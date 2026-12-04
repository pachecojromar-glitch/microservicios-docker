-- =====================================================================
-- Inicialización de Amazon RDS (MySQL 8.0)
-- Crea una base de datos y un usuario por microservicio.
-- Cada usuario SOLO tiene permisos sobre su propia base de datos.
--
-- Ejecutar UNA VEZ con el usuario administrador de RDS (admin).
-- ANTES de ejecutarlo, reemplaza las 4 contraseñas CAMBIAR_...
-- y NO subas a GitHub el archivo con las contraseñas reales.
-- =====================================================================

-- 1) Bases de datos (una por microservicio)
CREATE DATABASE IF NOT EXISTS users_db    CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE DATABASE IF NOT EXISTS auth_db     CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE DATABASE IF NOT EXISTS orders_db   CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE DATABASE IF NOT EXISTS products_db CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 2) Usuarios (uno por microservicio)
CREATE USER IF NOT EXISTS 'users_user'@'%'    IDENTIFIED BY 'CAMBIAR_PASS_USERS';
CREATE USER IF NOT EXISTS 'auth_user'@'%'     IDENTIFIED BY 'CAMBIAR_PASS_AUTH';
CREATE USER IF NOT EXISTS 'orders_user'@'%'   IDENTIFIED BY 'CAMBIAR_PASS_ORDERS';
CREATE USER IF NOT EXISTS 'products_user'@'%' IDENTIFIED BY 'CAMBIAR_PASS_PRODUCTS';

-- 3) Permisos: cada usuario accede exclusivamente a su base
GRANT ALL PRIVILEGES ON users_db.*    TO 'users_user'@'%';
GRANT ALL PRIVILEGES ON auth_db.*     TO 'auth_user'@'%';
GRANT ALL PRIVILEGES ON orders_db.*   TO 'orders_user'@'%';
GRANT ALL PRIVILEGES ON products_db.* TO 'products_user'@'%';
FLUSH PRIVILEGES;

-- 4) Verificación
SHOW DATABASES;
SELECT user, host FROM mysql.user WHERE user LIKE '%\_user';
SHOW GRANTS FOR 'users_user'@'%';
SHOW GRANTS FOR 'auth_user'@'%';
SHOW GRANTS FOR 'orders_user'@'%';
SHOW GRANTS FOR 'products_user'@'%';
