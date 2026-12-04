# Microservicios en AWS ECS con Fargate y Amazon RDS

Cuatro APIs REST independientes (Python, Java, Go y JavaScript). En **local** cada una usa su propia base **SQLite** con Docker Compose; en **AWS** se ejecutan en **Amazon ECS con Fargate**, con imágenes en **Amazon ECR**, y cada una se conecta a **su propia base de datos en Amazon RDS (MySQL 8.0)**.

El motor de base de datos se elige con la variable de entorno **`DB_ENGINE`** (`sqlite` | `mysql`): es **el mismo código y la misma imagen** en los dos entornos.

| API | Lenguaje | Puerto | Local (SQLite) | AWS (RDS MySQL) | Usuario RDS |
|---|---|---|---|---|---|
| Users API | Python 3.12 (Flask + PyMySQL) | 8000 | `users.db` | `users_db` | `users_user` |
| Auth API | Java 21 (HttpServer + JDBC) | 8001 | `auth.db` | `auth_db` | `auth_user` |
| Orders API | Go 1.24 (net/http + database/sql) | 8002 | `orders.db` | `orders_db` | `orders_user` |
| Products API | JavaScript (Node 22 + Express + mysql2) | 8003 | `products.db` | `products_db` | `products_user` |

## Arquitectura

```mermaid
flowchart LR
    subgraph Local["Entorno local · Docker Compose"]
        U1[users-api :8000] --- V1[(users.db)]
        A1[auth-api :8001] --- V2[(auth.db)]
        O1[orders-api :8002] --- V3[(orders.db)]
        P1[products-api :8003] --- V4[(products.db)]
    end

    subgraph AWS["AWS · us-east-1 · VPC por defecto"]
        ECR[(Amazon ECR<br/>4 repositorios)]
        subgraph ECS["ECS cluster · Fargate"]
            U2[users-api-service]
            A2[auth-api-service]
            O2[orders-api-service]
            P2[products-api-service]
        end
        subgraph RDS["Amazon RDS · MySQL 8.0"]
            D1[(users_db)]
            D2[(auth_db)]
            D3[(orders_db)]
            D4[(products_db)]
        end
        CW[CloudWatch Logs]
    end

    Cliente((Cliente HTTP)) -->|8000-8003| ECS
    ECR -.imagen.-> ECS
    U2 -->|users_user| D1
    A2 -->|auth_user| D2
    O2 -->|orders_user| D3
    P2 -->|products_user| D4
    ECS -.logs.-> CW
```

- **ECR**: un repositorio por microservicio.
- **ECS + Fargate**: un servicio por microservicio (1 tarea, 0.25 vCPU / 512 MB), con IP pública para el acceso externo y para descargar la imagen de ECR.
- **RDS MySQL**: una instancia con **4 bases de datos y 4 usuarios**; cada usuario tiene `GRANT` solo sobre su base, así que cada microservicio accede **exclusivamente** a la suya.
- **Seguridad**: el grupo de seguridad de RDS solo admite el puerto 3306 desde el grupo de seguridad de las tareas ECS (y desde tu IP para la administración). Las tareas usan el rol IAM `ecsTaskExecutionRole` (política `AmazonECSTaskExecutionRolePolicy`) para descargar la imagen de ECR y escribir en CloudWatch.
- **CloudWatch Logs**: un grupo de registros por servicio (`/ecs/users-api`, …).

**¿Por qué RDS y no DynamoDB?** Las APIs ya usan SQL: con RDS solo cambia el driver y algunos detalles del dialecto, y el aislamiento por microservicio se resuelve con usuarios y permisos de MySQL (`GRANT` por base). Una sola instancia db.t3.micro aloja las 4 bases, lo que mantiene el costo bajo.

## Estructura

```
.
├── docker-compose.yml          # local: 4 APIs + SQLite + 4 volúmenes
├── docker-compose.mysql.yml    # opcional: probar el modo mysql en tu PC
├── .env.example                # plantilla de contraseñas locales (.env no se sube)
├── pruebas.sh / pruebas.ps1    # pruebas rápidas con curl / PowerShell
├── users-api/                  # Python: app.py, requirements.txt, Dockerfile
├── auth-api/                   # Java: pom.xml, src/..., Dockerfile
├── orders-api/                 # Go: main.go, go.mod, Dockerfile
├── products-api/               # JavaScript: index.js, package.json, Dockerfile
├── aws/
│   ├── rds/init.sql            # crea las 4 bases y los 4 usuarios en RDS
│   ├── iam/                    # política de confianza del rol ecsTaskExecutionRole
│   ├── task-definitions/       # definiciones de tarea ECS (plantillas sin credenciales)
│   └── scripts/                # setup-iam-logs, push-ecr (sube imágenes), get-ips (IPs de las tareas)
└── docs/GUIA-AWS.md            # guía paso a paso del despliegue
```

## Variables de entorno

| Variable | Local | AWS | Descripción |
|---|---|---|---|
| `DB_ENGINE` | `sqlite` | `mysql` | Motor de base de datos |
| `DB_PATH` | `/data/<api>.db` | – | Archivo SQLite |
| `DB_HOST` | – | endpoint de RDS | Servidor MySQL |
| `DB_PORT` | – | `3306` | Puerto MySQL |
| `DB_NAME` | – | `users_db`, `auth_db`, … | Base de datos del microservicio |
| `DB_USER` | – | `users_user`, `auth_user`, … | Usuario con acceso solo a esa base |
| `DB_PASSWORD` | – | (secreto) | Se define en la tarea de ECS, **nunca en GitHub** |
| `PORT` | 8000–8003 | 8000–8003 | Puerto HTTP |

Cada API crea sus tablas al arrancar (`CREATE TABLE IF NOT EXISTS`) y, en AWS, reintenta la conexión unos segundos por si RDS tarda en responder. Las conexiones a RDS van cifradas con TLS.

## 1. Ejecución local (SQLite)

```bash
docker compose up -d --build     # construir y levantar los 4 servicios
docker compose ps                # estado
sh pruebas.sh                    # o en Windows: .\pruebas.ps1
docker compose logs auth-api     # logs de un servicio
```

Persistencia local:

```bash
docker compose down              # elimina los contenedores (los volúmenes quedan)
docker compose up -d
curl localhost:8003/products     # los datos siguen ahí
docker volume ls                 # users_data, auth_data, orders_data, products_data
```

> `docker compose down -v` borra también los volúmenes, es decir, todas las bases.

### Opcional: probar el modo MySQL en tu PC

Levanta un MySQL 8.0 local con el mismo `init.sql` de RDS y pone `DB_ENGINE=mysql` en las 4 APIs:

```bash
cp .env.example .env             # Windows: copy .env.example .env  (y edita las claves)
docker compose -f docker-compose.yml -f docker-compose.mysql.yml up -d --build
sh pruebas.sh                    # /health debe responder "db_engine": "mysql"
docker compose -f docker-compose.yml -f docker-compose.mysql.yml down -v
```

## 2. Despliegue en AWS

Resumen (el paso a paso, con lo que hay que elegir en cada pantalla, está en **[docs/GUIA-AWS.md](docs/GUIA-AWS.md)**):

1. Usuario IAM con `aws configure` y alerta de presupuesto.
2. Grupos de seguridad `microservicios-ecs-sg` (8000‑8003) y `microservicios-rds-sg` (3306 desde el SG de ECS); rol `ecsTaskExecutionRole` y grupos de logs (`aws/scripts/setup-iam-logs`).
3. RDS MySQL 8.0 `microservicios-db` y ejecutar `aws/rds/init.sql` (4 bases + 4 usuarios).
4. ECR: `.\aws\scripts\push-ecr.ps1` (o `bash aws/scripts/push-ecr.sh`).
5. ECS: clúster Fargate `microservicios-cluster`, 4 definiciones de tarea (`aws/task-definitions/`) y 4 servicios con IP pública.
6. Validar: `.\aws\scripts\get-ips.ps1` y `.\pruebas.ps1 <IP_USERS> <IP_AUTH> <IP_ORDERS> <IP_PRODUCTS>`.
7. **Eliminar los recursos al terminar.**

## Endpoints

### Users API — puerto 8000
| Método | Ruta | Descripción |
|---|---|---|
| GET | `/health` | Estado y motor de BD (`db_engine`) |
| POST | `/users` | Registrar `{"nombre","email","password"}` |
| GET | `/users` | Listar |
| GET | `/users/{id}` | Consultar |
| PUT | `/users/{id}` | Actualizar (cualquier campo) |
| DELETE | `/users/{id}` | Eliminar |

La contraseña se guarda como hash SHA-256 y nunca se devuelve.

### Auth API — puerto 8001
| Método | Ruta | Descripción |
|---|---|---|
| GET | `/health` | Estado y motor de BD |
| POST | `/login` | `{"username","password"}` → `200 {"valid":true}` o `401 {"valid":false}` |
| POST | `/register` | Registrar credenciales `{"username","password"}` |
| GET | `/logins` | Historial de intentos de login |

Usuario de prueba creado automáticamente: **admin / admin123**.

### Orders API — puerto 8002
| Método | Ruta | Descripción |
|---|---|---|
| GET | `/health` | Estado y motor de BD |
| POST | `/orders` | Crear `{"cliente","producto","cantidad","total"}` |
| GET | `/orders` | Listar |
| GET | `/orders/{id}` | Consultar |
| PUT | `/orders/{id}/estado` | `{"estado":"pendiente\|enviado\|entregado\|cancelado"}` |
| DELETE | `/orders/{id}` | Eliminar |

### Products API — puerto 8003
| Método | Ruta | Descripción |
|---|---|---|
| GET | `/health` | Estado y motor de BD |
| POST | `/products` | Registrar `{"nombre","descripcion","precio","stock"}` |
| GET | `/products` | Listar |
| GET | `/products/{id}` | Consultar |
| PUT | `/products/{id}` | Actualizar (cualquier campo) |
| DELETE | `/products/{id}` | Eliminar |

## Seguridad

- No hay contraseñas ni claves de AWS en el repositorio: `init.sql` y las definiciones de tarea tienen marcadores (`CAMBIAR_PASS_…`, `<PASSWORD_…>`), y los archivos con valores reales (`.env`, `*.local.json`, `init.local.sql`) están en `.gitignore`.
- Cada microservicio usa un usuario de MySQL distinto con permisos solo sobre su base.
- RDS solo acepta conexiones desde el grupo de seguridad de ECS (y desde tu IP mientras administras).
