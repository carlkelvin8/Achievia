-- Read-only production checks after the private-assets schema is installed.
-- Stop if missing_sources > 0 or private_mappings do not cover references.
with refs as (
  select id as module_id, 'file'::text as asset_kind,
         trim(both '/' from file) as source_path
  from public.modules where nullif(btrim(file),'') is not null
  union all
  select id, 'image', trim(both '/' from image)
  from public.modules where nullif(btrim(image),'') is not null
), inventory as (
  select r.*, o.id as source_object_id,
         p.object_path as private_path,
         private_o.id as private_object_id
  from refs r
  left join storage.objects o
    on o.bucket_id = 'admin' and o.name = r.source_path
  left join private.mother_notes_assets p
    on p.module_id = r.module_id and p.asset_kind = r.asset_kind
  left join storage.objects private_o
    on private_o.bucket_id = 'mother-notes'
   and private_o.name = p.object_path
)
select asset_kind, count(*) as references,
       count(source_object_id) as public_sources,
       count(*) - count(source_object_id) as missing_sources,
       count(private_path) as private_mappings,
       count(private_object_id) as private_objects,
       array_agg(module_id order by module_id)
         filter (where source_object_id is null and private_object_id is null)
         as unresolved_module_ids
from inventory group by asset_kind order by asset_kind;

-- Check for accidental broad access and status drift separately.
select id, public from storage.buckets
where id in ('admin', 'mother-notes') order by id;
select mode, status, count(*) from public.payment_orders
group by mode, status order by mode, status;
