const test = require("node:test");
const assert = require("node:assert");
const { isValidPing, isValidPhone } = require("../validators");

test("accepts a well-formed ping", () => {
  assert.strictEqual(
    isValidPing({ vehicleId: "veh-1", lat: 12.5, lng: 77.6, speed: 40, timestamp: "2026-08-06T10:00:00Z" }),
    true
  );
});

test("rejects out-of-range latitude", () => {
  assert.strictEqual(isValidPing({ vehicleId: "veh-1", lat: 999, lng: 77.6 }), false);
});

test("rejects missing vehicleId", () => {
  assert.strictEqual(isValidPing({ lat: 12.5, lng: 77.6 }), false);
});

test("rejects negative speed", () => {
  assert.strictEqual(isValidPing({ vehicleId: "veh-1", lat: 12.5, lng: 77.6, speed: -5 }), false);
});

test("accepts a well-formed phone number", () => {
  assert.strictEqual(isValidPhone("+919782078532"), true);
});

test("rejects a phone number with letters", () => {
  assert.strictEqual(isValidPhone("abc123"), false);
});

test("rejects an empty phone number", () => {
  assert.strictEqual(isValidPhone(""), false);
});
