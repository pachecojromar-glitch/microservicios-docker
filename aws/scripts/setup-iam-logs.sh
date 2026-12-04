#!/usr/bin/env bash
# Crea el rol de ejecución de tareas ECS y los 4 grupos de logs de CloudWatch (Linux / Mac / Git Bash).
# Uso (desde la raíz del repo):   bash aws/scripts/setup-iam-logs.sh [region]
set -euo pipefail
REGION="${1:-us-east-1}"
ROL="ecsTaskExecutionRole"

# 1) Rol IAM que usa ECS para descargar la imagen de ECR y enviar logs a CloudWatch
if ! aws iam get-role --role-name "$ROL" >/dev/null 2>&1; then
  aws iam create-role --role-name "$ROL" \
    --assume-role-policy-document file://aws/iam/ecs-tasks-trust-policy.json \
    --description "Rol de ejecucion de tareas ECS (ECR + CloudWatch Logs)" --query Role.Arn --output text
else
  echo "El rol $ROL ya existe"
fi
aws iam attach-role-policy --role-name "$ROL" \
  --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy
aws iam list-attached-role-policies --role-name "$ROL" --output table

# 2) Grupos de logs (el rol de ejecución no tiene permiso para crearlos por su cuenta)
for s in users-api auth-api orders-api products-api; do
  aws logs create-log-group --log-group-name "/ecs/$s" --region "$REGION" 2>/dev/null \
    && echo "Grupo de logs /ecs/$s creado" || echo "Grupo de logs /ecs/$s ya existe"
  aws logs put-retention-policy --log-group-name "/ecs/$s" --retention-in-days 7 --region "$REGION"
done
aws logs describe-log-groups --log-group-name-prefix /ecs/ --region "$REGION" \
  --query "logGroups[].{grupo:logGroupName,dias:retentionInDays}" --output table
