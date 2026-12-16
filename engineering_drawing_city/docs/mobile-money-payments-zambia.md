# Engineering Drawing City — Zambia mobile-money payments

## Subscription

K50 provides 30 days of premium access.

## Student experience

1. Student opens the subscription section.
2. Student selects **AIRTEL** or **MTN**.
3. EDC uses the student's saved profile phone number. If no number is saved, the student is asked to add one in Profile Settings.
4. Once merchant API access is approved and enabled, the provider sends its own payment prompt to that phone.
5. The student approves privately using the provider's PIN flow. EDC never requests or stores a PIN or OTP.
6. EDC waits for a verified provider transaction result. Only confirmed K50 ZMW payment activates the subscription.

The app must not display the merchant's wallet details or ask students to enter a recipient number.

## Merchant configuration

Merchant wallet phone numbers are not a substitute for merchant API credentials. The backend will have secure placeholders for the approved MTN Collection and Airtel Money API credentials. These are added as Cloudflare Worker secrets after merchant onboarding.

No real merchant numbers or credentials are included in source control.

## Development and release safety

- Firebase Authentication and Firestore remain on the Firebase Spark plan.
- The payment backend uses Cloudflare Workers and D1.
- Payment initiation is disabled by default with `PAYMENTS_ENABLED=false`.
- Production collection must not be enabled until both providers' Zambia merchant APIs have been validated in sandbox and the full payment lifecycle has passed security and failure-recovery tests.
- Do not deploy a live payment backend or collect money from the current draft.
