// Structured (JSON) logging so logs can be shipped to and queried in
// Azure Monitor / Log Analytics. console.error() gives no severity levels,
// no timestamps, and no request correlation - not usable in production.

const pino = require("pino");
const config = require("./config");

const logger = pino({
  level: config.logLevel,
  base: { service: "fleet-ping-service", env: config.nodeEnv },
  timestamp: pino.stdTimeFunctions.isoTime,
  // Pretty-print only for local/dev; production emits raw JSON for log
  // pipelines to parse.
  transport: config.isProduction
    ? undefined
    : {
        target: "pino-pretty",
        options: { colorize: true, translateTime: "SYS:standard" },
      },
});

module.exports = logger;
