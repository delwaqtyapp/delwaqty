-- Rollback for 504 (manual, only if the migration must be undone). No BEGIN/COMMIT.
DELETE FROM public.geo_aliases WHERE source = 'name_fix_504';
DELETE FROM public.regions WHERE id = md5('regions:EG121345:2')::uuid;
UPDATE public.regions r
   SET name_ar = b.old_name_ar, metadata = b.old_metadata
  FROM public.regions_name_fix_backup b
 WHERE b.id = r.id AND b.batch = '504';
DROP INDEX IF EXISTS public.idx_regions_parent_sort_key;
ALTER TABLE public.regions DROP COLUMN IF EXISTS sort_key;
DROP FUNCTION IF EXISTS public.arabic_sort_key(text);
-- regions_name_fix_backup is kept on purpose (audit trail).
