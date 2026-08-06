// Deliberately kept dependency-free: the validation needs here are small
// and well-bounded, so a schema-validation library would be more ceremony
// than value for a service this size.

function isFiniteNumber(v) {
  return typeof v === "number" && Number.isFinite(v);
}

function validatePing(body) {
  const errors = [];
  const { vehicleId, lat, lng, speed, timestamp } = body || {};

  if (typeof vehicleId !== "string" || vehicleId.trim().length === 0 || vehicleId.length > 50) {
    errors.push("vehicleId is required and must be a non-empty string (max 50 chars)");
  }
  if (!isFiniteNumber(lat) || lat < -90 || lat > 90) {
    errors.push("lat must be a number between -90 and 90");
  }
  if (!isFiniteNumber(lng) || lng < -180 || lng > 180) {
    errors.push("lng must be a number between -180 and 180");
  }
  if (speed !== undefined && (!isFiniteNumber(speed) || speed < 0 || speed > 400)) {
    errors.push("speed, if provided, must be a non-negative number");
  }
  if (timestamp !== undefined && isNaN(Date.parse(timestamp))) {
    errors.push("timestamp, if provided, must be a valid ISO date string");
  }

  return { valid: errors.length === 0, errors };
}

// Basic E.164-ish phone format check. Intentionally permissive - real
// validation should happen against the OTP provider, not here.
const PHONE_RE = /^\+?[1-9]\d{6,14}$/;

function validateLogin(body) {
  const errors = [];
  const { phone, otp } = body || {};

  if (typeof phone !== "string" || !PHONE_RE.test(phone)) {
    errors.push("phone must be a valid phone number");
  }
  if (typeof otp !== "string" || otp.length < 4 || otp.length > 8) {
    errors.push("otp is required");
  }

  return { valid: errors.length === 0, errors };
}

module.exports = { validatePing, validateLogin };
