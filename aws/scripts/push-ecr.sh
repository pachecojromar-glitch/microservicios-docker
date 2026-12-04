#!/usr/bin/env bash
# Construye las 4 imágenes y las sube a Amazon ECR (Linux / Mac / Git Bash).
# Uso (desde la raíz del repo):   bash aws/scripts/push-ecr.sh [region]
set -euo pipefail
REGION="${1:-us-east-1}"
SERVICIOS="users-api auth-api orders-api products-api"

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
REGISTRY="$ACCOUNT_ID.dkr.ecr.$REGION.amazonaws.com"
echo "Cuenta: $ACCOUNT_ID   Registro: $REGISTRY"

# 1) Crear los repositorios (si no existen)
for s in $SERVICIOS; do
  aws ecr describe-repositories --repository-names "$s" --region "$REGION" >/dev/null 2>&1 \
    || aws ecr create-repository --repository-name "$s" --region "$REGION" --query repository.repositoryUri --output text
done

# 2) Autenticar Docker contra ECR
aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "$REGISTRY"

# 3) Construir, etiquetar y subir
for s in $SERVICIOS; do
  echo "=== $s ==="
  docker build --platform linux/amd64 -t "$s:latest" "./$s"
  docker tag "$s:latest" "$REGISTRY/$s:latest"
  docker push "$REGISTRY/$s:latest"
done

# 4) Verificar
for s in $SERVICIOS; do
  aws ecr describe-images --repository-name "$s" --region "$REGION" \
    --query "imageDetails[].{repo:repositoryName,tags:join(',',imageTags),MB:imageSizeInBytes,subida:imagePushedAt}" --output table
done
