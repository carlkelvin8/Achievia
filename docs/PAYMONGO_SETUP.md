# PayMongo payments - setup and test plan

The versioned payment and free-trial migrations, Edge Functions, and test-mode
secrets are deployed to the Supabase production project. The PayMongo test
webhook is registered and enabled. A completed test payment and webhook delivery
are still required to verify the end-to-end flow.

## What was built

| Piece | File |
|---|---|
| Database (prices, orders, ledger, grants, entitlements, RPCs) | `supabase/migrations/20261129000000_paymongo_payments.sql` |
| One-time 7-day trial | `supabase/migrations/20261129100000_free_trial.sql` |
| Rollback (keeps payment data) | `supabase/reconciliation/rollback_paymongo_payments_20261014.sql` |
| Create checkout (Edge Function) | `supabase/functions/create-checkout/index.ts` |
| Webhook (Edge Function) | `supabase/functions/paymongo-webhook/index.ts` |
| Shared logic: signature, parsing, handlers | `supabase/functions/_shared/paymongo.ts`, `_shared/config.ts` |
| App: plans, checkout, "Payment processing" status | `lib/presentation/screens/billing/*`, `lib/presentation/provider/billing/*`, `lib/data/data_source/billing/*` |
| Local tests | `supabase/functions/tests/paymongo.test.ts`, `scripts/test_paymongo_payments.py`, `test/**/billing*` |

## Rules the implementation enforces

* Prices are integer centavos in `billing_plans` (₱299 = 29900, ₱599 = 59900,
  ₱999 = 99900, ₱1,699 = 169900). The app sends only a plan code; the Edge
  Function reads the amount from the database.
* One-time payment, time-limited access. No recurring billing anywhere.
* Only `fulfill_payment()` grants access, and only the signature-verified
  webhook calls it. The success redirect (`achievia://callback?payment=...`)
  just opens a status screen that reads the order from the backend.
* `fulfill_payment()` matches the stored order: mode, reference number, amount,
  currency and `paid` status. Any mismatch is recorded and grants nothing.
* Idempotent per webhook event id and per order (`subscription_grants` has the
  order id as its primary key); a second payment id cannot reuse an order.
* Renewing while active extends from the current expiry.
* Mother Notes is a separate row in `user_entitlements` with no expiry, so
  subscription expiry never touches it. It is seeded **inactive and without a
  price**; `create_payment_order` refuses it until you set one.
* Secrets (secret key, webhook secret) exist only as Edge Function secrets.
  Test and live have separate variables and `PAYMONGO_MODE` is explicit.

## Configuration (Edge Function secrets)

```
supabase secrets set \
  PAYMONGO_MODE=test \
  PAYMONGO_SECRET_KEY_TEST=sk_test_... \
  PAYMONGO_WEBHOOK_SECRET_TEST=whsk_... \
  PAYMONGO_PAYMENT_METHOD_TYPES=gcash,paymaya,card
```

`PAYMONGO_PAYMENT_METHOD_TYPES` must list only methods enabled on the merchant
account (Dashboard > Settings > Payment Methods); checkout refuses to start
without it. For live use `PAYMONGO_MODE=live` with the `_LIVE` variables on a
separate deployment/secret set. A `sk_live_` key in test mode (or the reverse)
is a configuration error and the functions refuse to run.

Optional: `PAYMENT_SUCCESS_URL`, `PAYMENT_CANCEL_URL` (default
`achievia://callback?payment=success|cancelled`; `&order=<id>` is appended),
`PAYMONGO_WEBHOOK_TOLERANCE_SECONDS` (default 86400, `0` disables).

## Deploy order

1. Apply the pending migrations to staging, including
   `20261129000000_paymongo_payments.sql`, and verify the billing RPCs before
   applying the migration to production.
2. `supabase functions deploy create-checkout`
3. `supabase functions deploy paymongo-webhook --no-verify-jwt`
   (PayMongo does not send a Supabase JWT.)
4. In PayMongo (test mode) register
   `https://<project>.supabase.co/functions/v1/paymongo-webhook`, subscribe to
   `checkout_session.payment.paid` and `payment.failed`, and copy the signing
   secret into `PAYMONGO_WEBHOOK_SECRET_TEST`.
5. Ship the app build that contains the Subscription screen.

## PayMongo API behavior

* Checkout Session: `POST /v2/checkout_sessions`, Basic auth (secret key as
  username, empty password); `line_items`, `payment_method_types`,
  `success_url`, `cancel_url`, `reference_number`, `metadata`; response
  `data.id`, `data.attributes.checkout_url`.
* Webhook signature: header `Paymongo-Signature: t=...,te=...,li=...`; HMAC
  SHA-256 over `<t>.<raw body>` with the webhook secret; compare `te` for test
  and `li` for live events. Event `checkout_session.payment.paid` for a paid
  session; `payment.failed` for a failed attempt. 2xx within 30 s; retried up
  to 12 times with exponential backoff.
* Amounts use the smallest currency unit: PHP 1.00 is sent as `100`, so stored
  integer centavos and outgoing checkout amounts use the same unit.
* The paid Checkout Session webhook contains the full session and payment
  details. At most one payment in `payments` is paid.

## Live contract checks - confirm in test mode

1. **First live contract test.** In PayMongo test mode, confirm the displayed
   total is PHP 299.00 and compare the received payload to the handler. The API
   docs specify the unit and payload shape, but a real test checkout validates
   the configured account and enabled channels end to end.
2. **Exact `checkout_session.payment.paid` payload.** The handler reads the
   session `id`, `attributes.reference_number`, and
   `attributes.payments[].attributes.{amount,currency,status,source.type}`.
   Fire one test event and compare; adjust `extractPaidCheckout` if the shape
   differs. If it cannot be read, the event is rejected and nothing is granted
   (fail closed).
3. **Checkout expiry / cancel events.** No documented webhook for an expired
   or cancelled checkout. Orders expire locally 24 h after creation and the
   app reports them as expired; a payment that still arrives later and is
   verified is granted and flagged `paid_after_expiry` (money was received).
4. **`payment.failed` payload.** It is mapped to an order on a best-effort
   basis (`metadata.order_id`, `external_reference_number`,
   `reference_number`); if no order can be matched it is only logged. It never
   changes access either way.
5. **Custom-scheme return URL.** `success_url`/`cancel_url` use
   `achievia://callback?...`. If PayMongo refuses a non-https URL, host a small
   https page that redirects to the app and set `PAYMENT_SUCCESS_URL` /
   `PAYMENT_CANCEL_URL`. The status screen works without any redirect: it
   follows the order id returned by `create-checkout`.

## Test-mode checklist (needs a PayMongo test account - not run here)

1. Subscription purchase: 1 month, then 3 months while active; check expiry.
2. Mother Notes: set a price, buy, confirm `get_my_access().mother_notes_owned`;
   let a subscription expire and confirm it stays owned.
3. Failed payment: use a PayMongo failing test card/outcome; status screen
   shows "did not go through", no access.
4. Delayed webhook: pause the endpoint (or return 500 once); app shows
   "Payment processing" until PayMongo's retry lands.
5. Duplicate delivery: dashboard "Resend" of the same event; expiry must not
   move again.
6. Abandon/expire: start a checkout, close it; no access, order reads expired
   after 24 h.

## Not covered (out of scope or needs a decision)

* **App-store billing programs.** Android in-app purchases use PayMongo in the
  current Flutter flow. Google Play generally requires Play Billing for digital
  subscriptions unless the app is eligible and enrolled in an applicable
  alternative billing program. Resolve the distribution path before a Play
  release. iOS store billing also needs its own in-app-purchase integration;
  PayMongo's hosted checkout is not an Apple IAP implementation.

* **Enforcing Mother Notes content access.** The entitlement exists and the app
  can read it (`accessStatusProvider`), but existing `modules` RLS still lets
  any signed-in user read them. Gating files by entitlement needs a product
  decision (which modules are "Mother Notes", free vs paid) and a storage /
  RLS change.
* **Subscription gating of other features.** Same: the entitlement is exposed,
  features are not yet gated by it.
* **Refunds / disputes.** No `refund.succeeded` or dispute handling; access is
  not revoked automatically.
* **Mother Notes price.** Not set (inactive). See the end of the migration.
