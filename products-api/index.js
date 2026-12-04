// Products API - JavaScript (Express)
// CRUD de productos. Puerto 8003.
//
// Base de datos según la variable de entorno DB_ENGINE:
//   - sqlite (por defecto, entorno local): archivo DB_PATH -> products.db
//   - mysql  (AWS): Amazon RDS MySQL, base DB_NAME          -> products_db
const express = require('express');
const fs = require('node:fs');
const path = require('node:path');

const DB_ENGINE = (process.env.DB_ENGINE || 'sqlite').toLowerCase();
const DB_PATH = process.env.DB_PATH || 'data/products.db';
const PORT = process.env.PORT || 8003;

// ---------- Capa de base de datos (misma interfaz para SQLite y MySQL) ----------
// query(sql, params) -> filas      run(sql, params) -> { insertId, changes }

let query, run, destino;

async function initDb() {
  if (DB_ENGINE === 'mysql') {
    const mysql = require('mysql2/promise');
    const pool = mysql.createPool({
      host: process.env.DB_HOST,
      port: Number(process.env.DB_PORT || 3306),
      user: process.env.DB_USER,
      password: process.env.DB_PASSWORD,
      database: process.env.DB_NAME || 'products_db',
      connectionLimit: 5,
      dateStrings: true, // fechas como texto "YYYY-MM-DD HH:MM:SS", igual que en SQLite
      connectTimeout: 5000,
      ssl: { rejectUnauthorized: false }, // conexión cifrada con RDS (TLS)
    });
    query = async (sql, params = []) => (await pool.query(sql, params))[0];
    run = async (sql, params = []) => {
      const [r] = await pool.query(sql, params);
      return { insertId: r.insertId, changes: r.affectedRows };
    };
    destino = `${process.env.DB_HOST}/${process.env.DB_NAME || 'products_db'}`;
    await waitForDb(() => pool.query('SELECT 1'));
    await run(`CREATE TABLE IF NOT EXISTS products (
      id INT AUTO_INCREMENT PRIMARY KEY,
      nombre VARCHAR(100) NOT NULL,
      descripcion VARCHAR(255) DEFAULT '',
      precio DOUBLE NOT NULL DEFAULT 0,
      stock INT NOT NULL DEFAULT 0,
      creado_en TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    )`);
  } else {
    const { DatabaseSync } = require('node:sqlite');
    fs.mkdirSync(path.dirname(DB_PATH), { recursive: true });
    const db = new DatabaseSync(DB_PATH);
    query = async (sql, params = []) => db.prepare(sql).all(...params);
    run = async (sql, params = []) => {
      const r = db.prepare(sql).run(...params);
      return { insertId: Number(r.lastInsertRowid), changes: r.changes };
    };
    destino = DB_PATH;
    db.exec(`CREATE TABLE IF NOT EXISTS products (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      nombre TEXT NOT NULL,
      descripcion TEXT DEFAULT '',
      precio REAL NOT NULL DEFAULT 0,
      stock INTEGER NOT NULL DEFAULT 0,
      creado_en TEXT DEFAULT CURRENT_TIMESTAMP
    )`);
  }
}

// En AWS la base puede tardar en aceptar conexiones: reintentar unos segundos
async function waitForDb(ping) {
  for (let intento = 1; ; intento++) {
    try {
      return await ping();
    } catch (err) {
      if (intento === 10) throw err;
      console.log(`Esperando la base de datos (${intento}/10): ${err.message}`);
      await new Promise((r) => setTimeout(r, 3000));
    }
  }
}

const findById = async (id) => (await query('SELECT * FROM products WHERE id = ?', [id]))[0];

// Pasa los errores de las rutas async al manejador de errores de Express
const h = (fn) => (req, res, next) => fn(req, res, next).catch(next);

// ---------- Endpoints ----------

const app = express();
app.use(express.json());

app.get('/health', (req, res) => res.json({ status: 'ok', service: 'products-api', db_engine: DB_ENGINE }));

// Registrar producto
app.post('/products', h(async (req, res) => {
  const { nombre, descripcion = '', precio = 0, stock = 0 } = req.body || {};
  if (!nombre) return res.status(400).json({ error: 'nombre es obligatorio' });
  const r = await run(
    'INSERT INTO products (nombre, descripcion, precio, stock) VALUES (?, ?, ?, ?)',
    [nombre, descripcion, Number(precio), Number(stock)],
  );
  res.status(201).json(await findById(r.insertId));
}));

// Listar productos
app.get('/products', h(async (req, res) => {
  res.json(await query('SELECT * FROM products ORDER BY id'));
}));

// Consultar por ID
app.get('/products/:id', h(async (req, res) => {
  const p = await findById(Number(req.params.id));
  if (!p) return res.status(404).json({ error: 'Producto no encontrado' });
  res.json(p);
}));

// Actualizar producto (solo los campos enviados)
app.put('/products/:id', h(async (req, res) => {
  const id = Number(req.params.id);
  const p = await findById(id);
  if (!p) return res.status(404).json({ error: 'Producto no encontrado' });
  const { nombre = p.nombre, descripcion = p.descripcion, precio = p.precio, stock = p.stock } = req.body || {};
  await run('UPDATE products SET nombre = ?, descripcion = ?, precio = ?, stock = ? WHERE id = ?',
    [nombre, descripcion, Number(precio), Number(stock), id]);
  res.json(await findById(id));
}));

// Eliminar producto
app.delete('/products/:id', h(async (req, res) => {
  const id = Number(req.params.id);
  const r = await run('DELETE FROM products WHERE id = ?', [id]);
  if (r.changes === 0) return res.status(404).json({ error: 'Producto no encontrado' });
  res.json({ message: `Producto ${id} eliminado` });
}));

// JSON inválido (400) u otros errores (500)
app.use((err, req, res, next) => {
  const status = err.type === 'entity.parse.failed' ? 400 : 500;
  res.status(status).json({ error: err.message });
});

initDb()
  .then(() => {
    app.listen(PORT, '0.0.0.0', () => {
      console.log(`Products API escuchando en el puerto ${PORT} usando ${DB_ENGINE} (${destino})`);
    });
  })
  .catch((err) => {
    console.error('No se pudo conectar a la base de datos:', err.message);
    process.exit(1);
  });
