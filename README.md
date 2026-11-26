# Arquitectura de Microservicios: 4 APIs multilenguaje con SQLite y Docker

Cuatro APIs REST independientes, cada una con su propia base SQLite y su propio contenedor, orquestadas con Docker Compose.

| API | Lenguaje | Puerto | Base de datos | Volumen |
|---|---|---|---|---|
| Users API | Python (Flask) | 8000 | `users.db` | `users_data` |
| Auth API | Java 21 (HttpServer del JDK) | 8001 | `auth.db` | `auth_data` |
| Orders API | Go 1.24 (net/http) | 8002 | `orders.db` | `orders_data` |
| Products API | JavaScript (Node 22 + Express) | 8003 | `products.db` | `products_data` |

Se usaron librerías mínimas (sin Spring Boot ni ORMs) para que las 4 APIs quepan juntas en una instancia pequeña de AWS (1 GB de RAM).

## Estructura

```
.
├── docker-compose.yml
├── pruebas.sh              # pruebas rápidas con curl
├── users-api/              # Python: app.py, requirements.txt, Dockerfile
├── auth-api/               # Java: pom.xml, src/..., Dockerfile
├── orders-api/             # Go: main.go, go.mod, Dockerfile
└── products-api/           # JavaScript: index.js, package.json, Dockerfile
```

Cada API crea su base de datos y sus tablas automáticamente al arrancar (en `/data/<nombre>.db` dentro del contenedor). `/data` está montado en un volumen distinto para cada servicio, así que ningún servicio puede ver la base de otro y los datos sobreviven aunque el contenedor se elimine.

## Ejecutar

```bash
docker compose up -d --build     # construir y levantar los 4 servicios
docker compose ps                # estado de los contenedores
docker compose logs -f           # logs de todos (o: docker compose logs auth-api)
docker compose down              # detener y eliminar contenedores (los volúmenes se mantienen)
```

> `docker compose down -v` borra también los volúmenes, es decir, **todas las bases de datos**.

## Endpoints

### Users API — `http://localhost:8000`
| Método | Ruta | Descripción |
|---|---|---|
| GET | `/health` | Estado de la API |
| POST | `/users` | Registrar usuario `{"nombre","email","password"}` |
| GET | `/users` | Listar usuarios |
| GET | `/users/{id}` | Consultar usuario |
| PUT | `/users/{id}` | Actualizar (cualquier campo) |
| DELETE | `/users/{id}` | Eliminar |

La contraseña se guarda como hash SHA-256 y nunca se devuelve en las respuestas.

### Auth API — `http://localhost:8001`
| Método | Ruta | Descripción |
|---|---|---|
| GET | `/health` | Estado de la API |
| POST | `/login` | Login `{"username","password"}` → `200 {"valid":true}` o `401 {"valid":false}` |
| POST | `/register` | Registrar credenciales `{"username","password"}` |
| GET | `/logins` | Historial de intentos de login (guardado en `auth.db`) |

Usuario de prueba creado automáticamente: **admin / admin123**.

### Orders API — `http://localhost:8002`
| Método | Ruta | Descripción |
|---|---|---|
| GET | `/health` | Estado de la API |
| POST | `/orders` | Crear pedido `{"cliente","producto","cantidad","total"}` |
| GET | `/orders` | Listar pedidos |
| GET | `/orders/{id}` | Consultar pedido |
| PUT | `/orders/{id}/estado` | Cambiar estado `{"estado":"pendiente\|enviado\|entregado\|cancelado"}` |
| DELETE | `/orders/{id}` | Eliminar |

### Products API — `http://localhost:8003`
| Método | Ruta | Descripción |
|---|---|---|
| GET | `/health` | Estado de la API |
| POST | `/products` | Registrar `{"nombre","descripcion","precio","stock"}` |
| GET | `/products` | Listar productos |
| GET | `/products/{id}` | Consultar producto |
| PUT | `/products/{id}` | Actualizar (cualquier campo) |
| DELETE | `/products/{id}` | Eliminar |

## Probar

Con todo levantado:

```bash
sh pruebas.sh              # en tu máquina
sh pruebas.sh <IP-pública> # contra el servidor en AWS
```

Ejemplos sueltos:

```bash
curl -X POST localhost:8000/users -H "Content-Type: application/json" \
     -d '{"nombre":"Omar","email":"omar@test.com","password":"1234"}'

curl -X POST localhost:8001/login -H "Content-Type: application/json" \
     -d '{"username":"admin","password":"admin123"}'

curl -X POST localhost:8002/orders -H "Content-Type: application/json" \
     -d '{"cliente":"Omar","producto":"Laptop","cantidad":1,"total":750}'

curl -X POST localhost:8003/products -H "Content-Type: application/json" \
     -d '{"nombre":"Mouse","precio":12,"stock":50}'
```

En Windows (PowerShell) usa `curl.exe` en lugar de `curl`, o Postman.

## Demostrar la persistencia

```bash
curl localhost:8003/products          # hay datos
docker compose down                   # se eliminan los contenedores
docker compose up -d                  # se crean contenedores nuevos
curl localhost:8003/products          # los datos siguen ahí
docker volume ls                      # los 4 volúmenes, uno por servicio
```

Para ver una base por dentro:

```bash
docker compose exec users-api python -c "import sqlite3;print(sqlite3.connect('/data/users.db').execute('select * from users').fetchall())"
```

## Despliegue económico en AWS

La opción más barata es **una sola instancia EC2** con Docker Compose (sin ECS, Fargate, RDS ni balanceador, que cuestan bastante más).

1. Lanzar una EC2 **t3.micro** (o t2.micro), AMI **Ubuntu 24.04**, disco de 8 GB gp3.
2. Security Group: puerto 22 y puertos 8000‑8003 abiertos **solo para "Mi IP"**.
3. Conectarse por SSH y ejecutar:

```bash
# Docker + Compose
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker ubuntu && newgrp docker

# 2 GB de swap: la compilación de Java/Go necesita algo más de 1 GB de RAM
sudo fallocate -l 2G /swapfile && sudo chmod 600 /swapfile
sudo mkswap /swapfile && sudo swapon /swapfile

# Proyecto
git clone https://github.com/<tu-usuario>/<tu-repo>.git
cd <tu-repo>
docker compose up -d --build
```

4. Probar con `sh pruebas.sh <IP-pública>` desde tu máquina.
5. **Al terminar, detener (Stop) o terminar la instancia** para no consumir horas. Los volúmenes viven en el disco de la instancia: con Stop se conservan, con Terminate se pierden.
