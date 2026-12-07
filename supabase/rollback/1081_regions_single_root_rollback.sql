-- 1081_regions_single_root_rollback.sql
--
-- Undoes 1081_regions_single_root.sql: the four comments, then the constraint, then
-- the column it reads.
--
-- A comment is cleared only when it is this file's. A pre-existing comment on one of
-- these four functions would be someone's note about the door, and dropping it to
-- NULL because a rollback ran is the kind of silent loss a rollback must not cause.
--
-- The column is dropped last and explicitly: dropping it would drop the constraint
-- with it, but a rollback that relies on that would leave no statement to read if the
-- column ever stopped being the only thing carrying the constraint.

DO $rb1081$
DECLARE
  v_fns text[] := ARRAY['public.admin_list_payout_requests(text,integer)',
                        'public.admin_review_payout(uuid,boolean,text)',
                        'public.admin_mark_payout_paid(uuid,text,text)',
                        'public.admin_reverse_payout(uuid,text)'];
  v_t   text;
BEGIN
  FOREACH v_t IN ARRAY v_fns LOOP
    IF position('1081:' in COALESCE(obj_description(v_t::regprocedure, 'pg_proc'), '')) > 0 THEN
      EXECUTE format('COMMENT ON FUNCTION %s IS NULL', v_t);
    END IF;
  END LOOP;
END
$rb1081$;

ALTER TABLE public.regions DROP CONSTRAINT IF EXISTS regions_single_root;
ALTER TABLE public.regions DROP COLUMN IF EXISTS root_marker;
