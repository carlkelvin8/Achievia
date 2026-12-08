-- Forward-only companion to 20261107000000_chat_unread_and_realtime.sql.
-- Retain the existing timestamp for compatibility with earlier read receipts.
begin;
set local lock_timeout = '5s';

-- No FK: a read boundary remains meaningful if its message is later deleted.
alter table public.chat_members
  add column if not exists last_read_message_id uuid;

-- Matches the history keyset ORDER BY and the unread timestamp/ID boundary.
create index if not exists chat_messages_conversation_created_id_idx
  on public.chat_messages(conversation_id, created_at, id);

create or replace function public.get_chat_unread_counts()
returns table(conversation_id uuid, unread_count bigint)
language sql stable security invoker set search_path = '' as $$
  select cm.conversation_id, count(m.id)
  from public.chat_members cm
  left join public.chat_messages m on m.conversation_id = cm.conversation_id
    and m.sender_id <> (select auth.uid())
    and (cm.last_read_at is null or m.created_at > cm.last_read_at
      or (m.created_at = cm.last_read_at and m.id > cm.last_read_message_id))
  where cm.profile_id = (select auth.uid())
  group by cm.conversation_id;
$$;

create or replace function public.mark_chat_read(
  p_conversation_id uuid, p_message_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare message_time timestamptz;
begin
  if auth.uid() is null or not public.is_chat_member(p_conversation_id) then
    raise exception 'Conversation is not accessible' using errcode = '42501';
  end if;
  select created_at into message_time from public.chat_messages
    where id = p_message_id and conversation_id = p_conversation_id;
  if message_time is null then
    raise exception 'Message is not in this conversation' using errcode = '22023';
  end if;
  update public.chat_members
    set last_read_at = message_time, last_read_message_id = p_message_id
    where conversation_id = p_conversation_id and profile_id = auth.uid()
      and (last_read_at is null or message_time > last_read_at
        or (message_time = last_read_at and p_message_id > last_read_message_id));
  -- Legacy timestamp-only receipts cover every message at their timestamp.
  -- NULL ID comparison intentionally preserves that boundary until it advances.
end;
$$;
revoke all on function public.get_chat_unread_counts() from public, anon;
revoke all on function public.mark_chat_read(uuid, uuid) from public, anon;
grant execute on function public.get_chat_unread_counts() to authenticated;
grant execute on function public.mark_chat_read(uuid, uuid) to authenticated;
notify pgrst, 'reload schema';
commit;
