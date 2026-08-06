const express = require("express");
const jwt = require("jsonwebtoken");
const rateLimit = require("express-rate-limit");
const db = require("../db");
const config = require("../config");
const logger = require("../logger");
const { validateLogin } = require("../validation");

const router = express.Router();

// Login is a brute-force target (phone + OTP guessing). Rate-limit per IP
// as a baseline control. This is not a substitute for OTP delivery/
// verification - see the known-limitations note below.
const loginLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 20,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: "too many login attempts, please try again later" },
});

router.post("/api/auth/login", loginLimiter, async (req, res) => {
  const { valid, errors } = validateLogin(req.body);
  if (!valid) {
    return res.status(400).json({ error: "invalid payload", details: errors });
  }

  const { phone, otp } = req.body;

  // KNOWN LIMITATION (documented in the technical report, not silently
  // fixed): the original code never verified the OTP against anything -
  // it looked up the driver by phone and issued a token regardless of
  // the OTP value. There is no OTP generation/storage/SMS-provider
  // integration in scope for this assessment. Building a real OTP
  // service (delivery + expiry + single-use enforcement) is out of
  // scope here, so this is called out explicitly rather than papering
  // over it with fake verification logic. The rate limiter above and the
  // parameterized query below close the concrete vulnerabilities that
  // were in scope (SQL injection, brute-force amplification).
  try {
    const result = await db.query(
      `SELECT id FROM drivers WHERE phone = $1`,
      [phone]
    );

    if (result.rows.length === 0) {
      return res.status(401).json({ error: "not found" });
    }

    const token = jwt.sign(
      { driverId: result.rows[0].id },
      config.jwt.secret,
      { expiresIn: config.jwt.expiresIn }
    );
    res.json({ token });
  } catch (err) {
    logger.error({ err }, "login failed");
    res.status(500).json({ error: "login failed" });
  }
});

module.exports = router;
