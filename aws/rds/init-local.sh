#!/bin/sh
# Solo para la prueba local con docker-compose.mysql.yml:
# ejecuta init.sql usando APP_DB_PASSWORD como contraseña de los 4 usuarios.
set -e
sed "s/CAMBIAR_PASS_[A-Z]*/${APP_DB_PASSWORD}/g" /init/init.sql | mysql -uroot -p"${MYSQL_ROOT_PASSWORD}"
