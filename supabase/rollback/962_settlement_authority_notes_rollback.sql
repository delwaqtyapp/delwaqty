-- Rollback for 962: the settlement authority comments are removed.
--
-- A comment carries no behaviour, so undoing it is clearing it. This file names
-- the same six objects 962 comments, clears each one, and asserts every one is
-- gone afterwards, so a rollback that half ran cannot pass.
--
-- Nothing else changes: no body, no privilege, no policy, no row.
--
-- Run it with scripts/run_rollback.sh, never plain psql. No top-level
-- BEGIN/COMMIT.

COMMENT ON FUNCTION public.has_permission(text, uuid, uuid) IS NULL;
COMMENT ON FUNCTION public.finalize_driver_earnings(timestamp with time zone) IS NULL;
COMMENT ON FUNCTION public.approve_settlement_request(uuid) IS NULL;
COMMENT ON FUNCTION public.reject_settlement_request(uuid, text) IS NULL;
COMMENT ON FUNCTION public.submit_settlement_request(numeric, text, text, text, text) IS NULL;
COMMENT ON TABLE public.platform_settlements IS NULL;

DO $post$
DECLARE
  v_left int;
BEGIN
  SELECT count(*) INTO v_left
    FROM (VALUES
      (obj_description('public.has_permission(text,uuid,uuid)'::regprocedure, 'pg_proc')),
      (obj_description('public.finalize_driver_earnings(timestamp with time zone)'::regprocedure, 'pg_proc')),
      (obj_description('public.approve_settlement_request(uuid)'::regprocedure, 'pg_proc')),
      (obj_description('public.reject_settlement_request(uuid,text)'::regprocedure, 'pg_proc')),
      (obj_description('public.submit_settlement_request(numeric,text,text,text,text)'::regprocedure, 'pg_proc')),
      (obj_description('public.platform_settlements'::regclass, 'pg_class'))
    ) AS c(comment)
   WHERE c.comment IS NOT NULL;
  IF v_left <> 0 THEN
    RAISE EXCEPTION '962 rollback postcheck: % comment(s) survived the rollback', v_left;
  END IF;
END
$post$;
