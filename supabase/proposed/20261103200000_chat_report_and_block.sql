-- PROPOSED - NOT APPLIED. Review, then run as one reviewed statement.
--
-- Lets students report and block each other in chat (required for an app with
-- user-to-user messages on Google Play).
--
--   * public.chat_blocks: who blocked whom. Either side of a block stops new
--     messages in their direct chat. Enforced by a trigger on chat_messages,
--     so an old app version cannot send past it either.
--   * public.chat_reports: read by staff only, through the dashboard. A report
--     keeps a copy of the message, so deleting the chat or an account does not
--     remove the evidence.
--
-- Clients have no direct access to either table; they use the three functions.
--
-- Open reports:
--   select * from public.chat_reports where status = 'open' order by created_at;
--
-- Rollback: supabase/reconciliation/rollback_chat_report_and_block_20261103.sql
begin;
set local lock_timeout = '5s';

create table if not exists public.chat_blocks (
  blocker_id uuid not null references auth.users(id) on delete cascade,
  blocked_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);

create index if not exists chat_blocks_blocked_idx
  on public.chat_blocks (blocked_id);

create table if not exists public.chat_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid references auth.users(id) on delete set null,
  reported_profile_id uuid references auth.users(id) on delete set null,
  -- No foreign keys: a report outlives the chat it came from.
  conversation_id uuid not null,
  message_id uuid,
  message_body text,
  reason text not null
    check (reason in ('harassment', 'hate', 'sexual', 'spam', 'other')),
  details text check (length(details) <= 1000),
  status text not null default 'open'
    check (status in ('open', 'reviewing', 'resolved', 'dismissed')),
  created_at timestamptz not null default now()
);

create unique index if not exists chat_reports_one_per_message
  on public.chat_reports (reporter_id, message_id)
  where message_id is not null;

create index if not exists chat_reports_status_idx
  on public.chat_reports (status, created_at);

alter table public.chat_blocks enable row level security;
alter table public.chat_reports enable row level security;
revoke all on public.chat_blocks, public.chat_reports
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Enforcement. The zz_ prefix runs this after stamp_chat_message, on the final
-- sender.
-- ---------------------------------------------------------------------------
create or replace function public.reject_blocked_chat_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (
    select 1
    from public.chat_conversations c
    join public.chat_members m
      on m.conversation_id = c.id and m.profile_id <> new.sender_id
    join public.chat_blocks b
      on (b.blocker_id = new.sender_id and b.blocked_id = m.profile_id)
      or (b.blocker_id = m.profile_id and b.blocked_id = new.sender_id)
    where c.id = new.conversation_id and c.type = 'direct'
  ) then
    raise exception 'chat_blocked' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

revoke all on function public.reject_blocked_chat_message()
  from public, anon, authenticated;

drop trigger if exists zz_reject_blocked_chat_message on public.chat_messages;
create trigger zz_reject_blocked_chat_message
  before insert on public.chat_messages
  for each row execute function public.reject_blocked_chat_message();

-- ---------------------------------------------------------------------------
-- Client functions
-- ---------------------------------------------------------------------------

-- Whether the caller blocked the other person in this direct chat. It never
-- tells the caller that they were the one blocked.
create or replace function public.get_chat_block_state(p_conversation_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.chat_conversations c
    join public.chat_members me
      on me.conversation_id = c.id and me.profile_id = (select auth.uid())
    join public.chat_members other
      on other.conversation_id = c.id and other.profile_id <> me.profile_id
    join public.chat_blocks b
      on b.blocker_id = me.profile_id and b.blocked_id = other.profile_id
    where c.id = p_conversation_id and c.type = 'direct'
  );
$$;

-- Blocks or unblocks the other person in a direct chat the caller belongs to.
create or replace function public.set_chat_block(
  p_conversation_id uuid,
  p_blocked boolean
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
  v_other uuid;
begin
  if v_me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select other.profile_id into v_other
  from public.chat_conversations c
  join public.chat_members me
    on me.conversation_id = c.id and me.profile_id = v_me
  join public.chat_members other
    on other.conversation_id = c.id and other.profile_id <> v_me
  where c.id = p_conversation_id and c.type = 'direct'
  limit 1;

  if v_other is null then
    raise exception 'not_a_direct_chat' using errcode = 'P0001';
  end if;

  if p_blocked then
    insert into public.chat_blocks (blocker_id, blocked_id)
    values (v_me, v_other)
    on conflict do nothing;
  else
    delete from public.chat_blocks
    where blocker_id = v_me and blocked_id = v_other;
  end if;
  return p_blocked;
end;
$$;

-- Reports a chat, or one message in it, that the caller can see. Reporting the
-- same message twice changes nothing.
create or replace function public.report_chat(
  p_conversation_id uuid,
  p_reason text,
  p_details text default null,
  p_message_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
  v_reported uuid;
  v_body text;
  v_details text := nullif(btrim(coalesce(p_details, '')), '');
begin
  if v_me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  if not exists (
    select 1 from public.chat_members
    where conversation_id = p_conversation_id and profile_id = v_me
  ) then
    raise exception 'not_a_member' using errcode = 'P0001';
  end if;

  if (select count(*) from public.chat_reports
      where reporter_id = v_me
        and created_at > now() - interval '1 hour') >= 20 then
    raise exception 'too_many_reports' using errcode = 'P0001';
  end if;

  if p_message_id is not null then
    select sender_id, body into v_reported, v_body
    from public.chat_messages
    where id = p_message_id
      and conversation_id = p_conversation_id
      and sender_id <> v_me;
    if v_reported is null then
      raise exception 'message_not_reportable' using errcode = 'P0001';
    end if;
  else
    select m.profile_id into v_reported
    from public.chat_members m
    join public.chat_conversations c on c.id = m.conversation_id
    where m.conversation_id = p_conversation_id
      and m.profile_id <> v_me
      and c.type = 'direct'
    limit 1;
  end if;

  insert into public.chat_reports (
    reporter_id, reported_profile_id, conversation_id, message_id,
    message_body, reason, details
  ) values (
    v_me, v_reported, p_conversation_id, p_message_id,
    v_body, p_reason, left(v_details, 1000)
  )
  on conflict (reporter_id, message_id) where message_id is not null
  do nothing;
end;
$$;

revoke all on function public.get_chat_block_state(uuid),
  public.set_chat_block(uuid, boolean),
  public.report_chat(uuid, text, text, uuid)
  from public, anon;
grant execute on function public.get_chat_block_state(uuid),
  public.set_chat_block(uuid, boolean),
  public.report_chat(uuid, text, text, uuid)
  to authenticated;

notify pgrst, 'reload schema';
commit;
