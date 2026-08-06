// Centralized configuration loaded from environment variables.
// Fails fast on startup if a required variable is missing, rather than
// letting the service boot into a broken/insecure state.

require("dotenv").config();

const REQUIRED_IN_ALL_ENVS = ["JWT_SECRET", "ADMIN_API_KEY"];

// In production, DB connection details must also be explicit (no defaults).
const REQUIRED_IN_PRODUCTION = [
  "DB_HOST",
  "DB_PORT",
  "DB_USER",
  "DB_PASSWORD",
  "DB_NAME",
];

const NODE_ENV = process.env.NODE_ENV || "development";
const IS_PRODUCTION = NODE_ENV === "production";

function requireEnv(keys) {
  const missing = keys.filter((k) => !process.env[k]);
  if (missing.length > 0) {
    // Intentionally throw synchronously at startup - the process should not
    // come up "successfully" without its required configuration.
    throw new Error(
      `Missing required environment variable(s): ${missing.join(", ")}`
    );
  }
}

requireEnv(REQUIRED_IN_ALL_ENVS);
if (IS_PRODUCTION) {
  requireEnv(REQUIRED_IN_PRODUCTION);
}

const config = {
  nodeEnv: NODE_ENV,
  isProduction: IS_PRODUCTION,
  port: parseInt(process.env.PORT || "3000", 10),
  logLevel: process.env.LOG_LEVEL || (IS_PRODUCTION ? "info" : "debug"),

  db: {
    host: process.env.DB_HOST || "localhost",
    port: parseInt(process.env.DB_PORT || "5432", 10),
    user: process.env.DB_USER || "postgres",
    password: process.env.DB_PASSWORD || "postgres",
    database: process.env.DB_NAME || "vexar_fleet",
    ssl:
      process.env.DB_SSL === "false"
        ? false
        : { rejectUnauthorized: process.env.DB_SSL_REJECT_UNAUTHORIZED !== "false" },
    poolMax: parseInt(process.env.DB_POOL_MAX || "10", 10),
    poolIdleTimeoutMs: parseInt(process.env.DB_POOL_IDLE_TIMEOUT_MS || "30000", 10),
    poolConnectionTimeoutMs: parseInt(
      process.env.DB_POOL_CONNECTION_TIMEOUT_MS || "5000",
      10
    ),
  },

  jwt: {
    secret: process.env.JWT_SECRET,
    expiresIn: process.env.JWT_EXPIRES_IN || "12h",
  },

  // Internal API key protecting service-to-service / admin-only endpoints.
  // In Azure this is expected to be sourced from Key Vault, not committed
  // or set as a plain container env var in production.
  adminApiKey: process.env.ADMIN_API_KEY,
};

module.exports = config;
