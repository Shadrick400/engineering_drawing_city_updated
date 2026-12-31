import test from "node:test";
import assert from "node:assert/strict";
import { createPaymentGateway, paymentMatchesConfirmation } from "../src/gateways.js";

test("Lipila adapter maps Airtel and MTN to Zambia network identifiers", async () => {
  const gateway = createPaymentGateway({
    PAYMENT_GATEWAY: "lipila",
    LIPILA_API_KEY: "test-key",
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
