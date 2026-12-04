# Guía paso a paso: ECR + ECS Fargate + RDS

Región: **us-east-1 (N. Virginia)**, la más económica y con todos los servicios. Todos los nombres de esta guía coinciden con los scripts y las plantillas del repositorio; si cambias alguno, cámbialo también allí.

| Recurso | Nombre |
|---|---|
| Grupo de seguridad de las tareas | `microservicios-ecs-sg` |
| Grupo de seguridad de RDS | `microservicios-rds-sg` |
| Instancia RDS | `microservicios-db` |
| Repositorios ECR | `users-api`, `auth-api`, `orders-api`, `products-api` |
| Rol IAM de ejecución de tareas | `ecsTaskExecutionRole` |
| Clúster ECS | `microservicios-cluster` |
| Servicios ECS | `users-api-service`, `auth-api-service`, `orders-api-service`, `products-api-service` |
| Grupos de logs | `/ecs/users-api`, `/ecs/auth-api`, `/ecs/orders-api`, `/ecs/products-api` |

**Orden recomendado:** 0 → 1 → 2 (RDS tarda ~10 min en crearse) → mientras tanto 3 (ECR) → 4 → 5 (ECS) → 6 (validar) → 7 (eliminar).

> 💲 Es una cuenta de AWS normal: Fargate, RDS y las IP públicas se cobran por hora mientras existan. Haz todo en una misma sesión de trabajo (grabación incluida) y elimina los recursos al terminar (Paso 7). Revisa en **Billing → Free Tier** si tu cuenta tiene capa gratuita o créditos para RDS.

> 🎥 Las líneas marcadas con 🎥 son lo que conviene grabar para el video.

---

## Paso 0. Preparación (una vez)

1. Ten instalados **Docker Desktop** (encendido) y **AWS CLI v2** (`aws --version`).
2. Copia el repositorio actualizado a tu carpeta `microservicios-docker` y comprueba que lo local sigue funcionando:
   ```powershell
   docker compose up -d --build
   .\pruebas.ps1
   ```
   🎥 *Parte 1 del video: `docker compose ps`, `.\pruebas.ps1`, `docker compose down` + `up -d` mostrando que los datos siguen, `docker volume ls`.*
3. **Usuario IAM para la CLI** (no uses las claves del usuario root):
   - Consola → **IAM** → **Users** → **Create user** → nombre `omar-cli` → **Attach policies directly** → `AdministratorAccess` (para la actividad; elimínalo al final) → **Create user**.
   - Entra al usuario → **Security credentials** → **Create access key** → caso de uso **Command Line Interface (CLI)** → copia el *Access key ID* y el *Secret access key* (solo se muestra una vez).
   - En PowerShell:
     ```powershell
     aws configure
     # AWS Access Key ID:     <tu access key>
     # AWS Secret Access Key: <tu secret key>
     # Default region name:   us-east-1
     # Default output format: json
     aws sts get-caller-identity
     ```
   Anota el número de cuenta (`Account`, 12 dígitos): es tu **`<ACCOUNT_ID>`**.

   > Las claves quedan en `C:\Users\<tu-usuario>\.aws\credentials`, fuera del repositorio. **Nunca** las pegues en código, en el README ni en el video.

4. **Alerta de presupuesto** (recomendado): Consola → **Billing and Cost Management** → **Budgets** → **Create budget** → plantilla **Monthly cost budget** → monto `10` USD → tu correo. AWS te avisa si el gasto se acerca a ese valor.

5. Define tus 5 contraseñas (solo letras y números, para evitar problemas con caracteres especiales) y guárdalas fuera del repositorio, por ejemplo en un bloc de notas:
   - Master de RDS (`admin`)
   - `users_user`, `auth_user`, `orders_user`, `products_user`

---

## Paso 1. Grupos de seguridad

Consola → **EC2** → **Security Groups** → **Create security group**. VPC: la **default** en ambos.

**1.1 `microservicios-ecs-sg`** (tareas Fargate)
- Description: `Acceso HTTP a los microservicios`
- Inbound rule: **Custom TCP**, Port range **8000-8003**, Source **Anywhere-IPv4 (0.0.0.0/0)**
- Outbound: dejar "All traffic" (necesario para descargar de ECR y llegar a RDS)

**1.2 `microservicios-rds-sg`** (base de datos)
- Description: `MySQL solo desde ECS y mi IP`
- Inbound rule 1: **MYSQL/Aurora (3306)**, Source **Custom** → selecciona `microservicios-ecs-sg`
- Inbound rule 2: **MYSQL/Aurora (3306)**, Source **My IP** (para ejecutar el script de inicialización y consultar los datos desde tu PC)

🎥 *Mostrar las reglas de entrada de los dos grupos: es la evidencia de "permisos de acceso a las bases de datos".*

### 1.3 Rol IAM de ejecución y grupos de logs

Las tareas de Fargate necesitan un rol IAM para **descargar la imagen de ECR** y **enviar los logs a CloudWatch**: el rol estándar `ecsTaskExecutionRole` con la política administrada `AmazonECSTaskExecutionRolePolicy`. Ese rol no puede crear grupos de logs, así que se crean antes.

```powershell
.\aws\scripts\setup-iam-logs.ps1
```
(Bash: `bash aws/scripts/setup-iam-logs.sh`). El script crea el rol si no existe (en algunas cuentas ya existe porque la consola de ECS lo crea), le adjunta la política y crea los 4 grupos `/ecs/<api>` con retención de 7 días.

*Por consola (alternativa, se ve mejor en el video):* **IAM** → **Roles** → **Create role** → *Trusted entity*: **AWS service** → *Use case*: **Elastic Container Service** → **Elastic Container Service Task** → **Next** → marca **AmazonECSTaskExecutionRolePolicy** → nombre `ecsTaskExecutionRole` → **Create role**. Los grupos de logs: **CloudWatch** → **Log groups** → **Create log group** → `/ecs/users-api` (×4).

🎥 *Mostrar el rol `ecsTaskExecutionRole` con su política: es la parte de IAM que pide la actividad.*

---

## Paso 2. Amazon RDS (MySQL)

### 2.1 Crear la instancia

Consola → **RDS** → **Create database**:

| Opción | Valor |
|---|---|
| Creation method | **Standard create** |
| Engine | **MySQL**, versión **8.0.x** (la más reciente de 8.0) |
| Templates | **Free tier** (o **Sandbox / Dev/Test**) |
| Deployment | **Single-AZ DB instance** |
| DB instance identifier | `microservicios-db` |
| Master username | `admin` |
| Credentials management | **Self managed** → escribe la contraseña master |
| Instance class | **db.t3.micro** (o db.t4g.micro) |
| Storage | gp2/gp3, **20 GiB**, desmarcar *Enable storage autoscaling* |
| Compute resource | Don't connect to an EC2 compute resource |
| VPC | Default VPC |
| **Public access** | **Yes** (para inicializarla desde tu PC; el SG la protege) |
| VPC security group | **Choose existing** → `microservicios-rds-sg` (quita `default`) |
| Database authentication | Password authentication |
| Monitoring | Desmarcar **Performance Insights** y **Enhanced Monitoring** (no hacen falta y generan costo) |
| Additional configuration → Initial database name | **vacío** (las bases las crea `init.sql`) |
| Backup retention | 1 día (o desactivar backups automáticos) |

**Create database** y espera a que el estado sea **Available** (5‑15 min). Mientras tanto, haz el Paso 3.

Cuando esté lista: clic en `microservicios-db` → **Connectivity & security** → copia el **Endpoint** (algo como `microservicios-db.xxxxxxxx.us-east-1.rds.amazonaws.com`). Es tu **`<RDS_ENDPOINT>`**.

🎥 *Mostrar la instancia Available, el endpoint y el security group asociado.*

### 2.2 Crear las 4 bases de datos y los 4 usuarios

1. Copia `aws/rds/init.sql` como **`aws/rds/init.local.sql`** (está en `.gitignore`, no se sube).
2. En `init.local.sql` reemplaza `CAMBIAR_PASS_USERS`, `CAMBIAR_PASS_AUTH`, `CAMBIAR_PASS_ORDERS` y `CAMBIAR_PASS_PRODUCTS` por tus contraseñas.
3. Ejecútalo contra RDS con el cliente de MySQL que trae la imagen de Docker (no hace falta instalar nada):

   **PowerShell**
   ```powershell
   $RDS = "<RDS_ENDPOINT>"
   Get-Content aws\rds\init.local.sql -Raw | docker run --rm -i mysql:8.0 mysql -h $RDS -u admin -p"<PASSWORD_MASTER>"
   ```
   **Bash**
   ```bash
   docker run --rm -i mysql:8.0 mysql -h <RDS_ENDPOINT> -u admin -p'<PASSWORD_MASTER>' < aws/rds/init.local.sql
   ```

   La salida debe listar `users_db`, `auth_db`, `orders_db`, `products_db`, los 4 usuarios y sus `GRANT ALL PRIVILEGES ON <su_db>.*`.

   *Alternativa gráfica:* **MySQL Workbench** → nueva conexión con el endpoint, usuario `admin` → abrir `init.local.sql` → ejecutar (⚡).

🎥 *Mostrar la ejecución del script y los GRANT de cada usuario.*

---

## Paso 3. Publicar las imágenes en Amazon ECR

Desde la raíz del repositorio:

**PowerShell**
```powershell
.\aws\scripts\push-ecr.ps1
```
> Si Windows bloquea el script: `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass` y vuelve a ejecutarlo.

**Bash / Git Bash**
```bash
bash aws/scripts/push-ecr.sh
```

El script hace los 5 puntos que pide la actividad:
1. Crea los repositorios `users-api`, `auth-api`, `orders-api`, `products-api` (si no existen).
2. Construye las imágenes (`docker build --platform linux/amd64`).
3. Autentica Docker con ECR (`aws ecr get-login-password | docker login ...`).
4. Etiqueta y sube cada imagen (`<ACCOUNT_ID>.dkr.ecr.us-east-1.amazonaws.com/<api>:latest`).
5. Verifica con `aws ecr describe-images`.

Si prefieres hacerlo a mano (por ejemplo para que se vea cada comando en el video), son estos comandos por cada API:
```powershell
aws ecr create-repository --repository-name users-api --region us-east-1
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin <ACCOUNT_ID>.dkr.ecr.us-east-1.amazonaws.com
docker build --platform linux/amd64 -t users-api ./users-api
docker tag users-api:latest <ACCOUNT_ID>.dkr.ecr.us-east-1.amazonaws.com/users-api:latest
docker push <ACCOUNT_ID>.dkr.ecr.us-east-1.amazonaws.com/users-api:latest
```

Verifica en la consola: **ECR** → **Private repositories** → cada repositorio tiene la imagen `latest`.

🎥 *Mostrar el script (o los comandos) y los 4 repositorios con su imagen en la consola de ECR.*

---

## Paso 4. Clúster y definiciones de tarea (ECS)

### 4.1 Clúster

Consola → **Amazon ECS** → **Clusters** → **Create cluster**
- Cluster name: `microservicios-cluster`
- Infrastructure: **AWS Fargate (serverless)** únicamente
- **Create**

### 4.2 Definiciones de tarea (×4)

Consola → **ECS** → **Task definitions** → **Create new task definition** → **Create new task definition with JSON**.

1. Borra el JSON de ejemplo y pega el contenido de `aws/task-definitions/users-api.json`.
2. **En el editor de la consola** (no en el archivo del repo) reemplaza:
   - `<ACCOUNT_ID>` (aparece 2 veces) → tu número de cuenta
   - `<RDS_ENDPOINT>` → el endpoint de RDS
   - `<PASSWORD_USERS>` → la contraseña de `users_user`
3. **Create**.
4. Repite con `auth-api.json`, `orders-api.json` y `products-api.json` (cada una con su contraseña).

Qué define cada plantilla:
- **Fargate**, red `awsvpc`, **0.25 vCPU / 512 MB**, Linux x86_64.
- **Imagen** de ECR y **puerto** del contenedor (8000, 8001, 8002, 8003).
- **Rol IAM**: `ecsTaskExecutionRole` como *task execution role* (descargar la imagen de ECR y escribir logs). No hace falta *task role* porque las APIs no llaman a servicios de AWS: se conectan a RDS con usuario y contraseña de MySQL.
- **Variables de entorno** de conexión: `DB_ENGINE=mysql`, `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, `DB_PASSWORD`.
- **Logs** en CloudWatch (`awslogs`, grupo `/ecs/<api>`).

> *Alternativa por CLI:* copia la plantilla como `aws/task-definitions/users-api.local.json` (ignorado por git), reemplaza los valores y ejecuta
> `aws ecs register-task-definition --cli-input-json file://aws/task-definitions/users-api.local.json`.

🎥 *Mostrar una definición de tarea: imagen de ECR, puerto, `ecsTaskExecutionRole` y las variables de entorno (puedes tapar la contraseña).*

---

## Paso 5. Servicios Fargate (×4)

Consola → **ECS** → **Clusters** → `microservicios-cluster` → pestaña **Services** → **Create**.

| Sección | Valor |
|---|---|
| Compute options | **Launch type** → **FARGATE**, Platform version **LATEST** |
| Application type | **Service** |
| Task definition | Family `users-api`, Revision la más reciente |
| Service name | `users-api-service` |
| Desired tasks | **1** |
| Networking → VPC | default |
| Subnets | todas las de la VPC default (son públicas) |
| Security group | **Use an existing security group** → `microservicios-ecs-sg` (quita `default`) |
| **Public IP** | **Turned on** (sin esto la tarea no puede descargar la imagen ni recibir peticiones) |
| Load balancing | Ninguno |

**Create** y repite para `auth-api`, `orders-api` y `products-api` (servicios `auth-api-service`, `orders-api-service`, `products-api-service`).

Espera a que cada servicio muestre **1/1 tasks running** (1‑3 min).

🎥 *Mostrar el clúster con los 4 servicios en estado Active y 1/1 Running.*

---

## Paso 6. Validación

### 6.1 IPs públicas de las tareas

```powershell
.\aws\scripts\get-ips.ps1
```
(o en la consola: servicio → **Tasks** → tarea → **Configuration** → **Public IP**)

```
users-api     http://3.85.x.x:8000
auth-api      http://54.90.x.x:8001
orders-api    http://34.201.x.x:8002
products-api  http://44.204.x.x:8003
```

### 6.2 Endpoints CRUD

```powershell
.\pruebas.ps1 <IP_USERS> <IP_AUTH> <IP_ORDERS> <IP_PRODUCTS>
```
Cada `/health` debe responder **`"db_engine": "mysql"`**: es la prueba de que la misma imagen ahora usa RDS. Para mostrar el CRUD completo (PUT y DELETE), usa Postman o:
```powershell
Invoke-RestMethod -Method Put -Uri http://<IP_PRODUCTS>:8003/products/1 -ContentType "application/json" -Body '{"stock":40}'
Invoke-RestMethod -Method Delete -Uri http://<IP_ORDERS>:8002/orders/1
```

🎥 *Mostrar las respuestas de las 4 APIs desplegadas.*

### 6.3 Ver los datos en RDS

```powershell
docker run --rm -it mysql:8.0 mysql -h <RDS_ENDPOINT> -u admin -p
```
```sql
SELECT * FROM users_db.users;
SELECT * FROM auth_db.credentials;
SELECT * FROM auth_db.login_logs;
SELECT * FROM orders_db.orders;
SELECT * FROM products_db.products;
```

**Aislamiento** (cada microservicio solo accede a su base):
```powershell
docker run --rm -it mysql:8.0 mysql -h <RDS_ENDPOINT> -u users_user -p
```
```sql
SHOW DATABASES;                         -- solo users_db (más information_schema y performance_schema)
SELECT * FROM products_db.products;     -- ERROR 1142: SELECT command denied
```

🎥 *Mostrar los registros creados desde las APIs y el error de acceso denegado.*

### 6.4 Persistencia tras reemplazar las tareas

1. ECS → `products-api-service` → **Update service** → marca **Force new deployment** → **Update** (o en **Tasks** selecciona la tarea → **Stop**; ECS crea otra automáticamente).
2. Espera a que la tarea nueva esté **Running**. Tendrá **otra IP pública**: vuelve a ejecutar `.\aws\scripts\get-ips.ps1`.
3. `curl.exe http://<NUEVA_IP>:8003/products` → **los productos siguen ahí** porque viven en RDS, no en el contenedor.

Repite con los otros servicios si quieres mostrarlo en todos.

🎥 *Mostrar la tarea vieja detenida, la nueva corriendo con otra IP y los mismos datos.*

### 6.5 Logs en CloudWatch

Consola → **CloudWatch** → **Logs** → **Log groups** → `/ecs/users-api` → el stream más reciente. Debe aparecer:
```
Users API usando mysql (microservicios-db.xxxx.us-east-1.rds.amazonaws.com/users_db)
```
y las peticiones atendidas. Igual en `/ecs/auth-api`, `/ecs/orders-api`, `/ecs/products-api`.

🎥 *Mostrar el log de arranque de al menos dos servicios.*

### Checklist de la Parte 5

- [ ] 4 servicios **Running** en Fargate
- [ ] APIs accesibles por los puertos 8000‑8003
- [ ] CRUD funcionando
- [ ] `/health` con `db_engine: mysql` y datos visibles en cada base de RDS
- [ ] Datos intactos después de reemplazar tareas
- [ ] SG de RDS solo desde ECS + `GRANT` por usuario (acceso denegado a bases ajenas)
- [ ] Logs en CloudWatch

---

## Problemas frecuentes

| Síntoma | Causa y solución |
|---|---|
| Tarea en *STOPPED* con `CannotPullContainerError` | **Public IP** desactivada en el servicio o URI de imagen incorrecta (revisa `<ACCOUNT_ID>`). |
| `ResourceInitializationError ... log group does not exist` | Faltan los grupos de logs: ejecuta `.\aws\scripts\setup-iam-logs.ps1` y redepliega el servicio. |
| `ECS was unable to assume the role ... ecsTaskExecutionRole` | El rol no existe o no tiene la relación de confianza con `ecs-tasks.amazonaws.com`: ejecuta `setup-iam-logs.ps1`. |
| Log: `Esperando la base de datos ... timed out` | Falta la regla 3306 desde `microservicios-ecs-sg` en `microservicios-rds-sg`, o el endpoint es incorrecto. |
| Log: `Access denied for user ...` | Contraseña distinta a la de `init.local.sql`, o no se ejecutó el script. Corrige la variable en una **nueva revisión** de la definición de tarea y actualiza el servicio. |
| No responde `http://IP:8000` | Falta la regla 8000‑8003 en `microservicios-ecs-sg`, o la tarea se reemplazó y cambió de IP. |
| Cambiaste una contraseña en `init.local.sql` y lo volviste a ejecutar | `CREATE USER IF NOT EXISTS` no cambia usuarios existentes: usa `ALTER USER 'users_user'@'%' IDENTIFIED BY 'nueva';` |
| `Unable to locate credentials` / `InvalidClientTokenId` | Ejecuta `aws configure` con las claves del usuario IAM (Paso 0.3). |
| `init.sql` no conecta desde tu PC | RDS sin *Public access* o tu IP cambió: edita la regla *My IP* del SG de RDS. |

---

## Paso 7. Eliminar los recursos (al terminar)

En este orden:

1. **ECS** → clúster → **Services**: selecciona cada servicio → **Delete service** (marca *Force delete*).
2. **ECS** → **Clusters** → `microservicios-cluster` → **Delete cluster**.
3. **ECS** → **Task definitions**: cada familia → selecciona las revisiones → **Actions → Deregister**, y luego **Delete**.
4. **ECR**: elimina los 4 repositorios (borra también las imágenes).
5. **RDS** → `microservicios-db` → **Actions → Delete** → desmarca *Create final snapshot* y *Retain automated backups* → escribe `delete me`.
6. **EC2** → **Security Groups**: borra `microservicios-ecs-sg` y `microservicios-rds-sg` (cuando ya no los use nada).
7. **CloudWatch** → **Log groups**: borra los 4 grupos `/ecs/...`.
8. **IAM**: si ya no lo vas a usar, desactiva o borra la *access key* del usuario `omar-cli` (o el usuario completo). El rol `ecsTaskExecutionRole` no genera costo y puede quedarse.
9. Al día siguiente revisa **Billing → Bills** para confirmar que no quedó nada cobrando.

Por CLI (opcional):
```bash
for s in users-api auth-api orders-api products-api; do
  aws ecs delete-service --cluster microservicios-cluster --service $s-service --force
  aws ecr delete-repository --repository-name $s --force
  aws logs delete-log-group --log-group-name /ecs/$s
done
aws ecs delete-cluster --cluster microservicios-cluster
aws rds delete-db-instance --db-instance-identifier microservicios-db --skip-final-snapshot --delete-automated-backups
```

---

## Guion sugerido para el video (8‑12 min)

1. **Local** (Parte 1): `docker compose up -d --build`, `docker compose ps`, `.\pruebas.ps1`, persistencia con `down`/`up`, `docker volume ls`.
2. **Código**: mostrar `DB_ENGINE` en `docker-compose.yml` y en una definición de tarea; explicar que es la misma imagen.
3. **ECR**: `push-ecr.ps1` y los 4 repositorios en la consola.
4. **IAM + RDS**: rol `ecsTaskExecutionRole`; instancia Available, SG, ejecución de `init.sql` y GRANTs.
5. **ECS**: clúster, definiciones de tarea (roles, puertos, variables) y 4 servicios Running.
6. **Pruebas**: `get-ips.ps1`, `pruebas.ps1` con las 4 IPs, `db_engine: mysql`.
7. **Datos en RDS**: `SELECT` en cada base + acceso denegado entre bases.
8. **Persistencia**: forzar nuevo despliegue → nueva IP → mismos datos.
9. **CloudWatch**: logs de arranque y peticiones.
10. **Cierre**: mencionar que se eliminan los recursos al terminar.
