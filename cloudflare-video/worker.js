/**
 * Engineering Drawing City - private R2 video delivery.
 *
 * Required Worker binding:
 *   EDC_VIDEOS: R2 bucket binding to the private "edc-videos" bucket.
 *
 * Required Worker variables/secrets:
 *   FIREBASE_PROJECT_ID = engineering-drawing-city-5dd6f
 *   PLAYBACK_SIGNING_SECRET = random secret of at least 32 bytes (secret)
 *   ALLOWED_ORIGINS = comma-separated exact app origins, e.g.
 *     http://localhost:5000,http://127.0.0.1:5000
 *
 * Routes:
 *   POST /playback/:firestoreVideoId  Authorization: Bearer <Firebase ID token>
 *   GET|HEAD /stream/:firestoreVideoId?token=<short-lived signed token>
 *
 * Firestore videos documents must contain:
 *   isPublished: true
 *   r2ObjectKey: "autocad/introduction-to-autocad.mp4"
 *
 * The bucket must remain private. Do not expose R2.dev/public bucket access.
 */

const TOKEN_TTL_SECONDS = 60 * 60;
const MAX_TOKEN_LENGTH = 4096;
const VIDEO_PREFIXES = ["autocad/", "engineering-drawing/"];

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const cors = corsHeaders(request, env);

    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: cors });
    }

    try {
      if (!env.EDC_VIDEOS) {
        return json({ error: "R2 binding EDC_VIDEOS is missing." }, 500, cors);
      }
      if (!env.FIREBASE_PROJECT_ID) {
        return json({ error: "FIREBASE_PROJECT_ID is not configured." }, 500, cors);
      }
      if (!env.PLAYBACK_SIGNING_SECRET || env.PLAYBACK_SIGNING_SECRET.length < 32) {
        return json({ error: "PLAYBACK_SIGNING_SECRET must be configured (at least 32 characters)." }, 500, cors);
      }

      if (url.pathname === "/admin/objects") {
        if (request.method !== "GET") return json({ error: "Method not allowed." }, 405, cors, { Allow: "GET, OPTIONS" });
        return await listAdminObjects(request, env, url, cors);
      }

      const subtitleUploadMatch = url.pathname.match(/^\/admin\/subtitles\/([A-Za-z0-9_-]{1,150})$/);
      if (subtitleUploadMatch) {
        if (request.method !== "PUT") return json({ error: "Method not allowed." }, 405, cors, { Allow: "PUT, OPTIONS" });
        return await uploadSubtitle(request, env, subtitleUploadMatch[1], cors);
      }

      const thumbnailUploadMatch = url.pathname.match(/^\/admin\/thumbnails\/([A-Za-z0-9_-]{1,150})$/);
      if (thumbnailUploadMatch) {
        if (request.method !== "PUT") return json({ error: "Method not allowed." }, 405, cors, { Allow: "PUT, OPTIONS" });
        return await uploadThumbnail(request, env, thumbnailUploadMatch[1], cors);
      }

      const thumbnailMatch = url.pathname.match(/^\/thumbnails\/([A-Za-z0-9_-]{1,150})$/);
      if (thumbnailMatch) {
        if (request.method !== "GET") return json({ error: "Method not allowed." }, 405, cors, { Allow: "GET, OPTIONS" });
        return await getThumbnail(request, env, thumbnailMatch[1], cors);
      }

      const captionsMatch = url.pathname.match(/^\/captions\/([A-Za-z0-9_-]{1,150})$/);
      if (captionsMatch) {
        if (request.method !== "GET") return json({ error: "Method not allowed." }, 405, cors, { Allow: "GET, OPTIONS" });
        return await getCaptions(request, env, captionsMatch[1], cors);
      }

      const playbackMatch = url.pathname.match(/^\/playback\/([A-Za-z0-9_-]{1,150})$/);
      if (playbackMatch) {
        if (request.method !== "POST") return json({ error: "Method not allowed." }, 405, cors, { Allow: "POST, OPTIONS" });
        return await createPlaybackUrl(request, env, playbackMatch[1], cors);
      }

      const streamMatch = url.pathname.match(/^\/stream\/([A-Za-z0-9_-]{1,150})$/);
      if (streamMatch) {
        if (request.method !== "GET" && request.method !== "HEAD") {
          return json({ error: "Method not allowed." }, 405, cors, { Allow: "GET, HEAD, OPTIONS" });
        }
        return await streamVideo(request, env, streamMatch[1], url, cors);
      }

      if (url.pathname === "/health" && request.method === "GET") {
        return json({ service: "edc-video-delivery", status: "ok" }, 200, cors);
      }

      return json({ error: "Not found." }, 404, cors);
    } catch (error) {
      console.error("EDC video delivery error:", error?.message || error);
      return json({ error: "Video service temporarily unavailable." }, 500, cors);
    }
  },
};


async function listAdminObjects(request, env, url, cors) {
  const idToken = bearerToken(request);
  if (!idToken) return json({ error: "Administrator sign-in is required." }, 401, cors);
  const uid = await authenticatedUid(env, idToken);
  if (!uid) return json({ error: "Your session is invalid. Please sign in again." }, 401, cors);
  const profile = await firestoreGet(env, `users/${uid}`, idToken);
  if (!profile || profile.fields?.role?.stringValue !== "admin" ||
      profile.fields?.isSuspended?.booleanValue === true) {
    return json({ error: "Administrator access is required." }, 403, cors);
  }

  const prefix = url.searchParams.get("prefix") || "";
  if (!VIDEO_PREFIXES.includes(prefix)) {
    return json({ error: "Use an approved video folder prefix." }, 400, cors);
  }
  const cursor = url.searchParams.get("cursor") || undefined;
  const page = await env.EDC_VIDEOS.list({ prefix, limit: 1000, cursor });
  const objects = page.objects
    .filter((object) => object.key.toLowerCase().endsWith(".mp4"))
    .map((object) => ({
      key: object.key,
      size: object.size,
      uploaded: object.uploaded ? object.uploaded.toISOString() : null,
    }));
  return json({
    objects,
    truncated: page.truncated,
    cursor: page.truncated ? page.cursor : null,
  }, 200, cors);
}



async function uploadThumbnail(request, env, videoId, cors) {
  const idToken = bearerToken(request);
  if (!idToken) return json({ error: "Administrator sign-in is required." }, 401, cors);
  const uid = await authenticatedUid(env, idToken);
  if (!uid) return json({ error: "Your session is invalid. Please sign in again." }, 401, cors);
  const profile = await firestoreGet(env, `users/${uid}`, idToken);
  if (!profile || profile.fields?.role?.stringValue !== "admin" ||
      profile.fields?.isSuspended?.booleanValue === true) {
    return json({ error: "Administrator access is required." }, 403, cors);
  }
  const video = await firestoreGet(env, `videos/${videoId}`, idToken);
  if (!video || !isAllowedObjectKey(video.fields?.r2ObjectKey?.stringValue)) {
    return json({ error: "Lesson not found or not stored in EDC R2." }, 404, cors);
  }
  const contentType = request.headers.get("Content-Type") || "";
  if (contentType !== "image/jpeg") return json({ error: "Thumbnail must be a JPEG image." }, 415, cors);
  const bytes = new Uint8Array(await request.arrayBuffer());
  if (!bytes.length || bytes.length > 2 * 1024 * 1024) {
    return json({ error: "Thumbnail must be no larger than 2 MB." }, 413, cors);
  }
  const key = `thumbnails/${videoId}.jpg`;
  await env.EDC_VIDEOS.put(key, bytes, {
    httpMetadata: { contentType: "image/jpeg", cacheControl: "private, max-age=300" },
    customMetadata: { videoId, uploadedBy: uid },
  });
  return json({ uploaded: true, thumbnailObjectKey: key }, 200, cors);
}

async function getThumbnail(request, env, videoId, cors) {
  const idToken = bearerToken(request);
  if (!idToken) return json({ error: "Sign in to view lesson previews." }, 401, cors);
  const uid = await authenticatedUid(env, idToken);
  if (!uid) return json({ error: "Your session is invalid. Please sign in again." }, 401, cors);
  const profile = await firestoreGet(env, `users/${uid}`, idToken);
  if (!profile || profile.fields?.isSuspended?.booleanValue === true) {
    return json({ error: "This EDC account cannot view lesson previews." }, 403, cors);
  }
  const isAdmin = profile.fields?.role?.stringValue === "admin";
  const video = await firestoreGet(env, `videos/${videoId}`, idToken);
  if (!video || (video.fields?.isPublished?.booleanValue !== true && !isAdmin)) {
    return json({ error: "Lesson preview is not available." }, 404, cors);
  }
  // Thumbnail objects are stored under a deterministic private R2 key.
  // Do not require a Firestore thumbnailUrl marker: older lessons and manual
  // R2 uploads may not have that optional metadata field populated.
  const key = `thumbnails/${videoId}.jpg`;
  const object = await env.EDC_VIDEOS.get(key);
  if (!object) return json({ error: "No thumbnail is available." }, 404, cors);
  const headers = new Headers(cors);
  headers.set("Content-Type", "image/jpeg");
  headers.set("Cache-Control", "private, max-age=300");
  headers.set("X-Content-Type-Options", "nosniff");
  return new Response(object.body, { status: 200, headers });
}

async function uploadSubtitle(request, env, videoId, cors) {
  const idToken = bearerToken(request);
  if (!idToken) return json({ error: "Administrator sign-in is required." }, 401, cors);
  const uid = await authenticatedUid(env, idToken);
  if (!uid) return json({ error: "Your session is invalid. Please sign in again." }, 401, cors);
  const profile = await firestoreGet(env, `users/${uid}`, idToken);
  if (!profile || profile.fields?.role?.stringValue !== "admin" ||
      profile.fields?.isSuspended?.booleanValue === true) {
    return json({ error: "Administrator access is required." }, 403, cors);
  }

  const video = await firestoreGet(env, `videos/${videoId}`, idToken);
  if (!video) return json({ error: "Lesson not found." }, 404, cors);
  const objectKey = video.fields?.r2ObjectKey?.stringValue;
  if (!isAllowedObjectKey(objectKey)) return json({ error: "Lesson video is not stored in the approved R2 folders." }, 409, cors);

  let body;
  try { body = await request.json(); } catch (_) { return json({ error: "Invalid upload request." }, 400, cors); }
  const encoded = body?.contentBase64;
  if (typeof encoded !== "string" || encoded.length < 4 || encoded.length > 1400000) {
    return json({ error: "Subtitle file must be no larger than 1 MB." }, 413, cors);
  }
  let bytes;
  try {
    const binary = atob(encoded);
    bytes = Uint8Array.from(binary, (character) => character.charCodeAt(0));
  } catch (_) {
    return json({ error: "Subtitle file encoding is invalid." }, 400, cors);
  }
  if (bytes.length === 0 || bytes.length > 1024 * 1024) return json({ error: "Subtitle file must be no larger than 1 MB." }, 413, cors);
  let text;
  try {
    text = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
  } catch (_) {
    return json({ error: "Subtitle file must use UTF-8 text encoding." }, 400, cors);
  }
  const normalizedText = text.replace(String.fromCharCode(0xFEFF), "").trimStart();
  if (!normalizedText.startsWith("WEBVTT")) {
    return json({ error: "Please upload a valid WebVTT (.vtt) subtitle file beginning with WEBVTT." }, 400, cors);
  }

  const key = `subtitles/${videoId}.vtt`;
  await env.EDC_VIDEOS.put(key, bytes, {
    httpMetadata: { contentType: "text/vtt; charset=utf-8", cacheControl: "private, no-store" },
    customMetadata: { videoId, uploadedBy: uid },
  });
  return json({ uploaded: true, subtitleObjectKey: key }, 200, cors);
}

async function getCaptions(request, env, videoId, cors) {
  const idToken = bearerToken(request);
  if (!idToken) return json({ error: "Sign in to load lesson captions." }, 401, cors);
  const uid = await authenticatedUid(env, idToken);
  if (!uid) return json({ error: "Your session is invalid. Please sign in again." }, 401, cors);
  const profile = await firestoreGet(env, `users/${uid}`, idToken);
  if (!profile || profile.fields?.isSuspended?.booleanValue === true) {
    return json({ error: "This EDC account cannot access lesson captions." }, 403, cors);
  }
  const isAdmin = profile.fields?.role?.stringValue === "admin";
  const video = await firestoreGet(env, `videos/${videoId}`, idToken);
  if (!video || (video.fields?.isPublished?.booleanValue !== true && !isAdmin)) {
    return json({ error: "Lesson captions are not available." }, 404, cors);
  }
  if (!isAdmin && !(await findActiveSubscription(env, uid, idToken))) {
    return json({ error: "An active subscription is required to load captions." }, 403, cors);
  }
  const key = video.fields?.subtitleObjectKey?.stringValue;
  if (key !== `subtitles/${videoId}.vtt`) return json({ error: "No subtitles are available for this lesson." }, 404, cors);
  const object = await env.EDC_VIDEOS.get(key);
  if (!object) return json({ error: "No subtitles are available for this lesson." }, 404, cors);
  return new Response(object.body, {
    status: 200,
    headers: new Headers({
      ...Object.fromEntries(cors.entries()),
      "Content-Type": "text/vtt; charset=utf-8",
      "Cache-Control": "private, no-store",
      "X-Content-Type-Options": "nosniff",
    }),
  });
}

async function createPlaybackUrl(request, env, videoId, cors) {
  const idToken = bearerToken(request);
  if (!idToken) return json({ error: "Sign in to watch this lesson." }, 401, cors);

  // Firestore REST evaluates the supplied Firebase ID token against the
  // project's deployed Security Rules. No service-account key is stored here.
  const uid = await authenticatedUid(env, idToken);
  if (!uid) return json({ error: "Your session is invalid. Please sign in again." }, 401, cors);

  const profile = await firestoreGet(env, `users/${uid}`, idToken);
  if (!profile) return json({ error: "Your EDC account could not be verified." }, 403, cors);
  if (profile.fields?.isSuspended?.booleanValue === true) {
    return json({ error: "This EDC account is suspended. Contact support for assistance." }, 403, cors);
  }

  const isAdmin = profile.fields?.role?.stringValue === "admin";
  let subscriptionExpiryMs = null;
  if (!isAdmin) {
    subscriptionExpiryMs = await findActiveSubscription(env, uid, idToken);
    if (!subscriptionExpiryMs) {
      return json({ error: "An active subscription is required to watch this lesson." }, 403, cors);
    }
  }

  const video = await firestoreGet(env, `videos/${videoId}`, idToken);
  if (!video) return json({ error: "This lesson was not found or is not accessible." }, 404, cors);
  if (video.fields?.isPublished?.booleanValue !== true && !isAdmin) {
    return json({ error: "This lesson is not currently published." }, 404, cors);
  }

  const objectKey = video.fields?.r2ObjectKey?.stringValue;
  if (!isAllowedObjectKey(objectKey)) {
    return json({ error: "This lesson has not been migrated to EDC video storage yet." }, 409, cors);
  }

  const object = await env.EDC_VIDEOS.head(objectKey);
  if (!object) return json({ error: "The lesson video file is not present in storage yet." }, 404, cors);

  const tokenExpiryMs = Math.min(Date.now() + TOKEN_TTL_SECONDS * 1000, subscriptionExpiryMs ?? Number.MAX_SAFE_INTEGER);
  const expiresAt = Math.floor(tokenExpiryMs / 1000);
  const payload = base64UrlEncode(JSON.stringify({
    uid,
    videoId,
    key: objectKey,
    exp: expiresAt,
  }));
  const signature = await sign(payload, env.PLAYBACK_SIGNING_SECRET);
  const playbackUrl = new URL(`/stream/${encodeURIComponent(videoId)}`, request.url);
  playbackUrl.searchParams.set("token", `${payload}.${signature}`);

  return json({
    playbackUrl: playbackUrl.toString(),
    expiresAt: new Date(expiresAt * 1000).toISOString(),
    durationSeconds: TOKEN_TTL_SECONDS,
    contentType: object.httpMetadata?.contentType || "video/mp4",
  }, 200, cors);
}

async function streamVideo(request, env, videoId, url, cors) {
  const token = url.searchParams.get("token") || "";
  if (!token || token.length > MAX_TOKEN_LENGTH) return json({ error: "A valid playback token is required." }, 401, cors);

  const splitAt = token.lastIndexOf(".");
  if (splitAt < 1) return json({ error: "Invalid playback token." }, 401, cors);
  const payload = token.slice(0, splitAt);
  const suppliedSignature = token.slice(splitAt + 1);
  const expectedSignature = await sign(payload, env.PLAYBACK_SIGNING_SECRET);
  if (!constantTimeEqual(suppliedSignature, expectedSignature)) {
    return json({ error: "Invalid playback token." }, 401, cors);
  }

  let claims;
  try {
    claims = JSON.parse(base64UrlDecode(payload));
  } catch {
    return json({ error: "Invalid playback token." }, 401, cors);
  }
  if (!claims || claims.videoId !== videoId || typeof claims.uid !== "string" ||
      !isAllowedObjectKey(claims.key) || !Number.isInteger(claims.exp) ||
      claims.exp <= Math.floor(Date.now() / 1000)) {
    return json({ error: "Playback link expired. Reopen the lesson to continue." }, 401, cors);
  }

  const head = await env.EDC_VIDEOS.head(claims.key);
  if (!head) return json({ error: "Video file not found." }, 404, cors);

  const headers = new Headers(cors);
  headers.set("Accept-Ranges", "bytes");
  headers.set("Cache-Control", "private, no-store, max-age=0");
  headers.set("Content-Type", head.httpMetadata?.contentType || "video/mp4");
  headers.set("Content-Disposition", "inline");
  headers.set("X-Content-Type-Options", "nosniff");
  headers.set("ETag", head.httpEtag);

  const rangeHeader = request.headers.get("Range");
  let object;
  let status = 200;

  if (rangeHeader) {
    const range = parseRange(rangeHeader, head.size);
    if (!range) {
      headers.set("Content-Range", `bytes */${head.size}`);
      return new Response(null, { status: 416, headers });
    }
    object = await env.EDC_VIDEOS.get(claims.key, {
      range: { offset: range.start, length: range.length },
    });
    if (!object) return json({ error: "Video file not found." }, 404, cors);
    status = 206;
    headers.set("Content-Range", `bytes ${range.start}-${range.end}/${head.size}`);
    headers.set("Content-Length", String(range.length));
  } else {
    object = await env.EDC_VIDEOS.get(claims.key);
    if (!object) return json({ error: "Video file not found." }, 404, cors);
    headers.set("Content-Length", String(head.size));
  }

  if (request.method === "HEAD") return new Response(null, { status, headers });
  return new Response(object.body, { status, headers });
}

async function authenticatedUid(env, idToken) {
  // Firebase Auth's accounts:lookup endpoint validates the ID token and
  // returns the UID. This endpoint is public and requires no service secret.
  const apiKey = env.FIREBASE_WEB_API_KEY;
  if (!apiKey) throw new Error("FIREBASE_WEB_API_KEY is not configured");
  const response = await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${encodeURIComponent(apiKey)}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ idToken }),
  });
  if (!response.ok) return null;
  const data = await response.json();
  return data.users?.[0]?.localId || null;
}

async function firestoreGet(env, documentPath, idToken) {
  const project = encodeURIComponent(env.FIREBASE_PROJECT_ID);
  const path = documentPath.split("/").map(encodeURIComponent).join("/");
  const response = await fetch(
    `https://firestore.googleapis.com/v1/projects/${project}/databases/(default)/documents/${path}`,
    { headers: { Authorization: `Bearer ${idToken}` } },
  );
  if (response.status === 404 || response.status === 403) return null;
  if (!response.ok) throw new Error(`Firestore read failed: ${response.status}`);
  return response.json();
}

async function findActiveSubscription(env, uid, idToken) {
  const project = encodeURIComponent(env.FIREBASE_PROJECT_ID);
  const endpoint = `https://firestore.googleapis.com/v1/projects/${project}/databases/(default)/documents:runQuery`;
  const response = await fetch(endpoint, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${idToken}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: "subscriptions" }],
        where: {
          fieldFilter: {
            field: { fieldPath: "userId" },
            op: "EQUAL",
            value: { stringValue: uid },
          },
        },
        limit: 5,
      },
    }),
  });
  if (!response.ok) {
    if (response.status === 403) return false;
    throw new Error(`Subscription check failed: ${response.status}`);
  }
  const rows = await response.json();
  const now = Date.now();
  const expiries = rows.map((row) => {
    const fields = row.document?.fields;
    if (!fields || fields.status?.stringValue !== "active") return null;
    const expiry = fields.expiryDate?.timestampValue;
    const expiryMs = expiry ? Date.parse(expiry) : NaN;
    return Number.isFinite(expiryMs) && expiryMs > now ? expiryMs : null;
  }).filter((value) => value !== null);
  return expiries.length ? Math.max(...expiries) : null;
}

function bearerToken(request) {
  const value = request.headers.get("Authorization") || "";
  const match = value.match(/^Bearer\s+(.+)$/i);
  return match?.[1] || null;
}

function isAllowedObjectKey(key) {
  return typeof key === "string" && key.length <= 512 &&
    !key.startsWith("/") && !key.includes("..") &&
    !key.includes("\\") && VIDEO_PREFIXES.some((prefix) => key.startsWith(prefix));
}

function parseRange(header, size) {
  const match = header.match(/^bytes=(\d*)-(\d*)$/);
  if (!match || (!match[1] && !match[2]) || size <= 0) return null;
  let start;
  let end;
  if (!match[1]) {
    const suffixLength = Number(match[2]);
    if (!Number.isSafeInteger(suffixLength) || suffixLength <= 0) return null;
    start = Math.max(0, size - suffixLength);
    end = size - 1;
  } else {
    start = Number(match[1]);
    end = match[2] ? Number(match[2]) : size - 1;
  }
  if (!Number.isSafeInteger(start) || !Number.isSafeInteger(end) ||
      start < 0 || start >= size || end < start) return null;
  end = Math.min(end, size - 1);
  return { start, end, length: end - start + 1 };
}

async function sign(value, secret) {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(value));
  return bytesToBase64Url(new Uint8Array(signature));
}

function constantTimeEqual(a, b) {
  if (typeof a !== "string" || typeof b !== "string" || a.length !== b.length) return false;
  let difference = 0;
  for (let i = 0; i < a.length; i++) difference |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return difference === 0;
}

function base64UrlEncode(value) {
  return bytesToBase64Url(new TextEncoder().encode(value));
}

function bytesToBase64Url(bytes) {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function base64UrlDecode(value) {
  const normal = value.replace(/-/g, "+").replace(/_/g, "/");
  const padded = normal + "=".repeat((4 - normal.length % 4) % 4);
  const binary = atob(padded);
  const bytes = Uint8Array.from(binary, (char) => char.charCodeAt(0));
  return new TextDecoder().decode(bytes);
}

function corsHeaders(request, env) {
  const headers = new Headers({
    "Access-Control-Allow-Methods": "GET, HEAD, POST, PUT, OPTIONS",
    "Access-Control-Allow-Headers": "Authorization, Content-Type, Range",
    "Access-Control-Expose-Headers": "Accept-Ranges, Content-Length, Content-Range, Content-Type, ETag",
    "Vary": "Origin",
  });
  const origin = request.headers.get("Origin");
  const allowed = (env.ALLOWED_ORIGINS || "")
    .split(",").map((value) => value.trim()).filter(Boolean);
  // Local development servers often bind to 0.0.0.0 but browsers use
  // localhost, 127.0.0.1, or 0.0.0.0 with different ephemeral ports.
  // CORS is not the access-control boundary: Firebase ID tokens and signed
  // playback URLs still protect every private resource.
  if (origin && (allowed.includes(origin) || isLocalDevelopmentOrigin(origin))) {
    headers.set("Access-Control-Allow-Origin", origin);
  }
  return headers;
}

function json(data, status, cors, extraHeaders = {}) {
  const headers = new Headers(cors);
  headers.set("Content-Type", "application/json; charset=utf-8");
  headers.set("Cache-Control", "no-store");
  for (const [key, value] of Object.entries(extraHeaders)) headers.set(key, value);
  return new Response(JSON.stringify(data), { status, headers });
}

function isLocalDevelopmentOrigin(origin) {
  try {
    const url = new URL(origin);
    return url.protocol === "http:" &&
      ["localhost", "127.0.0.1", "0.0.0.0", "[::1]"].includes(url.hostname);
  } catch (_) {
    return false;
  }
}
