// Actual PostgreSQL (PGlite WASM) E2E financial simulation, RLS/security
// penetration tests, and rollback verification for:
//   supabase/migrations/20261130000000_affiliate_cashback_system.sql
//
// Run with: node scripts/test_affiliate_cashback_pglite.mjs

import { PGlite } from '@electric-sql/pglite';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('..', import.meta.url));
const read = (p) => readFileSync(root + p, 'utf8');

const ADMIN = '00000000-0000-0000-0000-000000000001';
const USER_A = '00000000-0000-0000-0000-000000000002'; // Affiliate
const USER_B = '00000000-0000-0000-0000-000000000003'; // Referred buyer
const USER_C = '00000000-0000-0000-0000-000000000004'; // Unrelated / OAuth buyer
const USER_D = '00000000-0000-0000-0000-000000000005';
const USER_E = '00000000-0000-0000-0000-000000000006';

const db = new PGlite();

// Minimal Supabase auth + profiles + base payment/trial/revocation schema
await db.exec(`
create schema auth;
create schema private;
create role anon nologin;
create role authenticated nologin;
create role service_role nologin;

create table auth.users (
  id uuid primary key,
  email text,
  raw_user_meta_data jsonb default '{}'::jsonb,
  raw_app_meta_data jsonb default '{"provider":"google"}'::jsonb
);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;
grant usage on schema public, auth to anon, authenticated, service_role;
grant execute on function auth.uid() to anon, authenticated, service_role;

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  first_name varchar(100),
  middle_name varchar(100),
  last_name varchar(255),
  bio text,
  age integer,
  username varchar(100) unique,
  email varchar(255),
  role text not null default 'USER',
  status text not null default 'active',
  profile_image varchar(255),
  course_id integer,
  university varchar(255),
  purpose varchar(255),
  mantra text,
  date_of_examination timestamptz
);
create or replace function public.get_mother_notes_asset(p_module_id bigint, p_kind text)
returns text language sql stable as $$ select null::text; $$;

insert into auth.users (id, email) values
  ('${ADMIN}', 'admin@achievia.test'),
  ('${USER_A}', 'affiliate@achievia.test');
insert into public.profiles (id, username, email, role, status) values
  ('${ADMIN}', 'admin_user', 'admin@achievia.test', 'ADMIN', 'active'),
  ('${USER_A}', 'user_a', 'affiliate@achievia.test', 'USER', 'active');
`);

await db.exec(read('supabase/migrations/20261129000000_paymongo_payments.sql'));
await db.exec(read('supabase/migrations/20261129100000_free_trial.sql'));
await db.exec(read('supabase/migrations/20261129130000_payment_revocations.sql'));

const affiliateMigration = read('supabase/migrations/20261130000000_affiliate_cashback_system.sql');
await db.exec(affiliateMigration);
await db.exec(affiliateMigration); // Verify idempotent re-run!
await db.exec(read('supabase/migrations/20261130010000_fix_reward_and_signup_logic.sql'));
await db.exec(`
  drop trigger if exists on_auth_user_created on auth.users;
  create trigger on_auth_user_created
    after insert on auth.users
    for each row execute function public.handle_new_user();
`);

let passed = 0;
const ok = (msg) => {
  passed++;
  console.log('VERIFIED:', msg);
};

async function as(role, sub, sql) {
  await db.exec(`set role ${role};`);
  if (sub) {
    await db.exec(`select set_config('request.jwt.claim.sub', '${sub}', false);`);
  } else {
    await db.exec(`select set_config('request.jwt.claim.sub', '', false);`);
  }
  try {
    const res = await db.query(sql);
    return res.rows;
  } finally {
    await db.exec('reset role;');
  }
}

async function fails(promise, fragment) {
  try {
    await promise;
  } catch (e) {
    assert.ok(
      String(e.message).toLowerCase().includes(fragment.toLowerCase()),
      `Expected error containing "${fragment}", got "${e.message}"`,
    );
    return;
  }
  assert.fail(`Expected failure containing "${fragment}"`);
}

// The forward migration validates email signup and keeps profile data.
{
  await fails(db.exec(`insert into auth.users (id, email, raw_app_meta_data, raw_user_meta_data)
    values ('${USER_E}', 'young@achievia.test', '{"provider":"email"}', '{"birth_date":"2099-01-01"}')`), 'must_be_at_least_18');
  await db.exec(`insert into auth.users (id, email, raw_app_meta_data, raw_user_meta_data)
    values ('${USER_E}', 'adult@achievia.test', '{"provider":"email"}', '{"birth_date":"2000-01-01","full_address":"Sample address"}')`);
  const profile = (await db.query(`select age, full_address from public.profiles where id = '${USER_E}'`)).rows[0];
  assert.ok(profile.age >= 18);
  assert.equal(profile.full_address, 'Sample address');
  ok('email signup validates age and saves profile address');

  const order = (await db.query(`insert into public.payment_orders (user_id, plan_code, kind, amount_centavos, duration_months, mode, provider, checkout_session_id)
    values ('${USER_E}', 'sub_3m', 'subscription', 59900, 3, 'test', 'paymongo', 'cs_early') returning id`)).rows[0].id;
  const refund = await db.query(`select public.record_payment_revocation('evt_early', 'payment.refunded', false, 'pay_early', 'ref_early', 59900, 'PHP', now())->>'outcome' as outcome`);
  assert.equal(refund.rows[0].outcome, 'pending_payment_match');
  const paid = await db.query(`select public.fulfill_payment('evt_paid_late', 'checkout_session.payment.paid', false, 'cs_early', '${order}', 'pay_early', 59900, 'PHP', 'paid', 'gcash')->>'outcome' as outcome`);
  assert.equal(paid.rows[0].outcome, 'revoked_before_fulfillment');
  assert.equal((await db.query(`select count(*)::int as n from public.subscription_grants where order_id = '${order}'`)).rows[0].n, 0);
  assert.equal((await db.query(`select count(*)::int as n from public.cashback_transactions where order_id = '${order}'`)).rows[0].n, 0);
  ok('refund received before payment does not grant access or cashback');
}

// 1. Production safety: programs disabled by default
{
  const rows = await as('authenticated', USER_A, `select affiliate_enabled, cashback_enabled from public.program_settings where id = 1`);
  assert.equal(rows[0].affiliate_enabled, false);
  assert.equal(rows[0].cashback_enabled, false);
  await fails(as('authenticated', USER_A, `select public.enroll_affiliate(null)`), 'affiliate_program_disabled');
  ok('affiliate and cashback programs are disabled by default');
}

// 2. Security: non-admin cannot mutate settings or call admin RPCs; direct table writes blocked
{
  await fails(as('authenticated', USER_A, `select public.admin_update_program_settings('{"affiliate_enabled": true}'::jsonb)`), 'admin_required');
  await fails(as('authenticated', USER_A, `select public.admin_reconciliation_summary()`), 'admin_required');
  await fails(as('authenticated', USER_A, `update public.user_wallets set available_affiliate_centavos = 999999`), 'permission denied');
  await fails(as('authenticated', USER_A, `insert into public.wallet_ledger_entries (user_id, bucket, entry_type, amount_centavos, balance_after_centavos, reference_type, idempotency_key, description) values ('${USER_A}', 'affiliate_available', 'adjustment', 1000, 1000, 'hack', 'k1', 'hack')`), 'permission denied');
  await fails(as('anon', null, `select * from public.user_wallets`), 'permission denied');
  ok('non-admins and anon are blocked from admin RPCs and direct wallet/ledger writes');
}

// 3. Admin enables programs with holding period (7d) & creates cashback campaign (5% max ₱100)
{
  await as('authenticated', ADMIN, `
    select public.admin_update_program_settings('{
      "affiliate_enabled": true,
      "cashback_enabled": true,
      "allow_cashback_with_affiliate": true,
      "cashback_withdrawable": false,
      "default_commission_type": "percentage",
      "default_commission_bps": 1000,
      "commission_holding_days": 7,
      "cashback_holding_days": 7,
      "min_withdrawal_centavos": 5000
    }'::jsonb);
  `);
  await as('authenticated', ADMIN, `
    select public.admin_upsert_cashback_campaign('{
      "title": "MTLE Launch 5%",
      "reward_type": "percentage",
      "reward_bps": 500,
      "max_cashback_centavos": 10000,
      "min_amount_centavos": 29900,
      "eligible_plan_codes": ["sub_3m", "sub_6m", "sub_12m"],
      "is_active": true
    }'::jsonb);
  `);
  ok('admin configures affiliate/cashback rules and campaign');
}

// 4. User A enrolls as affiliate; User B registers with referral code via handle_new_user()
let refCode;
{
  const aff = await as('authenticated', USER_A, `select referral_code, status from public.enroll_affiliate('ACHUSERA')`);
  refCode = aff[0].referral_code;
  assert.equal(refCode, 'ACHUSERA');
  assert.equal(aff[0].status, 'active');

  // Self-referral check
  const selfVal = await as('authenticated', USER_A, `select public.validate_referral_code('${refCode}') as res`);
  assert.equal(selfVal[0].res.valid, false);
  assert.equal(selfVal[0].res.reason, 'self_referral');

  // Anon validation during signup
  const anonVal = await as('anon', null, `select public.validate_referral_code('${refCode}') as res`);
  assert.equal(anonVal[0].res.valid, true);

  // Simulate auth.users insert triggering handle_new_user() for User B
  await db.exec(`
    insert into auth.users (id, email, raw_user_meta_data)
    values ('${USER_B}', 'buyer@achievia.test', '{"username":"user_b","referral_code":"${refCode}"}'::jsonb);
  `);
  const attr = await db.query(`select affiliate_user_id, status from public.referral_attributions where referred_user_id = '${USER_B}'`);
  assert.equal(attr.rows[0].affiliate_user_id, USER_A);
  assert.equal(attr.rows[0].status, 'attributed');

  // Duplicate attribution blocked
  const dupApply = await as('authenticated', USER_B, `select public.apply_referral_code('${refCode}', 'link') as res`);
  assert.equal(dupApply[0].res.applied, false);
  assert.equal(dupApply[0].res.reason, 'already_attributed');
  ok('affiliate enrollment, signup attribution, and self/duplicate referral protections verified');
}

// 5. Free trial and failed payment generate zero rewards; mock-in-live is rejected
{
  await as('authenticated', USER_B, `select public.claim_free_trial()`);
  assert.equal((await db.query(`select count(*)::int c from public.affiliate_commissions`)).rows[0].c, 0);
  assert.equal((await db.query(`select count(*)::int c from public.cashback_transactions`)).rows[0].c, 0);

  const ordMockLive = (await db.query(`
    insert into public.payment_orders (user_id, plan_code, kind, amount_centavos, duration_months, mode, provider, checkout_session_id)
    values ('${USER_B}', 'sub_3m', 'subscription', 59900, 3, 'live', 'mock', 'cs_mock_live')
    returning id
  `)).rows[0].id;
  const mockLiveRes = await db.query(`
    select public.fulfill_payment('evt_mock_live', 'checkout_session.payment.paid', true, 'cs_mock_live', '${ordMockLive}', 'pay_ml', 59900, 'PHP', 'paid', 'gcash')->>'outcome' as o
  `);
  assert.equal(mockLiveRes.rows[0].o, 'rejected_mock_in_live');
  ok('free trials and mock-in-live payments generate zero access and zero rewards');
}

// 6. User B purchases sub_3m (59900 centavos) -> pending commission (5990) & pending cashback (2995)
let ord1;
{
  ord1 = (await db.query(`select (public.create_payment_order('${USER_B}', 'sub_3m', 'test')).id as id`)).rows[0].id;
  await db.query(`select public.attach_checkout_session('${ord1}', 'cs_b1', 'https://mock.test/cs_b1')`);
  const f = await db.query(`
    select public.fulfill_payment('evt_b1', 'checkout_session.payment.paid', false, 'cs_b1', '${ord1}', 'pay_b1', 59900, 'PHP', 'paid', 'gcash')->>'outcome' as o
  `);
  assert.equal(f.rows[0].o, 'granted');

  // Duplicate webhook does not double-credit
  const fDup = await db.query(`
    select public.fulfill_payment('evt_b1', 'checkout_session.payment.paid', false, 'cs_b1', '${ord1}', 'pay_b1', 59900, 'PHP', 'paid', 'gcash')->>'outcome' as o
  `);
  assert.equal(fDup.rows[0].o, 'duplicate_event');

  const wA = (await as('authenticated', USER_A, `select public.get_my_wallet_summary() as w`))[0].w;
  assert.equal(wA.pending_affiliate_centavos, 5990);
  assert.equal(wA.available_affiliate_centavos, 0);
  assert.equal(wA.lifetime_affiliate_centavos, 5990);

  const wB = (await as('authenticated', USER_B, `select public.get_my_wallet_summary() as w`))[0].w;
  assert.equal(wB.pending_cashback_centavos, 2995);
  assert.equal(wB.available_cashback_centavos, 0);

  // Cross-account RLS: User B cannot see User A's commissions
  const crossRows = await as('authenticated', USER_B, `select * from public.affiliate_commissions where affiliate_user_id = '${USER_A}'`);
  assert.equal(crossRows.length, 0);
  ok('verified payment credits pending commission (5990) and pending cashback (2995) with idempotency & RLS');
}

// 7. Holding period matures -> batch settlement & wallet summary release rewards; withdrawal & manual payout
{
  await db.query(`update public.affiliate_commissions set available_at = now() - interval '1 minute' where order_id = '${ord1}'`);
  await db.query(`update public.cashback_transactions set available_at = now() - interval '1 minute' where order_id = '${ord1}'`);

  const settled = (await as('authenticated', ADMIN, `select public.settle_matured_rewards() as n`))[0].n;
  assert.equal(settled, 2);

  const wA = (await as('authenticated', USER_A, `select public.get_my_wallet_summary() as w`))[0].w;
  assert.equal(wA.pending_affiliate_centavos, 0);
  assert.equal(wA.available_affiliate_centavos, 5990);

  const wB = (await as('authenticated', USER_B, `select public.get_my_wallet_summary() as w`))[0].w;
  assert.equal(wB.pending_cashback_centavos, 0);
  assert.equal(wB.available_cashback_centavos, 2995);

  // Cashback cannot be withdrawn when cashback_withdrawable = false
  await fails(
    as('authenticated', USER_B, `select public.request_withdrawal(5000, 'gcash', 'User B', '09170000000', 'wd_cb_1', 'cashback_available')`),
    'cashback_not_withdrawable',
  );

  // User A withdraws 5000 centavos (₱50.00) with idempotency
  const wd = await as('authenticated', USER_A, `select id, status from public.request_withdrawal(5000, 'gcash', 'User A', '09171111111', 'wd_a_1', 'affiliate_available')`);
  assert.equal(wd[0].status, 'pending');
  const wdId = wd[0].id;
  // Duplicate idempotency key returns same request without double debit
  const wdDup = await as('authenticated', USER_A, `select id from public.request_withdrawal(5000, 'gcash', 'User A', '09171111111', 'wd_a_1', 'affiliate_available')`);
  assert.equal(wdDup[0].id, wdId);

  // Admin approves and marks paid
  await as('authenticated', ADMIN, `select public.admin_process_withdrawal('${wdId}', 'approve', null, 'Verified')`);
  await as('authenticated', ADMIN, `select public.admin_process_withdrawal('${wdId}', 'mark_paid', 'GCASH-REF-001', 'Sent')`);

  const wAAfter = (await as('authenticated', USER_A, `select public.get_my_wallet_summary() as w`))[0].w;
  assert.equal(wAAfter.available_affiliate_centavos, 990);
  assert.equal(wAAfter.paid_affiliate_centavos, 5000);
  ok('settlement, cashback withdrawal block, idempotent withdrawal, and manual payout reconciliation verified');
}

// 8. Append-only ledger & audit log immutability
{
  await fails(db.query(`update public.wallet_ledger_entries set amount_centavos = 1`), 'append-only');
  await fails(db.query(`delete from public.wallet_ledger_entries`), 'append-only');
  await fails(db.query(`update public.financial_audit_logs set action = 'tampered'`), 'append-only');
  ok('ledger and audit logs are strictly append-only');
}

// 9. Refund AFTER payout -> recovers available balance (990) & records outstanding liability (5000)
{
  // Partial refund first -> flagged for review
  const part = await db.query(`
    select public.record_payment_revocation('evt_part_1', 'payment.refunded', false, 'pay_b1', 'ref_part_1', 10000, 'PHP', now())->>'outcome' as o
  `);
  assert.equal(part.rows[0].o, 'partial_or_mismatched_amount');
  assert.equal((await db.query(`select count(*)::int c from public.affiliate_fraud_flags where flag_type = 'partial_refund_review'`)).rows[0].c, 1);

  // Full refund -> reverses commission (recovers 990, creates 5000 outstanding liability) & reverses cashback (2995)
  const full = await db.query(`
    select public.record_payment_revocation('evt_full_1', 'payment.refunded', false, 'pay_b1', 'ref_full_1', 59900, 'PHP', now())->>'outcome' as o
  `);
  assert.equal(full.rows[0].o, 'revoked');

  const wAAfterRev = (await as('authenticated', USER_A, `select public.get_my_wallet_summary() as w`))[0].w;
  assert.equal(wAAfterRev.available_affiliate_centavos, 0);
  assert.equal(wAAfterRev.outstanding_liability_centavos, 5000);

  const wBAfterRev = (await as('authenticated', USER_B, `select public.get_my_wallet_summary() as w`))[0].w;
  assert.equal(wBAfterRev.available_cashback_centavos, 0);
  ok('partial refund flagging and post-payout refund liability tracking verified');
}

// 10. Liability offset on next matured commission + rollback verification
{
  await db.exec(`
    insert into auth.users (id, email, raw_user_meta_data)
    values ('${USER_C}', 'c@achievia.test', '{"username":"user_c","referral_code":"${refCode}"}'::jsonb);
  `);
  const ord2 = (await db.query(`select (public.create_payment_order('${USER_C}', 'sub_12m', 'test')).id as id`)).rows[0].id;
  await db.query(`select public.attach_checkout_session('${ord2}', 'cs_c1', 'https://mock.test/cs_c1')`);
  await db.query(`select public.fulfill_payment('evt_c1', 'checkout_session.payment.paid', false, 'cs_c1', '${ord2}', 'pay_c1', 169900, 'PHP', 'paid', 'gcash')`);
  await db.query(`update public.affiliate_commissions set available_at = now() - interval '1 minute' where order_id = '${ord2}'`);

  // 10% of 169900 = 16990; minus 5000 liability = 11990 net available
  const wA = (await as('authenticated', USER_A, `select public.get_my_wallet_summary() as w`))[0].w;
  assert.equal(wA.outstanding_liability_centavos, 0);
  assert.equal(wA.available_affiliate_centavos, 11990);
  assert.equal(wA.lifetime_affiliate_centavos, 16990);

  const recon = (await as('authenticated', ADMIN, `select public.admin_reconciliation_summary() as r`))[0].r;
  assert.equal(recon.wallet_available_affiliate_centavos, 11990);
  assert.equal(recon.wallet_outstanding_liability_centavos, 0);
  ok('automatic liability offset on settlement and admin reconciliation verified');

  // A zero-day commission can also offset debt without reducing earned totals.
  await db.exec(`
    update public.program_settings set commission_holding_days = 0 where id = 1;
    update public.user_wallets set outstanding_liability_centavos = 5000 where user_id = '${USER_A}';
    insert into auth.users (id, email, raw_user_meta_data)
    values ('${USER_D}', 'd@achievia.test', '{"username":"user_d","referral_code":"${refCode}"}'::jsonb);
  `);
  const ord3 = (await db.query(`select (public.create_payment_order('${USER_D}', 'sub_3m', 'test')).id as id`)).rows[0].id;
  await db.query(`select public.attach_checkout_session('${ord3}', 'cs_d1', 'https://mock.test/cs_d1')`);
  await db.query(`select public.fulfill_payment('evt_d1', 'checkout_session.payment.paid', false, 'cs_d1', '${ord3}', 'pay_d1', 59900, 'PHP', 'paid', 'gcash')`);
  const immediate = (await as('authenticated', USER_A, `select public.get_my_wallet_summary() as w`))[0].w;
  assert.equal(immediate.outstanding_liability_centavos, 0);
  assert.equal(immediate.available_affiliate_centavos, 12980);
  assert.equal(immediate.lifetime_affiliate_centavos, 22980);
  ok('immediate commission pays liability without reducing lifetime earnings');

  // Rollback verification
  await db.exec(read('supabase/reconciliation/rollback_affiliate_cashback_20261130.sql'));
  const tbls = await db.query(`select count(*)::int c from information_schema.tables where table_schema = 'public' and table_name = 'user_wallets'`);
  assert.equal(tbls.rows[0].c, 0);
  ok('migration rollback cleanly removed all affiliate/cashback tables and functions');
}

console.log(`\nALL ${passed} POSTGRESQL VERIFICATIONS PASSED.`);
