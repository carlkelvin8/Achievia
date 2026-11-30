-- Read state is advanced only through a message actually displayed by the
-- caller. A concurrent incoming message must remain unread.
begin;
create or replace function public.get_chat_unread_counts()
returns table(conversation_id uuid, unread_count bigint)
language sql stable security invoker set search_path = '' as $$
  select cm.conversation_id, count(m.id)
  from public.chat_members cm
  left join public.chat_messages m on m.conversation_id = cm.conversation_id
    and m.sender_id <> (select auth.uid())
    and (cm.last_read_at is null or m.created_at > cm.last_read_at)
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
    set last_read_at = greatest(last_read_at, message_time)
    where conversation_id = p_conversation_id and profile_id = auth.uid();
end;
$$;
revoke all on function public.get_chat_unread_counts() from public, anon;
revoke all on function public.mark_chat_read(uuid, uuid) from public, anon;
grant execute on function public.get_chat_unread_counts() to authenticated;
grant execute on function public.mark_chat_read(uuid, uuid) to authenticated;

-- All events still pass the existing member-only SELECT RLS policies.
do $$ declare t text; begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['chat_messages', 'chat_members', 'chat_conversations'] loop
      if not exists (select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;
notify pgrst, 'reload schema';
commit;
