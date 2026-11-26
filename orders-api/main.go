// Orders API - Go (net/http + SQLite)
// CRUD de pedidos. Puerto 8002. Base de datos: orders.db
package main

import (
	"database/sql"
	"encoding/json"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"strconv"

	_ "modernc.org/sqlite" // driver SQLite en Go puro (no necesita CGO)
)

type Order struct {
	ID       int64   `json:"id"`
	Cliente  string  `json:"cliente"`
	Producto string  `json:"producto"`
	Cantidad int     `json:"cantidad"`
	Total    float64 `json:"total"`
	Estado   string  `json:"estado"`
	Fecha    string  `json:"fecha"`
}

var db *sql.DB

var estadosValidos = map[string]bool{
	"pendiente": true, "enviado": true, "entregado": true, "cancelado": true,
}

func main() {
	dbPath := getenv("DB_PATH", "data/orders.db")
	os.MkdirAll(filepath.Dir(dbPath), 0o755)

	var err error
	db, err = sql.Open("sqlite", dbPath)
	if err != nil {
		log.Fatal(err)
	}
	db.SetMaxOpenConns(1) // SQLite: una conexión de escritura evita bloqueos

	_, err = db.Exec(`CREATE TABLE IF NOT EXISTS orders (
		id INTEGER PRIMARY KEY AUTOINCREMENT,
		cliente TEXT NOT NULL,
		producto TEXT NOT NULL,
		cantidad INTEGER NOT NULL DEFAULT 1,
		total REAL NOT NULL DEFAULT 0,
		estado TEXT NOT NULL DEFAULT 'pendiente',
		fecha TEXT DEFAULT (datetime('now'))
	)`)
	if err != nil {
		log.Fatal(err)
	}

	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, 200, map[string]string{"status": "ok", "service": "orders-api"})
	})
	mux.HandleFunc("POST /orders", createOrder)
	mux.HandleFunc("GET /orders", listOrders)
	mux.HandleFunc("GET /orders/{id}", getOrder)
	mux.HandleFunc("PUT /orders/{id}/estado", updateEstado)
	mux.HandleFunc("DELETE /orders/{id}", deleteOrder)

	port := getenv("PORT", "8002")
	log.Printf("Orders API escuchando en el puerto %s (DB: %s)", port, dbPath)
	log.Fatal(http.ListenAndServe(":"+port, mux))
}

func createOrder(w http.ResponseWriter, r *http.Request) {
	var o Order
	if err := json.NewDecoder(r.Body).Decode(&o); err != nil || o.Cliente == "" || o.Producto == "" {
		writeJSON(w, 400, map[string]string{"error": "cliente y producto son obligatorios"})
		return
	}
	if o.Cantidad <= 0 {
		o.Cantidad = 1
	}
	res, err := db.Exec("INSERT INTO orders (cliente, producto, cantidad, total) VALUES (?, ?, ?, ?)",
		o.Cliente, o.Producto, o.Cantidad, o.Total)
	if err != nil {
		writeJSON(w, 500, map[string]string{"error": err.Error()})
		return
	}
	id, _ := res.LastInsertId()
	created, _ := findOrder(id)
	writeJSON(w, 201, created)
}

func listOrders(w http.ResponseWriter, r *http.Request) {
	rows, err := db.Query("SELECT id, cliente, producto, cantidad, total, estado, fecha FROM orders ORDER BY id")
	if err != nil {
		writeJSON(w, 500, map[string]string{"error": err.Error()})
		return
	}
	defer rows.Close()
	orders := []Order{}
	for rows.Next() {
		var o Order
		rows.Scan(&o.ID, &o.Cliente, &o.Producto, &o.Cantidad, &o.Total, &o.Estado, &o.Fecha)
		orders = append(orders, o)
	}
	writeJSON(w, 200, orders)
}

func getOrder(w http.ResponseWriter, r *http.Request) {
	id, ok := parseID(w, r)
	if !ok {
		return
	}
	o, err := findOrder(id)
	if err != nil {
		writeJSON(w, 404, map[string]string{"error": "Pedido no encontrado"})
		return
	}
	writeJSON(w, 200, o)
}

// PUT /orders/{id}/estado  {"estado": "enviado"}
func updateEstado(w http.ResponseWriter, r *http.Request) {
	id, ok := parseID(w, r)
	if !ok {
		return
	}
	var body struct {
		Estado string `json:"estado"`
	}
	json.NewDecoder(r.Body).Decode(&body)
	if !estadosValidos[body.Estado] {
		writeJSON(w, 400, map[string]string{"error": "estado debe ser: pendiente, enviado, entregado o cancelado"})
		return
	}
	res, err := db.Exec("UPDATE orders SET estado = ? WHERE id = ?", body.Estado, id)
	if err != nil {
		writeJSON(w, 500, map[string]string{"error": err.Error()})
		return
	}
	if n, _ := res.RowsAffected(); n == 0 {
		writeJSON(w, 404, map[string]string{"error": "Pedido no encontrado"})
		return
	}
	o, _ := findOrder(id)
	writeJSON(w, 200, o)
}

func deleteOrder(w http.ResponseWriter, r *http.Request) {
	id, ok := parseID(w, r)
	if !ok {
		return
	}
	res, err := db.Exec("DELETE FROM orders WHERE id = ?", id)
	if err != nil {
		writeJSON(w, 500, map[string]string{"error": err.Error()})
		return
	}
	if n, _ := res.RowsAffected(); n == 0 {
		writeJSON(w, 404, map[string]string{"error": "Pedido no encontrado"})
		return
	}
	writeJSON(w, 200, map[string]string{"message": "Pedido " + strconv.FormatInt(id, 10) + " eliminado"})
}

// ---------- utilidades ----------

func findOrder(id int64) (Order, error) {
	var o Order
	err := db.QueryRow("SELECT id, cliente, producto, cantidad, total, estado, fecha FROM orders WHERE id = ?", id).
		Scan(&o.ID, &o.Cliente, &o.Producto, &o.Cantidad, &o.Total, &o.Estado, &o.Fecha)
	return o, err
}

func parseID(w http.ResponseWriter, r *http.Request) (int64, bool) {
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		writeJSON(w, 400, map[string]string{"error": "ID inválido"})
		return 0, false
	}
	return id, true
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(v)
}

func getenv(key, def string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return def
}
