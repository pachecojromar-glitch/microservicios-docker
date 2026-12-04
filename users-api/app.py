"""Users API - Python (Flask)
CRUD de usuarios. Puerto 8000.

Base de datos según la variable de entorno DB_ENGINE:
  - sqlite (por defecto, entorno local): archivo DB_PATH  -> users.db
  - mysql  (AWS): Amazon RDS MySQL, base DB_NAME          -> users_db
"""
import hashlib
import os
import sqlite3
import time

from flask import Flask, g, jsonify, request

DB_ENGINE = os.environ.get("DB_ENGINE", "sqlite").lower()
DB_PATH = os.environ.get("DB_PATH", "data/users.db")

if DB_ENGINE == "mysql":
    import pymysql

    IntegrityError = pymysql.err.IntegrityError
else:
    IntegrityError = sqlite3.IntegrityError

app = Flask(__name__)
app.json.ensure_ascii = False  # tildes legibles en el JSON


# ---------- Capa de base de datos (misma API para SQLite y MySQL) ----------

def connect():
    if DB_ENGINE == "mysql":
        return pymysql.connect(
            host=os.environ["DB_HOST"],
            port=int(os.environ.get("DB_PORT", 3306)),
            user=os.environ["DB_USER"],
            password=os.environ["DB_PASSWORD"],
            database=os.environ.get("DB_NAME", "users_db"),
            cursorclass=pymysql.cursors.DictCursor,
            charset="utf8mb4",
            connect_timeout=5,
            ssl={"check_hostname": False},  # conexión cifrada con RDS (TLS)
        )
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn


def sql(query):
    # SQLite usa "?" como marcador de parámetros; PyMySQL usa "%s"
    return query.replace("?", "%s") if DB_ENGINE == "mysql" else query


def execute(query, params=()):
    db = get_db()
    cur = db.cursor()
    cur.execute(sql(query), params)
    return cur


def get_db():
    if "db" not in g:
        g.db = connect()
    return g.db


@app.teardown_appcontext
def close_db(_exc):
    db = g.pop("db", None)
    if db is not None:
        db.close()


SCHEMA = {
    "sqlite": """CREATE TABLE IF NOT EXISTS users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        nombre VARCHAR(100) NOT NULL,
        email VARCHAR(150) NOT NULL UNIQUE,
        password_hash VARCHAR(64) NOT NULL,
        creado_en TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    )""",
    "mysql": """CREATE TABLE IF NOT EXISTS users (
        id INT AUTO_INCREMENT PRIMARY KEY,
        nombre VARCHAR(100) NOT NULL,
        email VARCHAR(150) NOT NULL UNIQUE,
        password_hash VARCHAR(64) NOT NULL,
        creado_en TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    )""",
}


def init_db():
    if DB_ENGINE == "sqlite":
        os.makedirs(os.path.dirname(DB_PATH) or ".", exist_ok=True)
    # En AWS la base puede tardar en aceptar conexiones: reintentar unos segundos
    for intento in range(1, 11):
        try:
            conn = connect()
            break
        except Exception as e:  # noqa: BLE001
            print(f"Esperando la base de datos ({intento}/10): {e}", flush=True)
            time.sleep(3)
    else:
        raise SystemExit("No se pudo conectar a la base de datos")
    try:
        conn.cursor().execute(SCHEMA[DB_ENGINE])
        conn.commit()
    finally:
        conn.close()
    destino = DB_PATH if DB_ENGINE == "sqlite" else f"{os.environ['DB_HOST']}/{os.environ.get('DB_NAME', 'users_db')}"
    print(f"Users API usando {DB_ENGINE} ({destino})", flush=True)


def hash_password(password):
    return hashlib.sha256(password.encode()).hexdigest()


def to_dict(row):
    # Nunca devolvemos el hash de la contraseña
    return {"id": row["id"], "nombre": row["nombre"], "email": row["email"], "creado_en": str(row["creado_en"])}


def find_user(user_id):
    return execute("SELECT * FROM users WHERE id = ?", (user_id,)).fetchone()


# ---------- Endpoints ----------

@app.get("/health")
def health():
    return jsonify({"status": "ok", "service": "users-api", "db_engine": DB_ENGINE})


@app.post("/users")
def create_user():
    data = request.get_json(silent=True) or {}
    nombre, email, password = data.get("nombre"), data.get("email"), data.get("password")
    if not nombre or not email or not password:
        return jsonify({"error": "nombre, email y password son obligatorios"}), 400
    try:
        cur = execute(
            "INSERT INTO users (nombre, email, password_hash) VALUES (?, ?, ?)",
            (nombre, email, hash_password(password)),
        )
        get_db().commit()
    except IntegrityError:
        return jsonify({"error": "El email ya está registrado"}), 409
    return jsonify(to_dict(find_user(cur.lastrowid))), 201


@app.get("/users")
def list_users():
    rows = execute("SELECT * FROM users ORDER BY id").fetchall()
    return jsonify([to_dict(r) for r in rows])


@app.get("/users/<int:user_id>")
def get_user(user_id):
    row = find_user(user_id)
    if row is None:
        return jsonify({"error": "Usuario no encontrado"}), 404
    return jsonify(to_dict(row))


@app.put("/users/<int:user_id>")
def update_user(user_id):
    row = find_user(user_id)
    if row is None:
        return jsonify({"error": "Usuario no encontrado"}), 404
    data = request.get_json(silent=True) or {}
    nombre = data.get("nombre", row["nombre"])
    email = data.get("email", row["email"])
    password_hash = hash_password(data["password"]) if data.get("password") else row["password_hash"]
    try:
        execute(
            "UPDATE users SET nombre = ?, email = ?, password_hash = ? WHERE id = ?",
            (nombre, email, password_hash, user_id),
        )
        get_db().commit()
    except IntegrityError:
        return jsonify({"error": "El email ya está registrado"}), 409
    return jsonify(to_dict(find_user(user_id)))


@app.delete("/users/<int:user_id>")
def delete_user(user_id):
    cur = execute("DELETE FROM users WHERE id = ?", (user_id,))
    get_db().commit()
    if cur.rowcount == 0:
        return jsonify({"error": "Usuario no encontrado"}), 404
    return jsonify({"message": f"Usuario {user_id} eliminado"})


init_db()

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", 8000)))
