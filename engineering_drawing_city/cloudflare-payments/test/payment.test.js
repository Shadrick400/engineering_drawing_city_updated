import test from "node:test";
import assert from "node:assert/strict";
import worker, { normalizePhone, normalizeStatus, isSubscriptionActive } from "../src/index.js";

test("normalizes a Zambian local mobile number", () => {
  assert.equal(normalizePhone("0971234567"), "260971234567");
});

test("normalizes international Zambian number with plus and spaces", () => {
  assert.equal(normalizePhone("+260 971 234 567"), "260971234567");
});

test("rejects invalid phone numbers", () => {
  for (const value of ["", "12345", "097123456", "09712345678", "abc0971234567", "250971234567"]) {
    assert.throws(() => normalizePhone(value));
  }
});

test("maps provider success statuses", () => {
  for (const value of ["SUCCESSFUL", "success", "COMPLETED", "TS"]) {
    assert.equal(normalizeStatus(value), "successful");
  }
});

test("maps provider failure statuses", () => {
  for (const value of ["FAILED", "failure", "REJECTED", "DECLINED", "EXPIRED", "CANCELLED"]) {
    assert.equal(normalizeStatus(value), "failed");
  }
});

test("keeps unknown provider states pending", () => {
  for (const value of ["", "PENDING", "PROCESSING", "unknown"]) {
    assert.equal(normalizeStatus(value), "pending");
  }
});

test("OPTIONS returns CORS preflight without authentication", async () => {
  const response = await worker.fetch(new Request("https://worker.test/payments/initiate", { method: "OPTIONS" }), {});
  assert.equal(response.status, 204);
});

test("GET is rejected", async () => {
  const response = await worker.fetch(new Request("https://worker.test/payments/initiate", { method: "GET" }), {});
  assert.equal(response.status, 405);
});

test("payment initiation is unavailable until merchant configuration is enabled", async () => {
  const response = await worker.fetch(new Request("https://worker.test/payments/initiate", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ provider: "AIRTEL", phone: "0971234567", requestId: "edc_test_request_1234567890" }),
  }), {});
  assert.equal(response.status, 503);
});

test("CORS preflight allows only an explicitly configured web origin", async () => {
  const response = await worker.fetch(new Request("https://worker.test/payments/initiate", {
    method: "OPTIONS",
    headers: { Origin: "http://localhost:5000" },
  }), { ALLOWED_ORIGINS: "http://localhost:5000" });
  assert.equal(response.status, 204);
  assert.equal(response.headers.get("Access-Control-Allow-Origin"), "http://localhost:5000");
});

test("CORS rejects an origin that is not on the allow-list", async () => {
  const response = await worker.fetch(new Request("https://worker.test/payments/initiate", {
    method: "POST",
    headers: { Origin: "https://attacker.example", "Content-Type": "application/json" },
    body: JSON.stringify({}),
  }), { ALLOWED_ORIGINS: "https://edc.example" });
  assert.equal(response.status, 403);
});

test("payment initiation is disabled by default before authentication or provider calls", async () => {
  const response = await worker.fetch(new Request("https://worker.test/payments/initiate", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ provider: "MTN", phone: "0971234567", requestId: "edc_test_request_1234567890" }),
  }), {});
  assert.equal(response.status, 503);
  assert.match((await response.json()).error, /not enabled yet/i);
});

test("payment status endpoint is also disabled by default", async () => {
  const response = await worker.fetch(new Request("https://worker.test/payments/status", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ paymentId: "test" }),
  }), {});
  assert.equal(response.status, 503);
});

test("keeps a paid subscription active until its expiry timestamp", () => {
  const now = Date.parse("2026-12-17T10:00:00.000Z");
  const active = {
    fields: {
      status: { stringValue: "active" },
      expiryDate: { timestampValue: "2026-12-18T10:00:00.000Z" },
    },
  };
  assert.equal(isSubscriptionActive(active, now), true);
  assert.equal(isSubscriptionActive(active, Date.parse("2026-12-18T10:00:00.000Z")), false);
});

test("does not block payment when subscription is missing, expired or inactive", () => {
  const now = Date.parse("2026-12-17T10:00:00.000Z");
  assert.equal(isSubscriptionActive(null, now), false);
  assert.equal(isSubscriptionActive({
    fields: {
      status: { stringValue: "active" },
      expiryDate: { timestampValue: "2026-12-16T10:00:00.000Z" },
    },
  }, now), false);
  assert.equal(isSubscriptionActive({
    fields: {
      status: { stringValue: "expired" },
      expiryDate: { timestampValue: "2026-12-18T10:00:00.000Z" },
    },
  }, now), false);
});
