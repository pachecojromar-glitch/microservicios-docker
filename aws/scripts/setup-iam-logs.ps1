# Crea el rol de ejecución de tareas ECS y los 4 grupos de logs de CloudWatch (Windows PowerShell).
# Uso (desde la raíz del repo):   .\aws\scripts\setup-iam-logs.ps1
param([string]$Region = "us-east-1")
$ErrorActionPreference = "Continue"  # los errores de comandos se controlan con $LASTEXITCODE
$rol = "ecsTaskExecutionRole"

# 1) Rol IAM que usa ECS para descargar la imagen de ECR y enviar logs a CloudWatch
aws iam get-role --role-name $rol *> $null
if ($LASTEXITCODE -ne 0) {
    Write-Host "Creando el rol $rol ..." -ForegroundColor Cyan
    aws iam create-role --role-name $rol `
        --assume-role-policy-document file://aws/iam/ecs-tasks-trust-policy.json `
        --description "Rol de ejecucion de tareas ECS (ECR + CloudWatch Logs)" --query Role.Arn --output text
    if ($LASTEXITCODE -ne 0) { throw "No se pudo crear el rol $rol" }
} else { Write-Host "El rol $rol ya existe" }
aws iam attach-role-policy --role-name $rol `
    --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy
if ($LASTEXITCODE -ne 0) { throw "No se pudo adjuntar la política al rol" }
aws iam list-attached-role-policies --role-name $rol --output table

# 2) Grupos de logs (el rol de ejecución no tiene permiso para crearlos por su cuenta)
foreach ($s in "users-api", "auth-api", "orders-api", "products-api") {
    $g = "/ecs/$s"
    aws logs create-log-group --log-group-name $g --region $Region *> $null
    if ($LASTEXITCODE -eq 0) { Write-Host "Grupo de logs $g creado" } else { Write-Host "Grupo de logs $g ya existe" }
    # Conservar los logs 7 días para no acumular costos
    aws logs put-retention-policy --log-group-name $g --retention-in-days 7 --region $Region
}
aws logs describe-log-groups --log-group-name-prefix /ecs/ --region $Region `
    --query "logGroups[].{grupo:logGroupName,dias:retentionInDays}" --output table
