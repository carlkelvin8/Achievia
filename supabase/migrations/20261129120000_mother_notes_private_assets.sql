begin;
set local lock_timeout = '5s';

-- Deploy only after inventory and backup. The mapping is populated after each
-- object has been copied and checksum-verified in the private bucket.
insert into storage.buckets (id, name, public)
values ('mother-notes', 'mother-notes', false)
on conflict (id) do update set public = false;

create table if not exists private.mother_notes_assets (
  module_id bigint not null references public.modules(id) on delete restrict,
  asset_kind text not null check (asset_kind in ('file', 'image')),
  object_path text not null check (
    length(object_path) between 1 and 1024
    and object_path !~ '(^/|(^|/)\.\.?(/|$)|[[:cntrl:]])'
  ),
  source_bucket text not null,
  source_path text not null,
  source_etag text,
  content_sha256 text not null check (content_sha256 ~ '^[0-9a-f]{64}$'),
  byte_size bigint not null check (byte_size > 0),
  copied_at timestamptz not null default now(),
  primary key (module_id, asset_kind),
  unique (object_path)
);
revoke all on private.mother_notes_assets from public, anon, authenticated;
grant select on private.mother_notes_assets to service_role;

-- Restrictive means a broad permissive storage policy cannot make the new
-- bucket directly readable. Signed downloads use the service role internally.
drop policy if exists "Mother Notes objects require signed URL" on storage.objects;
create policy "Mother Notes objects require signed URL" on storage.objects
  as restrictive for select to public
  using (bucket_id <> 'mother-notes');

create or replace function public.get_mother_notes_asset(p_module_id bigint, p_kind text)
returns text
language sql stable security definer set search_path = ''
as $$
  select a.object_path
  from private.mother_notes_assets a
  join public.modules m on m.id = a.module_id
  where a.module_id = p_module_id
    and a.asset_kind = p_kind
    and lower(m.status::text) in ('published', 'active')
    and m.deleted_at is null
    and (select private.can_access_mother_notes())
  limit 1;
$$;
revoke all on function public.get_mother_notes_asset(bigint, text)
  from public, anon;
grant execute on function public.get_mother_notes_asset(bigint, text)
  to authenticated;

notify pgrst, 'reload schema';
commit;
