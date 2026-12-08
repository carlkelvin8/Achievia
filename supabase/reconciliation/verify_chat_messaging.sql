-- Read-only deployment audit. Run against the intended staging project first.
begin read only;

select c.relname as table_name, c.relrowsecurity as rls_enabled,
  has_table_privilege('authenticated', c.oid, 'SELECT') as authenticated_select
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relname in ('chat_conversations', 'chat_members', 'chat_messages');

select tablename, policyname, roles, cmd, qual, with_check
from pg_policies where schemaname = 'public'
  and tablename in ('chat_conversations', 'chat_members', 'chat_messages')
order by tablename, policyname;

select p.oid::regprocedure as function_name, p.prosecdef as security_definer,
  p.proconfig,
  has_function_privilege('authenticated', p.oid, 'EXECUTE') as authenticated_execute,
  has_function_privilege('anon', p.oid, 'EXECUTE') as anonymous_execute
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.proname in
  ('is_chat_member', 'get_chat_unread_counts', 'mark_chat_read');

select to_regprocedure('public.get_chat_unread_counts()') is not null as unread_rpc_exists,
  to_regprocedure('public.mark_chat_read(uuid,uuid)') is not null as read_rpc_exists,
  exists (select 1 from information_schema.columns where table_schema = 'public'
    and table_name = 'chat_members' and column_name = 'last_read_message_id') as id_cursor_exists;

select pubname, schemaname, tablename from pg_publication_tables
where pubname = 'supabase_realtime'
  and schemaname = 'public'
  and tablename in ('chat_conversations', 'chat_members', 'chat_messages');

select indexname, indexdef from pg_indexes where schemaname = 'public'
  and tablename in ('chat_members', 'chat_messages');

select trigger_name, event_manipulation, action_timing, action_statement
from information_schema.triggers where event_object_schema = 'public'
  and event_object_table = 'chat_messages';

select has_table_privilege('authenticated', 'public.chat_members', 'UPDATE')
    as direct_membership_update_should_be_false,
  has_table_privilege('authenticated', 'public.chat_members', 'INSERT')
    as direct_membership_insert_should_be_false;
rollback;
