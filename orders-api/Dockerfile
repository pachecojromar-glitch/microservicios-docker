# Etapa 1: compilar el binario
FROM golang:1.24-alpine AS build
WORKDIR /src
COPY go.mod ./
COPY main.go .
# go mod tidy descarga el driver SQLite y genera go.sum
RUN go mod tidy && CGO_ENABLED=0 go build -ldflags="-s -w" -o orders-api .

# Etapa 2: imagen mínima
FROM alpine:3.20
WORKDIR /app
COPY --from=build /src/orders-api .

# Motor de base de datos: sqlite (local, por defecto) o mysql (Amazon RDS en AWS).
# En AWS se sobrescribe con las variables de entorno de la definición de tarea de ECS.
ENV DB_ENGINE=sqlite
# SQLite: la base vive en /data (montado como volumen en docker-compose)
ENV DB_PATH=/data/orders.db
RUN mkdir -p /data
VOLUME ["/data"]

EXPOSE 8002

CMD ["./orders-api"]
