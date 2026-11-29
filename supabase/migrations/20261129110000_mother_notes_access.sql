begin;
set local lock_timeout = '5s';

-- This schema is outside PostgREST's exposed schemas. The caller identity is
-- read inside the definer function; no user ID is accepted from a client.
create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

create or replace function private.can_access_mother_notes()
returns boolean
language sql stable security definer set search_path = ''
as $$
  select (select auth.uid()) is not null and (
    exists (
      select 1 from public.user_subscriptions s
      where s.user_id = (select auth.uid())
        and s.expires_at > now()
    )
    or exists (
      select 1 from public.user_trials t
      where t.user_id = (select auth.uid())
        and t.started_at <= now() and t.ends_at > now()
    )
    or exists (
      select 1 from public.user_entitlements e
      join public.payment_orders o on o.id = e.source_order_id
      where e.user_id = (select auth.uid())
        and e.kind = 'mother_notes' and o.status = 'paid'
    )
    or exists (
      select 1 from public.profiles p
      where p.id = (select auth.uid())
        and p.role in ('ADMIN', 'TEACHER') and p.status = 'active'
    )
  );
$$;
revoke all on function private.can_access_mother_notes() from public, anon;
grant execute on function private.can_access_mother_notes() to authenticated;

-- Restrictive policies combine with every existing permissive SELECT policy.
-- A direct table query and the security-invoker view get the same gate.
alter table public.modules enable row level security;
drop policy if exists "Mother Notes requires access" on public.modules;
create policy "Mother Notes requires access" on public.modules
  as restrictive for select to authenticated
  using ((select private.can_access_mother_notes()));

notify pgrst, 'reload schema';
commit;
