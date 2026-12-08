-- PROPOSED - NOT APPLIED. Review, then run as one reviewed statement.
-- Run 20261103200000_chat_report_and_block.sql first.
--
-- Lets a student delete their own account from the app (required by Google
-- Play for any app with sign-up).
--
-- delete_my_account() runs as one transaction: it either removes the account
-- or changes nothing. Deleting the auth user cascades to the profile and to
-- everything that references it with ON DELETE CASCADE.
--
--   Removed:  profile, study records, tasks, access and trial rows, their
--             direct chats, including the other person's messages in them.
--   Kept:     payment_orders and subscription_grants, with user_id cleared, as
--             accounting records. chat_reports, with the people cleared.
--   Refused:  any role other than USER, so a staff account cannot be removed
--             from a phone along with what it published.
--
-- Run this first. Any row with delete_rule 'a' (no action) or 'r' (restrict)
-- that is not handled below makes deletion fail for users who have such rows:
--
--   select c.conrelid::regclass as table_name, a.attname as column_name,
--          c.confrelid::regclass as refers_to, c.confdeltype as delete_rule
--   from pg_constraint c
--   join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any(c.conkey)
--   where c.contype = 'f'
--     and c.confrelid in ('auth.users'::regclass, 'public.profiles'::regclass)
--     and c.confdeltype in ('a', 'r')
--     and c.connamespace = 'public'::regnamespace
--   order by 1;
--
--   select role, count(*) from public.profiles group by 1;
--
-- A paid checkout that completes after the account is gone cannot be granted:
-- the webhook fails for that order, so refund it by hand.
--
-- Rollback: supabase/reconciliation/rollback_delete_my_account_20261103.sql
begin;
set local lock_timeout = '5s';

-- Accounting records stay, without the person.
do $$
declare
  v_table text;
  v_constraint name;
begin
  foreach v_table in array array['payment_orders', 'subscription_grants'] loop
    if to_regclass('public.' || v_table) is null then
      continue;
    end if;
    for v_constraint in
      select c.conname
      from pg_constraint c
      join pg_attribute a
        on a.attrelid = c.conrelid and a.attnum = any(c.conkey)
      where c.conrelid = ('public.' || v_table)::regclass
        and c.contype = 'f'
        and a.attname = 'user_id'
    loop
      execute format('alter table public.%I drop constraint %I',
                     v_table, v_constraint);
    end loop;
    execute format('alter table public.%I alter column user_id drop not null',
                   v_table);
    execute format(
      'alter table public.%I add constraint %I foreign key (user_id)
         references auth.users(id) on delete set null',
      v_table, v_table || '_user_id_fkey');
  end loop;
end;
$$;

create or replace function public.delete_my_account(p_confirmation text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
  v_table text;
begin
  if v_me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_confirmation is distinct from 'DELETE' then
    raise exception 'confirmation_required' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.profiles
    where id = v_me and upper(coalesce(role::text, 'USER')) <> 'USER'
  ) then
    raise exception 'staff_account' using errcode = 'P0001';
  end if;

  -- Without the deleted person a direct chat has no one to show it to, and
  -- its preview would keep their last message.
  delete from public.chat_conversations c
  where c.type = 'direct'
    and exists (
      select 1 from public.chat_members m
      where m.conversation_id = c.id and m.profile_id = v_me
    );

  -- Rows that reference the user without a cascade. Some of these tables are
  -- still proposed, so each one is optional.
  foreach v_table in array array[
    'mockboards_paused', 'user_subscriptions', 'user_entitlements', 'user_trials'
  ] loop
    if to_regclass('public.' || v_table) is not null then
      execute format('delete from public.%I where user_id = $1', v_table)
        using v_me;
    end if;
  end loop;

  if to_regclass('public.payment_orders') is not null then
    execute 'update public.payment_orders set status = ''cancelled''
             where user_id = $1 and status = ''pending'''
      using v_me;
  end if;

  delete from auth.users where id = v_me;
end;
$$;

revoke all on function public.delete_my_account(text) from public, anon;
grant execute on function public.delete_my_account(text) to authenticated;

notify pgrst, 'reload schema';
commit;
