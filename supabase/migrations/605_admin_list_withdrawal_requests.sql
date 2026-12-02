-- 605: admin_list_withdrawal_requests — list RPC for the admin withdrawal
-- review queue (admin_review_withdrawal / admin_mark_withdrawal_paid, 601).
--
-- No list path existed at HEAD 1da91534: withdrawal_requests has only the
-- owner-select RLS policy (withdrawals_owner_select), so a direct table
-- read from the admin app returns only the admin's own driver rows, and no
-- admin list RPC existed anywhere in the repo. Without this RPC the
-- withdrawal review queue page cannot list anything. Same gate as the
-- review RPCs: country admin + FINANCIAL_SETTLEMENT_APPROVE.
--
-- Numbering: 605 (verified free in all refs). 600 is kept by the sibling
-- commissions branch (fix/commissions-n1-n4, also claimed by in-flight
-- remote pr-600-cashier); 601-604 are taken by sibling fix branches.
-- Highest merged migration at HEAD 1da91534 is 598.
--
-- Tests: supabase/tests/605_admin_list_withdrawal_requests_test.sql (added
-- to the pgTAP list in .github/workflows/ci.yml).
--
-- NOTE (CI round 2): no top-level BEGIN/COMMIT — the migration runner owns
-- the transaction (same fix as 601).
--
-- NOTE (CI round 4): the RPC below selects r.reviewed_by,
-- r.rejection_reason and r.paid_by, but the baseline withdrawal_requests
-- table (000) has none of those columns — they are written by 601's review
-- RPCs (admin_review_withdrawal / admin_mark_withdrawal_paid), and 601 is a
-- sibling branch not present in this PR's CI run, so the function failed
-- with "column r.reviewed_by does not exist". The columns are added here
-- with IF NOT EXISTS so 605 is self-contained: a no-op once 601 (which
-- merges before 605) has added them. The Dart entity parses all three
-- fields from this RPC's rows and the review page displays the rejection
-- reason, so dropping them from the RPC/test instead would break the UI.

ALTER TABLE public.withdrawal_requests
  ADD COLUMN IF NOT EXISTS reviewed_by uuid,
  ADD COLUMN IF NOT EXISTS rejection_reason text,
  ADD COLUMN IF NOT EXISTS paid_by uuid;

CREATE OR REPLACE FUNCTION public.admin_list_withdrawal_requests(
  p_status text DEFAULT 'pending', p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER STABLE SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- Same permission as admin_review_withdrawal, so the list and the
  -- action agree.
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('all','pending','approved','rejected','paid') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS');
  END IF;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'requests', coalesce((
    SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at) FROM (
      SELECT r.id, r.driver_id, d.full_name AS driver_name, r.amount,
             r.method, r.status, r.created_at, r.processed_at,
             r.reviewed_by, r.rejection_reason, r.paid_by
        FROM public.withdrawal_requests r
        LEFT JOIN public.drivers d ON d.id = r.driver_id
       WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;

GRANT EXECUTE ON FUNCTION public.admin_list_withdrawal_requests(text, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_withdrawal_requests(text, integer) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_list_withdrawal_requests(text, integer) TO service_role;
REVOKE ALL ON FUNCTION public.admin_list_withdrawal_requests(text, integer) FROM PUBLIC;

NOTIFY pgrst, 'reload schema';
