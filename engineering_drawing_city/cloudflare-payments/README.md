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
- Webhooks are not used as standalone proof of payment. The published documentation does not currently provide a sufficiently specified cryptographic signature-verification contract for this integration; status is re-queried from the gateway instead.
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

## Cloudflare setup (later)

1. Create the D1 database: `npx wrangler d1 create engineering-drawing-city-payments`.
2. Put the returned database ID into `wrangler.toml`.
3. Apply migrations to the intended environment.
4. Add only the approved gateway credentials with `npx wrangler secret put SECRET_NAME`.
5. Configure the real EDC web origin.
6. Keep `PAYMENTS_ENABLED=false` until sandbox and security checks pass.

## Local checks

Run `npm test` from this directory. Unit tests cover gateway selection, network mapping, transaction matching, status handling and the existing Worker safety checks. These tests do not replace real sandbox or merchant certification.

## Release checklist

- Confirm EDC merchant onboarding, API access, settlement arrangements, fee schedule and production base URL directly with Lipila/Lenco.
- Test successful, declined, expired, delayed, duplicate and ambiguous requests for Airtel and MTN.
- Confirm gateway status responses include the expected reference, amount, currency, payer and network for every successful transaction.
- Add signed webhook support only after the provider supplies a verifiable signature specification; continue server-side status verification.
- Add production rate limiting and monitoring.
- Confirm reconciliation for provider debit success followed by Firestore/D1 failure.
- Review Firestore rules and least-privilege service account permissions.
- Run Worker tests, Flutter analysis/tests and the web release build.
- Do not deploy or enable live collections without explicit approval.
