// VexarDrive - Fleet Ping Service
//
// Hardened for production. See docs/TECHNICAL_REPORT.md for the full list of
// issues found in the original version and why each change below was made.

const express = require("express");
const { Pool } = require("pg");
const jwt = require("jsonwebtoken");
const helmet = require("helmet");
const rateLimit = require("express-rate-limit");
const pino = require("pino");
const pinoHttp = require("pino-http");
const { isValidPing, isValidPhone } = require("./validators");

// --- Config -------------------------------------------------------------
// Nothing secret is hardcoded or defaulted here. If a required secret is
// missing, the process refuses to start rather than running insecurely.
// In Azure, these env vars are injected by Container Apps from Key Vault
// references (see infra/terraform) - never from the image or the repo.
const REQUIRED_ENV = ["DB_HOST", "DB_USER", "DB_PASSWORD", "DB_NAME", "JWT_SECRET"];
const missing = REQUIRED_ENV.filter((k) => !process.env[k]);
if (missing.length > 0) {
  // eslint-disable-next-line no-console
  console.error(`Missing required environment variables: ${missing.join(", ")}`);
  process.exit(1);
}

const PORT = process.env.PORT || 3000;
const JWT_SECRET = process.env.JWT_SECRET;
const JWT_EXPIRY = process.env.JWT_EXPIRY || "15m"; // short-lived; see auth notes in report
const NODE_ENV = process.env.NODE_ENV || "production";

const logger = pino({
  level: process.env.LOG_LEVEL || "info",
  // Structured JSON logs -> stdout, scraped by Container Apps / Log Analytics.
  // Never log secrets, tokens, or raw request bodies containing PII.
  redact: ["req.headers.authorization", "req.body.otp", "req.body.password"],
});

// --- DB pool --------------------------------------------------------------
// One pooled connection reused across requests instead of connect/teardown
// per request (the original code opened+closed a new TCP+TLS connection to
// Postgres on every single ping, which cannot survive fleet-scale traffic).
const pool = new Pool({
  host: process.env.DB_HOST,
  port: Number(process.env.DB_PORT) || 5432,
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  database: process.env.DB_NAME,
  ssl: NODE_ENV === "production" ? { rejectUnauthorized: true } : false,
  max: Number(process.env.DB_POOL_MAX) || 10,
  idleTimeoutMillis: 30000,
  connectionTimeoutMillis: 5000,
});

pool.on("error", (err) => {
  // Idle client errors must not crash the process.
  logger.error({ err }, "unexpected pg pool error");
});

let dbReachable = false;
async function checkDb() {
  try {
    await pool.query("SELECT 1");
    dbReachable = true;
  } catch (err) {
    dbReachable = false;
    logger.warn({ err }, "readiness DB check failed");
  }
  return dbReachable;
}

// --- App --------------------------------------------------------------
const app = express();
app.disable("x-powered-by");
app.use(helmet());
app.use(express.json({ limit: "50kb" }));
app.use(pinoHttp({ logger }));

// Basic abuse protection on the two write-heavy / auth-sensitive routes.
// Tune limits per real traffic; these are conservative defaults.
const pingLimiter = rateLimit({ windowMs: 60 * 1000, max: 300 });
const authLimiter = rateLimit({ windowMs: 60 * 1000, max: 20 });

function authMiddleware(req, res, next) {
  const header = req.headers.authorization || "";
  const token = header.startsWith("Bearer ") ? header.slice(7) : null;
  if (!token) return res.status(401).json({ error: "missing token" });
  try {
    req.driver = jwt.verify(token, JWT_SECRET);
    next();
  } catch (err) {
    return res.status(401).json({ error: "invalid or expired token" });
  }
}

// Placeholder role check. In this trimmed-down schema there is no role
// column, so this only demonstrates where RBAC belongs. See report for
// how this should evolve (a `role` column + per-role scopes in the JWT).
function requireAdmin(req, res, next) {
  if (req.driver && req.driver.role === "admin") return next();
  return res.status(403).json({ error: "forbidden" });
}

// --- Health & readiness (used by Container Apps probes + uptime checks) --
app.get("/health", (req, res) => {
  // Liveness: process is up and serving. Deliberately does not touch the DB
  // so a slow/degraded DB doesn't cause the platform to kill a healthy pod.
  res.status(200).json({ status: "ok" });
});

app.get("/ready", async (req, res) => {
  // Readiness: can this instance actually serve traffic right now.
  const ok = await checkDb();
  if (ok) return res.status(200).json({ status: "ready" });
  return res.status(503).json({ status: "not-ready" });
});

app.get("/", (req, res) => {
  res.send("VexarDrive Fleet Ping Service is running");
});

// --- Fleet vehicle ping ingestion ----------------------------------------
app.post("/api/fleet/ping", pingLimiter, authMiddleware, async (req, res) => {
  if (!isValidPing(req.body)) {
    return res.status(400).json({ error: "invalid ping payload" });
  }
  const { vehicleId, lat, lng, speed, timestamp } = req.body;
  try {
    await pool.query(
      `INSERT INTO fleet_pings (vehicle_id, lat, lng, speed, ts) VALUES ($1, $2, $3, $4, $5)`,
      [vehicleId, lat, lng, speed ?? null, timestamp ?? new Date().toISOString()]
    );
    res.json({ status: "ok" });
  } catch (err) {
    req.log.error({ err }, "ping insert failed");
    res.status(500).json({ error: "insert failed" });
  }
});

// --- Driver login ----------------------------------------------------------
app.post("/api/auth/login", authLimiter, async (req, res) => {
  const { phone, otp } = req.body || {};
  if (!isValidPhone(phone)) {
    return res.status(400).json({ error: "invalid phone" });
  }
  if (typeof otp !== "string" || otp.length === 0) {
    return res.status(400).json({ error: "invalid otp" });
  }

  try {
    // Parameterized query - fixes the SQL injection in the original code,
    // which string-concatenated `phone` directly into the SQL text.
    const result = await pool.query(`SELECT * FROM drivers WHERE phone = $1`, [phone]);
    if (result.rows.length === 0) {
      return res.status(401).json({ error: "not found" });
    }

    // NOTE: OTP verification against a real OTP provider/store is out of
    // scope for this trimmed schema (no otp table exists). This is called
    // out explicitly in the report as a "what I chose not to change" item -
    // implementing a fake OTP check would be worse than flagging the gap.

    const token = jwt.sign({ driverId: result.rows[0].id }, JWT_SECRET, {
      expiresIn: JWT_EXPIRY,
    });
    res.json({ token });
  } catch (err) {
    req.log.error({ err }, "login failed");
    res.status(500).json({ error: "login failed" });
  }
});

// --- Admin: list drivers ---------------------------------------------------
// Original code had NO auth check at all on this route, leaking every
// driver's PII (phone numbers, names) to anyone on the internet.
app.get("/api/admin/drivers", authMiddleware, requireAdmin, async (req, res) => {
  try {
    const result = await pool.query(
      `SELECT id, phone, name, created_at FROM drivers ORDER BY id LIMIT 500`
    );
    res.json(result.rows);
  } catch (err) {
    req.log.error({ err }, "admin drivers query failed");
    res.status(500).json({ error: "query failed" });
  }
});

// --- Fallback error handler -------------------------------------------------
// eslint-disable-next-line no-unused-vars
app.use((err, req, res, next) => {
  (req.log || logger).error({ err }, "unhandled error");
  res.status(500).json({ error: "internal error" });
});

const server = app.listen(PORT, () => {
  logger.info(`Server listening on port ${PORT}`);
});

// --- Graceful shutdown ------------------------------------------------------
// Container Apps sends SIGTERM on scale-down/redeploy and gives a grace
// period before SIGKILL. Without this, in-flight requests get dropped and
// pool connections leak on every deploy.
function shutdown(signal) {
  logger.info(`${signal} received, shutting down gracefully`);
  server.close(async () => {
    try {
      await pool.end();
    } finally {
      process.exit(0);
    }
  });
  setTimeout(() => process.exit(1), 10000).unref();
}
process.on("SIGTERM", () => shutdown("SIGTERM"));
process.on("SIGINT", () => shutdown("SIGINT"));

module.exports = app;
