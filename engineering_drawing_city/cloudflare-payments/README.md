# Engineering Drawing City — mobile-money payment backend

This is a **development integration**, not a live collection service. Payments remain disabled by default.

## Checkout

- K50 buys 30 days of access.
- Students choose **AIRTEL** or **MTN**.
- EDC uses the mobile number saved in the student's profile.
- The gateway sends the payment prompt to the student's phone. EDC never asks for or stores a PIN or OTP.
- The app-facing API remains `/payments/initiate` and `/payments/status`; the gateway is selected server-side.
- Only a verified K50 ZMW transaction for the expected network, payer and unique reference can activate a subscription.

## Gateway adapters

### Lipila / Limopay (first integration)

The adapter uses the current Limopay API contract:

- Base URL is configured with `LIPILA_API_BASE` (sandbox: `https://sandbox.lipila.tech/api/v1`; production URL must be confirmed in EDC's merchant dashboard).
- `LIPILA_WALLET_ID` identifies EDC's collection wallet.
- `LIPILA_WEB_API_KEY` is used for browser-originated requests and `LIPILA_ANDROID_API_KEY` for native Android requests. The Worker sends the selected key as `X-API-KEY`; neither key is sent to Flutter.
- Collection: `POST /payments/mobile-money/{wallet_id}/`.
- Status verification: `GET /payments/{reference}/`.
- Zambia network values: `AIRTEL_OAPI_ZMB` and `MTN_MOMO_ZMB`.
- Webhook events: `deposit.completed` and `deposit.failed` are received at `/webhooks/lipila`. The callback is only a notification; EDC immediately fetches the transaction status from Lipila and verifies the original reference, exact K50 ZMW amount, network and payer before granting access.
- A Cloudflare Cron Trigger runs reconciliation every five minutes as a fallback if a webhook is delayed or missed. It also retries Firestore synchronization for terminal D1 records that have not yet been marked synchronized.

Limopay's published sandbox documentation says sandbox mobile-money prompts are not sent to real phones; test outcomes are simulated using its published test accounts. Complete a real-device flow with the provider after EDC receives the appropriate merchant access.

### Lenco (alternative adapter)

The Lenco adapter uses:

- `LENCO_API_BASE` (the API base issued/confirmed for EDC; current documented API base: `https://api.lenco.co/access/v2`).
- `LENCO_API_TOKEN`, sent as a Bearer token by the Worker.
- Collection: `POST /collections/mobile-money`.
- Status verification: `GET /collections/status/{reference}`.
- Operator values: `airtel` and `mtn`, country `zm`.

Set `PAYMENT_GATEWAY=lipila` or `PAYMENT_GATEWAY=lenco` in the Worker environment. Existing EDC checkout choices and subscription rules do not change when switching gateways. Each payment stores the gateway name in D1 so pending requests continue to be checked with the gateway that created them.

## Verification and security

- Payment initiation responses are never treated as proof of payment.
- EDC queries the selected gateway server-to-server using its secret API credential.
- Before activation, EDC checks successful/completed status, exact K50 amount, ZMW currency, expected provider, saved payer number, and the original unique reference.
- The status endpoint is authenticated with Firebase Authentication and scoped to the requesting user's payment.
- The provider API key/token and wallet identifier are never sent to Flutter.
- Webhooks are not used as standalone proof of payment. The current Limopay sandbox documentation describes event delivery and retries but does not specify a cryptographic signature-verification contract. EDC therefore treats the callback as a trigger only and re-queries Lipila's authenticated status endpoint before making any subscription change.
- Scheduled reconciliation runs every five minutes, checks up to 50 oldest pending/unsynchronized records per run, rotates attempts to avoid starvation, and retries Firestore writes idempotently.
- The payer's full mobile number is stored only in the private D1 payment database for matching the original payment, not copied into the Firestore admin payment record. The admin record continues to show only the last four digits.
- D1 stores a single in-flight payment lock per user and the gateway name. Apply all migrations, including `0004_client_platform.sql`, before running the Worker.
- Keep Firestore rules closed to client-created/approved payment records and subscriptions.
- Reconcile a successful debit if a Firestore write fails before enabling live collections.

## Configuration

### Worker variables

- `PAYMENTS_ENABLED=false` — must remain false until merchant onboarding, sandbox tests, security review and explicit launch approval.
- `PAYMENT_GATEWAY=lipila`
- `LIPILA_API_BASE=https://sandbox.lipila.tech/api/v1`
- `LENCO_API_BASE=https://api.lenco.co/access/v2`
- `ALLOWED_ORIGINS`
- `FIREBASE_PROJECT_ID`

### Cloudflare secrets

- `LIPILA_WEB_API_KEY`
- `LIPILA_ANDROID_API_KEY`
- `LIPILA_WALLET_ID` (merchant wallet identifier; do not confuse this with a student's payer number)
- `LENCO_API_TOKEN`
- `FIREBASE_WEB_API_KEY`
- `FIREBASE_SERVICE_ACCOUNT_JSON` (dedicated least-privilege service account)

For Lipila, configure both platform-specific API keys for the same wallet. The Worker selects the web key when a browser `Origin` is present and the Android key when it is absent; this is credential routing, not a security boundary. Firebase Authentication remains required. Only configure credentials for the gateway being tested. Never commit real credentials, paste them into Flutter, or put them in a public repository. Use Cloudflare Worker secrets.

## Subscription and admin behavior

- Provider-verified K50 payment creates one paid subscription for one calendar month, with month-end clamping.
- An active subscription blocks another payment until it expires.
- The admin console's complimentary 30-day grant uses `source=admin_free` and `amount=0`; it is not a paid transaction and does not require the gateway.

## Webhook setup in Lipila

After the Worker is deployed, configure the webhook on the Lipila API key used for EDC collections:

- Webhook URL: `https://engineering-drawing-city-payments.siameshadrick2468.workers.dev/webhooks/lipila`
- Subscribe to: `deposit.completed` and `deposit.failed`.
- Keep both platform API keys associated with the same EDC collection wallet.
- The Worker does not trust webhook status fields; it looks up the original reference with Lipila and validates the authoritative transaction response.

The scheduled five-minute reconciliation remains active even if the webhook is not configured or a delivery is missed.

## Cloudflare setup (later)

1. Create the D1 database: `npx wrangler d1 create engineering-drawing-city-payments`.
2. Put the returned database ID into `wrangler.toml`.
3. Apply migrations to the intended environment, including `0005_reconciliation.sql`.
4. Add only the approved gateway credentials with `npx wrangler secret put SECRET_NAME`.
5. Configure the real EDC web origin.
6. Keep `PAYMENTS_ENABLED=false` until sandbox and security checks pass.

## Local checks

Run `npm test` from this directory. Unit tests cover gateway selection, network mapping, transaction matching, webhook handling, scheduled reconciliation and the existing Worker safety checks. These tests do not replace real sandbox or merchant certification.

## Release checklist

- Confirm EDC merchant onboarding, API access, settlement arrangements, fee schedule and production base URL directly with Lipila/Lenco.
- Test successful, declined, expired, delayed, duplicate and ambiguous requests for Airtel and MTN.
- Confirm gateway status responses include the expected reference, amount, currency, payer and network for every successful transaction.
- Confirm the EDC webhook URL and selected event types in the Lipila dashboard; obtain and implement signature verification if Lipila publishes a verifiable signing specification.
- Add production rate limiting and monitoring.
- Confirm reconciliation for provider debit success followed by Firestore/D1 failure.
- Review Firestore rules and least-privilege service account permissions.
- Run Worker tests, Flutter analysis/tests and the web release build.
- Do not deploy or enable live collections without explicit approval.
