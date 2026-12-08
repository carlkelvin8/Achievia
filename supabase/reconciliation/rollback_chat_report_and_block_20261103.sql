-- Undoes supabase/proposed/20261103200000_chat_report_and_block.sql.
-- This deletes every block and every report: export chat_reports first.
begin;

drop trigger if exists zz_reject_blocked_chat_message on public.chat_messages;
drop function if exists public.reject_blocked_chat_message();
drop function if exists public.get_chat_block_state(uuid);
drop function if exists public.set_chat_block(uuid, boolean);
drop function if exists public.report_chat(uuid, text, text, uuid);
drop table if exists public.chat_reports;
drop table if exists public.chat_blocks;

notify pgrst, 'reload schema';
commit;
