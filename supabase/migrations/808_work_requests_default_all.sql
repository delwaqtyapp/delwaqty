-- 808: the work-requests list without a filter must mean "all" (R4-07).
--
-- The admin opens the work-requests list without choosing a status and finds
-- it empty, thinking there are no requests, while 3 approved requests exist
-- that only appear when "approved" is chosen explicitly. list_work_requests
-- defaults p_status to 'pending', so a no-argument call returns only the
-- pending bucket - which is empty on prod today - and the admin page itself
-- opens on 'pending' too. "No filter" must mean "all", not "pending".
--
-- Fix (both defaults, same change):
--   * SQL: list_work_requests(p_status text DEFAULT 'all'). The WHERE clause
--     already handles 'all' (and NULL); only the default changes. The
--     _can_review_applications gate, the columns, and the 200-row limit are
--     untouched. Explicit 'pending' still returns only pending.
--   * Dart (same PR): the admin page opens on 'all' (initial _status and
--     the tab-switch reset - 'all' is valid for both tabs' RPCs, so the
--     reset keeps its vocabulary-safety purpose) and the two provider doc
--     comments say 'all' (default).
--
-- Method: CREATE OR REPLACE on list_work_requests only (same signature
-- shape, so grants are preserved). A0 refuses unless the live body is the
-- 555 body (pending default + the 'all' branch + the review gate).
-- Rollback: supabase/rollback/808_work_requests_default_all_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).
--
-- Number: renumbered 749 -> 808. 749 belongs to #611, which is in the
-- merge group; 808 is the next free number above 807.

DO $a0$
BEGIN
  IF to_regprocedure('public.list_work_requests(text)') IS NULL THEN
    RAISE EXCEPTION 'A0: list_work_requests missing';
  END IF;
  IF position('DEFAULT ''pending''' in pg_get_functiondef('public.list_work_requests(text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'A0: list_work_requests is not the 555 body (pending default missing) - reconcile drift first';
  END IF;
  IF position('p_status = ''all''' in pg_get_functiondef('public.list_work_requests(text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'A0: list_work_requests lost its all branch - pre-image changed';
  END IF;
  IF position('_can_review_applications' in pg_get_functiondef('public.list_work_requests(text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'A0: list_work_requests lost its review gate - pre-image changed';
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public.list_work_requests(p_status text DEFAULT 'all')
 RETURNS TABLE(id uuid, user_id uuid, full_name text, email text, account_type text, service text,
               display_name text, contact_phone text, has_id_card boolean, has_driving_license boolean,
               has_trade_license boolean, has_commercial_register boolean, id_card_path text,
               status text, rejection_reason text, created_at timestamptz)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT r.id, r.user_id, u.full_name, u.email, r.account_type, r.service, r.display_name,
         r.contact_phone, r.id_card_path IS NOT NULL, r.driving_license_path IS NOT NULL,
         r.trade_license_path IS NOT NULL, r.commercial_register_path IS NOT NULL,
         r.id_card_path, r.status, r.rejection_reason, r.created_at
    FROM public.work_requests r
    JOIN public.users u ON u.id = r.user_id
   WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
     AND auth.uid() IS NOT NULL AND public._can_review_applications(r.region_id)
   ORDER BY r.created_at DESC
   LIMIT 200;
$f$;

DO $post$
BEGIN
  IF position('DEFAULT ''all''' in pg_get_functiondef('public.list_work_requests(text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '808: list_work_requests did not take the all default';
  END IF;
  IF position('_can_review_applications' in pg_get_functiondef('public.list_work_requests(text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '808: list_work_requests lost its review gate';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.list_work_requests(text)', 'EXECUTE') THEN
    RAISE EXCEPTION '749: authenticated lost EXECUTE on list_work_requests';
  END IF;
END $post$;
