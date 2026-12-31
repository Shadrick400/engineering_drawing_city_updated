import test from "node:test";
import assert from "node:assert/strict";
import worker from "../src/index.js";

function fakeDb() {
  return {
    prepare() {
      return {
        all: async () => ({ results: [] }),
        bind() {
          return {
            first: async () => null,
            all: async () => ({ results: [] }),
            run: async () => ({ meta: { changes: 0 } }),
          };
        },
      };
    },
  };
}

test("Lipila webhook acknowledges an unmatched callback without trusting its success status", async () => {
  const response = await worker.fetch(new Request("https://payments.test/webhooks/lipila", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      event: "deposit.completed",
      data: {
        reference: "not-an-edc-reference",
        amount: "5000.00",
        currency: "ZMW",
        status: "completed",
      },
    }),
  }), {
    PAYMENTS: fakeDb(),
    LIPILA_WEB_API_KEY: "test-key",
    LIPILA_WALLET_ID: "test-wallet",
  });

  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { received: true, matched: false });
});

test("Lipila webhook refuses service when reconciliation dependencies are missing", async () => {
  const response = await worker.fetch(new Request("https://payments.test/webhooks/lipila", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ event: "deposit.completed", data: { reference: "edc_test" } }),
  }), {});

  assert.equal(response.status, 503);
});

test("Lipila webhook rejects malformed JSON", async () => {
  const response = await worker.fetch(new Request("https://payments.test/webhooks/lipila", {
    method: "POST",
    body: "{not-json",
  }), {
    PAYMENTS: fakeDb(),
    LIPILA_WEB_API_KEY: "test-key",
    LIPILA_WALLET_ID: "test-wallet",
  });

  assert.equal(response.status, 400);
});

test("scheduled reconciliation safely runs when there are no outstanding payments", async () => {
  const env = { PAYMENTS: fakeDb(), FIREBASE_SERVICE_ACCOUNT_JSON: "configured", FIREBASE_PROJECT_ID: "edc-test" };
  let task;
  worker.scheduled({}, env, { waitUntil(promise) { task = promise; } });
  await task;
  assert.ok(task instanceof Promise);
});
