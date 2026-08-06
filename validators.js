// Pure validation helpers - no I/O, so these are unit-testable in CI
// without a database or environment secrets.

function isValidPing(body) {
  const { vehicleId, lat, lng, speed, timestamp } = body || {};
  if (typeof vehicleId !== "string" || vehicleId.length === 0 || vehicleId.length > 50) return false;
  if (typeof lat !== "number" || lat < -90 || lat > 90) return false;
  if (typeof lng !== "number" || lng < -180 || lng > 180) return false;
  if (speed !== undefined && (typeof speed !== "number" || speed < 0)) return false;
  if (timestamp !== undefined && Number.isNaN(Date.parse(timestamp))) return false;
  return true;
}

function isValidPhone(phone) {
  return typeof phone === "string" && /^\+?[0-9]{7,15}$/.test(phone);
}

module.exports = { isValidPing, isValidPhone };
