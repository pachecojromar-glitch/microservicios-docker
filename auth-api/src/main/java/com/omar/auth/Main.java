package com.omar.auth;

import com.google.gson.Gson;
import com.google.gson.JsonObject;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.sql.*;
import java.util.*;

/**
 * Auth API - Java (JDK HttpServer)
 * Login y validación de credenciales. Puerto 8001.
 *
 * Base de datos según la variable de entorno DB_ENGINE:
 *   - sqlite (por defecto, entorno local): archivo DB_PATH -> auth.db
 *   - mysql  (AWS): Amazon RDS MySQL, base DB_NAME          -> auth_db
 */
public class Main {

    private static final Gson GSON = new Gson();
    private static final Map<String, String> ENV = System.getenv();
    private static final boolean MYSQL = ENV.getOrDefault("DB_ENGINE", "sqlite").equalsIgnoreCase("mysql");
    private static final String DB_PATH = ENV.getOrDefault("DB_PATH", "data/auth.db");
    private static final String DB_URL = MYSQL
            ? "jdbc:mysql://" + ENV.get("DB_HOST") + ":" + ENV.getOrDefault("DB_PORT", "3306") + "/"
              + ENV.getOrDefault("DB_NAME", "auth_db")
              + "?sslMode=PREFERRED&allowPublicKeyRetrieval=true&connectTimeout=5000"
            : "jdbc:sqlite:" + DB_PATH;

    public static void main(String[] args) throws Exception {
        initDb();
        int port = Integer.parseInt(System.getenv().getOrDefault("PORT", "8001"));
        HttpServer server = HttpServer.create(new InetSocketAddress("0.0.0.0", port), 0);

        server.createContext("/health", ex -> {
            if (!method(ex, "GET")) return;
            send(ex, 200, Map.of("status", "ok", "service", "auth-api", "db_engine", MYSQL ? "mysql" : "sqlite"));
        });
        server.createContext("/register", Main::register);
        server.createContext("/login", Main::login);
        server.createContext("/logins", Main::listLogins);

        server.start();
        String destino = MYSQL ? ENV.get("DB_HOST") + "/" + ENV.getOrDefault("DB_NAME", "auth_db") : DB_PATH;
        System.out.println("Auth API escuchando en el puerto " + port + " usando "
                + (MYSQL ? "mysql" : "sqlite") + " (" + destino + ")");
    }

    // ---------- Base de datos ----------

    private static Connection conn() throws SQLException {
        if (MYSQL) {
            return DriverManager.getConnection(DB_URL, ENV.get("DB_USER"), ENV.get("DB_PASSWORD"));
        }
        return DriverManager.getConnection(DB_URL);
    }

    private static void initDb() throws Exception {
        if (!MYSQL) {
            File parent = new File(DB_PATH).getAbsoluteFile().getParentFile();
            if (parent != null) parent.mkdirs();
        }
        // En AWS la base puede tardar en aceptar conexiones: reintentar unos segundos
        Connection c = null;
        for (int intento = 1; c == null; intento++) {
            try {
                c = conn();
            } catch (SQLException e) {
                if (intento == 10) throw e;
                System.out.println("Esperando la base de datos (" + intento + "/10): " + e.getMessage());
                Thread.sleep(3000);
            }
        }
        String autoId = MYSQL ? "INT AUTO_INCREMENT PRIMARY KEY" : "INTEGER PRIMARY KEY AUTOINCREMENT";
        try (Connection conn = c; Statement st = conn.createStatement()) {
            st.execute("CREATE TABLE IF NOT EXISTS credentials (" +
                    "id " + autoId + "," +
                    "username VARCHAR(100) NOT NULL UNIQUE," +
                    "password_hash VARCHAR(64) NOT NULL," +
                    "creado_en TIMESTAMP DEFAULT CURRENT_TIMESTAMP)");
            st.execute("CREATE TABLE IF NOT EXISTS login_logs (" +
                    "id " + autoId + "," +
                    "username VARCHAR(100) NOT NULL," +
                    "exitoso INTEGER NOT NULL," +
                    "fecha TIMESTAMP DEFAULT CURRENT_TIMESTAMP)");
            // Usuario de prueba para la demostración (no falla si ya existe)
            String insertIgnore = MYSQL ? "INSERT IGNORE" : "INSERT OR IGNORE";
            st.execute(insertIgnore + " INTO credentials (username, password_hash) VALUES " +
                    "('admin', '" + sha256("admin123") + "')");
        }
    }

    /** Error de clave duplicada en SQLite (UNIQUE) o MySQL (código 1062) */
    private static boolean isDuplicate(SQLException e) {
        return e.getErrorCode() == 1062 || (e.getMessage() != null && e.getMessage().contains("UNIQUE"));
    }

    // ---------- Endpoints ----------

    /** POST /register  {"username":"...", "password":"..."} */
    private static void register(HttpExchange ex) throws IOException {
        if (!method(ex, "POST")) return;
        JsonObject body = readJson(ex);
        String user = str(body, "username"), pass = str(body, "password");
        if (user == null || pass == null) {
            send(ex, 400, Map.of("error", "username y password son obligatorios"));
            return;
        }
        try (Connection c = conn();
             PreparedStatement ps = c.prepareStatement(
                     "INSERT INTO credentials (username, password_hash) VALUES (?, ?)")) {
            ps.setString(1, user);
            ps.setString(2, sha256(pass));
            ps.executeUpdate();
            send(ex, 201, Map.of("message", "Credenciales registradas", "username", user));
        } catch (SQLException e) {
            if (isDuplicate(e)) {
                send(ex, 409, Map.of("error", "El usuario ya existe"));
            } else {
                send(ex, 500, Map.of("error", e.getMessage()));
            }
        }
    }

    /** POST /login  {"username":"...", "password":"..."} */
    private static void login(HttpExchange ex) throws IOException {
        if (!method(ex, "POST")) return;
        JsonObject body = readJson(ex);
        String user = str(body, "username"), pass = str(body, "password");
        if (user == null || pass == null) {
            send(ex, 400, Map.of("error", "username y password son obligatorios"));
            return;
        }
        try (Connection c = conn()) {
            boolean valid = false;
            try (PreparedStatement ps = c.prepareStatement(
                    "SELECT password_hash FROM credentials WHERE username = ?")) {
                ps.setString(1, user);
                ResultSet rs = ps.executeQuery();
                if (rs.next()) valid = rs.getString(1).equals(sha256(pass));
            }
            // Registrar el intento de autenticación
            try (PreparedStatement ps = c.prepareStatement(
                    "INSERT INTO login_logs (username, exitoso) VALUES (?, ?)")) {
                ps.setString(1, user);
                ps.setInt(2, valid ? 1 : 0);
                ps.executeUpdate();
            }
            if (valid) {
                send(ex, 200, Map.of("valid", true, "message", "Credenciales válidas", "username", user));
            } else {
                send(ex, 401, Map.of("valid", false, "message", "Credenciales inválidas"));
            }
        } catch (SQLException e) {
            send(ex, 500, Map.of("error", e.getMessage()));
        }
    }

    /** GET /logins  -> historial de intentos de login */
    private static void listLogins(HttpExchange ex) throws IOException {
        if (!method(ex, "GET")) return;
        List<Map<String, Object>> out = new ArrayList<>();
        try (Connection c = conn(); Statement st = c.createStatement();
             ResultSet rs = st.executeQuery("SELECT * FROM login_logs ORDER BY id DESC")) {
            while (rs.next()) {
                Map<String, Object> m = new LinkedHashMap<>();
                m.put("id", rs.getInt("id"));
                m.put("username", rs.getString("username"));
                m.put("exitoso", rs.getInt("exitoso") == 1);
                m.put("fecha", rs.getString("fecha"));
                out.add(m);
            }
            send(ex, 200, out);
        } catch (SQLException e) {
            send(ex, 500, Map.of("error", e.getMessage()));
        }
    }

    // ---------- Utilidades ----------

    private static boolean method(HttpExchange ex, String expected) throws IOException {
        if (!ex.getRequestMethod().equalsIgnoreCase(expected)) {
            send(ex, 405, Map.of("error", "Método no permitido"));
            return false;
        }
        return true;
    }

    private static JsonObject readJson(HttpExchange ex) {
        try (InputStream in = ex.getRequestBody()) {
            String s = new String(in.readAllBytes(), StandardCharsets.UTF_8);
            JsonObject o = GSON.fromJson(s, JsonObject.class);
            return o != null ? o : new JsonObject();
        } catch (Exception e) {
            return new JsonObject();
        }
    }

    private static String str(JsonObject o, String key) {
        return o.has(key) && !o.get(key).isJsonNull() ? o.get(key).getAsString() : null;
    }

    private static void send(HttpExchange ex, int status, Object body) throws IOException {
        byte[] bytes = GSON.toJson(body).getBytes(StandardCharsets.UTF_8);
        ex.getResponseHeaders().set("Content-Type", "application/json; charset=utf-8");
        ex.sendResponseHeaders(status, bytes.length);
        try (OutputStream os = ex.getResponseBody()) {
            os.write(bytes);
        }
    }

    private static String sha256(String text) {
        try {
            byte[] h = MessageDigest.getInstance("SHA-256").digest(text.getBytes(StandardCharsets.UTF_8));
            StringBuilder sb = new StringBuilder();
            for (byte b : h) sb.append(String.format("%02x", b));
            return sb.toString();
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
    }
}
