const jwt = require("jsonwebtoken");
const config = require("../config");

// Verifies the driver-issued JWT on the Authorization header.
// Does not use the driver's own token for admin access - see adminAuth.js.
function requireDriverAuth(req, res, next) {
  const header = req.headers.authorization || "";
  const [scheme, token] = header.split(" ");

  if (scheme !== "Bearer" || !token) {
    return res.status(401).json({ error: "missing or malformed authorization header" });
  }

  try {
    const payload = jwt.verify(token, config.jwt.secret);
    req.driver = { id: payload.driverId };
    return next();
  } catch (err) {
    return res.status(401).json({ error: "invalid or expired token" });
  }
}

module.exports = { requireDriverAuth };
