const express = require("express");
const db = require("../db");
const logger = require("../logger");
const { validatePing } = require("../validation");

const router = express.Router();

// High-frequency endpoint - called continuously by devices in the field.
// Uses the shared pool (see src/db.js) rather than opening a new
// connection per request.
router.post("/api/fleet/ping", async (req, res) => {
  const { valid, errors } = validatePing(req.body);
  if (!valid) {
    return res.status(400).json({ error: "invalid payload", details: errors });
  }

  const { vehicleId, lat, lng, speed, timestamp } = req.body;
  const ts = timestamp ? new Date(timestamp) : new Date();

  try {
    await db.query(
      `INSERT INTO fleet_pings (vehicle_id, lat, lng, speed, ts) VALUES ($1, $2, $3, $4, $5)`,
      [vehicleId, lat, lng, speed ?? null, ts]
    );
    res.status(201).json({ status: "ok" });
  } catch (err) {
    logger.error({ err, vehicleId }, "failed to insert fleet ping");
    res.status(500).json({ error: "insert failed" });
  }
});

module.exports = router;
