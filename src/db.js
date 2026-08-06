// Connection-pooled Postgres access.
//
// The original code opened and tore down a brand new pg.Client on every
// single request (including the high-frequency ping ingestion endpoint).
// Under real fleet load that causes connection-setup overhead on every
// request and will exhaust Postgres's max_connections quickly. A pool
// reuses a small set of long-lived connections instead.

const { Pool } = require("pg");
const config = require("./config");
const logger = require("./logger");

const pool = new Pool({
  host: config.db.host,
  port: config.db.port,
  user: config.db.user,
  password: config.db.password,
  database: config.db.database,
  ssl: config.db.ssl,
  max: config.db.poolMax,
  idleTimeoutMillis: config.db.poolIdleTimeoutMs,
  connectionTimeoutMillis: config.db.poolConnectionTimeoutMs,
});

pool.on("error", (err) => {
  // Errors on idle clients in the pool (e.g. connection dropped by the
  // server) must be handled here or they crash the process.
  logger.error({ err }, "Unexpected error on idle Postgres client");
});

async function query(text, params) {
  const start = Date.now();
  const result = await pool.query(text, params);
  logger.debug(
    { durationMs: Date.now() - start, rowCount: result.rowCount },
    "db query executed"
  );
  return result;
}

async function checkConnection() {
  await pool.query("SELECT 1");
}

async function shutdown() {
  await pool.end();
}

module.exports = { pool, query, checkConnection, shutdown };
