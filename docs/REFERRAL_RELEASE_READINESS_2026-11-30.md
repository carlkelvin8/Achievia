# Affiliate and cashback release readiness — 30 November 2026

## Release decision

The fixed 5% referral commission and 5% buyer cashback passed isolated staging
verification. Production release remains conditional on hosted Supabase staging
and real PayMongo sandbox delivery checks. No hosted database was accessed and no
real payment or merchant API transaction was initiated.

The staging environment was a disposable PostgreSQL 16 Docker container with
`--network none`, synthetic accounts, the existing billing catalogue and payment,
trial, revocation, affiliate and reward-fix migrations. The approved forward
migration `20261130020000_fixed_referral_rewards.sql` was applied there. This is
database staging with an auth fixture, not a complete hosted Supabase stack.

Evidence: `docs/release-evidence/referral-staging.json` includes the migration
SHA-256, synthetic transaction records, wallet snapshots, admin reconciliation,
signed-event outcomes, refunds and rollback results. Snapshot UI tests read those
actual staging results, rather than inventing independent expected balances.

## Verified lifecycle and amounts

Each new buyer applied the existing affiliate code through authenticated
`apply_referral_code`; orders were created from the actual four catalogue plans
through `create_payment_order` and `attach_checkout_session`. Before settlement,
buyers had no subscription access. Events signed with an ephemeral synthetic HMAC
secret passed through the production `PaymongoPaymentProvider` signature verifier
and `processNormalizedPaymentEvent` dispatcher. A local adapter called the database
as `service_role`, with the same fulfilment arguments as the Edge Function.

| Plan | Amount PHP | Commission PHP | Cashback PHP | Remainder PHP |
| --- | ---: | ---: | ---: | ---: |
| sub_1m | 299.00 | 14.95 | 14.95 | 269.10 |
| sub_3m | 599.00 | 29.95 | 29.95 | 539.10 |
| sub_6m | 999.00 | 49.95 | 49.95 | 899.10 |
| sub_12m | 1699.00 | 84.95 | 84.95 | 1529.10 |

All four credited separate commissions and buyer cashback entries and activated
subscription access. The new affiliate commission total was **PHP 179.80**. With
a preserved historical commission of PHP 59.90, the affiliate dashboard and admin
wallet total were **PHP 239.70**. Total cashback including the historical PHP 29.95
was **PHP 209.75**. The first buyer's wallet and history showed PHP 14.95 while no
campaign was active. These are pre-refund snapshots.

A signed full refund of the PHP 299 purchase reversed both PHP 14.95 rewards and
removed that buyer's subscription access. The affiliate balance became PHP 224.75;
other buyers' access and their rewards remained intact.

Historical commissions, cashback, wallets, ledger records, campaigns, referral codes
and subscription grants were identical before and immediately after migration.
Rollback and reapplication also preserved all post-cutover financial records.

## UI verification

The existing affiliate dashboard, cashback dashboard, wallet ledger and admin
reconciliation screens passed four widget tests backed by exported staging data.
The tests verify code display, accumulated balances, all four commission amounts,
buyer cashback history, transaction credits and administrative totals.

One existing admin reconciliation Row overflowed on a 430-pixel screen. Its label
and amount now use flex constraints so they can wrap. The existing row style,
typography and visual structure are retained. No other UI components were changed
for staging verification. This was widget verification; a mobile app connected to
hosted staging over HTTP has not been exercised.

### Android emulator follow-up

The screens were subsequently run on the connected Android 16/API 36 x86_64
emulator using `integration_test/referral_staging_device_test.dart` and the real
`AppTheme.lightTheme`. The test uses an embedded copy of the exported synthetic
staging snapshot through the shared test repository. It checks wallet/dashboard
balances, scrolls to the 12-month commission, tests back navigation through
GoRouter, switches ledger filters and verifies admin totals. The final run passed
without layout exceptions. Six device screenshots were captured and inspected:

- `screenshots/emulator/referral-staging/01-affiliate-wallet.png`
- `screenshots/emulator/referral-staging/02-affiliate-dashboard.png`
- `screenshots/emulator/referral-staging/03-commission-history.png`
- `screenshots/emulator/referral-staging/04-buyer-cashback.png`
- `screenshots/emulator/referral-staging/05-affiliate-ledger.png`
- `screenshots/emulator/referral-staging/06-admin-reconciliation.png`

Reproduce with:
`flutter drive --no-pub --driver=test_driver/referral_screenshots.dart --target=integration_test/referral_staging_device_test.dart -d emulator-5554`.
The Android build reports an existing NDK 27 versus integration_test NDK 28.2
warning but builds and runs successfully. This emulator run verifies the device
UI against staging output; it does not remove the hosted PayMongo/Supabase
transport blockers listed below.

## Final scoped security review

No new critical/high finding was observed within the tested financial boundaries.
This is a scoped code and adversarial fixture review, not a certification of the
whole application or deployed environment. The security skill had no Deno-specific
reference; webhook review used the implementation, production tests and general
backend security principles. Database review used Postgres privilege/RLS guidance.

| Boundary | Verified result |
| --- | --- |
| Signature verification | Forged, unsigned and stale HMAC events rejected before database processing; mode mismatch ignored without balance changes. Verifier uses bounded timestamp tolerance and timing-safe digest comparison (`paymongo.ts:63,76`; provider `payment_provider.ts:142,156`). |
| Settlement privilege | Anonymous and authenticated callers denied `fulfill_payment` and private reward processing. Service role is retained only in the backend. Existing function ACLs survive replacement. |
| Wallet integrity | Direct client writes denied, admin mutation RPCs reject ordinary users, and cross-user commission reads filtered by RLS. Ledger/audit immutability retained. |
| Duplication | Same event ID, new event ID for the same order, and simultaneous duplicate deliveries credit once. Existing unique payment/order constraints remain. |
| Concurrency | Independent buyer payments accumulate in the same affiliate wallet; simultaneous same-buyer payments produce one initial referral reward when renewals are off. Subscription grants remain correct. |
| Eligibility/fraud | Signup alone, invalid/self referrals, suspended affiliates, unsuccessful payments and amount mismatches cannot earn usable referral rewards. Repeated-refund history keeps rewards pending without a release date. |
| Overrides/campaigns | Both percentage and fixed overrides cannot change eligible subscription referral rates. Referral cashback works without campaigns, and overlapping campaigns cannot double-credit the order. Unrelated campaign rewards still work. |
| Atomicity | A controlled cashback failure rolls back the order's paid state, commission and subscription grant; retry succeeds after removing the fault. |
| Refunds | Signed full refund reverses rewards/access. Existing holding periods, liability recovery and withdrawal policies are retained and covered by relevant regressions. |
| Precision | Backend bigint centavos, fixed 500 bps; existing fractional-cent truncation retained. No client price or reward calculation is authoritative. |

Code boundaries: `20261130020000_fixed_referral_rewards.sql` replaces reward,
fulfilment and attribution functions, keeps empty `search_path` on privileged
functions, explicitly revokes client access to the reward helper, and uses the
same buyer advisory lock before marking a payment paid and before attribution.

## Commands and observed results

- `python scripts/verify_referral_staging.py` — PASS: actual plan identities,
  authenticated attribution, signed-event verifier/dispatcher into PostgreSQL,
  administrative snapshots, forged/duplicate events, refund and rollback/reapply.
- `python scripts/test_fixed_referral_rewards.py` — PASS: all dedicated financial,
  concurrent purchase, override, campaign, failed payment, fraud, permissions,
  atomicity, refund and reconciliation checks.
- `node --test supabase/functions/tests/paymongo.test.ts supabase/functions/tests/payment_provider.test.ts`
  — 25 passed.
- `flutter test test/presentation/screens/affiliate/referral_staging_snapshot_test.dart test/presentation/screens/affiliate/affiliate_screens_test.dart`
  — 11 passed, including four new snapshot-backed UI tests.
- Targeted Flutter analysis of the two affected production files and the new UI
  tests — clean. Full analysis from implementation had three existing info-level
  diagnostics unrelated to financial logic.

All Docker staging/test containers were removed after verification. The signed
adapter uses no actual merchant secret, creates a random key per run and permits
only the named staging containers with network mode `none`.

## Remaining blockers

1. No `PAYMONGO_SECRET_KEY_TEST`, `PAYMONGO_WEBHOOK_SECRET_TEST`, payment method
   configuration, or authorized hosted staging URL/service-role configuration was
   available in the process environment or workspace env files. Merchant-originated
   sandbox checkout, actual Edge Function HTTP ingress, Supabase PostgREST transport,
   webhook dashboard retries and device-to-hosted-staging smoke tests remain blocked.
2. Supabase staging schema drift, deployed ACL/RLS state, secrets, gateway settings
   and full migration history have not been compared with this local fixture.
3. The implementation and staging artifacts still require a reviewed source commit
   and deployment approval. No production release or hosted staging deployment was
   performed by this verification.

## Production deployment checklist

- [ ] Review the migration SHA-256 against the evidence and commit the scoped source,
  tests, and release artifacts. Review other pending migrations; do not deploy them
  implicitly with this release.
- [ ] Confirm the exact staging project identity and authorized connection. Apply
  pending prerequisites through the normal migration runner, then this migration.
  Verify staging has the existing payment/revocation/affiliate migrations and RPC ACLs.
- [ ] Configure explicit PayMongo `test` mode, test secret key, test webhook secret
  and enabled test methods in staging. Keep service-role credentials server-side.
  Register the staging webhook and use verified sandbox events, not success redirects.
- [ ] Complete four-plan sandbox checkout, duplicate delivery, refund, subscription
  access and authenticated device dashboard checks. Reconcile each order, reward,
  ledger credit and wallet/RPC/admin total before approving production.
- [ ] Obtain explicit production deployment approval; verify project identity, backup
  restore availability/PITR, rollout window and responsible operator.
- [ ] Capture prior function definitions, ACLs, settings/defaults and financial totals
  using `supabase/reconciliation/capture_referral_release_baseline.sql`. Store them
  securely outside the application repo if they contain real operational data.
- [ ] Coordinate a short settlement maintenance window and drain in-flight work.
  Incoming paid events during maintenance must receive a retriable non-2xx response
  or remain in a durable queue. Do not acknowledge and discard them. Preserve refund
  event processing where the deployment architecture permits.
- [ ] Apply only `20261130020000_fixed_referral_rewards.sql` with stop-on-error via
  the normal migration workflow. It is transactional and has a five-second lock
  timeout. Retry a lock timeout during a quieter window; do not force through locks.
- [ ] Confirm fixed 500 bps defaults, preserved activation/renewal settings, constraints,
  privileges and RLS. Do not enable programs or recurring rewards as part of rollout.
- [ ] Resume paid processing only with the approved 5% definitions installed. Observe
  the next authorized real eligible purchase; do not initiate one just to test.
  Compare amounts and IDs across payment, rewards, ledger, wallet and access.
- [ ] Monitor webhook 5xx/retries, lock/deadlock errors, duplicate credit counts,
  reward rates, unmatched refunds, liabilities and admin ledger reconciliation.

## Safe database rollback strategy

**Before commit:** any failure or lock timeout rolls back the migration transaction.
Do not drop tables or apply the old destructive affiliate-system rollback script.

**After commit, before resuming settlement:** keep incoming paid events queued or
returning retriable errors and drain active transactions. Restore only the three
previous function definitions captured from the actual target, inside one transaction
with a lock timeout. Preserve their ACLs and schema. Verify exact function identities
and privileges against the capture. Keep a record of the applied repair in migration
history through the normal reviewed forward repair process.

**After new rewards exist:** the same definition-only recovery is possible while
settlement is paused, and was rehearsed against post-migration rewards. It must not
delete or recalculate ledger entries, payment events, subscription grants, attributions,
campaigns or wallet balances. Restoring older code does NOT authorize its older 10%
or override-based financial policy. Do not resume payments under those definitions.
Install a reviewed forward fix that retains 5%/5%, reconcile the existing data, and
then replay queued events with their original IDs so idempotency is preserved.

Keep the approved 500 bps setting during containment. Do not restore the old rate
or whole-database backup over newer financial data. Whole-database recovery is an
incident procedure requiring a separately approved reconciliation plan and timeline.
Refunds, liabilities and withdrawals must be reconciled before resuming payouts.

**Observed rehearsal:** previous definitions were restored inside a rolled-back
transaction; then, after new signed payments/refunds, old definitions were restored
and the approved migration reapplied while no payments were processed. Financial
snapshots were identical throughout. This rehearses data preservation; actual
hosted gateway maintenance/retry behavior still needs staging verification.
