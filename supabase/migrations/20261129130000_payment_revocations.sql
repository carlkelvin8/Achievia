begin;
set local lock_timeout = '5s';

-- A signed webhook may arrive before the paid webhook. Keep its payment ID
-- independently of the order, then apply it whenever access is evaluated.
create table public.payment_revocations (
  event_id text primary key references public.payment_webhook_events(event_id),
  payment_id text not null,
  livemode boolean not null,
  kind text not null check (kind in ('full_refund', 'dispute')),
  amount_centavos integer not null check (amount_centavos > 0),
  currency text not null check (currency = 'PHP'),
  resource_id text not null,
  occurred_at timestamptz not null,
  created_at timestamptz not null default now()
);
create index payment_revocations_payment_idx
  on public.payment_revocations(payment_id);
alter table public.payment_revocations enable row level security;
revoke all on public.payment_revocations from public, anon, authenticated;

create or replace function private.valid_subscription_expiry_for(p_user_id uuid)
returns timestamptz language sql stable security definer set search_path = ''
as $$
  select max(g.ends_at)
  from public.subscription_grants g
  join public.payment_orders o on o.id = g.order_id
  where g.user_id = p_user_id and o.status = 'paid'
    and not exists (
      select 1 from public.payment_revocations r
      where r.payment_id = o.paymongo_payment_id
        and r.livemode = (o.mode = 'live') and r.currency = o.currency
        and (r.kind = 'dispute' or r.amount_centavos = o.amount_centavos));
$$;
revoke all on function private.valid_subscription_expiry_for(uuid)
  from public, anon, authenticated;

-- Keep the legacy aggregate accurate for existing readers and future stacking.
-- A reversal received before its paid event is also accounted for here.
create or replace function private.sync_subscription_expiry()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  new.expires_at := coalesce(
    private.valid_subscription_expiry_for(new.user_id),
    now() - interval '1 microsecond');
  return new;
end;
$$;
drop trigger if exists sync_subscription_expiry on public.user_subscriptions;
create trigger sync_subscription_expiry
  before insert or update on public.user_subscriptions
  for each row execute function private.sync_subscription_expiry();

create or replace function private.rebalance_subscription_after_revocation(
  p_user_id uuid)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  v_cursor timestamptz;
  v_grant record;
begin
  perform pg_advisory_xact_lock(
    hashtextextended('subscription:' || p_user_id::text, 0));
  select greatest(now(), coalesce(max(g.ends_at), now())) into v_cursor
  from public.subscription_grants g
  join public.payment_orders o on o.id = g.order_id
  where g.user_id = p_user_id and o.status = 'paid'
    and g.starts_at <= now() and g.ends_at > now()
    and not exists (select 1 from public.payment_revocations r
                    where r.payment_id = o.paymongo_payment_id
                      and r.livemode = (o.mode = 'live')
                      and r.currency = o.currency
                      and (r.kind = 'dispute' or
                           r.amount_centavos = o.amount_centavos));
  for v_grant in
    select g.order_id, g.starts_at, g.ends_at, g.months
    from public.subscription_grants g
    join public.payment_orders o on o.id = g.order_id
    where g.user_id = p_user_id and o.status = 'paid'
      and g.starts_at > now()
      and not exists (select 1 from public.payment_revocations r
                      where r.payment_id = o.paymongo_payment_id
                        and r.livemode = (o.mode = 'live')
                        and r.currency = o.currency
                        and (r.kind = 'dispute' or
                             r.amount_centavos = o.amount_centavos))
    order by g.starts_at, g.order_id
  loop
    if v_grant.starts_at > v_cursor then
      update public.subscription_grants
      set starts_at = v_cursor,
          ends_at = v_cursor + make_interval(months => v_grant.months)
      where order_id = v_grant.order_id;
      v_cursor := v_cursor + make_interval(months => v_grant.months);
    else
      v_cursor := greatest(v_cursor, v_grant.ends_at);
    end if;
  end loop;
  update public.user_subscriptions set updated_at = now()
  where user_id = p_user_id;
end;
$$;
revoke all on function private.rebalance_subscription_after_revocation(uuid)
  from public, anon, authenticated;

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
      -- A partial refund requires review; do not revoke unrelated paid value.
      v_outcome := 'partial_or_mismatched_amount';
    else
      insert into public.payment_revocations
        (event_id, payment_id, livemode, kind, amount_centavos, currency,
         resource_id, occurred_at)
      values (p_event_id, p_payment_id, p_livemode,
              case when p_event_type = 'dispute.created' then 'dispute'
                   else 'full_refund' end,
              p_amount, 'PHP', p_resource_id, p_occurred_at);
      if v_order.id is not null and v_order.kind = 'subscription' then
        perform private.rebalance_subscription_after_revocation(v_order.user_id);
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
revoke all on function public.record_payment_revocation(
  text,text,boolean,text,text,integer,text,timestamptz)
  from public, anon, authenticated;
grant execute on function public.record_payment_revocation(
  text,text,boolean,text,text,integer,text,timestamptz)
  to service_role;

-- Effective access is derived from each paid grant, not the cached aggregate
-- in user_subscriptions. A reversal can revoke one purchase without removing
-- a separate paid term, active trial, or lifetime purchase.
create or replace function private.active_subscription_expiry()
returns timestamptz
language sql stable security definer set search_path = ''
as $$
  select max(g.ends_at)
  from public.subscription_grants g
  join public.payment_orders o on o.id = g.order_id
  where g.user_id = (select auth.uid())
    and g.starts_at <= now() and g.ends_at > now()
    and o.status = 'paid'
    and not exists (
      select 1 from public.payment_revocations r
      where r.payment_id = o.paymongo_payment_id
        and r.livemode = (o.mode = 'live')
        and r.currency = o.currency
        and (r.kind = 'dispute' or r.amount_centavos = o.amount_centavos)
    );
$$;
revoke all on function private.active_subscription_expiry() from public, anon;
grant execute on function private.active_subscription_expiry() to authenticated;

create or replace function private.can_access_mother_notes()
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.profiles p
                 where p.id = (select auth.uid()) and p.status = 'active') and (
    (select private.active_subscription_expiry()) is not null
    or exists (select 1 from public.user_trials t
               where t.user_id = (select auth.uid())
                 and t.started_at <= now() and t.ends_at > now())
    or exists (
      select 1 from public.user_entitlements e
      join public.payment_orders o on o.id = e.source_order_id
      where e.user_id = (select auth.uid())
        and e.kind = 'mother_notes' and o.status = 'paid'
        and not exists (
          select 1 from public.payment_revocations r
          where r.payment_id = o.paymongo_payment_id
            and r.livemode = (o.mode = 'live')
            and r.currency = o.currency
            and (r.kind = 'dispute' or r.amount_centavos = o.amount_centavos)))
    or exists (select 1 from public.profiles p
               where p.id = (select auth.uid())
                 and p.role in ('ADMIN', 'TEACHER') and p.status = 'active')
  );
$$;

-- Only the Edge Function service role may bind a verified, signed download
-- token's user ID to the same entitlement check used by authenticated RPCs.
create or replace function public.get_authorized_mother_notes_asset(
  p_user_id uuid, p_module_id bigint, p_kind text
) returns text
language plpgsql security definer set search_path = ''
as $$
begin
  if p_user_id is null then return null; end if;
  perform set_config('request.jwt.claim.sub', p_user_id::text, true);
  return public.get_mother_notes_asset(p_module_id, p_kind);
end;
$$;
revoke all on function public.get_authorized_mother_notes_asset(uuid,bigint,text)
  from public, anon, authenticated;
grant execute on function public.get_authorized_mother_notes_asset(uuid,bigint,text)
  to service_role;

create or replace function public.get_my_access()
returns jsonb language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'mother_notes_access', (select private.can_access_mother_notes()),
    'subscription_active', (select private.active_subscription_expiry()) is not null,
    'subscription_expires_at', (select private.active_subscription_expiry()),
    'mother_notes_owned', exists (
      select 1 from public.user_entitlements e
      join public.payment_orders o on o.id = e.source_order_id
      where e.user_id = (select auth.uid()) and e.kind = 'mother_notes'
        and o.status = 'paid'
        and not exists (select 1 from public.payment_revocations r
                        where r.payment_id = o.paymongo_payment_id
                          and r.livemode = (o.mode = 'live')
                          and r.currency = o.currency
                          and (r.kind = 'dispute' or r.amount_centavos = o.amount_centavos))),
    'staff_access', exists (
      select 1 from public.profiles p
      where p.id = (select auth.uid())
        and p.role in ('ADMIN', 'TEACHER') and p.status = 'active'),
    'trial_used', exists (select 1 from public.user_trials t
                          where t.user_id = (select auth.uid())),
    'trial_active', coalesce((select t.started_at <= now() and t.ends_at > now()
                             from public.user_trials t
                             where t.user_id = (select auth.uid())), false),
    'trial_ends_at', (select t.ends_at from public.user_trials t
                      where t.user_id = (select auth.uid()))
  );
$$;
revoke all on function public.get_my_access() from public, anon;
grant execute on function public.get_my_access() to authenticated;

create or replace function public.claim_free_trial()
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_ends timestamptz;
begin
  if v_uid is null then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;
  if (select private.active_subscription_expiry()) is not null then
    return jsonb_build_object('status', 'subscribed');
  end if;
  select ends_at into v_ends from public.user_trials where user_id = v_uid;
  if found then
    return jsonb_build_object('status', 'already_used', 'ends_at', v_ends);
  end if;
  insert into public.user_trials (user_id, started_at, ends_at)
  values (v_uid, now(), now() + interval '7 days')
  on conflict (user_id) do nothing
  returning ends_at into v_ends;
  if v_ends is null then
    select ends_at into v_ends from public.user_trials where user_id = v_uid;
    return jsonb_build_object('status', 'already_used', 'ends_at', v_ends);
  end if;
  return jsonb_build_object('status', 'started', 'ends_at', v_ends);
end;
$$;
revoke all on function public.claim_free_trial() from public, anon;
grant execute on function public.claim_free_trial() to authenticated;

notify pgrst, 'reload schema';
commit;
