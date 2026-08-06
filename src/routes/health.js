const express = require("express");
const db = require("../db");
const logger = require("../logger");

const router = express.Router();

// Liveness: process is up and able to respond. Must not depend on the
// database - if it did, a DB blip would cause the orchestrator to kill
// and restart healthy app instances too.
router.get("/healthz", (req, res) => {
  res.status(200).json({ status: "ok" });
});

// Readiness: process is up AND able to serve traffic (i.e. can reach
// Postgres). Used to gate traffic during rollout and to pull an instance
// out of rotation if its DB connectivity fails.
router.get("/readyz", async (req, res) => {
  try {
    await db.checkConnection();
    res.status(200).json({ status: "ready" });
  } catch (err) {
    logger.error({ err }, "readiness check failed");
    res.status(503).json({ status: "not ready" });
  }
});

module.exports = router;
