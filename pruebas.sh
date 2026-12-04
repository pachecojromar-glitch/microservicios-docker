#!/usr/bin/env sh
# Pruebas rápidas de las 4 APIs con curl.
#   sh pruebas.sh                              -> local (localhost)
#   sh pruebas.sh <IP>                         -> las 4 APIs en el mismo host (EC2 / Docker)
#   sh pruebas.sh <IP_USERS> <IP_AUTH> <IP_ORDERS> <IP_PRODUCTS>   -> AWS Fargate (una IP por tarea)
U="${1:-localhost}"; A="${2:-$U}"; O="${3:-$U}"; P="${4:-$U}"
J="Content-Type: application/json"
s() { printf '\n\033[1;32m== %s\033[0m\n' "$1"; }

s "Users API  ($U:8000)"
curl -s "http://$U:8000/health"; echo
curl -s -X POST "http://$U:8000/users" -H "$J" -d "{\"nombre\":\"Omar\",\"email\":\"omar$(date +%s)@test.com\",\"password\":\"1234\"}"; echo
curl -s "http://$U:8000/users"; echo

s "Auth API   ($A:8001)"
curl -s "http://$A:8001/health"; echo
curl -s -X POST "http://$A:8001/login" -H "$J" -d '{"username":"admin","password":"admin123"}'; echo
curl -s -X POST "http://$A:8001/login" -H "$J" -d '{"username":"admin","password":"mala"}'; echo
curl -s "http://$A:8001/logins"; echo

s "Orders API ($O:8002)"
curl -s "http://$O:8002/health"; echo
curl -s -X POST "http://$O:8002/orders" -H "$J" -d '{"cliente":"Omar","producto":"Laptop","cantidad":1,"total":750}'; echo
curl -s "http://$O:8002/orders"; echo

s "Products API ($P:8003)"
curl -s "http://$P:8003/health"; echo
curl -s -X POST "http://$P:8003/products" -H "$J" -d '{"nombre":"Mouse","descripcion":"Inalámbrico","precio":12,"stock":50}'; echo
curl -s "http://$P:8003/products"; echo
