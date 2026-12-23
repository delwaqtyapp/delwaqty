-- Rollback for 1421. No BEGIN/COMMIT: the applier wraps this.
--
-- WHAT THIS UNDOES, in the order the forward migration did it:
--   1. the grants 1421's sweep took, restored from the log rows it wrote - only those rows, by swept_by,
--      so 1419's rows are left for 1419's rollback and neither rollback restores what the other took;
--   2. the three helper functions;
--   3. the swept_by column, which 1421 added and 1419 does not know about.
--
-- It does not touch the guard, the log table, or any row whose swept_by is '1419': those belong to 1419's
-- rollback, which runs after this one in the applier's reverse order.

DO $undo_grants$
DECLARE
  r record;
BEGIN
  IF to_regclass('public.acl_truncate_revocations') IS NULL THEN
    RAISE NOTICE '1421 rollback: no acl_truncate_revocations table, so 1419 was rolled back first and there is nothing of 1421''s to restore';
    RETURN;
  END IF;
  FOR r IN
    SELECT schema_name, table_name, grantee
      FROM public.acl_truncate_revocations
     WHERE swept_by = '1421'
     ORDER BY schema_name, table_name, grantee
  LOOP
    IF EXISTS (SELECT 1
                 FROM pg_catalog.pg_class c
                 JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
                WHERE n.nspname = r.schema_name AND c.relname = r.table_name) THEN
      PERFORM public._acl_truncate_restore(r.schema_name, r.table_name, r.grantee);
    END IF;
  END LOOP;
  DELETE FROM public.acl_truncate_revocations WHERE swept_by = '1421';
END
$undo_grants$;

DROP FUNCTION IF EXISTS public._acl_truncate_sweep(text);
DROP FUNCTION IF EXISTS public._acl_truncate_revoke(text, text, text, text);
DROP FUNCTION IF EXISTS public._acl_truncate_restore(text, text, text);

DO $undo_column$
BEGIN
  IF to_regclass('public.acl_truncate_revocations') IS NOT NULL THEN
    ALTER TABLE public.acl_truncate_revocations DROP COLUMN IF EXISTS swept_by;
  END IF;
END
$undo_column$;
