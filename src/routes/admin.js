const express = require("express");
const db = require("../db");
const logger = require("../logger");
const { requireAdminKey } = require("../middleware/adminAuth");

const router = express.Router();

// Previously unauthenticated - returned all driver PII to anyone who hit
// the URL. Now requires the internal admin API key (see adminAuth.js) and
// returns only the fields an operator tool actually needs, rather than
// SELECT * which would leak any sensitive column added to this table later.
router.get("/api/admin/drivers", requireAdminKey, async (req, res) => {
  try {
    const result = await db.query(
      `SELECT id, phone, name, created_at FROM drivers ORDER BY id`
    );
    res.json(result.rows);
  } catch (err) {
    logger.error({ err }, "failed to list drivers");
    res.status(500).json({ error: "failed to list drivers" });
  }
});

module.exports = router;
