# Muestra la IP pública de la tarea Fargate de cada microservicio (cambia cada vez que la tarea se reemplaza).
# Uso:  .\aws\scripts\get-ips.ps1 [-Cluster microservicios-cluster] [-Region us-east-1]
param([string]$Cluster = "microservicios-cluster", [string]$Region = "us-east-1")

$puertos = @{ "users-api" = 8000; "auth-api" = 8001; "orders-api" = 8002; "products-api" = 8003 }
foreach ($s in $puertos.Keys | Sort-Object { $puertos[$_] }) {
    $task = aws ecs list-tasks --cluster $Cluster --service-name "$s-service" --region $Region --query "taskArns[0]" --output text
    if (-not $task -or $task -eq "None") { Write-Host ("{0,-13} sin tareas en ejecución" -f $s); continue }
    $eni = aws ecs describe-tasks --cluster $Cluster --tasks $task --region $Region `
        --query "tasks[0].attachments[0].details[?name=='networkInterfaceId'].value | [0]" --output text
    $ip = aws ec2 describe-network-interfaces --network-interface-ids $eni --region $Region `
        --query "NetworkInterfaces[0].Association.PublicIp" --output text
    Write-Host ("{0,-13} http://{1}:{2}" -f $s, $ip, $puertos[$s])
}
