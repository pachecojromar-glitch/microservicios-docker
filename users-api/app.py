"""Users API - Python (Flask + SQLite)
CRUD de usuarios. Puerto 8000. Base de datos: users.db
"""
import hashlib
import os
import sqlite3

from flask import Flask, g, jsonify, request

DB_PATH = os.environ.get("DB_PATH", "data/users.db")

app = Flask(__name__)
app.json.ensure_ascii = False  # tildes legibles en el JSON


def get_db():
    if "db" not in g:
        g.db = sqlite3.connect(DB_PATH)
        g.db.row_factory = sqlite3.Row
    return g.db


@app.teardown_appcontext
def close_db(_exc):
    db = g.pop("db", None)
    if db is not None:
        db.close()


def init_db():
    os.makedirs(os.path.dirname(DB_PATH) or ".", exist_ok=True)
    with sqlite3.connect(DB_PATH) as conn:
        conn.execute(
            """CREATE TABLE IF NOT EXISTS users (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                nombre TEXT NOT NULL,
                email TEXT NOT NULL UNIQUE,
                password_hash TEXT NOT NULL,
                creado_en TEXT DEFAULT (datetime('now'))
            )"""
        )


def hash_password(password):
    return hashlib.sha256(password.encode()).hexdigest()


def to_dict(row):
    # Nunca devolvemos el hash de la contraseña
    return {"id": row["id"], "nombre": row["nombre"], "email": row["email"], "creado_en": row["creado_en"]}


@app.get("/health")
def health():
    return jsonify({"status": "ok", "service": "users-api"})


@app.post("/users")
def create_user():
    data = request.get_json(silent=True) or {}
    nombre, email, password = data.get("nombre"), data.get("email"), data.get("password")
    if not nombre or not email or not password:
        return jsonify({"error": "nombre, email y password son obligatorios"}), 400
    try:
        cur = get_db().execute(
            "INSERT INTO users (nombre, email, password_hash) VALUES (?, ?, ?)",
            (nombre, email, hash_password(password)),
        )
        get_db().commit()
    except sqlite3.IntegrityError:
        return jsonify({"error": "El email ya está registrado"}), 409
    row = get_db().execute("SELECT * FROM users WHERE id = ?", (cur.lastrowid,)).fetchone()
    return jsonify(to_dict(row)), 201


@app.get("/users")
def list_users():
    rows = get_db().execute("SELECT * FROM users ORDER BY id").fetchall()
    return jsonify([to_dict(r) for r in rows])


@app.get("/users/<int:user_id>")
def get_user(user_id):
    row = get_db().execute("SELECT * FROM users WHERE id = ?", (user_id,)).fetchone()
    if row is None:
        return jsonify({"error": "Usuario no encontrado"}), 404
    return jsonify(to_dict(row))


@app.put("/users/<int:user_id>")
def update_user(user_id):
    db = get_db()
    row = db.execute("SELECT * FROM users WHERE id = ?", (user_id,)).fetchone()
    if row is None:
        return jsonify({"error": "Usuario no encontrado"}), 404
    data = request.get_json(silent=True) or {}
    nombre = data.get("nombre", row["nombre"])
    email = data.get("email", row["email"])
    password_hash = hash_password(data["password"]) if data.get("password") else row["password_hash"]
    try:
        db.execute(
            "UPDATE users SET nombre = ?, email = ?, password_hash = ? WHERE id = ?",
            (nombre, email, password_hash, user_id),
        )
        db.commit()
    except sqlite3.IntegrityError:
        return jsonify({"error": "El email ya está registrado"}), 409
    row = db.execute("SELECT * FROM users WHERE id = ?", (user_id,)).fetchone()
    return jsonify(to_dict(row))


@app.delete("/users/<int:user_id>")
def delete_user(user_id):
    db = get_db()
    cur = db.execute("DELETE FROM users WHERE id = ?", (user_id,))
    db.commit()
    if cur.rowcount == 0:
        return jsonify({"error": "Usuario no encontrado"}), 404
    return jsonify({"message": f"Usuario {user_id} eliminado"})


init_db()

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", 8000)))
