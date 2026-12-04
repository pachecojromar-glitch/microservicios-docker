FROM python:3.12-slim

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app.py .

# Motor de base de datos: sqlite (local, por defecto) o mysql (Amazon RDS en AWS).
# En AWS se sobrescribe con las variables de entorno de la definición de tarea de ECS.
ENV DB_ENGINE=sqlite
# SQLite: la base vive en /data (montado como volumen en docker-compose)
ENV DB_PATH=/data/users.db
RUN mkdir -p /data
VOLUME ["/data"]

EXPOSE 8000

CMD ["gunicorn", "-w", "1", "-b", "0.0.0.0:8000", "app:app"]
