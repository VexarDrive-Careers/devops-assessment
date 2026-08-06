const crypto = require("crypto");
const config = require("../config");

// The original service had no authentication at all on the admin endpoint.
// There is no "admin user" concept in the drivers table, so rather than
// bolting on a fake role system, this protects the endpoint with a
// separate internal API key - intended to be sourced from Key Vault and
// used for service-to-service / operator tooling access, not driver logins.
//
// This is a pragmatic stopgap, not a full admin identity system - see the
// technical report for the reasoning and what a longer-term solution
// (e.g. Azure AD-backed operator auth) would look like.
function requireAdminKey(req, res, next) {
  const provided = req.headers["x-admin-api-key"];

  if (!provided || typeof provided !== "string") {
    return res.status(401).json({ error: "missing admin api key" });
  }

  const expected = config.adminApiKey;

  // Constant-time comparison to avoid leaking key contents via timing.
  const providedBuf = Buffer.from(provided);
  const expectedBuf = Buffer.from(expected);

  const matches =
    providedBuf.length === expectedBuf.length &&
    crypto.timingSafeEqual(providedBuf, expectedBuf);

  if (!matches) {
    return res.status(403).json({ error: "invalid admin api key" });
  }

  return next();
}

module.exports = { requireAdminKey };
