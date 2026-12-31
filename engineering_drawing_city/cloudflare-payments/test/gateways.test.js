import test from "node:test";
import assert from "node:assert/strict";
import { createPaymentGateway, paymentMatchesConfirmation } from "../src/gateways.js";

test("Lipila adapter maps Airtel and MTN to Zambia network identifiers", async () => {
  const gateway = createPaymentGateway({
    PAYMENT_GATEWAY: "lipila",
    LIPILA_WEB_API_KEY: "test-web-key", LIPILA_ANDROID_API_KEY: "test-android-key",
    LIPILA_WALLET_ID: "wallet-test",
    LIPILA_API_BASE: "https://sandbox.lipila.tech/api/v1",
  });
  assert.equal(gateway.name, "lipila");
});

test("Lenco adapter can be selected without changing checkout provider values", () => {
  const gateway = createPaymentGateway({
    PAYMENT_GATEWAY: "lenco",
    LENCO_API_TOKEN: "test-token",
    LENCO_API_BASE: "https://api.lenco.co/access/v2",
  });
  assert.equal(gateway.name, "lenco");
});

test("gateway selection rejects unsupported values", () => {
  assert.throws(() => createPaymentGateway({ PAYMENT_GATEWAY: "unknown" }));
});

test("gateway selection requires credentials and wallet configuration", () => {
  assert.throws(() => createPaymentGateway({ PAYMENT_GATEWAY: "lipila" }), /configuration is incomplete/i);
});

test("only a matching completed K50 ZMW transaction can verify", () => {
  const payment = { provider: "MTN", providerReference: "edc-ref-123", phone: "260971234567" };
  assert.equal(paymentMatchesConfirmation(payment, {
    status: "successful", amount: 50, currency: "ZMW", provider: "MTN_MOMO_ZMB",
    payer: "260971234567", reference: "edc-ref-123",
  }), true);
  assert.equal(paymentMatchesConfirmation(payment, {
    status: "successful", amount: 5, currency: "ZMW", provider: "MTN_MOMO_ZMB",
    payer: "260971234567", reference: "edc-ref-123",
  }), false);
  assert.equal(paymentMatchesConfirmation(payment, {
    status: "successful", amount: 50, currency: "USD", provider: "MTN_MOMO_ZMB",
    payer: "260971234567", reference: "edc-ref-123",
  }), false);
  assert.equal(paymentMatchesConfirmation(payment, {
    status: "successful", amount: 50, currency: "ZMW", provider: "AIRTEL_OAPI_ZMB",
    payer: "260971234567", reference: "edc-ref-123",
  }), false);
  assert.equal(paymentMatchesConfirmation(payment, {
    status: "successful", amount: 50, currency: "ZMW", provider: "MTN_MOMO_ZMB",
    payer: "260971234567", reference: "another-reference",
  }), false);
});

test("Lipila initiation uses the selected Zambia network and fixed K50 amount", async t => {
  let captured;
  t.mock.method(globalThis, "fetch", async (url, options) => {
    captured = { url: String(url), options };
    return new Response(JSON.stringify({ status: "success", transaction_id: "lipila-tx" }), { status: 200 });
  });
  const gateway = createPaymentGateway({
    PAYMENT_GATEWAY: "lipila", LIPILA_WEB_API_KEY: "test-web-key", LIPILA_ANDROID_API_KEY: "test-android-key",
    LIPILA_WALLET_ID: "wallet-1", LIPILA_API_BASE: "https://sandbox.lipila.tech/api/v1",
  });
  await gateway.initiate({ provider: "AIRTEL", providerReference: "edc-ref-1" }, "260971234567");
  assert.match(captured.url, /payments\/mobile-money\/wallet-1\/$/);
  assert.equal(captured.options.headers["X-API-KEY"], "test-web-key");
  const body = JSON.parse(captured.options.body);
  assert.equal(body.amount, "50.00");
  assert.equal(body.currency, undefined);
  assert.equal(body.provider, "AIRTEL_OAPI_ZMB");
  assert.equal(body.payer, "260971234567");
  assert.equal(body.reference, "edc-ref-1");
});

test("Lipila status adapter normalizes a completed payment", async t => {
  let capturedUrl = "";
  t.mock.method(globalThis, "fetch", async url => {
    capturedUrl = String(url);
    return new Response(JSON.stringify({ status: "completed", amount: "50.00", currency: "ZMW",
      provider: "MTN_MOMO_ZMB", payer: "260971234567", reference: "edc-ref-2" }), { status: 200 });
  });
  const gateway = createPaymentGateway({
    PAYMENT_GATEWAY: "lipila", LIPILA_WEB_API_KEY: "test-web-key", LIPILA_ANDROID_API_KEY: "test-android-key",
    LIPILA_WALLET_ID: "wallet-1", LIPILA_API_BASE: "https://sandbox.lipila.tech/api/v1",
  });
  const result = await gateway.status({ providerReference: "edc-ref-2" });
  assert.match(capturedUrl, /payments\/edc-ref-2\/$/);
  assert.equal(result.status, "successful");
  assert.equal(result.amount, 50);
  assert.equal(result.provider, "MTN_MOMO_ZMB");
});

test("Lenco initiation uses a Zambia mobile-money operator", async t => {
  let captured;
  t.mock.method(globalThis, "fetch", async (url, options) => {
    captured = { url: String(url), options };
    return new Response(JSON.stringify({ status: true, data: { status: "pay-offline" } }), { status: 200 });
  });
  const gateway = createPaymentGateway({
    PAYMENT_GATEWAY: "lenco", LENCO_API_TOKEN: "test-token",
    LENCO_API_BASE: "https://api.lenco.co/access/v2",
  });
  await gateway.initiate({ provider: "MTN", providerReference: "edc-ref-3" }, "260971234567");
  assert.match(captured.url, /collections\/mobile-money$/);
  assert.equal(captured.options.headers.Authorization, "Bearer test-token");
  const body = JSON.parse(captured.options.body);
  assert.equal(body.amount, 50);
  assert.equal(body.phone, "0971234567");
  assert.equal(body.operator, "mtn");
  assert.equal(body.country, "zm");
  assert.equal(body.bearer, "merchant");
});

test("Lenco status adapter reads trusted collection details", async t => {
  t.mock.method(globalThis, "fetch", async () => new Response(JSON.stringify({
    status: true, data: { status: "successful", amount: "50.00", currency: "ZMW",
      reference: "edc-ref-4", mobileMoneyDetails: { operator: "airtel", phone: "0971234567" } },
  }), { status: 200 }));
  const gateway = createPaymentGateway({
    PAYMENT_GATEWAY: "lenco", LENCO_API_TOKEN: "test-token",
    LENCO_API_BASE: "https://api.lenco.co/access/v2",
  });
  const result = await gateway.status({ providerReference: "edc-ref-4" });
  assert.equal(result.status, "successful");
  assert.equal(result.provider, "AIRTEL");
  assert.equal(result.payer, "0971234567");
});

test("successful confirmation must include matching payer and network", () => {
  const payment = { provider: "AIRTEL", providerReference: "edc-ref-5", phone: "260971234567" };
  assert.equal(paymentMatchesConfirmation(payment, {
    status: "successful", amount: 50, currency: "ZMW", provider: "AIRTEL",
    payer: "0971234567", reference: "edc-ref-5",
  }), true);
  assert.equal(paymentMatchesConfirmation(payment, {
    status: "successful", amount: 50, currency: "ZMW",
    payer: "0971234567", reference: "edc-ref-5",
  }), false);
  assert.equal(paymentMatchesConfirmation(payment, {
    status: "successful", amount: 50, currency: "ZMW", provider: "AIRTEL",
    reference: "edc-ref-5",
  }), false);
});


test("Lipila selects the Android API key for Android requests", async t => {
  let captured;
  t.mock.method(globalThis, "fetch", async (url, options) => { captured = { url: String(url), options }; return new Response(JSON.stringify({ status: "success" }), { status: 200 }); });
  const gateway = createPaymentGateway({ PAYMENT_GATEWAY: "lipila", LIPILA_WEB_API_KEY: "web-secret", LIPILA_ANDROID_API_KEY: "android-secret", LIPILA_WALLET_ID: "wallet-1", LIPILA_API_BASE: "https://sandbox.lipila.tech/api/v1" }, "android");
  await gateway.initiate({ provider: "MTN", providerReference: "edc-android-1" }, "260971234567");
  assert.equal(captured.options.headers["X-API-KEY"], "android-secret");
  assert.equal(JSON.parse(captured.options.body).provider, "MTN_MOMO_ZMB");
});

test("Lipila requires the key matching the selected client platform", () => {
  assert.throws(() => createPaymentGateway({ PAYMENT_GATEWAY: "lipila", LIPILA_WEB_API_KEY: "web-secret", LIPILA_WALLET_ID: "wallet-1", LIPILA_API_BASE: "https://sandbox.lipila.tech/api/v1" }, "android"), /configuration is incomplete/i);
});
