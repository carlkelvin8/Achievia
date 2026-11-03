-- Undoes the function from supabase/proposed/20261103300000_delete_my_account.sql.
-- Accounts already deleted cannot be restored, and the user_id columns stay
-- nullable with ON DELETE SET NULL: orders of deleted accounts have no owner to
-- put back.
begin;

drop function if exists public.delete_my_account(text);

notify pgrst, 'reload schema';
commit;
