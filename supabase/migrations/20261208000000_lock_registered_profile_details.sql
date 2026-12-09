-- Students may update their avatar and profile preferences, but registration
-- identity fields stay administrator-managed so generated document watermarks
-- use the name captured when the account was registered.
begin;
set local lock_timeout = '5s';

revoke update on public.profiles from anon, authenticated;
revoke update (
  first_name,
  middle_name,
  last_name,
  bio,
  age,
  username,
  email,
  university,
  course_id,
  birth_date,
  full_address
) on public.profiles from anon, authenticated;

grant update (profile_image, purpose, mantra, date_of_examination)
  on public.profiles to authenticated;

notify pgrst, 'reload schema';
commit;
