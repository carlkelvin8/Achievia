-- Read-only inventory against the production schema before any cutover.
-- A basename candidate is diagnostic only; never copy it without checking
-- the bytes and ownership against the original uploader's records.
with refs as (
  select id as module_id, 'file'::text as asset_kind,
         trim(both '/' from file) as source_path
  from public.modules where nullif(btrim(file), '') is not null
  union all
  select id, 'image', trim(both '/' from image)
  from public.modules where nullif(btrim(image), '') is not null
)
select r.module_id, r.asset_kind, r.source_path,
       o.bucket_id as exact_bucket, o.id as exact_object_id,
       o.metadata ->> 'size' as exact_size_bytes,
       o.metadata ->> 'eTag' as exact_etag,
       o.updated_at as exact_updated_at,
       coalesce((
         select jsonb_agg(jsonb_build_object(
           'bucket', candidate.bucket_id, 'path', candidate.name,
           'object_id', candidate.id) order by candidate.bucket_id, candidate.name)
         from storage.objects candidate
         where lower(regexp_replace(candidate.name, '^.*/', '')) =
               lower(regexp_replace(r.source_path, '^.*/', ''))
           and (candidate.bucket_id <> 'admin' or candidate.name <> r.source_path)
       ), '[]'::jsonb) as alternate_basename_candidates
from refs r
left join storage.objects o
  on o.bucket_id = 'admin' and o.name = r.source_path
order by r.module_id, r.asset_kind;
