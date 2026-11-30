-- Forward-only fixes for signup validation, reward reversals, and affiliate updates.
-- Apply through the normal Supabase migration pipeline; do not edit deployed history.

alter table public.profiles
  add column if not exists birth_date date,
  add column if not exists full_address text;

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_username text := left(nullif(btrim(meta ->> 'username'), ''), 100);
  v_age integer;
  v_birth_date date;
  v_course integer;
  v_exam timestamptz;
  v_constraint text;
  v_column text;
begin
  if nullif(btrim(meta ->> 'birth_date'), '') is not null then
    begin
      if btrim(meta ->> 'birth_date') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
        raise exception 'invalid_birth_date';
      end if;
      v_birth_date := btrim(meta ->> 'birth_date')::date;
    exception when others then
      raise exception 'invalid_birth_date' using errcode = '22023';
    end;
  elsif coalesce(new.raw_app_meta_data ->> 'provider', 'email') = 'email' then
    raise exception 'birth_date_required' using errcode = '22023';
  end if;

  if v_birth_date is not null then
    if v_birth_date > current_date or
       extract(year from age(current_date, v_birth_date)) < 18 then
      raise exception 'must_be_at_least_18' using errcode = '22023';
    end if;
    v_age := extract(year from age(current_date, v_birth_date))::integer;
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
    university, purpose, mantra, date_of_examination, birth_date, full_address)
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
    v_exam,
    v_birth_date,
    left(nullif(btrim(meta ->> 'full_address'), ''), 1000));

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
  v_wallet public.user_wallets;
  v_comm_offset bigint := 0;
  v_cb_offset bigint := 0;
begin
  select * into v_order from public.payment_orders where id = p_order_id;
  if not found or v_order.status <> 'paid' then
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
  v_cb_recoverable bigint;
  v_cb_shortfall bigint;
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
      perform pg_advisory_xact_lock(
        hashtextextended('wallet:' || v_cb.user_id::text, 0)
      );
      insert into public.user_wallets (user_id)
      values (v_cb.user_id)
      on conflict (user_id) do nothing;
      select * into v_wallet
      from public.user_wallets
      where user_id = v_cb.user_id
      for update;

      v_cb_recoverable := least(
        coalesce(v_wallet.available_cashback_centavos, 0),
        v_cb.cashback_centavos
      );
      v_cb_shortfall := v_cb.cashback_centavos - v_cb_recoverable;

      if v_cb_recoverable > 0 then
        perform private.apply_wallet_delta(
          v_cb.user_id, 'cashback_available', 'cashback_reversal',
          -v_cb_recoverable, 'cashback_transaction', v_cb.id,
          'cb_rev:' || p_order_id::text,
          'Cashback reversed (' || p_reason || ')', null
        );
      end if;

      if v_cb_shortfall > 0 then
        update public.user_wallets
        set outstanding_liability_centavos = outstanding_liability_centavos + v_cb_shortfall,
            updated_at = now()
        where user_id = v_cb.user_id;

        insert into public.affiliate_fraud_flags (user_id, order_id, flag_type, severity, details)
        values (
          v_cb.user_id, p_order_id, 'cashback_reversal_shortfall', 'high',
          jsonb_build_object(
            'cashback_centavos', v_cb.cashback_centavos,
            'recovered_centavos', v_cb_recoverable,
            'outstanding_liability_centavos', v_cb_shortfall,
            'event_id', p_event_id
          )
        );
        perform private.log_financial_audit(
          null, 'cashback_liability_recorded', 'user_wallet', v_cb.user_id::text,
          jsonb_build_object('order_id', p_order_id, 'shortfall_centavos', v_cb_shortfall)
        );
      end if;
    end if;

    update public.cashback_transactions
    set status = 'reversed', reversed_at = now(), updated_at = now()
    where id = v_cb.id;
  end if;
end;
$$;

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
    select * into v_wallet
    from public.user_wallets
    where user_id = v_cb.user_id
    for update;
    v_offset := least(
      coalesce(v_wallet.outstanding_liability_centavos, 0),
      v_cb.cashback_centavos
    );
    v_net := v_cb.cashback_centavos - v_offset;

    if v_offset > 0 then
      update public.user_wallets
      set outstanding_liability_centavos = outstanding_liability_centavos - v_offset,
          updated_at = now()
      where user_id = v_cb.user_id;
      perform private.log_financial_audit(
        null, 'cashback_liability_offset', 'cashback_transaction', v_cb.id::text,
        jsonb_build_object('offset_centavos', v_offset, 'net_available_centavos', v_net)
      );
    end if;

    if v_net > 0 then
      perform private.apply_wallet_delta(
      v_cb.user_id, 'cashback_available', 'cashback_release',
        v_net, 'cashback_transaction', v_cb.id,
        'cb_rel_in:' || v_cb.id::text,
        'Cashback available (' || v_cb.plan_code || ')', null
      );
    end if;
    update public.cashback_transactions
    set status = 'available', updated_at = now()
    where id = v_cb.id;
    v_settled := v_settled + 1;
  end loop;

  return v_settled;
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
    custom_commission_type = coalesce(p_custom_commission_type, custom_commission_type),
    custom_commission_bps = coalesce(p_custom_commission_bps, custom_commission_bps),
    custom_commission_centavos = coalesce(p_custom_commission_centavos, custom_commission_centavos),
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
  if coalesce(v_wallet.outstanding_liability_centavos, 0) > 0 then
    raise exception 'outstanding_reward_liability' using errcode = '22023';
  end if;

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
  v_wallet public.user_wallets;
  v_offset bigint;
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
    select * into v_wallet
    from public.user_wallets
    where user_id = v_req.user_id
    for update;
    v_offset := least(
      coalesce(v_wallet.outstanding_liability_centavos, 0),
      v_req.amount_centavos
    );
    if v_offset > 0 then
      perform private.apply_wallet_delta(
        v_req.user_id, v_req.source_bucket, 'adjustment',
        -v_offset, 'withdrawal_request', v_req.id,
        'wd_liability_recovery:' || v_req.id::text,
        'Withdrawal refund applied to outstanding reward liability', v_uid
      );
      update public.user_wallets
      set outstanding_liability_centavos = outstanding_liability_centavos - v_offset,
          updated_at = now()
      where user_id = v_req.user_id;
      perform private.log_financial_audit(
        v_uid, 'withdrawal_refund_liability_recovery', 'withdrawal_request', v_req.id::text,
        jsonb_build_object('offset_centavos', v_offset)
      );
    end if;
    update public.withdrawal_requests
    set status = 'rejected',
        admin_notes = coalesce(p_admin_notes, admin_notes),
        reviewed_by = v_uid,
        reviewed_at = now(),
        updated_at = now()
    where id = v_req.id
    returning * into v_req;

  elsif p_action = 'mark_paid' then
    select * into v_wallet
    from public.user_wallets
    where user_id = v_req.user_id
    for update;
    if coalesce(v_wallet.outstanding_liability_centavos, 0) > 0 then
      raise exception 'outstanding_reward_liability' using errcode = '22023';
    end if;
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
  if p_payment_id is not null and p_payment_id ~ '^pay_' then
    perform pg_advisory_xact_lock(hashtextextended('payment:' || p_payment_id, 0));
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
