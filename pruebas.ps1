# Pruebas rápidas de las 4 APIs desde Windows PowerShell.
#   .\pruebas.ps1                                   -> local (localhost)
#   .\pruebas.ps1 <IP_USERS> <IP_AUTH> <IP_ORDERS> <IP_PRODUCTS>   -> AWS Fargate (una IP por tarea)
param([string]$U = "localhost", [string]$A = "", [string]$O = "", [string]$P = "")
if (-not $A) { $A = $U }; if (-not $O) { $O = $U }; if (-not $P) { $P = $U }

function Call($method, $url, $body = $null) {
    try {
        if ($body) { $r = Invoke-RestMethod -Method $method -Uri $url -ContentType "application/json; charset=utf-8" -Body ([System.Text.Encoding]::UTF8.GetBytes(($body | ConvertTo-Json -Compress))) }
        else { $r = Invoke-RestMethod -Method $method -Uri $url }
        Write-Host "$method $url" -ForegroundColor DarkGray; $r | ConvertTo-Json -Depth 5 -Compress
    } catch {
        Write-Host "$method $url -> $($_.Exception.Message)" -ForegroundColor Yellow
        if ($_.ErrorDetails.Message) { $_.ErrorDetails.Message }
    }
}

Write-Host "`n== Users API ($U`:8000)" -ForegroundColor Green
Call GET "http://$U`:8000/health"
Call POST "http://$U`:8000/users" @{ nombre = "Omar"; email = "omar$(Get-Random)@test.com"; password = "1234" }
Call GET "http://$U`:8000/users"

Write-Host "`n== Auth API ($A`:8001)" -ForegroundColor Green
Call GET "http://$A`:8001/health"
Call POST "http://$A`:8001/login" @{ username = "admin"; password = "admin123" }
Call POST "http://$A`:8001/login" @{ username = "admin"; password = "mala" }
Call GET "http://$A`:8001/logins"

Write-Host "`n== Orders API ($O`:8002)" -ForegroundColor Green
Call GET "http://$O`:8002/health"
Call POST "http://$O`:8002/orders" @{ cliente = "Omar"; producto = "Laptop"; cantidad = 1; total = 750 }
Call GET "http://$O`:8002/orders"

Write-Host "`n== Products API ($P`:8003)" -ForegroundColor Green
Call GET "http://$P`:8003/health"
Call POST "http://$P`:8003/products" @{ nombre = "Mouse"; descripcion = "Inalámbrico"; precio = 12; stock = 50 }
Call GET "http://$P`:8003/products"
