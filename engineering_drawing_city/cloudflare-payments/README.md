# Engineering Drawing City — mobile-money payment backend

This is a **development foundation**, not a live collection service. Payments are deliberately disabled by default.

## Intended checkout

- K50 buys 30 days of access.
- The student taps **AIRTEL** or **MTN**.
- The app uses the mobile number saved in the student's profile. It does not display or ask for a recipient/merchant wallet number.
- The provider's own payment prompt handles the student's PIN. EDC must never collect PINs or OTPs.
- The subscription is activated only after a trusted provider confirmation is verified.

## Important: merchant details are not recipient phone numbers

For an API-based wallet prompt, the backend needs approved merchant collection credentials issued by the provider. It does not use a personal wallet number as a hidden destination. We will leave credential placeholders below until EDC is registered and approved.

### MTN credentials and environment

- `MTN_COLLECTION_SUBSCRIPTION_KEY`
- `MTN_COLLECTION_API_USER`
- `MTN_COLLECTION_API_KEY`
- `MTN_API_BASE` (exact sandbox or production host issued/confirmed by MTN)
- `MTN_TARGET_ENVIRONMENT` (for example `sandbox` during tests or `mtnzambia` for approved Zambia production)

### Airtel credentials and environment

- `AIRTEL_CLIENT_ID`
- `AIRTEL_CLIENT_SECRET`
- `AIRTEL_API_BASE` (exact Zambia test or production host confirmed in Airtel's developer portal)

### Firebase backend secrets

- `FIREBASE_WEB_API_KEY`
- `FIREBASE_SERVICE_ACCOUNT_JSON` (dedicated least-privilege service account; never a project-owner key)

The Firebase project ID and browser origin allow-list are non-secret configuration. Provider API base URLs and environment names are configuration values but are intentionally left as placeholders until confirmed in the provider's own portal. Real credentials must be stored as Cloudflare Worker secrets, never in Flutter, Git, or a committed file.

## Admin subscriptions and complimentary access

The administrator console separates provider-verified paid transactions from students
without an active paid subscription. A payment is counted as paid only when the trusted
backend records an approved transaction, a successful provider status, the configured
K50 ZMW amount, and an AIRTEL or MTN provider.

Administrators can grant a student one complimentary 30-day access period from the
Unpaid page. This writes a subscription with `source=admin_free` and `amount=0`;
it does not create a payment record or count the student as paid. A student with
unexpired access cannot be granted another complimentary period until that access
expires. Complimentary access does not enable or require the mobile-money Worker.

## Safe defaults

- `PAYMENTS_ENABLED=false` in `wrangler.toml` and `.dev.vars.example`.
- The Worker rejects payment initiation while disabled.
- The Worker rejects browser origins not explicitly listed in `ALLOWED_ORIGINS`.
- No merchant phone numbers, API keys, or private keys are committed.
- Do not switch `PAYMENTS_ENABLED` to true until the Airtel/MTN Zambia API contracts, merchant credentials, sandbox responses, callback/status verification, and security review are complete.

## Cloudflare setup (later)

1. Create a Cloudflare account.
2. From this directory, create the D1 database: `npx wrangler d1 create engineering-drawing-city-payments`.
3. Put the returned database ID into `wrangler.toml`.
4. Apply migrations to the intended environment.
5. Add the secrets above with `npx wrangler secret put SECRET_NAME`.
6. Set the correct `ALLOWED_ORIGINS` for the deployed EDC website.
7. Keep `PAYMENTS_ENABLED=false` until merchant onboarding and end-to-end sandbox tests pass.

## Local checks

Run `npm test` from this directory. The initial tests cover phone normalization, provider status normalization, HTTP method handling, CORS preflight, and authentication boundaries. They do not prove that provider sandbox or production collections work.

## Release checklist

- Confirm provider-specific Zambia API endpoints, request fields, status fields, and amount/currency fields against the merchant documentation issued to EDC. MTN's public sandbox currently uses `X-Target-Environment: sandbox` and EUR, while Zambia production uses the `mtnzambia` environment and ZMW; do not treat a sandbox EUR test as a K50 ZMW payment.
- Airtel's official portal requires application registration, testing, compliance and approval before production access.
- Test successful, rejected, expired, delayed, duplicate, and ambiguous payments for both providers.
- Add provider callback signature verification and rate limiting.
- Confirm the Worker reconciles a successful provider debit if a Firestore write fails.
- Review Firestore rules so clients cannot create or approve payment records or subscriptions.
- Run Flutter analysis/tests and Worker tests.
- Never grant access based on an SMS screenshot, an initiation HTTP response, or a user-entered transaction reference.
