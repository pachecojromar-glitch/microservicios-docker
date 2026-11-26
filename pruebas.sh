#!/bin/sh
# Pruebas rápidas de las 4 APIs. Uso:  sh pruebas.sh  [host]
# Ejemplo en AWS:  sh pruebas.sh 3.85.10.20
H=${1:-localhost}
JSON='Content-Type: application/json'

paso() { echo; echo "==> $1"; }

paso "USERS API (Python :8000)"
curl -s http://$H:8000/health; echo
curl -s -X POST http://$H:8000/users -H "$JSON" -d '{"nombre":"Omar","email":"omar@test.com","password":"1234"}'; echo
curl -s http://$H:8000/users; echo
curl -s -X PUT http://$H:8000/users/1 -H "$JSON" -d '{"nombre":"Omar Pacheco"}'; echo
curl -s http://$H:8000/users/1; echo

paso "AUTH API (Java :8001)"
curl -s http://$H:8001/health; echo
curl -s -X POST http://$H:8001/login -H "$JSON" -d '{"username":"admin","password":"admin123"}'; echo
curl -s -X POST http://$H:8001/login -H "$JSON" -d '{"username":"admin","password":"mala"}'; echo
curl -s http://$H:8001/logins; echo

paso "ORDERS API (Go :8002)"
curl -s http://$H:8002/health; echo
curl -s -X POST http://$H:8002/orders -H "$JSON" -d '{"cliente":"Omar","producto":"Laptop","cantidad":2,"total":1500}'; echo
curl -s -X PUT http://$H:8002/orders/1/estado -H "$JSON" -d '{"estado":"enviado"}'; echo
curl -s http://$H:8002/orders; echo

paso "PRODUCTS API (JavaScript :8003)"
curl -s http://$H:8003/health; echo
curl -s -X POST http://$H:8003/products -H "$JSON" -d '{"nombre":"Laptop","descripcion":"Core i5 16GB","precio":750,"stock":10}'; echo
curl -s -X PUT http://$H:8003/products/1 -H "$JSON" -d '{"stock":8}'; echo
curl -s http://$H:8003/products; echo
