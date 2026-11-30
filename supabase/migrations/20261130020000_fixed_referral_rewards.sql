-- Forward-only approved subscription referral split: 5% affiliate, 5% buyer.
-- No historical reward, wallet, campaign, attribution or renewal-policy edits.
-- Program activation remains controlled by existing settings. Referral cashback
-- is automatic when affiliate eligibility succeeds, independent of campaigns.
begin;
set local lock_timeout = '5s';
alter table public.program_settings alter column default_commission_bps set default 500;
update public.program_settings
set default_commission_type = 'percentage', default_commission_bps = 500
where id = 1;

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
  v_referral_reward boolean := false;
  v_wallet public.user_wallets;
  v_comm_offset bigint := 0;
  v_cb_offset bigint := 0;
begin
  select * into v_order from public.payment_orders where id = p_order_id;
  if not found or v_order.status <> 'paid' or v_order.paid_at is null
     or v_order.paymongo_payment_id is null then
    return;
  end if;

  -- Safety guard: mock orders in live mode never grant rewards.
  if v_order.provider = 'mock' and v_order.mode = 'live' then
    return;
  end if;

  -- A refund/dispute may be received before the paid webhook. Never create
  -- rewards for that payment when its later paid event is reconciled.
  if v_order.paymongo_payment_id is not null and exists (
    select 1
    from public.payment_revocations r
    where r.payment_id = v_order.paymongo_payment_id
      and r.livemode = (v_order.mode = 'live')
      and r.currency = v_order.currency
      and (r.kind = 'dispute' or
           (r.kind = 'full_refund' and r.amount_centavos = v_order.amount_centavos))
  ) then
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
          -- Approved subscription referral split. Overrides still apply to
          -- unrelated purchase kinds, but cannot change this contract.
          v_referral_reward := v_order.kind = 'subscription';
          if v_referral_reward then
            v_comm_type := 'percentage';
            v_comm_bps := 500;
            -- Integer centavos, rounded down to preserve existing money policy.
            v_comm_centavos := (v_order.amount_centavos::bigint * 500) / 10000;
          else
            v_comm_type := coalesce(v_aff.custom_commission_type, v_settings.default_commission_type);
            if v_comm_type = 'percentage' then
              v_comm_bps := coalesce(v_aff.custom_commission_bps, v_settings.default_commission_bps);
              v_comm_centavos := (v_order.amount_centavos::bigint * v_comm_bps::bigint) / 10000;
            else
              v_comm_bps := null;
              v_comm_centavos := coalesce(v_aff.custom_commission_centavos, v_settings.default_commission_centavos);
            end if;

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

              -- Instant commissions also repay existing reversal liabilities
              -- before any of the new earnings can be withdrawn.
              if v_comm_status = 'available' then
                select * into v_wallet
                from public.user_wallets
                where user_id = v_aff.user_id
                for update;
                v_comm_offset := least(
                  coalesce(v_wallet.outstanding_liability_centavos, 0),
                  v_comm_centavos
                );
                if v_comm_offset > 0 then
                  perform private.apply_wallet_delta(
                    v_aff.user_id, 'affiliate_available', 'adjustment',
                    -v_comm_offset, 'affiliate_commission', v_comm_id,
                    'comm_liability_offset:' || v_order.id::text,
                    'Outstanding reward reversal offset', null
                  );
                  update public.user_wallets
                  set outstanding_liability_centavos = outstanding_liability_centavos - v_comm_offset,
                      updated_at = now()
                  where user_id = v_aff.user_id;
                  perform private.log_financial_audit(
                    null, 'commission_liability_offset', 'affiliate_commission', v_comm_id::text,
                    jsonb_build_object('offset_centavos', v_comm_offset)
                  );
                end if;
              end if;
            end if;
          end if;
        end if;
      end if;
    end if;
  end if;

  -- 2. Cashback
  if v_referral_reward or (v_settings.cashback_enabled and
      (v_settings.allow_cashback_with_affiliate or not v_commission_created)) then
    if not v_referral_reward then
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

    end if;

    if v_referral_reward or v_campaign.id is not null then
      if v_referral_reward then
        v_cb_centavos := (v_order.amount_centavos::bigint * 500) / 10000;
      elsif v_campaign.reward_type = 'percentage' then
        v_cb_centavos := (v_order.amount_centavos::bigint * v_campaign.reward_bps::bigint) / 10000;
      else
        v_cb_centavos := v_campaign.reward_centavos::bigint;
      end if;

      if not v_referral_reward and v_campaign.max_cashback_centavos is not null then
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
            case when v_referral_reward then 'Referral subscription cashback (5%)'
                 else 'Cashback for ' || v_campaign.title end,
            null
          );

          -- Pay down any outstanding reward reversal before leaving instant
          -- cashback withdrawable.
          if v_cb_status = 'available' then
            select * into v_wallet
            from public.user_wallets
            where user_id = v_order.user_id
            for update;
            v_cb_offset := least(
              coalesce(v_wallet.outstanding_liability_centavos, 0),
              v_cb_centavos
            );
            if v_cb_offset > 0 then
              perform private.apply_wallet_delta(
                v_order.user_id, 'cashback_available', 'adjustment',
                -v_cb_offset, 'cashback_transaction', v_cb_id,
                'cb_liability_offset:' || v_order.id::text,
                'Outstanding reward reversal offset', null
              );
              update public.user_wallets
              set outstanding_liability_centavos = outstanding_liability_centavos - v_cb_offset,
                  updated_at = now()
              where user_id = v_order.user_id;
              perform private.log_financial_audit(
                null, 'cashback_liability_offset', 'cashback_transaction', v_cb_id::text,
                jsonb_build_object('offset_centavos', v_cb_offset)
              );
            end if;
          end if;
        end if;
      end if;
    end if;
  end if;
end;
$$;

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
  if p_event_id is null or btrim(p_event_id) = '' or
     p_event_type <> 'checkout_session.payment.paid' or
     p_livemode is null or p_payment_id is null or p_payment_id !~ '^pay_' then
    raise exception 'invalid paid payment event' using errcode = '22023';
  end if;

  -- Serialize paid and reversal events for the same payment, including when
  -- the reversal arrives before its order has a payment ID.
  perform pg_advisory_xact_lock(hashtextextended('payment:' || p_payment_id, 0));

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

  -- Serialize eligibility decisions BEFORE any order becomes paid. This also
  -- coordinates with applying a referral code while payment is settling.
  if found then
    perform pg_advisory_xact_lock(
      hashtextextended('referral-purchase:' || v_order.user_id::text, 0));
  end if;

  if v_order.id is null then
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
    select 1
    from public.payment_revocations r
    where r.payment_id = p_payment_id
      and r.livemode = p_livemode
      and r.currency = v_order.currency
      and (r.kind = 'dispute' or
           (r.kind = 'full_refund' and r.amount_centavos = v_order.amount_centavos))
  ) then
    update public.payment_orders
    set status = 'paid', paid_at = now(),
        paymongo_payment_id = p_payment_id,
        payment_method = p_payment_method,
        paid_after_expiry = (status = 'expired' or expires_at < now())
    where id = v_order.id;
    v_outcome := 'revoked_before_fulfillment';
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

  perform pg_advisory_xact_lock(
    hashtextextended('referral-purchase:' || v_uid::text, 0));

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

-- CREATE OR REPLACE preserves existing ACLs; keep the internal helper private.
revoke all on function private.process_rewards_for_paid_order(uuid) from public, anon, authenticated;
commit;
