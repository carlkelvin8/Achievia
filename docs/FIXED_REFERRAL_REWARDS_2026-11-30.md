# Approved referral reward computation

Implemented by `supabase/migrations/20261130020000_fixed_referral_rewards.sql`.
This is a forward migration following `20261130010000_fix_reward_and_signup_logic.sql`.

## Behavior

- An eligible paid subscription attributed to an active affiliate receives a
  fixed 500 basis point affiliate commission and 500 basis point buyer cashback.
- Affiliate percentage/fixed overrides cannot change subscription referral rewards.
- Referral cashback does not require an active campaign or the campaign cashback
  enable/coexistence switches. It uses a null campaign ID and the existing wallet,
  transaction and immutable ledger tables. The unique order constraint prevents
  campaign stacking. Non-referral campaign selection and rewards are preserved.
- The affiliate program enable switch, attribution status, active affiliate status,
  self-referral prohibition, and existing commission renewal setting still govern
  referral eligibility. The migration does not enable programs or change renewals.
- Renewal eligibility continues to use the existing prior-paid-order rule. Buyer
  transaction locks now precede marking an order paid, so simultaneous purchases
  cannot both be treated as the initial eligible purchase when renewals are off.
  Referral code application uses the same lock to serialize with settlement.
- Each amount is calculated from the verified order snapshot in integer centavos.
  Fractional centavos truncate, preserving the existing monetary rounding policy.
  The platform remainder is payment minus both rewards; no new platform ledger
  account is introduced. Processing fees are outside this computation.
- Existing holding periods, fraud holds, liability offsets, releases, reversals,
  withdrawal restrictions, RLS and financial RPC permissions remain in place.
- There is no balance backfill or historical transaction update. The only data
  update sets the program default commission type/rate to percentage/500 bps.
- Flutter's missing-rate fallback is updated to 500 bps; UI components are unchanged.

## Observed computations (PHP)

| Verified amount | Affiliate | Buyer cashback | Platform before expenses |
| ---: | ---: | ---: | ---: |
| 299.00 | 14.95 | 14.95 | 269.10 |
| 599.00 | 29.95 | 29.95 | 539.10 |
| 999.00 | 49.95 | 49.95 | 899.10 |
| 1699.00 | 84.95 | 84.95 | 1529.10 |

## Local verification

`python scripts/test_fixed_referral_rewards.py` runs PostgreSQL 16 in a disposable
Docker container with networking disabled and no hosted credentials. It applies
the existing migrations, generates historical fixtures, applies the new migration
twice, and verifies:

- All four prices, accumulated balances and fixed/percentage override resistance.
- No campaign and disabled campaign cashback; active campaign precedence; unrelated
  campaign rewards still work.
- Independent concurrent buyers, duplicate concurrent delivery, and same-buyer
  concurrent initial purchases; existing renewal opt-in/out; subscription grants.
- Signup without rewards, invalid/self referrals, suspended affiliates, unsuccessful
  payment statuses, mismatched amounts, fractional cents, and holding periods.
- Forced cashback failure rolls back payment, commission and subscription changes;
  a subsequent retry succeeds. Repeated-refund fraud holds remain unavailable.
- Refunds reverse both rewards. Dashboard wallet RPC totals agree with the ledger
  and admin reconciliation. Clients cannot write wallets, call settlement or internal
  reward functions, and cannot read another affiliate's commissions.
- Historical records and balances are unchanged by migration, including rerun.

All checks passed. Additional regression commands passed:

- `node --test supabase/functions/tests/paymongo.test.ts supabase/functions/tests/payment_provider.test.ts` — 25 tests, including forged/unsigned webhooks, payment modes and failed payments.
- `node scripts/test_affiliate_cashback_pglite.mjs` — 14 legacy checks.
- `node scripts/test_paymongo_payments_pglite.mjs` — 19 legacy payment/trial checks.
- Focused Flutter affiliate, entity, migration and legal tests — 19 tests.
- Focused Flutter billing helper/screen and auth provider tests — 55 tests.
- Targeted Flutter analysis — clean. Full analysis reports three existing info
  diagnostics in `affiliate_ui_smoke_test.dart` and `birthday_field.dart`.

Legacy scripts verify their original migration versions; the dedicated PostgreSQL
suite above verifies the new migration and is the authority for the new rates.
The test fixture is `scripts/referral_rewards_fixture.sql`, derived from the
existing financial test bootstrap.

## Deployment requirements

No hosted database was modified, no real payment was processed and nothing was
deployed. Apply the forward migration through the normal reviewed migration
pipeline to staging first. Existing schema/migrations must already be present;
review current affiliate activation and renewal settings without changing them.
The migration runs in one transaction with a five-second lock timeout; retry it
during a quieter window if concurrent schema activity prevents acquiring locks.

Use PayMongo test-mode signed events to smoke-test the deployed staging webhook,
wallet RPCs and subscription access with the new migration. Production activation
requires explicit authorization and PayMongo approval/live credentials. No Edge
Function changes or new dependencies are required for this update.
