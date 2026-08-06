const express = require("express");
const helmet = require("helmet");
const pinoHttp = require("pino-http");
const logger = require("./logger");

const healthRoutes = require("./routes/health");
const fleetRoutes = require("./routes/fleet");
const authRoutes = require("./routes/auth");
const adminRoutes = require("./routes/admin");

function createApp() {
  const app = express();

  // Disable the X-Powered-By header and set sane security headers.
  app.use(helmet());
  app.use(express.json({ limit: "100kb" }));

  // Structured, correlated request logging (replaces console.error calls).
  app.use(pinoHttp({ logger }));

  app.get("/", (req, res) => {
    res.send("VexarDrive Fleet Ping Service is running");
  });

  app.use(healthRoutes);
  app.use(fleetRoutes);
  app.use(authRoutes);
  app.use(adminRoutes);

  // 404 for anything unmatched.
  app.use((req, res) => {
    res.status(404).json({ error: "not found" });
  });

  // Centralized error handler - catches anything thrown/rejected in route
  // handlers that wasn't already caught locally, so the process never
  // leaks a stack trace to the client or crashes on an unhandled error.
  // eslint-disable-next-line no-unused-vars
  app.use((err, req, res, next) => {
    req.log ? req.log.error({ err }, "unhandled error") : logger.error({ err }, "unhandled error");
    res.status(500).json({ error: "internal server error" });
  });

  return app;
}

module.exports = createApp;
