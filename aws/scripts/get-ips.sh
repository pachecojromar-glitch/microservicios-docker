#!/usr/bin/env bash
# Muestra la IP pública de la tarea Fargate de cada microservicio (cambia cada vez que la tarea se reemplaza).
# Uso:  bash aws/scripts/get-ips.sh [cluster] [region]
CLUSTER="${1:-microservicios-cluster}"
REGION="${2:-us-east-1}"
for par in users-api:8000 auth-api:8001 orders-api:8002 products-api:8003; do
  s="${par%%:*}"; port="${par##*:}"
  task=$(aws ecs list-tasks --cluster "$CLUSTER" --service-name "$s-service" --region "$REGION" --query "taskArns[0]" --output text)
  if [ -z "$task" ] || [ "$task" = "None" ]; then printf "%-13s sin tareas en ejecución\n" "$s"; continue; fi
  eni=$(aws ecs describe-tasks --cluster "$CLUSTER" --tasks "$task" --region "$REGION" \
        --query "tasks[0].attachments[0].details[?name=='networkInterfaceId'].value | [0]" --output text)
  ip=$(aws ec2 describe-network-interfaces --network-interface-ids "$eni" --region "$REGION" \
        --query "NetworkInterfaces[0].Association.PublicIp" --output text)
  printf "%-13s http://%s:%s\n" "$s" "$ip" "$port"
done
