-- Affiliate, Cashback, Wallet Ledger, and Admin Reconciliation Migration
-- Version: 20261130000000
--
-- Security & Accounting Model:
--   * All monetary amounts are stored in integer/bigint minor units (centavos, PHP).
--   * Clients NEVER write to wallets, commissions, cashback, ledger entries, or
--     program settings directly; all mutations run inside SECURITY DEFINER RPCs
--     with explicit role/ownership checks and search_path = ''.
--   * wallet_ledger_entries and financial_audit_logs are strictly append-only
--     (UPDATE and DELETE are blocked by trigger).
--   * Affiliate commissions and cashback are generated ONLY inside
--     fulfill_payment() after verified payment settlement, and reversed inside
--     record_payment_revocation() on full refund or dispute.
--   * Mock provider orders (provider = 'mock') are forbidden in live mode and
--     never generate real production subscription access or withdrawable funds.

begin;
set local lock_timeout = '5s';

create schema if not exists private;

-- ---------------------------------------------------------------------------
-- 0. Payment orders provider column (PayMongo vs local/test mock)
-- ---------------------------------------------------------------------------
alter table public.payment_orders
  add column if not exists provider text not null default 'paymongo'
  check (provider in ('paymongo', 'mock'));

-- ---------------------------------------------------------------------------
-- 1. Program settings (singleton row id = 1, admin-configurable)
-- ---------------------------------------------------------------------------
create table if not exists public.program_settings (
  id integer primary key default 1 check (id = 1),
  affiliate_enabled boolean not null default false,
  cashback_enabled boolean not null default false,
  allow_cashback_with_affiliate boolean not null default true,
  cashback_withdrawable boolean not null default false,
  default_commission_type text not null default 'percentage'
    check (default_commission_type in ('percentage', 'fixed')),
  default_commission_bps integer not null default 1000
    check (default_commission_bps between 0 and 10000),
  default_commission_centavos integer not null default 0
    check (default_commission_centavos >= 0),
  commission_applies_to_renewals boolean not null default true,
  commission_holding_days integer not null default 0
    check (commission_holding_days between 0 and 90),
  cashback_holding_days integer not null default 0
    check (cashback_holding_days between 0 and 90),
  min_withdrawal_centavos integer not null default 10000
    check (min_withdrawal_centavos >= 100),
  payout_provider_enabled boolean not null default false,
  auto_approve_affiliates boolean not null default true,
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now()
);

insert into public.program_settings (id) values (1) on conflict (id) do nothing;

-- ---------------------------------------------------------------------------
-- 2. Affiliate profiles & referral attributions
-- ---------------------------------------------------------------------------
create table if not exists public.affiliate_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  referral_code text not null unique
    check (referral_code ~ '^[A-Z0-9]{6,16}$'),
  status text not null default 'active'
    check (status in ('pending', 'active', 'suspended', 'rejected')),
  custom_commission_type text
    check (custom_commission_type in ('percentage', 'fixed')),
  custom_commission_bps integer
    check (custom_commission_bps is null or custom_commission_bps between 0 and 10000),
  custom_commission_centavos integer
    check (custom_commission_centavos is null or custom_commission_centavos >= 0),
  fraud_flag_count integer not null default 0 check (fraud_flag_count >= 0),
  notes text,
  approved_by uuid references auth.users(id) on delete set null,
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists affiliate_profiles_status_idx
  on public.affiliate_profiles (status, created_at desc);

create table if not exists public.referral_attributions (
  referred_user_id uuid primary key references auth.users(id) on delete cascade,
  affiliate_user_id uuid not null references public.affiliate_profiles(user_id) on delete restrict,
  referral_code text not null,
  source text not null default 'signup'
    check (source in ('signup', 'link', 'manual', 'oauth')),
  status text not null default 'attributed'
    check (status in ('attributed', 'converted', 'flagged', 'rejected')),
  fraud_reason text,
  created_at timestamptz not null default now(),
  check (referred_user_id <> affiliate_user_id)
);

create index if not exists referral_attributions_affiliate_idx
  on public.referral_attributions (affiliate_user_id, created_at desc);

-- ---------------------------------------------------------------------------
-- 3. Cashback campaigns
-- ---------------------------------------------------------------------------
create table if not exists public.cashback_campaigns (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(btrim(title)) between 2 and 120),
  description text,
  reward_type text not null check (reward_type in ('percentage', 'fixed')),
  reward_bps integer not null default 0 check (reward_bps between 0 and 10000),
  reward_centavos integer not null default 0 check (reward_centavos >= 0),
  max_cashback_centavos integer check (max_cashback_centavos is null or max_cashback_centavos > 0),
  min_amount_centavos integer not null default 0 check (min_amount_centavos >= 0),
  eligible_plan_codes text[],
  starts_at timestamptz not null default now(),
  ends_at timestamptz,
  is_active boolean not null default true,
  priority integer not null default 0,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at is null or ends_at > starts_at),
  check (
    (reward_type = 'percentage' and reward_bps > 0)
    or (reward_type = 'fixed' and reward_centavos > 0)
  )
);

create index if not exists cashback_campaigns_active_idx
  on public.cashback_campaigns (is_active, priority desc, starts_at)
  where is_active;

-- ---------------------------------------------------------------------------
-- 4. Commissions & Cashback transactions (one per paid order max)
-- ---------------------------------------------------------------------------
create table if not exists public.affiliate_commissions (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.payment_orders(id) on delete restrict,
  affiliate_user_id uuid not null references public.affiliate_profiles(user_id) on delete restrict,
  referred_user_id uuid not null references auth.users(id) on delete restrict,
  plan_code text not null,
  order_amount_centavos integer not null check (order_amount_centavos > 0),
  commission_type text not null check (commission_type in ('percentage', 'fixed')),
  commission_bps integer,
  commission_centavos bigint not null check (commission_centavos >= 0),
  status text not null check (status in ('pending', 'approved', 'available', 'paid', 'reversed', 'rejected')),
  is_renewal boolean not null default false,
  fraud_flagged boolean not null default false,
  fraud_reason text,
  available_at timestamptz,
  approved_by uuid references auth.users(id) on delete set null,
  reversed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (affiliate_user_id <> referred_user_id)
);

create index if not exists affiliate_commissions_affiliate_idx
  on public.affiliate_commissions (affiliate_user_id, created_at desc);
create index if not exists affiliate_commissions_status_idx
  on public.affiliate_commissions (status, available_at);

create table if not exists public.cashback_transactions (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.payment_orders(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  campaign_id uuid references public.cashback_campaigns(id) on delete set null,
  plan_code text not null,
  order_amount_centavos integer not null check (order_amount_centavos > 0),
  cashback_centavos bigint not null check (cashback_centavos >= 0),
  status text not null check (status in ('pending', 'available', 'reversed', 'rejected')),
  fraud_flagged boolean not null default false,
  fraud_reason text,
  available_at timestamptz,
  reversed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists cashback_transactions_user_idx
  on public.cashback_transactions (user_id, created_at desc);
create index if not exists cashback_transactions_status_idx
  on public.cashback_transactions (status, available_at);

-- ---------------------------------------------------------------------------
-- 5. Wallets & Append-only Ledger
-- ---------------------------------------------------------------------------
create table if not exists public.user_wallets (
  user_id uuid primary key references auth.users(id) on delete cascade,
  lifetime_affiliate_centavos bigint not null default 0 check (lifetime_affiliate_centavos >= 0),
  pending_affiliate_centavos bigint not null default 0 check (pending_affiliate_centavos >= 0),
  available_affiliate_centavos bigint not null default 0 check (available_affiliate_centavos >= 0),
  paid_affiliate_centavos bigint not null default 0 check (paid_affiliate_centavos >= 0),
  pending_cashback_centavos bigint not null default 0 check (pending_cashback_centavos >= 0),
  available_cashback_centavos bigint not null default 0 check (available_cashback_centavos >= 0),
  outstanding_liability_centavos bigint not null default 0 check (outstanding_liability_centavos >= 0),
  updated_at timestamptz not null default now()
);

create table if not exists public.wallet_ledger_entries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  bucket text not null check (bucket in (
    'affiliate_pending', 'affiliate_available', 'affiliate_paid',
    'cashback_pending', 'cashback_available'
  )),
  entry_type text not null check (entry_type in (
    'commission_credit', 'commission_release', 'commission_reversal',
    'cashback_credit', 'cashback_release', 'cashback_reversal',
    'withdrawal_hold', 'withdrawal_payout', 'withdrawal_refund', 'adjustment'
  )),
  amount_centavos bigint not null check (amount_centavos <> 0),
  balance_after_centavos bigint not null check (balance_after_centavos >= 0),
  reference_type text not null,
  reference_id uuid,
  idempotency_key text not null unique,
  description text not null,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create index if not exists wallet_ledger_user_idx
  on public.wallet_ledger_entries (user_id, created_at desc);

-- ---------------------------------------------------------------------------
-- 6. Withdrawal requests, Fraud flags, Immutable Audit logs
-- ---------------------------------------------------------------------------
create table if not exists public.withdrawal_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  amount_centavos bigint not null check (amount_centavos > 0),
  source_bucket text not null default 'affiliate_available'
    check (source_bucket in ('affiliate_available', 'cashback_available')),
  payout_method text not null
    check (payout_method in ('gcash', 'maya', 'bank_transfer', 'manual')),
  payout_account_name text not null check (char_length(btrim(payout_account_name)) between 2 and 120),
  payout_account_number text not null check (char_length(btrim(payout_account_number)) between 4 and 64),
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'paid', 'rejected', 'cancelled')),
  idempotency_key text not null unique,
  admin_notes text,
  payout_reference text,
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  paid_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists withdrawal_requests_user_idx
  on public.withdrawal_requests (user_id, created_at desc);
create index if not exists withdrawal_requests_status_idx
  on public.withdrawal_requests (status, created_at desc);

create table if not exists public.affiliate_fraud_flags (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete set null,
  order_id uuid references public.payment_orders(id) on delete set null,
  flag_type text not null,
  severity text not null default 'medium' check (severity in ('low', 'medium', 'high')),
  details jsonb not null default '{}'::jsonb,
  status text not null default 'open' check (status in ('open', 'reviewed', 'dismissed', 'confirmed')),
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists affiliate_fraud_flags_status_idx
  on public.affiliate_fraud_flags (status, created_at desc);

create table if not exists public.financial_audit_logs (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references auth.users(id) on delete set null,
  action text not null,
  target_type text not null,
  target_id text,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists financial_audit_logs_created_idx
  on public.financial_audit_logs (created_at desc);

-- Immutability trigger for append-only ledger and audit log
create or replace function private.prevent_append_only_mutation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  raise exception 'Table %.% is append-only; UPDATE and DELETE are forbidden',
    tg_table_schema, tg_table_name using errcode = '42501';
end;
$$;

drop trigger if exists immutable_wallet_ledger on public.wallet_ledger_entries;
create trigger immutable_wallet_ledger
  before update or delete on public.wallet_ledger_entries
  for each row execute function private.prevent_append_only_mutation();

drop trigger if exists immutable_financial_audit_logs on public.financial_audit_logs;
create trigger immutable_financial_audit_logs
  before update or delete on public.financial_audit_logs
  for each row execute function private.prevent_append_only_mutation();

-- ---------------------------------------------------------------------------
-- 7. Row Level Security & Least-Privilege Grants
-- ---------------------------------------------------------------------------
alter table public.program_settings enable row level security;
alter table public.affiliate_profiles enable row level security;
alter table public.referral_attributions enable row level security;
alter table public.cashback_campaigns enable row level security;
alter table public.affiliate_commissions enable row level security;
alter table public.cashback_transactions enable row level security;
alter table public.user_wallets enable row level security;
alter table public.wallet_ledger_entries enable row level security;
alter table public.withdrawal_requests enable row level security;
alter table public.affiliate_fraud_flags enable row level security;
alter table public.financial_audit_logs enable row level security;

revoke all on
  public.program_settings,
  public.affiliate_profiles,
  public.referral_attributions,
  public.cashback_campaigns,
  public.affiliate_commissions,
  public.cashback_transactions,
  public.user_wallets,
  public.wallet_ledger_entries,
  public.withdrawal_requests,
  public.affiliate_fraud_flags,
  public.financial_audit_logs
  from public, anon, authenticated;

-- Helper: checks if caller is an active ADMIN
create or replace function private.is_active_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid())
      and p.role = 'ADMIN'
      and p.status = 'active'
  );
$$;

grant select on public.program_settings to authenticated;
grant select on public.affiliate_profiles to authenticated;
grant select on public.referral_attributions to authenticated;
grant select on public.cashback_campaigns to authenticated;
grant select on public.affiliate_commissions to authenticated;
grant select on public.cashback_transactions to authenticated;
grant select on public.user_wallets to authenticated;
grant select on public.wallet_ledger_entries to authenticated;
grant select on public.withdrawal_requests to authenticated;
grant select on public.affiliate_fraud_flags to authenticated;
grant select on public.financial_audit_logs to authenticated;

drop policy if exists "Authenticated read program settings" on public.program_settings;
create policy "Authenticated read program settings" on public.program_settings
  for select to authenticated using (true);

drop policy if exists "Users read own affiliate profile or admin" on public.affiliate_profiles;
create policy "Users read own affiliate profile or admin" on public.affiliate_profiles
  for select to authenticated
  using (user_id = (select auth.uid()) or (select private.is_active_admin()));

drop policy if exists "Users read own referrals or admin" on public.referral_attributions;
create policy "Users read own referrals or admin" on public.referral_attributions
  for select to authenticated
  using (
    affiliate_user_id = (select auth.uid())
    or referred_user_id = (select auth.uid())
    or (select private.is_active_admin())
  );

drop policy if exists "Read active cashback campaigns or admin" on public.cashback_campaigns;
create policy "Read active cashback campaigns or admin" on public.cashback_campaigns
  for select to authenticated
  using (
    (is_active and (ends_at is null or ends_at > now()))
    or (select private.is_active_admin())
  );

drop policy if exists "Users read own commissions or admin" on public.affiliate_commissions;
create policy "Users read own commissions or admin" on public.affiliate_commissions
  for select to authenticated
  using (affiliate_user_id = (select auth.uid()) or (select private.is_active_admin()));

drop policy if exists "Users read own cashback or admin" on public.cashback_transactions;
create policy "Users read own cashback or admin" on public.cashback_transactions
  for select to authenticated
  using (user_id = (select auth.uid()) or (select private.is_active_admin()));

drop policy if exists "Users read own wallet or admin" on public.user_wallets;
create policy "Users read own wallet or admin" on public.user_wallets
  for select to authenticated
  using (user_id = (select auth.uid()) or (select private.is_active_admin()));

drop policy if exists "Users read own ledger or admin" on public.wallet_ledger_entries;
create policy "Users read own ledger or admin" on public.wallet_ledger_entries
  for select to authenticated
  using (user_id = (select auth.uid()) or (select private.is_active_admin()));

drop policy if exists "Users read own withdrawals or admin" on public.withdrawal_requests;
create policy "Users read own withdrawals or admin" on public.withdrawal_requests
  for select to authenticated
  using (user_id = (select auth.uid()) or (select private.is_active_admin()));

drop policy if exists "Admins read fraud flags" on public.affiliate_fraud_flags;
create policy "Admins read fraud flags" on public.affiliate_fraud_flags
  for select to authenticated
  using ((select private.is_active_admin()));

drop policy if exists "Admins read financial audit logs" on public.financial_audit_logs;
create policy "Admins read financial audit logs" on public.financial_audit_logs
  for select to authenticated
  using ((select private.is_active_admin()));

-- ---------------------------------------------------------------------------
-- 8. Internal Wallet & Reward Helpers (private schema)
-- ---------------------------------------------------------------------------
create or replace function private.log_financial_audit(
  p_actor_id uuid,
  p_action text,
  p_target_type text,
  p_target_id text,
  p_details jsonb default '{}'::jsonb
) returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.financial_audit_logs (actor_id, action, target_type, target_id, details)
  values (p_actor_id, p_action, p_target_type, p_target_id, coalesce(p_details, '{}'::jsonb));
$$;

create or replace function private.apply_wallet_delta(
  p_user_id uuid,
  p_bucket text,
  p_entry_type text,
  p_delta bigint,
  p_reference_type text,
  p_reference_id uuid,
  p_idempotency_key text,
  p_description text,
  p_created_by uuid default null
) returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_wallet public.user_wallets;
  v_after bigint;
begin
  if p_delta = 0 then
    return false;
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('wallet:' || p_user_id::text, 0)
  );

  if exists (
    select 1 from public.wallet_ledger_entries
    where idempotency_key = p_idempotency_key
  ) then
    return false;
  end if;

  insert into public.user_wallets (user_id)
  values (p_user_id)
  on conflict (user_id) do nothing;

  select * into v_wallet
  from public.user_wallets
  where user_id = p_user_id
  for update;

  if p_bucket = 'affiliate_pending' then
    v_after := v_wallet.pending_affiliate_centavos + p_delta;
    if v_after < 0 then
      raise exception 'insufficient_affiliate_pending_balance' using errcode = '22023';
    end if;
    update public.user_wallets
    set pending_affiliate_centavos = v_after, updated_at = now()
    where user_id = p_user_id;
  elsif p_bucket = 'affiliate_available' then
    v_after := v_wallet.available_affiliate_centavos + p_delta;
    if v_after < 0 then
      raise exception 'insufficient_affiliate_available_balance' using errcode = '22023';
    end if;
    update public.user_wallets
    set available_affiliate_centavos = v_after, updated_at = now()
    where user_id = p_user_id;
  elsif p_bucket = 'affiliate_paid' then
    v_after := v_wallet.paid_affiliate_centavos + p_delta;
    if v_after < 0 then
      raise exception 'insufficient_affiliate_paid_balance' using errcode = '22023';
    end if;
    update public.user_wallets
    set paid_affiliate_centavos = v_after, updated_at = now()
    where user_id = p_user_id;
  elsif p_bucket = 'cashback_pending' then
    v_after := v_wallet.pending_cashback_centavos + p_delta;
    if v_after < 0 then
      raise exception 'insufficient_cashback_pending_balance' using errcode = '22023';
    end if;
    update public.user_wallets
    set pending_cashback_centavos = v_after, updated_at = now()
    where user_id = p_user_id;
  elsif p_bucket = 'cashback_available' then
    v_after := v_wallet.available_cashback_centavos + p_delta;
    if v_after < 0 then
      raise exception 'insufficient_cashback_available_balance' using errcode = '22023';
    end if;
    update public.user_wallets
    set available_cashback_centavos = v_after, updated_at = now()
    where user_id = p_user_id;
  else
    raise exception 'invalid_wallet_bucket' using errcode = '22023';
  end if;

  if p_entry_type = 'commission_credit' and p_delta > 0 then
    update public.user_wallets
    set lifetime_affiliate_centavos = lifetime_affiliate_centavos + p_delta,
        updated_at = now()
    where user_id = p_user_id;
  elsif p_entry_type = 'commission_reversal' and p_delta < 0 then
    update public.user_wallets
    set lifetime_affiliate_centavos = greatest(0, lifetime_affiliate_centavos + p_delta),
        updated_at = now()
    where user_id = p_user_id;
  end if;

  insert into public.wallet_ledger_entries (
    user_id, bucket, entry_type, amount_centavos, balance_after_centavos,
    reference_type, reference_id, idempotency_key, description, created_by
  ) values (
    p_user_id, p_bucket, p_entry_type, p_delta, v_after,
    p_reference_type, p_reference_id, p_idempotency_key, p_description, p_created_by
  );

  return true;
end;
$$;

-- Processes affiliate commission and cashback for a verified paid order.
create or replace function private.process_rewards_for_paid_order(p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.payment_orders;
  v_settings public.program_settings;
  v_attr public.referral_attributions;
  v_aff public.affiliate_profiles;
  v_is_renewal boolean;
  v_prior_revocations integer;
  v_suspicious boolean := false;
  v_suspicious_reason text := null;
  v_comm_type text;
  v_comm_bps integer;
  v_comm_centavos bigint := 0;
  v_comm_status text;
  v_avail_at timestamptz;
  v_comm_id uuid;
  v_campaign public.cashback_campaigns;
  v_cb_centavos bigint := 0;
  v_cb_status text;
  v_cb_id uuid;
  v_commission_created boolean := false;
begin
  select * into v_order from public.payment_orders where id = p_order_id;
  if not found or v_order.status <> 'paid' then
    return;
  end if;

  -- Safety guard: mock orders in live mode never grant rewards.
  if v_order.provider = 'mock' and v_order.mode = 'live' then
    return;
  end if;

  select * into v_settings from public.program_settings where id = 1;
  if not found then
    return;
  end if;

  -- Fraud signal: repeated refund/dispute exploitation by buyer in last 30d.
  select count(*)::integer into v_prior_revocations
  from public.payment_revocations r
  join public.payment_orders o on o.paymongo_payment_id = r.payment_id
  where o.user_id = v_order.user_id
    and r.created_at >= now() - interval '30 days';

  if v_prior_revocations >= 2 then
    v_suspicious := true;
    v_suspicious_reason := 'repeated_refund_history';
    insert into public.affiliate_fraud_flags (user_id, order_id, flag_type, severity, details)
    values (
      v_order.user_id, v_order.id, 'repeated_refund_exploitation', 'high',
      jsonb_build_object('prior_revocations_30d', v_prior_revocations)
    );
  end if;

  -- 1. Affiliate commission
  if v_settings.affiliate_enabled then
    select * into v_attr
    from public.referral_attributions
    where referred_user_id = v_order.user_id
      and status in ('attributed', 'converted');

    if found then
      select * into v_aff
      from public.affiliate_profiles
      where user_id = v_attr.affiliate_user_id
        and status = 'active';

      if found and v_aff.user_id <> v_order.user_id then
        v_is_renewal := exists (
          select 1 from public.payment_orders o2
          where o2.user_id = v_order.user_id
            and o2.status = 'paid'
            and o2.id <> v_order.id
        );

        if not v_is_renewal or v_settings.commission_applies_to_renewals then
          v_comm_type := coalesce(v_aff.custom_commission_type, v_settings.default_commission_type);
          if v_comm_type = 'percentage' then
            v_comm_bps := coalesce(v_aff.custom_commission_bps, v_settings.default_commission_bps);
            v_comm_centavos := (v_order.amount_centavos::bigint * v_comm_bps::bigint) / 10000;
          else
            v_comm_bps := null;
            v_comm_centavos := coalesce(v_aff.custom_commission_centavos, v_settings.default_commission_centavos);
          end if;

          if v_comm_centavos > 0 then
            if v_suspicious then
              v_comm_status := 'pending';
              v_avail_at := null;
            elsif v_settings.commission_holding_days > 0 then
              v_comm_status := 'pending';
              v_avail_at := now() + make_interval(days => v_settings.commission_holding_days);
            else
              v_comm_status := 'available';
              v_avail_at := now();
            end if;

            insert into public.affiliate_commissions (
              order_id, affiliate_user_id, referred_user_id, plan_code,
              order_amount_centavos, commission_type, commission_bps,
              commission_centavos, status, is_renewal, fraud_flagged,
              fraud_reason, available_at
            ) values (
              v_order.id, v_aff.user_id, v_order.user_id, v_order.plan_code,
              v_order.amount_centavos, v_comm_type, v_comm_bps,
              v_comm_centavos, v_comm_status, v_is_renewal, v_suspicious,
              v_suspicious_reason, v_avail_at
            )
            on conflict (order_id) do nothing
            returning id into v_comm_id;

            if v_comm_id is not null then
              v_commission_created := true;
              update public.referral_attributions
              set status = 'converted'
              where referred_user_id = v_order.user_id and status = 'attributed';

              perform private.apply_wallet_delta(
                v_aff.user_id,
                case when v_comm_status = 'available' then 'affiliate_available' else 'affiliate_pending' end,
                'commission_credit',
                v_comm_centavos,
                'affiliate_commission',
                v_comm_id,
                'comm_credit:' || v_order.id::text,
                'Affiliate commission for order ' || v_order.plan_code,
                null
              );
            end if;
          end if;
        end if;
      end if;
    end if;
  end if;

  -- 2. Cashback
  if v_settings.cashback_enabled and (v_settings.allow_cashback_with_affiliate or not v_commission_created) then
    select * into v_campaign
    from public.cashback_campaigns c
    where c.is_active = true
      and c.starts_at <= now()
      and (c.ends_at is null or c.ends_at > now())
      and v_order.amount_centavos >= c.min_amount_centavos
      and (
        c.eligible_plan_codes is null
        or cardinality(c.eligible_plan_codes) = 0
        or v_order.plan_code = any(c.eligible_plan_codes)
      )
    order by c.priority desc, c.created_at desc
    limit 1;

    if found then
      if v_campaign.reward_type = 'percentage' then
        v_cb_centavos := (v_order.amount_centavos::bigint * v_campaign.reward_bps::bigint) / 10000;
      else
        v_cb_centavos := v_campaign.reward_centavos::bigint;
      end if;

      if v_campaign.max_cashback_centavos is not null then
        v_cb_centavos := least(v_cb_centavos, v_campaign.max_cashback_centavos::bigint);
      end if;
      v_cb_centavos := least(v_cb_centavos, v_order.amount_centavos::bigint);

      if v_cb_centavos > 0 then
        if v_suspicious then
          v_cb_status := 'pending';
          v_avail_at := null;
        elsif v_settings.cashback_holding_days > 0 then
          v_cb_status := 'pending';
          v_avail_at := now() + make_interval(days => v_settings.cashback_holding_days);
        else
          v_cb_status := 'available';
          v_avail_at := now();
        end if;

        insert into public.cashback_transactions (
          order_id, user_id, campaign_id, plan_code, order_amount_centavos,
          cashback_centavos, status, fraud_flagged, fraud_reason, available_at
        ) values (
          v_order.id, v_order.user_id, v_campaign.id, v_order.plan_code,
          v_order.amount_centavos, v_cb_centavos, v_cb_status, v_suspicious,
          v_suspicious_reason, v_avail_at
        )
        on conflict (order_id) do nothing
        returning id into v_cb_id;

        if v_cb_id is not null then
          perform private.apply_wallet_delta(
            v_order.user_id,
            case when v_cb_status = 'available' then 'cashback_available' else 'cashback_pending' end,
            'cashback_credit',
            v_cb_centavos,
            'cashback_transaction',
            v_cb_id,
            'cb_credit:' || v_order.id::text,
            'Cashback for ' || v_campaign.title,
            null
          );
        end if;
      end if;
    end if;
  end if;
end;
$$;

-- Reverses affiliate commission and cashback when an order is refunded/disputed.
create or replace function private.reverse_rewards_for_order(
  p_order_id uuid,
  p_reason text,
  p_event_id text
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_comm public.affiliate_commissions;
  v_cb public.cashback_transactions;
  v_wallet public.user_wallets;
  v_recoverable bigint;
  v_shortfall bigint;
begin
  -- Reverse affiliate commission
  select * into v_comm
  from public.affiliate_commissions
  where order_id = p_order_id
  for update;

  if found and v_comm.status not in ('reversed', 'rejected') then
    if v_comm.status = 'pending' then
      perform private.apply_wallet_delta(
        v_comm.affiliate_user_id, 'affiliate_pending', 'commission_reversal',
        -v_comm.commission_centavos, 'affiliate_commission', v_comm.id,
        'comm_rev:' || p_order_id::text,
        'Commission reversed (' || p_reason || ')', null
      );
    elsif v_comm.status in ('approved', 'available', 'paid') then
      perform pg_advisory_xact_lock(
        hashtextextended('wallet:' || v_comm.affiliate_user_id::text, 0)
      );
      insert into public.user_wallets (user_id)
      values (v_comm.affiliate_user_id)
      on conflict (user_id) do nothing;
      select * into v_wallet
      from public.user_wallets
      where user_id = v_comm.affiliate_user_id
      for update;

      v_recoverable := least(
        coalesce(v_wallet.available_affiliate_centavos, 0),
        v_comm.commission_centavos
      );
      v_shortfall := v_comm.commission_centavos - v_recoverable;

      if v_recoverable > 0 then
        perform private.apply_wallet_delta(
          v_comm.affiliate_user_id, 'affiliate_available', 'commission_reversal',
          -v_recoverable, 'affiliate_commission', v_comm.id,
          'comm_rev:' || p_order_id::text,
          'Commission reversed (' || p_reason || ')', null
        );
      end if;

      if v_shortfall > 0 then
        update public.user_wallets
        set outstanding_liability_centavos = outstanding_liability_centavos + v_shortfall,
            lifetime_affiliate_centavos = greatest(0, lifetime_affiliate_centavos - v_shortfall),
            updated_at = now()
        where user_id = v_comm.affiliate_user_id;

        insert into public.affiliate_fraud_flags (user_id, order_id, flag_type, severity, details)
        values (
          v_comm.affiliate_user_id, p_order_id,
          case when v_comm.status = 'paid' then 'reversal_after_payout' else 'reversal_after_withdrawal' end,
          'high',
          jsonb_build_object(
            'commission_centavos', v_comm.commission_centavos,
            'recovered_centavos', v_recoverable,
            'outstanding_liability_centavos', v_shortfall,
            'event_id', p_event_id
          )
        );
        perform private.log_financial_audit(
          null, 'affiliate_liability_recorded', 'user_wallet', v_comm.affiliate_user_id::text,
          jsonb_build_object('order_id', p_order_id, 'shortfall_centavos', v_shortfall)
        );
      end if;
    end if;

    update public.affiliate_commissions
    set status = 'reversed', reversed_at = now(), updated_at = now()
    where id = v_comm.id;
  end if;

  -- Reverse cashback
  select * into v_cb
  from public.cashback_transactions
  where order_id = p_order_id
  for update;

  if found and v_cb.status not in ('reversed', 'rejected') then
    if v_cb.status = 'pending' then
      perform private.apply_wallet_delta(
        v_cb.user_id, 'cashback_pending', 'cashback_reversal',
        -v_cb.cashback_centavos, 'cashback_transaction', v_cb.id,
        'cb_rev:' || p_order_id::text,
        'Cashback reversed (' || p_reason || ')', null
      );
    elsif v_cb.status = 'available' then
      select * into v_wallet from public.user_wallets where user_id = v_cb.user_id;
      if coalesce(v_wallet.available_cashback_centavos, 0) >= v_cb.cashback_centavos then
        perform private.apply_wallet_delta(
          v_cb.user_id, 'cashback_available', 'cashback_reversal',
          -v_cb.cashback_centavos, 'cashback_transaction', v_cb.id,
          'cb_rev:' || p_order_id::text,
          'Cashback reversed (' || p_reason || ')', null
        );
      else
        insert into public.affiliate_fraud_flags (user_id, order_id, flag_type, severity, details)
        values (
          v_cb.user_id, p_order_id, 'cashback_reversal_shortfall', 'high',
          jsonb_build_object('cashback_centavos', v_cb.cashback_centavos, 'event_id', p_event_id)
        );
      end if;
    end if;

    update public.cashback_transactions
    set status = 'reversed', reversed_at = now(), updated_at = now()
    where id = v_cb.id;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 9. Hook into fulfill_payment() & record_payment_revocation()
-- ---------------------------------------------------------------------------
create or replace function public.fulfill_payment(
  p_event_id text,
  p_event_type text,
  p_livemode boolean,
  p_session_id text,
  p_reference text,
  p_payment_id text,
  p_amount integer,
  p_currency text,
  p_payment_status text,
  p_payment_method text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.payment_orders;
  v_outcome text;
  v_current timestamptz;
  v_starts timestamptz;
  v_ends timestamptz;
begin
  if p_event_id is null or btrim(p_event_id) = '' then
    raise exception 'event id is required' using errcode = '22023';
  end if;

  insert into public.payment_webhook_events
    (event_id, event_type, livemode, outcome)
  values (p_event_id, p_event_type, p_livemode, 'processing')
  on conflict (event_id) do nothing;
  if not found then
    return jsonb_build_object('outcome', 'duplicate_event');
  end if;

  select * into v_order
  from public.payment_orders
  where checkout_session_id = p_session_id
  for update;

  if not found then
    v_outcome := 'unknown_order';
  elsif v_order.provider = 'mock' and p_livemode then
    v_outcome := 'rejected_mock_in_live';
  elsif v_order.mode is distinct from (case when p_livemode then 'live'
                                            else 'test' end) then
    v_outcome := 'rejected_mode_mismatch';
  elsif p_reference is distinct from v_order.id::text then
    v_outcome := 'rejected_reference_mismatch';
  elsif p_amount is distinct from v_order.amount_centavos then
    v_outcome := 'rejected_amount_mismatch';
  elsif upper(coalesce(p_currency, '')) <> v_order.currency then
    v_outcome := 'rejected_currency_mismatch';
  elsif lower(coalesce(p_payment_status, '')) <> 'paid' then
    v_outcome := 'rejected_not_paid';
  elsif v_order.status = 'paid' then
    v_outcome := 'already_paid';
  elsif p_payment_id is not null and exists (
    select 1 from public.payment_orders
    where paymongo_payment_id = p_payment_id and id <> v_order.id
  ) then
    v_outcome := 'rejected_payment_reused';
  else
    update public.payment_orders
    set status = 'paid',
        paid_at = now(),
        paymongo_payment_id = coalesce(p_payment_id, paymongo_payment_id),
        payment_method = p_payment_method,
        paid_after_expiry = (status = 'expired' or expires_at < now())
    where id = v_order.id;

    if v_order.kind = 'subscription' then
      perform pg_advisory_xact_lock(
        hashtextextended('subscription:' || v_order.user_id::text, 0)
      );

      select expires_at into v_current
      from public.user_subscriptions
      where user_id = v_order.user_id
      for update;

      v_starts := greatest(coalesce(v_current, now()), now());
      v_ends := v_starts + make_interval(months => v_order.duration_months);

      insert into public.subscription_grants
        (order_id, user_id, starts_at, ends_at, months)
      values (v_order.id, v_order.user_id, v_starts, v_ends,
              v_order.duration_months);

      insert into public.user_subscriptions (user_id, expires_at)
      values (v_order.user_id, v_ends)
      on conflict (user_id) do update
        set expires_at = excluded.expires_at, updated_at = now();
    else
      insert into public.user_entitlements (user_id, kind, source_order_id)
      values (v_order.user_id, v_order.kind, v_order.id)
      on conflict do nothing;
    end if;

    -- Generate affiliate commission and cashback atomically
    perform private.process_rewards_for_paid_order(v_order.id);

    v_outcome := 'granted';
  end if;

  update public.payment_webhook_events
  set outcome = v_outcome, order_id = v_order.id
  where event_id = p_event_id;

  return jsonb_build_object('outcome', v_outcome, 'order_id', v_order.id);
end;
$$;

create or replace function public.record_payment_revocation(
  p_event_id text, p_event_type text, p_livemode boolean,
  p_payment_id text, p_resource_id text, p_amount integer,
  p_currency text, p_occurred_at timestamptz
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_order public.payment_orders;
  v_outcome text;
  v_kind text;
begin
  if p_event_id is null or p_event_id !~ '^evt_' or
     p_livemode is null or
     p_event_type not in ('payment.refund.updated', 'payment.refunded',
                          'dispute.created') or
     p_occurred_at is null or p_occurred_at > now() + interval '5 minutes' then
    raise exception 'invalid reversal event' using errcode = '22023';
  end if;
  insert into public.payment_webhook_events
    (event_id, event_type, livemode, outcome)
  values (p_event_id, p_event_type, p_livemode, 'processing')
  on conflict (event_id) do nothing;
  if not found then
    return jsonb_build_object('outcome', 'duplicate_event');
  end if;

  if p_payment_id is null or p_payment_id !~ '^pay_' or
     p_resource_id is null or btrim(p_resource_id) = '' or
     p_amount is null or p_amount <= 0 or upper(coalesce(p_currency,'')) <> 'PHP' then
    v_outcome := 'unresolved_reversal';
  else
    select * into v_order from public.payment_orders
    where paymongo_payment_id = p_payment_id for update;
    if found and v_order.mode is distinct from
       (case when p_livemode then 'live' else 'test' end) then
      v_outcome := 'rejected_mode_mismatch';
    elsif found and p_event_type <> 'dispute.created' and
          v_order.amount_centavos <> p_amount then
      v_outcome := 'partial_or_mismatched_amount';
      insert into public.affiliate_fraud_flags (user_id, order_id, flag_type, severity, details)
      values (
        v_order.user_id, v_order.id, 'partial_refund_review', 'medium',
        jsonb_build_object(
          'order_amount_centavos', v_order.amount_centavos,
          'refund_amount_centavos', p_amount,
          'event_id', p_event_id
        )
      );
    else
      v_kind := case when p_event_type = 'dispute.created' then 'dispute'
                     else 'full_refund' end;
      insert into public.payment_revocations
        (event_id, payment_id, livemode, kind, amount_centavos, currency,
         resource_id, occurred_at)
      values (p_event_id, p_payment_id, p_livemode, v_kind,
              p_amount, 'PHP', p_resource_id, p_occurred_at);
      if v_order.id is not null then
        if v_order.kind = 'subscription' then
          perform private.rebalance_subscription_after_revocation(v_order.user_id);
        end if;
        perform private.reverse_rewards_for_order(v_order.id, v_kind, p_event_id);
      end if;
      v_outcome := case when v_order.id is not null then 'revoked'
                        else 'pending_payment_match' end;
    end if;
  end if;
  update public.payment_webhook_events
  set outcome = v_outcome, order_id = v_order.id
  where event_id = p_event_id;
  return jsonb_build_object('outcome', v_outcome);
end;
$$;

-- ---------------------------------------------------------------------------
-- 10. Referral Attribution at Signup & Client RPCs
-- ---------------------------------------------------------------------------
create or replace function private.try_attribute_referral(
  p_referred_user_id uuid,
  p_raw_code text,
  p_source text default 'signup'
) returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code text := upper(btrim(coalesce(p_raw_code, '')));
  v_aff public.affiliate_profiles;
  v_settings public.program_settings;
begin
  if v_code = '' or p_referred_user_id is null then
    return false;
  end if;

  select * into v_settings from public.program_settings where id = 1;
  if not found or not v_settings.affiliate_enabled then
    return false;
  end if;

  select * into v_aff
  from public.affiliate_profiles
  where referral_code = v_code and status = 'active';

  if not found or v_aff.user_id = p_referred_user_id then
    return false;
  end if;

  insert into public.referral_attributions (
    referred_user_id, affiliate_user_id, referral_code, source
  ) values (
    p_referred_user_id, v_aff.user_id, v_aff.referral_code, p_source
  )
  on conflict (referred_user_id) do nothing;

  return found;
end;
$$;

-- Patch handle_new_user() to attribute referral_code if present in metadata,
-- without ever blocking account creation if the code is invalid.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_username text := left(nullif(btrim(meta ->> 'username'), ''), 100);
  v_age integer;
  v_course integer;
  v_exam timestamptz;
  v_constraint text;
  v_column text;
begin
  if btrim(coalesce(meta ->> 'age', '')) ~ '^[0-9]{1,9}$' then
    v_age := btrim(meta ->> 'age')::integer;
  end if;
  if btrim(coalesce(meta ->> 'courseId', '')) ~ '^[0-9]{1,9}$' then
    v_course := btrim(meta ->> 'courseId')::integer;
  end if;

  begin
    v_exam := nullif(btrim(meta ->> 'date_of_examination'), '')::timestamptz;
  exception when others then
    v_exam := null;
  end;

  if v_username is null then
    v_username := left(
      coalesce(nullif(split_part(coalesce(new.email, ''), '@', 1), ''), 'user'),
      90) || '_' || substr(replace(new.id::text, '-', ''), 1, 6);
  elsif exists (
    select 1 from public.profiles p
    where lower(btrim(p.username)) = lower(v_username) and p.id <> new.id
  ) then
    raise exception 'username already taken'
      using errcode = '23505', constraint = 'profiles_username_key';
  end if;

  insert into public.profiles (id, first_name, middle_name, last_name, bio,
    age, username, email, role, status, profile_image, course_id,
    university, purpose, mantra, date_of_examination)
  values (new.id,
    left(meta ->> 'first_name', 100),
    left(meta ->> 'middle_name', 100),
    left(meta ->> 'last_name', 255),
    meta ->> 'bio',
    v_age,
    v_username,
    left(new.email, 255),
    'USER', 'active',
    left(meta ->> 'profile_image', 255),
    v_course,
    left(meta ->> 'university', 255),
    left(meta ->> 'purpose', 255),
    meta ->> 'mantra',
    v_exam);

  if nullif(btrim(meta ->> 'referral_code'), '') is not null then
    perform private.try_attribute_referral(new.id, meta ->> 'referral_code', 'signup');
  end if;

  return new;
exception when others then
  get stacked diagnostics v_constraint = constraint_name, v_column = column_name;
  raise exception
    'handle_new_user failed: sqlstate=% constraint=% column=% message=%',
    sqlstate, coalesce(v_constraint, '-'), coalesce(v_column, '-'), sqlerrm
    using errcode = sqlstate;
end;
$$;

-- Validates a referral code during signup (callable by anon & authenticated).
create or replace function public.validate_referral_code(p_code text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when not coalesce((select affiliate_enabled from public.program_settings where id = 1), false)
      then jsonb_build_object('valid', false, 'reason', 'program_disabled')
    when exists (
      select 1 from public.affiliate_profiles a
      where a.referral_code = upper(btrim(coalesce(p_code, '')))
        and a.status = 'active'
        and a.user_id is distinct from (select auth.uid())
    )
      then jsonb_build_object('valid', true, 'code', upper(btrim(p_code)))
    when exists (
      select 1 from public.affiliate_profiles a
      where a.referral_code = upper(btrim(coalesce(p_code, '')))
        and a.user_id = (select auth.uid())
    )
      then jsonb_build_object('valid', false, 'reason', 'self_referral')
    else jsonb_build_object('valid', false, 'reason', 'not_found')
  end;
$$;

-- Post-signup referral attribution (e.g. OAuth or deep link before first purchase).
create or replace function public.apply_referral_code(p_code text, p_source text default 'link')
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_code text := upper(btrim(coalesce(p_code, '')));
  v_aff public.affiliate_profiles;
  v_settings public.program_settings;
begin
  if v_uid is null then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;
  if p_source not in ('signup', 'link', 'manual', 'oauth') then
    raise exception 'invalid_source' using errcode = '22023';
  end if;

  select * into v_settings from public.program_settings where id = 1;
  if not found or not v_settings.affiliate_enabled then
    return jsonb_build_object('applied', false, 'reason', 'program_disabled');
  end if;

  if exists (select 1 from public.referral_attributions where referred_user_id = v_uid) then
    return jsonb_build_object('applied', false, 'reason', 'already_attributed');
  end if;

  if exists (select 1 from public.payment_orders where user_id = v_uid and status = 'paid') then
    return jsonb_build_object('applied', false, 'reason', 'already_purchased');
  end if;

  select * into v_aff
  from public.affiliate_profiles
  where referral_code = v_code and status = 'active';
  if not found then
    return jsonb_build_object('applied', false, 'reason', 'not_found');
  end if;
  if v_aff.user_id = v_uid then
    return jsonb_build_object('applied', false, 'reason', 'self_referral');
  end if;

  insert into public.referral_attributions (
    referred_user_id, affiliate_user_id, referral_code, source
  ) values (
    v_uid, v_aff.user_id, v_aff.referral_code, p_source
  ) on conflict (referred_user_id) do nothing;

  return jsonb_build_object('applied', true, 'code', v_aff.referral_code);
end;
$$;

-- Registers or returns the caller's affiliate profile and unique referral code.
create or replace function public.enroll_affiliate(p_preferred_code text default null)
returns public.affiliate_profiles
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_existing public.affiliate_profiles;
  v_settings public.program_settings;
  v_code text;
  v_status text;
  v_try integer := 0;
begin
  if v_uid is null then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;

  select * into v_existing from public.affiliate_profiles where user_id = v_uid;
  if found then
    return v_existing;
  end if;

  select * into v_settings from public.program_settings where id = 1;
  if not found or not v_settings.affiliate_enabled then
    raise exception 'affiliate_program_disabled' using errcode = 'P0001';
  end if;

  v_status := case when v_settings.auto_approve_affiliates then 'active' else 'pending' end;

  if nullif(btrim(coalesce(p_preferred_code, '')), '') is not null then
    v_code := upper(regexp_replace(btrim(p_preferred_code), '[^A-Za-z0-9]', '', 'g'));
    if v_code !~ '^[A-Z0-9]{6,16}$' then
      raise exception 'invalid_referral_code_format' using errcode = '22023';
    end if;
    if exists (select 1 from public.affiliate_profiles where referral_code = v_code) then
      raise exception 'referral_code_taken' using errcode = '23505';
    end if;
  else
    loop
      v_try := v_try + 1;
      v_code := 'ACH' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 7));
      exit when not exists (select 1 from public.affiliate_profiles where referral_code = v_code)
             or v_try >= 10;
    end loop;
  end if;

  insert into public.affiliate_profiles (
    user_id, referral_code, status,
    approved_at
  ) values (
    v_uid, v_code, v_status,
    case when v_status = 'active' then now() else null end
  )
  on conflict (user_id) do nothing
  returning * into v_existing;

  if v_existing.user_id is null then
    select * into v_existing from public.affiliate_profiles where user_id = v_uid;
  else
    insert into public.user_wallets (user_id) values (v_uid) on conflict do nothing;
    perform private.log_financial_audit(
      v_uid, 'affiliate_enrolled', 'affiliate_profile', v_uid::text,
      jsonb_build_object('referral_code', v_existing.referral_code, 'status', v_existing.status)
    );
  end if;

  return v_existing;
end;
$$;

-- Releases matured pending commissions and cashback whose holding period has elapsed.
-- Automatically offsets any outstanding post-payout liability before crediting available balance.
create or replace function private.release_matured_rewards_for(p_user_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_comm record;
  v_cb record;
  v_wallet public.user_wallets;
  v_offset bigint;
  v_net bigint;
  v_settled integer := 0;
begin
  for v_comm in
    select id, affiliate_user_id, commission_centavos, plan_code
    from public.affiliate_commissions
    where affiliate_user_id = p_user_id
      and status = 'pending'
      and not fraud_flagged
      and available_at is not null
      and available_at <= now()
    for update
  loop
    perform private.apply_wallet_delta(
      v_comm.affiliate_user_id, 'affiliate_pending', 'commission_release',
      -v_comm.commission_centavos, 'affiliate_commission', v_comm.id,
      'comm_rel_out:' || v_comm.id::text,
      'Commission matured (' || v_comm.plan_code || ')', null
    );

    select * into v_wallet
    from public.user_wallets
    where user_id = v_comm.affiliate_user_id
    for update;

    v_offset := least(
      coalesce(v_wallet.outstanding_liability_centavos, 0),
      v_comm.commission_centavos
    );
    v_net := v_comm.commission_centavos - v_offset;

    if v_offset > 0 then
      update public.user_wallets
      set outstanding_liability_centavos = outstanding_liability_centavos - v_offset,
          updated_at = now()
      where user_id = v_comm.affiliate_user_id;

      perform private.log_financial_audit(
        null, 'liability_offset_on_settlement', 'affiliate_commission', v_comm.id::text,
        jsonb_build_object('offset_centavos', v_offset, 'net_available_centavos', v_net)
      );
    end if;

    if v_net > 0 then
      perform private.apply_wallet_delta(
        v_comm.affiliate_user_id, 'affiliate_available', 'commission_release',
        v_net, 'affiliate_commission', v_comm.id,
        'comm_rel_in:' || v_comm.id::text,
        'Commission available (' || v_comm.plan_code || ')', null
      );
    end if;

    update public.affiliate_commissions
    set status = 'available', updated_at = now()
    where id = v_comm.id;
    v_settled := v_settled + 1;
  end loop;

  for v_cb in
    select id, user_id, cashback_centavos, plan_code
    from public.cashback_transactions
    where user_id = p_user_id
      and status = 'pending'
      and not fraud_flagged
      and available_at is not null
      and available_at <= now()
    for update
  loop
    perform private.apply_wallet_delta(
      v_cb.user_id, 'cashback_pending', 'cashback_release',
      -v_cb.cashback_centavos, 'cashback_transaction', v_cb.id,
      'cb_rel_out:' || v_cb.id::text,
      'Cashback matured (' || v_cb.plan_code || ')', null
    );
    perform private.apply_wallet_delta(
      v_cb.user_id, 'cashback_available', 'cashback_release',
      v_cb.cashback_centavos, 'cashback_transaction', v_cb.id,
      'cb_rel_in:' || v_cb.id::text,
      'Cashback available (' || v_cb.plan_code || ')', null
    );
    update public.cashback_transactions
    set status = 'available', updated_at = now()
    where id = v_cb.id;
    v_settled := v_settled + 1;
  end loop;

  return v_settled;
end;
$$;

-- Batch settlement endpoint for scheduled jobs or admin trigger.
create or replace function public.settle_matured_rewards()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid;
  v_total integer := 0;
begin
  if current_user <> 'service_role' and not private.is_active_admin() then
    raise exception 'admin_or_service_role_required' using errcode = '42501';
  end if;

  for v_uid in
    select distinct user_id from (
      select affiliate_user_id as user_id
      from public.affiliate_commissions
      where status = 'pending' and not fraud_flagged
        and available_at is not null and available_at <= now()
      union
      select user_id
      from public.cashback_transactions
      where status = 'pending' and not fraud_flagged
        and available_at is not null and available_at <= now()
    ) pending_users
  loop
    v_total := v_total + private.release_matured_rewards_for(v_uid);
  end loop;

  return v_total;
end;
$$;

-- Returns caller's wallet summary, releasing any matured commissions first.
create or replace function public.get_my_wallet_summary()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_wallet public.user_wallets;
  v_settings public.program_settings;
begin
  if v_uid is null then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;

  perform private.release_matured_rewards_for(v_uid);

  insert into public.user_wallets (user_id) values (v_uid) on conflict do nothing;
  select * into v_wallet from public.user_wallets where user_id = v_uid;
  select * into v_settings from public.program_settings where id = 1;

  return jsonb_build_object(
    'lifetime_affiliate_centavos', v_wallet.lifetime_affiliate_centavos,
    'pending_affiliate_centavos', v_wallet.pending_affiliate_centavos,
    'available_affiliate_centavos', v_wallet.available_affiliate_centavos,
    'paid_affiliate_centavos', v_wallet.paid_affiliate_centavos,
    'pending_cashback_centavos', v_wallet.pending_cashback_centavos,
    'available_cashback_centavos', v_wallet.available_cashback_centavos,
    'outstanding_liability_centavos', v_wallet.outstanding_liability_centavos,
    'min_withdrawal_centavos', v_settings.min_withdrawal_centavos,
    'cashback_withdrawable', v_settings.cashback_withdrawable,
    'payout_provider_enabled', v_settings.payout_provider_enabled
  );
end;
$$;

-- Submits a withdrawal request with atomic balance hold & idempotency.
create or replace function public.request_withdrawal(
  p_amount_centavos bigint,
  p_payout_method text,
  p_account_name text,
  p_account_number text,
  p_idempotency_key text,
  p_source_bucket text default 'affiliate_available'
) returns public.withdrawal_requests
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_settings public.program_settings;
  v_existing public.withdrawal_requests;
  v_req public.withdrawal_requests;
  v_wallet public.user_wallets;
  v_open_count integer;
begin
  if v_uid is null then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    raise exception 'idempotency_key_required' using errcode = '22023';
  end if;
  if p_payout_method not in ('gcash', 'maya', 'bank_transfer', 'manual') then
    raise exception 'invalid_payout_method' using errcode = '22023';
  end if;
  if p_source_bucket not in ('affiliate_available', 'cashback_available') then
    raise exception 'invalid_source_bucket' using errcode = '22023';
  end if;
  if char_length(btrim(coalesce(p_account_name, ''))) < 2 or
     char_length(btrim(coalesce(p_account_number, ''))) < 4 then
    raise exception 'invalid_payout_account' using errcode = '22023';
  end if;

  select * into v_existing
  from public.withdrawal_requests
  where idempotency_key = p_idempotency_key and user_id = v_uid;
  if found then
    return v_existing;
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('wallet:' || v_uid::text, 0)
  );

  perform private.release_matured_rewards_for(v_uid);

  select * into v_settings from public.program_settings where id = 1;
  if p_source_bucket = 'cashback_available' and not v_settings.cashback_withdrawable then
    raise exception 'cashback_not_withdrawable' using errcode = '42501';
  end if;
  if p_amount_centavos is null or p_amount_centavos < v_settings.min_withdrawal_centavos then
    raise exception 'below_minimum_withdrawal' using errcode = '22023';
  end if;

  select count(*)::integer into v_open_count
  from public.withdrawal_requests
  where user_id = v_uid and status in ('pending', 'approved');
  if v_open_count >= 3 then
    raise exception 'too_many_pending_withdrawals' using errcode = '22023';
  end if;

  insert into public.user_wallets (user_id) values (v_uid) on conflict do nothing;
  select * into v_wallet from public.user_wallets where user_id = v_uid for update;

  if p_source_bucket = 'affiliate_available' and v_wallet.available_affiliate_centavos < p_amount_centavos then
    raise exception 'insufficient_balance' using errcode = '22023';
  elsif p_source_bucket = 'cashback_available' and v_wallet.available_cashback_centavos < p_amount_centavos then
    raise exception 'insufficient_balance' using errcode = '22023';
  end if;

  insert into public.withdrawal_requests (
    user_id, amount_centavos, source_bucket, payout_method,
    payout_account_name, payout_account_number, status, idempotency_key
  ) values (
    v_uid, p_amount_centavos, p_source_bucket, p_payout_method,
    btrim(p_account_name), btrim(p_account_number), 'pending', p_idempotency_key
  ) returning * into v_req;

  perform private.apply_wallet_delta(
    v_uid, p_source_bucket, 'withdrawal_hold', -p_amount_centavos,
    'withdrawal_request', v_req.id, 'wd_hold:' || v_req.id::text,
    'Withdrawal request hold (' || p_payout_method || ')', v_uid
  );

  perform private.log_financial_audit(
    v_uid, 'withdrawal_requested', 'withdrawal_request', v_req.id::text,
    jsonb_build_object('amount_centavos', p_amount_centavos, 'method', p_payout_method)
  );

  return v_req;
end;
$$;

-- ---------------------------------------------------------------------------
-- 11. Admin RPCs (strictly gated by private.is_active_admin())
-- ---------------------------------------------------------------------------
create or replace function public.admin_update_program_settings(p_patch jsonb)
returns public.program_settings
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_row public.program_settings;
begin
  if not private.is_active_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;

  update public.program_settings
  set
    affiliate_enabled = coalesce((p_patch->>'affiliate_enabled')::boolean, affiliate_enabled),
    cashback_enabled = coalesce((p_patch->>'cashback_enabled')::boolean, cashback_enabled),
    allow_cashback_with_affiliate = coalesce((p_patch->>'allow_cashback_with_affiliate')::boolean, allow_cashback_with_affiliate),
    cashback_withdrawable = coalesce((p_patch->>'cashback_withdrawable')::boolean, cashback_withdrawable),
    default_commission_type = coalesce(p_patch->>'default_commission_type', default_commission_type),
    default_commission_bps = coalesce((p_patch->>'default_commission_bps')::integer, default_commission_bps),
    default_commission_centavos = coalesce((p_patch->>'default_commission_centavos')::integer, default_commission_centavos),
    commission_applies_to_renewals = coalesce((p_patch->>'commission_applies_to_renewals')::boolean, commission_applies_to_renewals),
    commission_holding_days = coalesce((p_patch->>'commission_holding_days')::integer, commission_holding_days),
    cashback_holding_days = coalesce((p_patch->>'cashback_holding_days')::integer, cashback_holding_days),
    min_withdrawal_centavos = coalesce((p_patch->>'min_withdrawal_centavos')::integer, min_withdrawal_centavos),
    payout_provider_enabled = coalesce((p_patch->>'payout_provider_enabled')::boolean, payout_provider_enabled),
    auto_approve_affiliates = coalesce((p_patch->>'auto_approve_affiliates')::boolean, auto_approve_affiliates),
    updated_by = v_uid,
    updated_at = now()
  where id = 1
  returning * into v_row;

  perform private.log_financial_audit(
    v_uid, 'program_settings_updated', 'program_settings', '1', p_patch
  );
  return v_row;
end;
$$;

create or replace function public.admin_update_affiliate(
  p_affiliate_user_id uuid,
  p_status text,
  p_custom_commission_type text default null,
  p_custom_commission_bps integer default null,
  p_custom_commission_centavos integer default null,
  p_notes text default null
) returns public.affiliate_profiles
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_row public.affiliate_profiles;
begin
  if not private.is_active_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  if p_status not in ('pending', 'active', 'suspended', 'rejected') then
    raise exception 'invalid_status' using errcode = '22023';
  end if;

  update public.affiliate_profiles
  set
    status = p_status,
    custom_commission_type = p_custom_commission_type,
    custom_commission_bps = p_custom_commission_bps,
    custom_commission_centavos = p_custom_commission_centavos,
    notes = coalesce(p_notes, notes),
    approved_by = case when p_status = 'active' then v_uid else approved_by end,
    approved_at = case when p_status = 'active' and approved_at is null then now() else approved_at end,
    updated_at = now()
  where user_id = p_affiliate_user_id
  returning * into v_row;

  if not found then
    raise exception 'affiliate_not_found' using errcode = 'P0002';
  end if;

  perform private.log_financial_audit(
    v_uid, 'affiliate_updated', 'affiliate_profile', p_affiliate_user_id::text,
    jsonb_build_object('status', p_status, 'custom_type', p_custom_commission_type)
  );
  return v_row;
end;
$$;

create or replace function public.admin_upsert_cashback_campaign(p_payload jsonb)
returns public.cashback_campaigns
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid := nullif(p_payload->>'id', '')::uuid;
  v_plans text[];
  v_row public.cashback_campaigns;
begin
  if not private.is_active_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;

  if p_payload ? 'eligible_plan_codes' and jsonb_typeof(p_payload->'eligible_plan_codes') = 'array' then
    select array_agg(elem::text) into v_plans
    from jsonb_array_elements_text(p_payload->'eligible_plan_codes') as elem;
  end if;

  if v_id is null then
    insert into public.cashback_campaigns (
      title, description, reward_type, reward_bps, reward_centavos,
      max_cashback_centavos, min_amount_centavos, eligible_plan_codes,
      starts_at, ends_at, is_active, priority, created_by
    ) values (
      p_payload->>'title',
      p_payload->>'description',
      p_payload->>'reward_type',
      coalesce((p_payload->>'reward_bps')::integer, 0),
      coalesce((p_payload->>'reward_centavos')::integer, 0),
      nullif(p_payload->>'max_cashback_centavos', '')::integer,
      coalesce((p_payload->>'min_amount_centavos')::integer, 0),
      v_plans,
      coalesce((p_payload->>'starts_at')::timestamptz, now()),
      nullif(p_payload->>'ends_at', '')::timestamptz,
      coalesce((p_payload->>'is_active')::boolean, true),
      coalesce((p_payload->>'priority')::integer, 0),
      v_uid
    ) returning * into v_row;
  else
    update public.cashback_campaigns
    set
      title = coalesce(p_payload->>'title', title),
      description = coalesce(p_payload->>'description', description),
      reward_type = coalesce(p_payload->>'reward_type', reward_type),
      reward_bps = coalesce((p_payload->>'reward_bps')::integer, reward_bps),
      reward_centavos = coalesce((p_payload->>'reward_centavos')::integer, reward_centavos),
      max_cashback_centavos = case when p_payload ? 'max_cashback_centavos'
        then nullif(p_payload->>'max_cashback_centavos', '')::integer
        else max_cashback_centavos end,
      min_amount_centavos = coalesce((p_payload->>'min_amount_centavos')::integer, min_amount_centavos),
      eligible_plan_codes = case when p_payload ? 'eligible_plan_codes' then v_plans else eligible_plan_codes end,
      starts_at = coalesce((p_payload->>'starts_at')::timestamptz, starts_at),
      ends_at = case when p_payload ? 'ends_at'
        then nullif(p_payload->>'ends_at', '')::timestamptz
        else ends_at end,
      is_active = coalesce((p_payload->>'is_active')::boolean, is_active),
      priority = coalesce((p_payload->>'priority')::integer, priority),
      updated_at = now()
    where id = v_id
    returning * into v_row;
    if not found then
      raise exception 'campaign_not_found' using errcode = 'P0002';
    end if;
  end if;

  perform private.log_financial_audit(
    v_uid, 'cashback_campaign_saved', 'cashback_campaign', v_row.id::text, p_payload
  );
  return v_row;
end;
$$;

create or replace function public.admin_process_withdrawal(
  p_withdrawal_id uuid,
  p_action text,
  p_payout_reference text default null,
  p_admin_notes text default null
) returns public.withdrawal_requests
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_req public.withdrawal_requests;
begin
  if not private.is_active_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  if p_action not in ('approve', 'reject', 'mark_paid') then
    raise exception 'invalid_action' using errcode = '22023';
  end if;

  select * into v_req
  from public.withdrawal_requests
  where id = p_withdrawal_id
  for update;
  if not found then
    raise exception 'withdrawal_not_found' using errcode = 'P0002';
  end if;

  if p_action = 'approve' then
    if v_req.status <> 'pending' then
      raise exception 'invalid_state_transition' using errcode = '22023';
    end if;
    update public.withdrawal_requests
    set status = 'approved',
        admin_notes = coalesce(p_admin_notes, admin_notes),
        reviewed_by = v_uid,
        reviewed_at = now(),
        updated_at = now()
    where id = v_req.id
    returning * into v_req;

  elsif p_action = 'reject' then
    if v_req.status not in ('pending', 'approved') then
      raise exception 'invalid_state_transition' using errcode = '22023';
    end if;
    perform private.apply_wallet_delta(
      v_req.user_id, v_req.source_bucket, 'withdrawal_refund',
      v_req.amount_centavos, 'withdrawal_request', v_req.id,
      'wd_refund:' || v_req.id::text,
      'Withdrawal rejected — funds returned to balance', v_uid
    );
    update public.withdrawal_requests
    set status = 'rejected',
        admin_notes = coalesce(p_admin_notes, admin_notes),
        reviewed_by = v_uid,
        reviewed_at = now(),
        updated_at = now()
    where id = v_req.id
    returning * into v_req;

  elsif p_action = 'mark_paid' then
    if v_req.status not in ('pending', 'approved') then
      raise exception 'invalid_state_transition' using errcode = '22023';
    end if;
    if nullif(btrim(coalesce(p_payout_reference, '')), '') is null then
      raise exception 'payout_reference_required' using errcode = '22023';
    end if;
    if v_req.source_bucket = 'affiliate_available' then
      perform private.apply_wallet_delta(
        v_req.user_id, 'affiliate_paid', 'withdrawal_payout',
        v_req.amount_centavos, 'withdrawal_request', v_req.id,
        'wd_paid:' || v_req.id::text,
        'Manual payout recorded (' || btrim(p_payout_reference) || ')', v_uid
      );
    end if;
    update public.withdrawal_requests
    set status = 'paid',
        payout_reference = btrim(p_payout_reference),
        admin_notes = coalesce(p_admin_notes, admin_notes),
        reviewed_by = coalesce(reviewed_by, v_uid),
        reviewed_at = coalesce(reviewed_at, now()),
        paid_at = now(),
        updated_at = now()
    where id = v_req.id
    returning * into v_req;
  end if;

  perform private.log_financial_audit(
    v_uid, 'withdrawal_' || p_action, 'withdrawal_request', v_req.id::text,
    jsonb_build_object('payout_reference', p_payout_reference, 'notes', p_admin_notes)
  );
  return v_req;
end;
$$;

create or replace function public.admin_resolve_fraud_flag(
  p_flag_id uuid,
  p_status text
) returns public.affiliate_fraud_flags
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_flag public.affiliate_fraud_flags;
begin
  if not private.is_active_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  if p_status not in ('reviewed', 'dismissed', 'confirmed') then
    raise exception 'invalid_status' using errcode = '22023';
  end if;

  update public.affiliate_fraud_flags
  set status = p_status, reviewed_by = v_uid, reviewed_at = now()
  where id = p_flag_id
  returning * into v_flag;
  if not found then
    raise exception 'flag_not_found' using errcode = 'P0002';
  end if;

  perform private.log_financial_audit(
    v_uid, 'fraud_flag_' || p_status, 'affiliate_fraud_flag', p_flag_id::text, '{}'::jsonb
  );
  return v_flag;
end;
$$;

create or replace function public.admin_reconciliation_summary()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.is_active_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;

  return jsonb_build_object(
    'total_paid_orders_centavos', coalesce((select sum(amount_centavos)::bigint from public.payment_orders where status = 'paid' and provider = 'paymongo'), 0),
    'total_commissions_centavos', coalesce((select sum(commission_centavos)::bigint from public.affiliate_commissions where status not in ('reversed', 'rejected')), 0),
    'total_cashback_centavos', coalesce((select sum(cashback_centavos)::bigint from public.cashback_transactions where status not in ('reversed', 'rejected')), 0),
    'total_pending_withdrawals_centavos', coalesce((select sum(amount_centavos)::bigint from public.withdrawal_requests where status in ('pending', 'approved')), 0),
    'total_paid_withdrawals_centavos', coalesce((select sum(amount_centavos)::bigint from public.withdrawal_requests where status = 'paid'), 0),
    'open_fraud_flags_count', (select count(*)::integer from public.affiliate_fraud_flags where status = 'open'),
    'wallet_available_affiliate_centavos', coalesce((select sum(available_affiliate_centavos)::bigint from public.user_wallets), 0),
    'wallet_pending_affiliate_centavos', coalesce((select sum(pending_affiliate_centavos)::bigint from public.user_wallets), 0),
    'wallet_available_cashback_centavos', coalesce((select sum(available_cashback_centavos)::bigint from public.user_wallets), 0),
    'wallet_outstanding_liability_centavos', coalesce((select sum(outstanding_liability_centavos)::bigint from public.user_wallets), 0)
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 12. RPC Permissions
-- ---------------------------------------------------------------------------
revoke all on function private.log_financial_audit(uuid, text, text, text, jsonb) from public, anon, authenticated;
revoke all on function private.apply_wallet_delta(uuid, text, text, bigint, text, uuid, text, text, uuid) from public, anon, authenticated;
revoke all on function private.process_rewards_for_paid_order(uuid) from public, anon, authenticated;
revoke all on function private.reverse_rewards_for_order(uuid, text, text) from public, anon, authenticated;
revoke all on function private.try_attribute_referral(uuid, text, text) from public, anon, authenticated;
revoke all on function private.release_matured_rewards_for(uuid) from public, anon, authenticated;

revoke all on function public.settle_matured_rewards() from public, anon;
grant execute on function public.settle_matured_rewards() to authenticated, service_role;

revoke all on function public.validate_referral_code(text) from public;
grant execute on function public.validate_referral_code(text) to anon, authenticated;

revoke all on function public.apply_referral_code(text, text) from public, anon;
grant execute on function public.apply_referral_code(text, text) to authenticated;

revoke all on function public.enroll_affiliate(text) from public, anon;
grant execute on function public.enroll_affiliate(text) to authenticated;

revoke all on function public.get_my_wallet_summary() from public, anon;
grant execute on function public.get_my_wallet_summary() to authenticated;

revoke all on function public.request_withdrawal(bigint, text, text, text, text, text) from public, anon;
grant execute on function public.request_withdrawal(bigint, text, text, text, text, text) to authenticated;

revoke all on function public.admin_update_program_settings(jsonb) from public, anon;
grant execute on function public.admin_update_program_settings(jsonb) to authenticated;

revoke all on function public.admin_update_affiliate(uuid, text, text, integer, integer, text) from public, anon;
grant execute on function public.admin_update_affiliate(uuid, text, text, integer, integer, text) to authenticated;

revoke all on function public.admin_upsert_cashback_campaign(jsonb) from public, anon;
grant execute on function public.admin_upsert_cashback_campaign(jsonb) to authenticated;

revoke all on function public.admin_process_withdrawal(uuid, text, text, text) from public, anon;
grant execute on function public.admin_process_withdrawal(uuid, text, text, text) to authenticated;

revoke all on function public.admin_resolve_fraud_flag(uuid, text) from public, anon;
grant execute on function public.admin_resolve_fraud_flag(uuid, text) to authenticated;

revoke all on function public.admin_reconciliation_summary() from public, anon;
grant execute on function public.admin_reconciliation_summary() to authenticated;

notify pgrst, 'reload schema';
commit;
