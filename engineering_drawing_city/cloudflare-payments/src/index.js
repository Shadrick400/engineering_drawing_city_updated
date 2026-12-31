import { createPaymentGateway, paymentMatchesConfirmation } from "./gateways.js";
function corsHeaders(env, origin) {
  const allowedOrigins = String(env.ALLOWED_ORIGINS || "")
    .split(",")
    .map(value => value.trim())
    .filter(Boolean);
  const headers = {
    "Access-Control-Allow-Headers": "Authorization, Content-Type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
  if (origin && allowedOrigins.includes(origin)) {
    headers["Access-Control-Allow-Origin"] = origin;
  }
  return headers;
}

const json = (data, status = 200, headers = {}) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { ...headers, "Content-Type": "application/json" },
  });
const fail = (message, status = 400, headers = {}) =>
  json({ error: message }, status, headers);

function b64url(bytes) {
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}
const enc = new TextEncoder();

async function googleAccessToken(env) {
  const sa = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT_JSON);
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(enc.encode(JSON.stringify({ alg: "RS256", typ: "JWT" })));
  const claims = b64url(enc.encode(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/datastore",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  })));
  const unsigned = header + "." + claims;
  const pem = sa.private_key.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  const key = await crypto.subtle.importKey("pkcs8", Uint8Array.from(atob(pem), c => c.charCodeAt(0)), { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, enc.encode(unsigned));
  const assertion = unsigned + "." + b64url(new Uint8Array(sig));
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }),
  });
  if (!response.ok) throw new Error("Google service authentication failed");
  return (await response.json()).access_token;
}

async function firestore(env, path, method = "GET", body = null) {
  const token = await googleAccessToken(env);
  let url = "https://firestore.googleapis.com/v1/projects/" + env.FIREBASE_PROJECT_ID + "/databases/(default)/documents/" + path;
  if (method === "PATCH" && body?.fields) {
    const mask = Object.keys(body.fields).map(k => "updateMask.fieldPaths=" + encodeURIComponent(k)).join("&");
    url += (url.includes("?") ? "&" : "?") + mask;
  }
  const response = await fetch(url, {
    method, headers: { Authorization: "Bearer " + token, "Content-Type": "application/json" },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!response.ok) {
    const error = new Error("Firestore request failed (" + response.status + ")");
    error.status = response.status;
    throw error;
  }
  return response.status === 204 ? null : response.json();
}

const fsString = value => ({ stringValue: String(value) });
const fsInt = value => ({ integerValue: String(value) });
const fsTimestamp = value => ({ timestampValue: new Date(value).toISOString() });

export function addOneCalendarMonth(value) {
  const date = new Date(value);
  if (!Number.isFinite(date.getTime())) throw new Error("Invalid subscription start date.");
  const target = new Date(date.getTime());
  const originalDay = target.getUTCDate();
  target.setUTCDate(1);
  target.setUTCMonth(target.getUTCMonth() + 1);
  const lastDay = new Date(Date.UTC(target.getUTCFullYear(), target.getUTCMonth() + 1, 0)).getUTCDate();
  target.setUTCDate(Math.min(originalDay, lastDay));
  return target;
}
function paymentFields(p) {
  return { userId: fsString(p.userId), amount: fsInt(50), paymentReference: fsString(p.provider + " mobile-money push"),
    provider: fsString(p.provider), gateway: fsString(p.gateway || "lipila"),
    providerReference: fsString(p.providerReference), phoneLast4: fsString(p.phoneLast4),
    status: fsString(p.status), providerStatus: fsString(p.providerStatus), requestId: fsString(p.requestId),
    submittedAt: fsTimestamp(p.createdAt), paymentMethod: fsString("mobile_money_push") };
}
async function upsertDocument(env, collection, id, fields) {
  const path = collection + "/" + encodeURIComponent(id);
  try { await firestore(env, path); await firestore(env, path, "PATCH", { fields }); }
  catch (error) {
    if (error.status !== 404) throw error;
    await firestore(env, collection + "?documentId=" + encodeURIComponent(id), "POST", { fields });
  }
}
async function savePayment(env, p) { await upsertDocument(env, "payments", p.id, paymentFields(p)); }
async function saveSubscription(env, uid, paymentId, approvedAt) {
  const now = new Date(approvedAt);
  await upsertDocument(env, "subscriptions", uid, {
    userId: fsString(uid), status: fsString("active"), startDate: fsTimestamp(now),
    expiryDate: fsTimestamp(addOneCalendarMonth(now)), amount: fsInt(50),
    paymentReference: fsString(paymentId), source: fsString("payment"),
    approvedBy: fsString("verified-provider"), createdAt: fsTimestamp(now),
  });
}

async function authenticate(request, env) {
  const token = (request.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
  if (!token) return null;
  const response = await fetch("https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=" + encodeURIComponent(env.FIREBASE_WEB_API_KEY), {
    method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ idToken: token }),
  });
  if (!response.ok) return null;
  const data = await response.json();
  return data.users?.[0]?.localId || null;
}
export function normalizePhone(value) {
  const digits = String(value || "").replace(/[\s()+-]/g, "");
  if (/^0[0-9]{9}$/.test(digits)) return "260" + digits.slice(1);
  if (/^260[0-9]{9}$/.test(digits)) return digits;
  throw new Error("Enter a valid Zambian mobile number.");
}

async function savedPhoneForUser(env, uid) {
  const profile = await firestore(env, "users/" + encodeURIComponent(uid));
  const savedPhone = profile?.fields?.phoneNumber?.stringValue;
  if (!savedPhone) throw new Error("Add a valid mobile number in your profile before paying.");
  return normalizePhone(savedPhone);
}

async function providerFetch(url, options) {
  const response = await fetch(url, options);
  const body = await response.json().catch(() => ({}));
  if (!response.ok) {
    const error = new Error("Mobile-money provider rejected the request.");
    error.status = response.status;
    throw error;
  }
  return { status: response.status, body };
}
async function mtnToken(env) {
  const base = env.MTN_API_BASE;
  if (!base || String(base).startsWith("SET_")) throw new Error("MTN API base URL is not configured.");
  const basic = btoa(env.MTN_COLLECTION_API_USER + ":" + env.MTN_COLLECTION_API_KEY);
  const result = await providerFetch(base + "/collection/token/", { method: "POST", headers: {
    Authorization: "Basic " + basic, "Ocp-Apim-Subscription-Key": env.MTN_COLLECTION_SUBSCRIPTION_KEY,
  }});
  if (!result.body.access_token) throw new Error("MTN authentication failed");
  return { token: result.body.access_token, base };
}
async function startProvider(env, p, phone) {
  if (p.provider === "MTN") {
    const { token, base } = await mtnToken(env);
    const result = await providerFetch(base + "/collection/v1_0/requesttopay", { method: "POST", headers: {
      Authorization: "Bearer " + token, "X-Reference-Id": p.providerReference,
      "X-Target-Environment": env.MTN_TARGET_ENVIRONMENT,
      "Ocp-Apim-Subscription-Key": env.MTN_COLLECTION_SUBSCRIPTION_KEY, "Content-Type": "application/json",
    }, body: JSON.stringify({ amount: "50", currency: "ZMW", externalId: p.id,
      payer: { partyIdType: "MSISDN", partyId: phone },
      payerMessage: "Engineering Drawing City subscription", payeeNote: "K50 subscription for 30 days" }) });
    if (result.status !== 202) throw new Error("MTN did not accept the payment request");
    return;
  }
  const base = env.AIRTEL_API_BASE;
  if (!base || String(base).startsWith("SET_")) throw new Error("Airtel API base URL is not configured.");
  const auth = await providerFetch(base + "/auth/oauth2/token", { method: "POST", headers: { "Content-Type": "application/json", Accept: "application/json" },
    body: JSON.stringify({ client_id: env.AIRTEL_CLIENT_ID, client_secret: env.AIRTEL_CLIENT_SECRET, grant_type: "client_credentials" }) });
  if (!auth.body.access_token) throw new Error("Airtel authentication failed");
  const result = await providerFetch(base + "/merchant/v1/payments/", { method: "POST", headers: {
    Authorization: "Bearer " + auth.body.access_token, "Content-Type": "application/json", Accept: "application/json", "X-Country": "ZM", "X-Currency": "ZMW",
  }, body: JSON.stringify({ reference: p.providerReference, subscriber: { country: "ZM", currency: "ZMW", msisdn: phone },
    transaction: { amount: 50, country: "ZM", currency: "ZMW", id: p.providerReference } }) });
  const code = result.body?.data?.transaction?.status_code;
  if (result.status !== 200 || (code && !["TS", "SUCCESS", "SUCCESSFUL"].includes(String(code).toUpperCase()))) throw new Error("Airtel did not accept the payment request");
}
async function providerStatus(env, p) {
  if (p.provider === "MTN") {
    const { token, base } = await mtnToken(env);
    return (await providerFetch(base + "/collection/v1_0/requesttopay/" + encodeURIComponent(p.providerReference), {
      headers: { Authorization: "Bearer " + token, "X-Target-Environment": env.MTN_TARGET_ENVIRONMENT, "Ocp-Apim-Subscription-Key": env.MTN_COLLECTION_SUBSCRIPTION_KEY },
    })).body;
  }
  const base = env.AIRTEL_API_BASE;
  if (!base || String(base).startsWith("SET_")) throw new Error("Airtel API base URL is not configured.");
  const auth = await providerFetch(base + "/auth/oauth2/token", { method: "POST", headers: { "Content-Type": "application/json", Accept: "application/json" },
    body: JSON.stringify({ client_id: env.AIRTEL_CLIENT_ID, client_secret: env.AIRTEL_CLIENT_SECRET, grant_type: "client_credentials" }) });
  const body = (await providerFetch(base + "/standard/v1/payments/" + encodeURIComponent(p.providerReference), {
    headers: { Authorization: "Bearer " + auth.body.access_token, Accept: "application/json", "X-Country": "ZM", "X-Currency": "ZMW" },
  })).body;
  return body?.data?.transaction || body?.transaction || body?.data || body;
}
export function isSubscriptionActive(document, now = Date.now()) {
  const fields = document?.fields || {};
  const status = fields.status?.stringValue ?? fields.status;
  const expiryValue = fields.expiryDate?.timestampValue ??
    fields.expiryDate?.stringValue ?? fields.expiryDate;
  const expiryTime = typeof expiryValue === "number"
    ? expiryValue
    : Date.parse(String(expiryValue || ""));
  return status === "active" && Number.isFinite(expiryTime) && expiryTime > now;
}

export function normalizeStatus(value) {
  const s = String(value || "").toUpperCase();
  if (["SUCCESSFUL", "SUCCESS", "COMPLETED", "TS"].includes(s)) return "successful";
  if (["FAILED", "FAILURE", "REJECTED", "DECLINED", "EXPIRED", "CANCELLED"].includes(s)) return "failed";
  return "pending";
}

export default {
  async fetch(request, env) {
    const origin = request.headers.get("Origin");
    const headers = corsHeaders(env, origin);
    const allowedOrigins = String(env.ALLOWED_ORIGINS || "")
      .split(",").map(value => value.trim()).filter(Boolean);
    const respond = (data, status = 200) => json(data, status, headers);
    const reject = (message, status = 400) => fail(message, status, headers);

    if (origin && !allowedOrigins.includes(origin)) {
      return new Response("Origin not allowed", { status: 403 });
    }
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
    if (request.method !== "POST") return reject("POST required", 405);
    const url = new URL(request.url);
    if (["/payments/initiate", "/payments/status"].includes(url.pathname)
      && env.PAYMENTS_ENABLED !== "true") {
      return reject("Mobile-money payments are not enabled yet. Merchant onboarding and sandbox verification are still required.", 503);
    }
    const uid = await authenticate(request, env);
    if (!uid) return reject("Please sign in again.", 401);
    try {
      if (url.pathname === "/payments/initiate") {
        const data = await request.json();
        const provider = String(data.provider || "").toUpperCase();
        if (!["MTN", "AIRTEL"].includes(provider)) return reject("Select Airtel Money or MTN MoMo.");
        const gatewayName = String(env.PAYMENT_GATEWAY || "lipila").toLowerCase();
        const requiredSecrets = gatewayName === "lenco"
          ? ["LENCO_API_TOKEN", "LENCO_API_BASE"]
          : ["LIPILA_API_KEY", "LIPILA_WALLET_ID", "LIPILA_API_BASE"];
        const missingSecrets = requiredSecrets.filter(key => !env[key] || String(env[key]).startsWith("SET_"));
        if (!["lipila", "lenco"].includes(gatewayName) || !env.FIREBASE_SERVICE_ACCOUNT_JSON || !env.FIREBASE_WEB_API_KEY || missingSecrets.length) {
          return reject("Payment gateway configuration is incomplete. No payment request was sent.", 503);
        }
        let currentSubscription = null;
        try {
          currentSubscription = await firestore(
            env,
            "subscriptions/" + encodeURIComponent(uid),
          );
        } catch (error) {
          if (error.status !== 404) throw error;
        }
        if (isSubscriptionActive(currentSubscription)) {
          const expiry = currentSubscription.fields.expiryDate.timestampValue;
          return reject(
            "Your subscription is already active until " + expiry +
              ". New payments are unavailable until it expires.",
            409,
          );
        }
        const phone = await savedPhoneForUser(env, uid);
        const requestId = String(data.requestId || "");
        if (!/^[A-Za-z0-9_-]{20,100}$/.test(requestId)) return reject("Invalid payment request.");
        const id = "mm_" + uid + "_" + requestId;
        const prior = await env.PAYMENTS.prepare("SELECT * FROM payments WHERE id=? AND user_id=?").bind(id, uid).first();
        if (prior) return respond({ paymentId: prior.id, status: prior.status, alreadyRequested: true });
        const existingLock = await env.PAYMENTS.prepare("SELECT payment_id FROM user_locks WHERE user_id=?").bind(uid).first();
        if (existingLock) return respond({ paymentId: existingLock.payment_id, status: "pending", alreadyRequested: true });
        const reserved = await env.PAYMENTS.prepare("INSERT OR IGNORE INTO user_locks (user_id,payment_id) VALUES (?,?)").bind(uid, id).run();
        if (!reserved.meta.changes) {
          const lock = await env.PAYMENTS.prepare("SELECT payment_id FROM user_locks WHERE user_id=?").bind(uid).first();
          return respond({ paymentId: lock?.payment_id || id, status: "pending", alreadyRequested: true });
        }
        const p = { id, userId: uid, provider, gateway: gatewayName, providerReference: "edc_" + crypto.randomUUID(),
          phone, phoneLast4: phone.slice(-4), requestId, status: "pending",
          providerStatus: "initiating", createdAt: new Date().toISOString() };
        const lock = await env.PAYMENTS.prepare("INSERT OR IGNORE INTO payments (id,user_id,provider,gateway,provider_ref,phone_last4,request_id,status,provider_status,created_at) VALUES (?,?,?,?,?,?,?,?,?,?)")
          .bind(p.id, uid, provider, gatewayName, p.providerReference, p.phoneLast4, requestId, p.status, p.providerStatus, p.createdAt).run();
        if (!lock.meta.changes) {
          const saved = await env.PAYMENTS.prepare("SELECT * FROM payments WHERE id=?").bind(id).first();
          return respond({ paymentId: saved?.id || id, status: saved?.status || "pending", alreadyRequested: true });
        }
        try {
          await savePayment(env, p);
        } catch (e) {
          await env.PAYMENTS.prepare("DELETE FROM user_locks WHERE user_id=? AND payment_id=?").bind(uid, id).run();
          await env.PAYMENTS.prepare("DELETE FROM payments WHERE id=?").bind(id).run();
          throw e;
        }
        try {
          await createPaymentGateway(env).initiate(p, phone);
          p.providerStatus = "pending";
          await env.PAYMENTS.prepare("UPDATE payments SET provider_status=? WHERE id=?").bind("pending", id).run();
          return respond({ paymentId: id, status: "pending", alreadyRequested: false });
        } catch (e) {
          if ([400, 401, 403, 422].includes(e.status)) {
            await env.PAYMENTS.prepare("UPDATE payments SET status='rejected',provider_status='failed' WHERE id=?").bind(id).run();
            await env.PAYMENTS.prepare("DELETE FROM user_locks WHERE user_id=? AND payment_id=?").bind(uid, id).run();
            await firestore(env, "payments/" + encodeURIComponent(id), "PATCH", { fields: { status: fsString("rejected"), providerStatus: fsString("failed") } });
            return respond({ paymentId: id, status: "rejected", message: "Provider declined the request." });
          }
          p.providerStatus = "unknown";
          await env.PAYMENTS.prepare("UPDATE payments SET provider_status=? WHERE id=?").bind("unknown", id).run();
          await firestore(env, "payments/" + encodeURIComponent(id), "PATCH", { fields: { providerStatus: fsString("unknown") } });
          return respond({ paymentId: id, status: "pending", message: "Request outcome is uncertain. Do not initiate another payment." });
        }
      }
      if (url.pathname === "/payments/status") {
        const data = await request.json();
        const id = String(data.paymentId || "");
        const p = await env.PAYMENTS.prepare("SELECT * FROM payments WHERE id=? AND user_id=?").bind(id, uid).first();
        if (!p) return reject("Payment request not found.", 404);
        if (p.status === "approved" && p.approved_at) {
          await saveSubscription(env, uid, id, p.approved_at);
          await firestore(env, "payments/" + encodeURIComponent(id), "PATCH", { fields: {
            status: fsString("approved"), providerStatus: fsString("successful"),
            reviewedAt: fsTimestamp(p.approved_at), reviewedBy: fsString("verified-provider"),
          }});
          await env.PAYMENTS.prepare("DELETE FROM user_locks WHERE user_id=? AND payment_id=?").bind(uid, id).run();
          return respond({ status: "approved" });
        }
        if (p.status === "rejected") {
          await firestore(env, "payments/" + encodeURIComponent(id), "PATCH", { fields: {
            status: fsString("rejected"), providerStatus: fsString("failed"),
          }});
          await env.PAYMENTS.prepare("DELETE FROM user_locks WHERE user_id=? AND payment_id=?").bind(uid, id).run();
          return respond({ status: "rejected" });
        }
        if (p.status !== "pending") return respond({ status: p.status });
        const payment = { id: p.id, userId: uid, provider: p.provider, gateway: p.gateway || "lipila",
          providerReference: p.provider_ref, phone: "260" + p.phone_last4, phoneLast4: p.phone_last4,
          requestId: p.request_id, status: p.status, providerStatus: p.provider_status, createdAt: p.created_at };
        let result;
        try { result = await createPaymentGateway({ ...env, PAYMENT_GATEWAY: payment.gateway }).status(payment); }
        catch (_) { return respond({ status: "pending" }); }
        const status = result.status;
        if (status === "successful") {
          if (!paymentMatchesConfirmation(payment, result)) return reject("Gateway confirmation did not match this K50 ZMW payment. It is held for review.", 409);
          const approvedAt = p.approved_at || new Date().toISOString();
          await env.PAYMENTS.prepare("UPDATE payments SET approved_at=COALESCE(approved_at,?) WHERE id=? AND user_id=?").bind(approvedAt, id, uid).run();
          await saveSubscription(env, uid, id, approvedAt);
          await firestore(env, "payments/" + encodeURIComponent(id), "PATCH", { fields: {
            status: fsString("approved"), providerStatus: fsString("successful"), reviewedAt: fsTimestamp(approvedAt), reviewedBy: fsString("verified-provider"),
          }});
          await env.PAYMENTS.prepare("UPDATE payments SET status='approved',provider_status='successful' WHERE id=? AND user_id=? AND status='pending'").bind(id, uid).run();
          await env.PAYMENTS.prepare("DELETE FROM user_locks WHERE user_id=? AND payment_id=?").bind(uid, id).run();
          return respond({ status: "approved" });
        }
        if (status === "failed") {
          await env.PAYMENTS.prepare("UPDATE payments SET status='rejected',provider_status='failed' WHERE id=? AND user_id=? AND status='pending'").bind(id, uid).run();
          await env.PAYMENTS.prepare("DELETE FROM user_locks WHERE user_id=? AND payment_id=?").bind(uid, id).run();
          await firestore(env, "payments/" + encodeURIComponent(id), "PATCH", { fields: { status: fsString("rejected"), providerStatus: fsString("failed") }});
          return respond({ status: "rejected" });
        }
        return respond({ status: "pending" });
      }
      return reject("Not found", 404);
    } catch (e) {
      return reject(e.message || "Payment service error", 500);
    }
  },
};
