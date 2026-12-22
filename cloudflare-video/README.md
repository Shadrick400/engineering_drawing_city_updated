# EDC private video delivery (Cloudflare R2)

This Worker serves EDC MP4 lessons from a **private** R2 bucket. It checks Firebase
Authentication and the existing Firestore subscription records before issuing a
short-lived playback URL. The stream endpoint supports HTTP byte ranges for seeking.

## Required Cloudflare configuration

Worker: `edc-video-delivery`

R2 binding (Production and Preview if used):
- Variable name: `EDC_VIDEOS`
- Bucket: `edc-videos`

Variables:
- `FIREBASE_PROJECT_ID` = `engineering-drawing-city-5dd6f`
- `FIREBASE_WEB_API_KEY` = the Firebase **Web API key** from the existing FlutterFire web config. This is a Firebase client API key, not a service-account credential.
- `ALLOWED_ORIGINS` = comma-separated exact origins for the EDC web app. For local testing include `http://localhost:5000,http://127.0.0.1:5000,http://localhost:8080`. Add the final production origin when known.

Secret:
- `PLAYBACK_SIGNING_SECRET` = a randomly generated secret of at least 32 characters. Generate locally with `openssl rand -hex 32` and add it using the Cloudflare Worker Secrets UI. Never commit it or paste it into chat.

Do not enable public bucket access, R2.dev, or a public custom domain for this bucket.

## Firestore video document fields

The existing `videos/{videoId}` document needs:
- `isPublished`: boolean
- `r2ObjectKey`: string, e.g. `autocad/introduction-to-autocad.mp4`

The Worker reads the current `users/{uid}`, `subscriptions`, and `videos/{videoId}`
documents using the learner's Firebase ID token. Firestore Security Rules must remain
deployed and must permit users to read their own profile, their own subscription query,
and published video documents only when their subscription is active (or when they are
an administrator). No service-account key or Firestore Admin credential is used.

## API

### Admin library inventory

The authenticated admin dashboard calls:

```http
GET /admin/objects?prefix=engineering-drawing/
Authorization: Bearer <Firebase ID token>
```

Use `autocad/` for AutoCAD. The Worker verifies the Firebase session, reads the
caller's Firestore profile, and permits only non-suspended users whose profile
role is `admin`. It lists MP4 object keys from the private R2 bucket, paginating
with the returned cursor. The Flutter admin dashboard uses these keys to create
missing Firestore lesson records. Titles are generated from the MP4 filenames;
the folder determines the student section. No public R2 URL is returned.

Upload files manually into one of these folders:

- `engineering-drawing/<lesson-name>.mp4`
- `autocad/<lesson-name>.mp4`

Then use **Sync from Cloudflare** in the corresponding admin section. Do not
upload files to a public bucket or expose R2.dev URLs.

### Playback

1. The app requests a playback URL:

```http
POST /playback/{firestoreVideoId}
Authorization: Bearer <Firebase ID token>
```

Response includes a short-lived `playbackUrl` (60 minutes) and expiry timestamp.
The app passes this URL to its native video widget. It should request a fresh URL
when the old one expires or when reopening a lesson.

2. The media player requests:

```http
GET /stream/{firestoreVideoId}?token=<signed-token>
Range: bytes=0-
```

The Worker returns MP4 bytes and supports `206 Partial Content`, `Content-Range`,
`Accept-Ranges`, suffix ranges and `416 Range Not Satisfiable`.

The signed URL is a bearer credential until it expires. Do not log it, expose a
copy-link button, persist it in Firestore, or include it in analytics. A learner
could still share a live URL until expiry; this design prevents permanent public
links, not all screen recording or temporary sharing.

## Test the Worker

- `GET /health` should return `{"service":"edc-video-delivery","status":"ok"}`.
- Unauthenticated `POST /playback/{id}` should return 401.
- An authenticated account without an active subscription should return 403.
- An active subscriber should receive a signed URL only for a published video with
  a valid `r2ObjectKey`.
- `GET /stream/{id}?token=...` should return 200.
- `Range: bytes=0-1023` should return 206 and `Content-Range: bytes 0-1023/<size>`.
- Expired, malformed, tampered, or wrong-video tokens should return 401.

## Current migration status

The app now uses R2 object keys as its only supported video source. The admin
dashboard no longer asks for YouTube links or manual video metadata entry; it
synchronizes MP4 objects from the two approved R2 folders into Firestore lesson
records. Existing Firestore records that contain only YouTube IDs will not appear
in the student library until their matching MP4 files are uploaded to R2 and
synchronized.

The Worker and Flutter changes still require deployment/configuration and
end-to-end validation before R2 sync or playback will work in the live app.
