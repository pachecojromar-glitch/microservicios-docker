FROM node:22-alpine

WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci --omit=dev

COPY index.js .

# SQLite: la base vive en /data (montado como volumen en docker-compose)
ENV DB_PATH=/data/products.db
RUN mkdir -p /data
VOLUME ["/data"]

EXPOSE 8003

CMD ["node", "--disable-warning=ExperimentalWarning", "index.js"]
