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


async function syncRejectedPayment(env, p) {
  await upsertDocument(env, "payments", p.id, {
    ...paymentFields({
      userId: p.user_id, provider: p.provider, gateway: p.gateway || "lipila",
      providerReference: p.provider_ref, phoneLast4: p.phone_last4,
      requestId: p.request_id, status: "rejected", providerStatus: "failed",
      createdAt: p.created_at,
    }),
  });
  await env.PAYMENTS.prepare("UPDATE payments SET firestore_synced_at=COALESCE(firestore_synced_at,?),payer_phone=NULL WHERE id=? AND status='rejected'").bind(new Date().toISOString(), p.id).run();
  await env.PAYMENTS.prepare("DELETE FROM user_locks WHERE user_id=? AND payment_id=?").bind(p.user_id, p.id).run();
}

async function syncApprovedPayment(env, p) {
  const approvedAt = p.approved_at || new Date().toISOString();
  await saveSubscription(env, p.user_id, p.id, approvedAt);
  await upsertDocument(env, "payments", p.id, {
    ...paymentFields({ ...p, userId: p.user_id, provider: p.provider, gateway: p.gateway || "lipila",
      providerReference: p.provider_ref, phoneLast4: p.phone_last4, requestId: p.request_id,
      status: "approved", providerStatus: "successful", createdAt: p.created_at }),
    reviewedAt: fsTimestamp(approvedAt),
    reviewedBy: fsString("verified-provider"),
  });
  await env.PAYMENTS.prepare("UPDATE payments SET firestore_synced_at=COALESCE(firestore_synced_at,?) WHERE id=? AND status='approved'").bind(new Date().toISOString(), p.id).run();
  await env.PAYMENTS.prepare("DELETE FROM user_locks WHERE user_id=? AND payment_id=?").bind(p.user_id, p.id).run();
  return "approved";
}

async function reconcilePayment(env, p) {
  if (p.status === "approved") return syncApprovedPayment(env, p);
  if (p.status === "rejected") {
    await syncRejectedPayment(env, p);
    return "rejected";
  }
  if (p.status !== "pending") return p.status;

  const phone = p.payer_phone || await savedPhoneForUser(env, p.user_id);
  const payment = {
    id: p.id, userId: p.user_id, provider: p.provider, gateway: p.gateway || "lipila",
    providerReference: p.provider_ref, phone, phoneLast4: p.phone_last4,
    requestId: p.request_id, status: p.status, providerStatus: p.provider_status,
    createdAt: p.created_at,
  };
  const result = await createPaymentGateway(
    { ...env, PAYMENT_GATEWAY: payment.gateway },
    p.client_platform || "web",
  ).status(payment);

  if (result.status === "successful") {
    if (!paymentMatchesConfirmation(payment, result)) {
      await env.PAYMENTS.prepare("UPDATE payments SET provider_status='review' WHERE id=? AND status='pending'").bind(p.id).run();
      await upsertDocument(env, "payments", p.id, {
        ...paymentFields({ ...payment, status: "pending", providerStatus: "review" }),
      });
      return "review";
    }
    const approvedAt = p.approved_at || new Date().toISOString();
    await env.PAYMENTS.prepare(
      "UPDATE payments SET status='approved',provider_status='successful',approved_at=COALESCE(approved_at,?),payer_phone=NULL WHERE id=? AND user_id=? AND status='pending'",
    ).bind(approvedAt, p.id, p.user_id).run();
    const latest = await env.PAYMENTS.prepare("SELECT * FROM payments WHERE id=? AND user_id=?").bind(p.id, p.user_id).first();
    if (latest?.status === "approved") return syncApprovedPayment(env, latest);
    return latest?.status || "pending";
  }

  if (result.status === "failed") {
    await env.PAYMENTS.prepare(
      "UPDATE payments SET status='rejected',provider_status='failed',payer_phone=NULL WHERE id=? AND user_id=? AND status='pending'",
    ).bind(p.id, p.user_id).run();
    const latest = await env.PAYMENTS.prepare("SELECT * FROM payments WHERE id=? AND user_id=?").bind(p.id, p.user_id).first();
    if (latest?.status === "rejected") return syncRejectedPayment(env, latest);
    if (latest?.status === "approved") return syncApprovedPayment(env, latest);
    return latest?.status || "pending";
  }

  await env.PAYMENTS.prepare("UPDATE payments SET provider_status='pending' WHERE id=? AND status='pending'").bind(p.id).run();
  await upsertDocument(env, "payments", p.id, {
    ...paymentFields({ ...payment, status: "pending", providerStatus: "pending" }),
  });
  return "pending";
}

async function reconcileOutstanding(env) {
  if (!env.PAYMENTS || !env.FIREBASE_SERVICE_ACCOUNT_JSON || !env.FIREBASE_PROJECT_ID) return;
  const rows = await env.PAYMENTS.prepare(
    "SELECT * FROM payments WHERE status='pending' OR (status IN ('approved','rejected') AND firestore_synced_at IS NULL) ORDER BY COALESCE(last_checked_at,created_at) ASC LIMIT 50",
  ).all();
  for (const payment of rows.results || []) {
    try {
      await reconcilePayment(env, payment);
    } catch (error) {
      // Keep the record available for the next scheduled retry. Never infer success from an error.
      console.error("Payment reconciliation failed", payment.id, error?.message || "unknown error");
    } finally {
      await env.PAYMENTS.prepare("UPDATE payments SET last_checked_at=? WHERE id=?").bind(new Date().toISOString(), payment.id).run().catch(() => {});
    }
  }
}

async function handleLipilaWebhook(request, env) {
  let event;
  try {
    const raw = await request.text();
    if (raw.length > 32768) return fail("Webhook payload too large.", 413);
    event = JSON.parse(raw);
  } catch (_) {
    return fail("Invalid webhook payload.", 400);
  }
  const data = event?.data || event || {};
  const references = [
    data.reference, data.identifier, data.referenceId,
    event?.reference, event?.identifier, event?.referenceId,
  ].filter(value => typeof value === "string" && value.length > 0);
  if (!references.length) return json({ received: true, matched: false }, 200);
  let payment = null;
  for (const reference of [...new Set(references)]) {
    payment = await env.PAYMENTS.prepare("SELECT * FROM payments WHERE provider_ref=? AND gateway='lipila'").bind(reference).first();
    if (payment) break;
  }
  if (!payment) return json({ received: true, matched: false }, 200);
  try {
    const status = await reconcilePayment(env, payment);
    return json({ received: true, matched: true, status }, 200);
  } catch (error) {
    console.error("Lipila webhook reconciliation failed", payment.id, error?.message || "unknown error");
    return fail("Payment status could not yet be verified. Lipila may retry this callback.", 503);
  }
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
    const url = new URL(request.url);
    if (url.pathname === "/webhooks/lipila") {
      if (request.method !== "POST") return json({ error: "POST required" }, 405);
      if (!env.PAYMENTS || !env.LIPILA_WEB_API_KEY || !env.LIPILA_WALLET_ID) {
        return json({ error: "Webhook verification is not configured." }, 503);
      }
      return handleLipilaWebhook(request, env);
    }
    if (request.method !== "POST") return reject("POST required", 405);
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
          : ["LIPILA_WEB_API_KEY", "LIPILA_ANDROID_API_KEY", "LIPILA_WALLET_ID", "LIPILA_API_BASE"];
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
        const clientPlatform = origin ? "web" : "android";
        const p = { id, userId: uid, provider, gateway: gatewayName, clientPlatform, providerReference: "edc_" + crypto.randomUUID(),
          phone, phoneLast4: phone.slice(-4), requestId, status: "pending",
          providerStatus: "initiating", createdAt: new Date().toISOString() };
        const lock = await env.PAYMENTS.prepare("INSERT OR IGNORE INTO payments (id,user_id,provider,gateway,client_platform,provider_ref,phone_last4,payer_phone,request_id,status,provider_status,created_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)")
          .bind(p.id, uid, provider, gatewayName, clientPlatform, p.providerReference, p.phoneLast4, p.phone, requestId, p.status, p.providerStatus, p.createdAt).run();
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
          await createPaymentGateway(env, clientPlatform).initiate(p, phone);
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
        try {
          const status = await reconcilePayment(env, p);
          return respond({ status });
        } catch (error) {
          console.error("Payment status check failed", p.id, error?.message || "unknown error");
          return respond({ status: "pending" });
        }
      }
      return reject("Not found", 404);
    } catch (e) {
      return reject(e.message || "Payment service error", 500);
    }
  },

  async scheduled(_controller, env, ctx) {
    ctx.waitUntil(reconcileOutstanding(env));
  },
};
