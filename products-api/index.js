// Products API - JavaScript (Express + SQLite nativo de Node)
// CRUD de productos. Puerto 8003. Base de datos: products.db
const express = require('express');
const { DatabaseSync } = require('node:sqlite');
const fs = require('node:fs');
const path = require('node:path');

const DB_PATH = process.env.DB_PATH || 'data/products.db';
const PORT = process.env.PORT || 8003;

fs.mkdirSync(path.dirname(DB_PATH), { recursive: true });
const db = new DatabaseSync(DB_PATH);
db.exec(`CREATE TABLE IF NOT EXISTS products (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  nombre TEXT NOT NULL,
  descripcion TEXT DEFAULT '',
  precio REAL NOT NULL DEFAULT 0,
  stock INTEGER NOT NULL DEFAULT 0,
  creado_en TEXT DEFAULT (datetime('now'))
)`);

const app = express();
app.use(express.json());

const findById = (id) => db.prepare('SELECT * FROM products WHERE id = ?').get(id);

app.get('/health', (req, res) => res.json({ status: 'ok', service: 'products-api' }));

// Registrar producto
app.post('/products', (req, res) => {
  const { nombre, descripcion = '', precio = 0, stock = 0 } = req.body || {};
  if (!nombre) return res.status(400).json({ error: 'nombre es obligatorio' });
  const r = db
    .prepare('INSERT INTO products (nombre, descripcion, precio, stock) VALUES (?, ?, ?, ?)')
    .run(nombre, descripcion, Number(precio), Number(stock));
  res.status(201).json(findById(r.lastInsertRowid));
});

// Listar productos
app.get('/products', (req, res) => {
  res.json(db.prepare('SELECT * FROM products ORDER BY id').all());
});

// Consultar por ID
app.get('/products/:id', (req, res) => {
  const p = findById(Number(req.params.id));
  if (!p) return res.status(404).json({ error: 'Producto no encontrado' });
  res.json(p);
});

// Actualizar producto (solo los campos enviados)
app.put('/products/:id', (req, res) => {
  const id = Number(req.params.id);
  const p = findById(id);
  if (!p) return res.status(404).json({ error: 'Producto no encontrado' });
  const { nombre = p.nombre, descripcion = p.descripcion, precio = p.precio, stock = p.stock } = req.body || {};
  db.prepare('UPDATE products SET nombre = ?, descripcion = ?, precio = ?, stock = ? WHERE id = ?')
    .run(nombre, descripcion, Number(precio), Number(stock), id);
  res.json(findById(id));
});

// Eliminar producto
app.delete('/products/:id', (req, res) => {
  const id = Number(req.params.id);
  const r = db.prepare('DELETE FROM products WHERE id = ?').run(id);
  if (r.changes === 0) return res.status(404).json({ error: 'Producto no encontrado' });
  res.json({ message: `Producto ${id} eliminado` });
});

// JSON inválido u otros errores
app.use((err, req, res, next) => res.status(400).json({ error: err.message }));

app.listen(PORT, '0.0.0.0', () => {
  console.log(`Products API escuchando en el puerto ${PORT} (DB: ${DB_PATH})`);
});
