# Construye las 4 imágenes y las sube a Amazon ECR (Windows PowerShell).
# Uso (desde la raíz del repo):   .\aws\scripts\push-ecr.ps1
# Requisitos: Docker Desktop encendido y AWS CLI configurada (aws configure).
param([string]$Region = "us-east-1")

$ErrorActionPreference = "Continue"  # los errores de comandos se controlan con $LASTEXITCODE
$servicios = @("users-api", "auth-api", "orders-api", "products-api")

function Run($cmd) {
    Write-Host "> $cmd" -ForegroundColor DarkGray
    Invoke-Expression $cmd
    if ($LASTEXITCODE -ne 0) { throw "Falló: $cmd" }
}

$accountId = (aws sts get-caller-identity --query Account --output text)
if ($LASTEXITCODE -ne 0) { throw "AWS CLI sin credenciales. Ejecuta aws configure con las claves de tu usuario IAM." }
$registry = "$accountId.dkr.ecr.$Region.amazonaws.com"
Write-Host "Cuenta: $accountId   Registro: $registry" -ForegroundColor Cyan

# 1) Crear los repositorios (si no existen)
foreach ($s in $servicios) {
    aws ecr describe-repositories --repository-names $s --region $Region *> $null
    if ($LASTEXITCODE -ne 0) {
        Run "aws ecr create-repository --repository-name $s --region $Region --output text --query repository.repositoryUri"
    } else { Write-Host "Repositorio $s ya existe" }
}

# 2) Autenticar Docker contra ECR
aws ecr get-login-password --region $Region | docker login --username AWS --password-stdin $registry
if ($LASTEXITCODE -ne 0) { throw "No se pudo iniciar sesión en ECR" }

# 3) Construir, etiquetar y subir
foreach ($s in $servicios) {
    Write-Host "`n=== $s ===" -ForegroundColor Green
    Run "docker build --platform linux/amd64 -t ${s}:latest ./$s"
    Run "docker tag ${s}:latest $registry/${s}:latest"
    Run "docker push $registry/${s}:latest"
}

# 4) Verificar
foreach ($s in $servicios) {
    aws ecr describe-images --repository-name $s --region $Region `
        --query "imageDetails[].{repo:repositoryName,tags:join(',',imageTags),MB:imageSizeInBytes,subida:imagePushedAt}" --output table
}
