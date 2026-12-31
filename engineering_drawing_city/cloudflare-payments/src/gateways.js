const jsonHeaders = { accept: "application/json", "content-type": "application/json" };

async function requestJson(url, options) {
  const response = await fetch(url, options);
  const body = await response.json().catch(() => ({}));
  if (!response.ok) {
    const error = new Error("Payment gateway request failed.");
    error.status = response.status;
    throw error;
  }
  return body;
}

function gatewayName(env) {
  const name = String(env.PAYMENT_GATEWAY || "lipila").trim().toLowerCase();
  if (!["lipila", "lenco"].includes(name)) {
    throw new Error("Unsupported payment gateway configuration.");
  }
  return name;
}

function requireConfig(env, keys) {
  const missing = keys.filter(key => !env[key] || String(env[key]).startsWith("SET_"));
  if (missing.length) throw new Error("Payment gateway configuration is incomplete.");
}

function networkFor(provider) {
  if (provider === "AIRTEL") return "AIRTEL_OAPI_ZMB";
  if (provider === "MTN") return "MTN_MOMO_ZMB";
  throw new Error("Unsupported mobile-money network.");
}

function normalizeStatus(value) {
  const status = String(value || "").trim().toLowerCase();
  if (["successful", "success", "completed"].includes(status)) return "successful";
  if (["failed", "failure", "rejected", "declined", "expired", "cancelled"].includes(status)) return "failed";
  return "pending";
}

function lipila(env, clientPlatform) {
  const apiKeyName = clientPlatform === "android" ? "LIPILA_ANDROID_API_KEY" : "LIPILA_WEB_API_KEY";
  requireConfig(env, [apiKeyName, "LIPILA_WALLET_ID", "LIPILA_API_BASE"]);
  const base = String(env.LIPILA_API_BASE).replace(/\/+$/, "");
  const headers = { ...jsonHeaders, "X-API-KEY": env[apiKeyName] };
  return {
    name: "lipila",
    async initiate(payment, phone) {
      const body = await requestJson(
        base + "/payments/mobile-money/" + encodeURIComponent(env.LIPILA_WALLET_ID) + "/",
        {
          method: "POST",
          headers,
          body: JSON.stringify({
            amount: "50.00",
            reference: payment.providerReference,
            payer: phone,
            provider: networkFor(payment.provider),
            payer_message: "Engineering Drawing City - 30 day subscription",
          }),
        },
      );
      if (body.status === false || body.status === "error") {
        throw new Error("Lipila could not initiate the payment.");
      }
      return body;
    },
    async status(payment) {
      const body = await requestJson(
        base + "/payments/" + encodeURIComponent(payment.providerReference) + "/",
        { method: "GET", headers },
      );
      const data = body.data || body;
      return {
        status: normalizeStatus(data.status),
        amount: Number(data.amount),
        currency: String(data.currency || "").toUpperCase(),
        provider: String(data.provider || "").toUpperCase(),
        payer: String(data.payer || data.accountNumber || "").replace(/[^0-9]/g, ""),
        reference: String(data.reference || ""),
        raw: data,
      };
    },
  };
}

function lenco(env) {
  requireConfig(env, ["LENCO_API_TOKEN", "LENCO_API_BASE"]);
  const base = String(env.LENCO_API_BASE).replace(/\/+$/, "");
  const headers = { ...jsonHeaders, Authorization: "Bearer " + env.LENCO_API_TOKEN };
  return {
    name: "lenco",
    async initiate(payment, phone) {
      const body = await requestJson(base + "/collections/mobile-money", {
        method: "POST",
        headers,
        body: JSON.stringify({
          amount: 50,
          reference: payment.providerReference,
          phone: "0" + phone.slice(-9),
          operator: payment.provider === "AIRTEL" ? "airtel" : "mtn",
          country: "zm",
          bearer: "merchant",
        }),
      });
      if (body.status !== true || !body.data) {
        throw new Error("Lenco could not initiate the payment.");
      }
      return body.data;
    },
    async status(payment) {
      const body = await requestJson(
        base + "/collections/status/" + encodeURIComponent(payment.providerReference),
        { method: "GET", headers },
      );
      const data = body.data || {};
      return {
        status: normalizeStatus(data.status),
        amount: Number(data.amount),
        currency: String(data.currency || "").toUpperCase(),
        provider: String(data.mobileMoneyDetails?.operator || "").toUpperCase(),
        payer: String(data.mobileMoneyDetails?.phone || "").replace(/[^0-9]/g, ""),
        reference: String(data.reference || ""),
        raw: data,
      };
    },
  };
}

export function createPaymentGateway(env, clientPlatform = "web") {
  const platform = String(clientPlatform || "web").trim().toLowerCase();
  if (!["web", "android"].includes(platform)) throw new Error("Unsupported payment client platform.");
  return gatewayName(env) === "lenco" ? lenco(env) : lipila(env, platform);
}

export function paymentMatchesConfirmation(payment, confirmation) {
  if (!confirmation || confirmation.status !== "successful") return false;
  if (confirmation.amount !== 50 || confirmation.currency !== "ZMW") return false;
  if (confirmation.reference !== payment.providerReference) return false;
  const expectedNetwork = payment.provider === "AIRTEL" ? "AIRTEL" : "MTN";
  if (!confirmation.provider || !confirmation.provider.includes(expectedNetwork)) return false;
  const expectedPhone = String(payment.phone || "").replace(/[^0-9]/g, "");
  const actualPhone = String(confirmation.payer || "").replace(/[^0-9]/g, "");
  if (!expectedPhone || !actualPhone || !actualPhone.endsWith(expectedPhone.slice(-9))) return false;
  return true;
}
