// VexarDrive - Fleet Ping Service
// Entry point: wires up the app, starts the HTTP server, and handles
// graceful shutdown so in-flight requests and DB connections aren't
// dropped abruptly on deploys/restarts (important for container
// orchestration, which sends SIGTERM before killing a pod/revision).

const config = require("./src/config");
const logger = require("./src/logger");
const db = require("./src/db");
const createApp = require("./src/app");

const app = createApp();

const server = app.listen(config.port, () => {
  logger.info({ port: config.port, env: config.nodeEnv }, "server listening");
});

async function shutdown(signal) {
  logger.info({ signal }, "shutdown initiated");

  server.close(async (err) => {
    if (err) {
      logger.error({ err }, "error during server close");
      process.exitCode = 1;
    }
    try {
      await db.shutdown();
      logger.info("db pool closed, exiting");
    } catch (dbErr) {
      logger.error({ err: dbErr }, "error closing db pool");
      process.exitCode = 1;
    }
    process.exit();
  });

  // Force-exit if graceful shutdown hangs (e.g. a stuck connection).
  setTimeout(() => {
    logger.error("graceful shutdown timed out, forcing exit");
    process.exit(1);
  }, 10_000).unref();
}

process.on("SIGTERM", () => shutdown("SIGTERM"));
process.on("SIGINT", () => shutdown("SIGINT"));

process.on("unhandledRejection", (reason) => {
  logger.error({ reason }, "unhandled promise rejection");
});

module.exports = app;
