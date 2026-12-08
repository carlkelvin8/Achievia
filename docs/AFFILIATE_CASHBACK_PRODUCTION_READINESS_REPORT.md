# Achievia — Affiliate & Cashback System Production Readiness Report

**Date:** 2026-11-30

**Scope:** Affiliate Referral System, Cashback Campaigns, Internal Wallet & Append-Only Ledger, Admin Dashboard, PayMongo Provider Abstraction, Deep-Link Attribution, and End-to-End Verification.

---

## 1. Completed Implementations

| Layer | File | Purpose |
|---|---|---|
| **Database Migration** | `supabase/migrations/20261130000000_affiliate_cashback_system.sql` | 11 tables, RLS policies, append-only immutability triggers, integer centavos accounting, `fulfill_payment()` & `record_payment_revocation()` reward hooks, `settle_matured_rewards()`, `outstanding_liability_centavos` recovery, and admin RPCs. |
| **Rollback Script** | `supabase/reconciliation/rollback_affiliate_cashback_20261130.sql` | Cleanly drops all affiliate/cashback tables, triggers, functions, and `payment_orders.provider` column. |
| **Payment Abstraction** | `supabase/functions/_shared/payment_provider.ts` | Unified `PaymentProvider` interface, `PaymongoPaymentProvider` (HMAC-SHA256 webhook verification), `MockPaymentProvider` (strictly forbidden in live/production), and `processNormalizedPaymentEvent()`. |
| **Webhook Wiring** | `supabase/functions/paymongo-webhook/index.ts` | Connected `PaymongoPaymentProvider` + `processNormalizedPaymentEvent()` to `fulfill_payment`, `record_payment_failure`, and `record_payment_revocation`. |
| **Flutter Domain & Data** | `lib/domain/entities/api/affiliate/affiliate_entities.dart`, `lib/data/data_source/affiliate/affiliate_remote_datasource.dart`, `lib/presentation/provider/affiliate/affiliate_provider.dart` | Integer-centavo models, repository interface + Supabase implementation, Riverpod providers. |
| **Flutter User UI** | `lib/presentation/screens/affiliate/*` | Wallet Hub, Affiliate Dashboard (enroll, copy/share code & link, referrals, commissions), Cashback Dashboard, Withdrawals (GCash/Maya/Bank Transfer), Filterable Ledger, Program Terms. |
| **Flutter Admin UI** | `lib/presentation/screens/admin/affiliate_admin_screen.dart` | Admin-only 5-tab dashboard: Settings & Reconciliation, Affiliates, Cashback Campaigns, Withdrawals & Manual Payouts, Fraud Flags & Audit Logs. |
| **Signup & Deep Links** | `android/app/src/main/AndroidManifest.xml`, `lib/core/constants/routers/app_router.dart`, `lib/presentation/widgets/forms/signup_form.dart` | `achievia://referral?code=...` & `https://achievia.app/ref/...` parsing, `SharedPreferences` persistence across OAuth/email confirmation, and signup referral code verification. |

---

## 2. Vulnerabilities & Defects Discovered and Resolved

1. **Production Reward Default**: `program_settings.affiliate_enabled` and `cashback_enabled` previously defaulted to `true`. **Fixed**: Changed defaults to `false` so production rewards remain disabled until explicitly enabled by an administrator.
2. **PayMongo Abstraction Disconnected**: `paymongo-webhook/index.ts` was not yet calling `PaymongoPaymentProvider`. **Fixed**: Wired `PaymongoPaymentProvider` and `processNormalizedPaymentEvent()` into `paymongo-webhook/index.ts`.
3. **Android Referral Deep Link Missing**: `AndroidManifest.xml` only registered `achievia://callback`, preventing `achievia://referral?code=...` from opening the app on Android. **Fixed**: Added `<data android:scheme="achievia" android:host="referral" />` and persisted pending referral codes in `SharedPreferences` across Google OAuth and email confirmation redirects.
4. **Post-Payout Refund Liability**: Refunds occurring after affiliate withdrawal only logged a fraud flag without tracking recoverable debt. **Fixed**: Added `user_wallets.outstanding_liability_centavos`, compensating recovery from available balance, fraud flagging, and automatic liability offset on future matured commission settlements.
5. **Cashback Holding Period & Batch Settlement**: `release_matured_commissions_for()` previously only settled commissions. **Fixed**: Replaced with `private.release_matured_rewards_for()` and added `public.settle_matured_rewards()` (`service_role` / `ADMIN` only) to settle both matured commissions and cashback.
6. **Partial Refund Review**: `record_payment_revocation()` returned `partial_or_mismatched_amount` without creating an admin review item. **Fixed**: Inserts a `partial_refund_review` row in `affiliate_fraud_flags`.
7. **Rollback Dependency Order**: `rollback_affiliate_cashback_20261130.sql` failed in PostgreSQL when dropping `private.is_active_admin()` before dropping RLS-dependent tables. **Fixed**: Reordered drops so tables are dropped before `private.is_active_admin()`.

---

## 3. Actual PostgreSQL (PGlite WASM) Execution & Security Results

- **`node scripts/test_paymongo_payments_pglite.mjs`**: **19 / 19 checks passed** (PayMongo catalog, order snapshots, idempotency, mismatches, renewals, Mother Notes lifetime entitlement, free trial rules, RLS, and rollbacks).
- **`node scripts/test_affiliate_cashback_pglite.mjs`**: **11 / 11 verification suites passed**:
  - Programs disabled by default (`affiliate_enabled = false`, `cashback_enabled = false`).
  - `anon` and non-admin `authenticated` users blocked from `admin_*` RPCs (`admin_required`) and direct `user_wallets` / `wallet_ledger_entries` writes (`permission denied`).
  - Cross-account `SELECT` blocked by RLS (0 rows returned).
  - Admin configuration, affiliate enrollment, signup attribution via `handle_new_user()`, self-referral rejection, and duplicate attribution rejection verified.
  - Free trials and `provider = 'mock'` in `livemode = true` (`rejected_mock_in_live`) grant zero access and zero rewards.
  - Verified `sub_3m` payment (₱599.00) credits pending commission (₱59.90) and pending cashback (₱29.95); duplicate webhook returns `duplicate_event`.
  - Holding period settlement (`settle_matured_rewards()`) releases both commission and cashback; cashback withdrawal rejected when `cashback_withdrawable = false`.
  - Idempotent withdrawal (`request_withdrawal`) + admin approval & manual payout (`admin_process_withdrawal`) reconcile accurately.
  - Append-only `UPDATE`/`DELETE` on `wallet_ledger_entries` and `financial_audit_logs` rejected by trigger.
  - Partial refund creates `partial_refund_review` flag; full refund after payout recovers available balance (₱9.90), records `outstanding_liability_centavos` (₱50.00), and automatically offsets the next matured commission.
  - Rollback script (`rollback_affiliate_cashback_20261130.sql`) cleanly removes all affiliate/cashback objects.

---

## 4. Edge Function & Flutter Test Results

- **Edge Function Unit Tests** (`node --test supabase/functions/tests/paymongo.test.ts supabase/functions/tests/payment_provider.test.ts`): **25 / 25 passed**.
- **Flutter Static Analysis** (`flutter analyze --no-pub`): **0 errors, 0 warnings** (0 issues in any affiliate/cashback/billing/router file; 4 pre-existing `info` lints in `birthday_field.dart` and `philippine_address_fields.dart`).
- **Full Flutter Unit, Widget & Migration Suite** (`flutter test --no-pub test/core test/data test/presentation test/supabase test/widget_test.dart`): **1,010 / 1,010 passed** (including `affiliate_entities_test.dart`, `affiliate_cashback_migration_test.dart`, `affiliate_screens_test.dart`, `billing_screens_test.dart`, `signup_submission_test.dart`, `mother_notes_access_test.dart`, and `handle_new_user_migration_test.dart`).

---

## 5. Android Emulator Smoke Testing & Screenshots

- **Device**: `emulator-5554` (`Achievia_QA_Phone`, Android).
- **`integration_test/affiliate_ui_smoke_test.dart`**: **Passed** on `emulator-5554` — verified rendering of Wallet Hub, Affiliate Dashboard, Cashback Dashboard, Withdrawals, Transaction Ledger, Terms, and Admin Dashboard with zero overflow.
- **Screenshot Evidence**: `qa-artifacts/emulator_affiliate_smoke.png` (2,652,768 bytes, captured directly from `emulator-5554`).
- **Existing `integration_test/auth_smoke_test.dart`**: Failed on `emulator-5554` because the emulator already held a signed-in session (`[SleepReminder] account changed: signedIn=true`), which is a documented pre-condition in `README.md` (*"An existing signed-in session fails the launch assertion without signing it out"*).

---

## 6. Unresolved Business & External Dependencies

1. **PayMongo Merchant Approval**: Live `PAYMONGO_SECRET_KEY_LIVE` and `PAYMONGO_WEBHOOK_SECRET_LIVE` are pending merchant approval.
2. **Manual Payouts**: Automated payout disbursement remains disabled (`payout_provider_enabled = false`) until a payout provider is integrated and verified.
3. **Deferred Deep Linking & Universal/App Links**: `achievia://referral?code=CODE` works when the app is installed; `https://achievia.app/ref/CODE` requires hosting `assetlinks.json` / `apple-app-site-association` on the real production domain (`website/src/lib/site.ts` still has placeholder `achievia.app`). Deferred deep linking (app not installed) is **not** implemented.
4. **iOS Simulator**: Not executed (host OS is Windows).

---

## 7. Production Deployment Checklist & Rollback

1. Apply `supabase/migrations/20261130000000_affiliate_cashback_system.sql` to staging first, then production.
2. Confirm `program_settings` has `affiliate_enabled = false`, `cashback_enabled = false`, `payout_provider_enabled = false`.
3. Deploy `paymongo-webhook` (and `create-checkout`) Edge Functions with `PAYMONGO_MODE` and webhook secrets configured.
4. Configure scheduled job (e.g., daily `pg_cron` or Edge cron) calling `public.settle_matured_rewards()` if `commission_holding_days > 0` or `cashback_holding_days > 0`.
5. Enable affiliate/cashback programs via `AffiliateAdminScreen` only after PayMongo live webhook verification and business sign-off.
6. **Rollback**: Execute `supabase/reconciliation/rollback_affiliate_cashback_20261130.sql` if schema removal is required.

---

## 8. Final Recommendation

- **Staging / Pre-PayMongo Testing:** **GO** — All 11 PostgreSQL E2E/security suites, 25 Edge Function tests, 1,010 Flutter tests, and Android emulator UI smoke tests pass.
- **Live Production Financial Rewards:** **NO-GO until PayMongo merchant approval & live webhook secrets are provisioned** (safe to deploy migration with `affiliate_enabled = false` and `cashback_enabled = false`).
