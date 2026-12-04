# Etapa 1: compilar con Maven
FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /build
COPY pom.xml .
RUN mvn -q dependency:go-offline
COPY src ./src
RUN mvn -q package -DskipTests

# Etapa 2: imagen liviana solo con el JRE
FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=build /build/target/auth-api.jar app.jar

# Motor de base de datos: sqlite (local, por defecto) o mysql (Amazon RDS en AWS).
# En AWS se sobrescribe con las variables de entorno de la definición de tarea de ECS.
ENV DB_ENGINE=sqlite
# SQLite: la base vive en /data (montado como volumen en docker-compose)
ENV DB_PATH=/data/auth.db
# Limita la RAM de Java para que quepa en una instancia pequeña
ENV JAVA_OPTS="-Xmx128m -XX:+UseSerialGC"
RUN mkdir -p /data
VOLUME ["/data"]

EXPOSE 8001

CMD ["sh", "-c", "java $JAVA_OPTS -jar app.jar"]
