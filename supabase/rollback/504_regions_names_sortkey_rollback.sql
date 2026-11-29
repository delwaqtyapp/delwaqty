-- Rollback for 504 (manual, only if the migration must be undone). No BEGIN/COMMIT.
-- The new village (Kafr El Dalil) may have been referenced since 504 ran (user region
-- preferences, users, addresses, places, assignments, ...). Deleting it would cascade or
-- null those references, so the rollback ABORTS if anything points at it. In that case
-- keep the row (or re-point the references) instead of rolling back.
DO $$
DECLARE
  v_new uuid := md5('regions:EG121345:2')::uuid;
  fk record;
  n bigint;
BEGIN
  FOR fk IN
    SELECT c.conrelid::regclass AS tbl, a.attname AS col
      FROM pg_constraint c
      JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
     WHERE c.contype = 'f' AND c.confrelid = 'public.regions'::regclass
  LOOP
    EXECUTE format('SELECT count(*) FROM %s WHERE %I = $1', fk.tbl, fk.col) INTO n USING v_new;
    IF n > 0 THEN
      RAISE EXCEPTION 'ROLLBACK_BLOCKED: % rows in % reference the new village', n, fk.tbl;
    END IF;
  END LOOP;
END $$;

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
