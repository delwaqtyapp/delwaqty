-- 1356: the admin queue for pharmacy license proofs.
--
-- 1355 landed the gate and its three doors (submit, decide, revoke)
-- plus the per-shop state read, but no way for a decider to FIND the
-- proofs waiting on him: merchant_pharmacy_licenses is RLS-on with no
-- client grants, so the admin app cannot list it, and the per-shop
-- state RPC answers only about a shop the caller already names. The
-- Flutter admin door this migration serves needs the queue itself.
--
-- One read-only list, gated by the same predicate that gates the
-- decision: a row is listed only when _pharmacy_license_can_decide
-- says the caller may decide THAT shop (owner: all; a delegate: his
-- grant's region scope; a delegate never sees his own shop). A caller
-- who can decide nothing gets an empty list, never an error that
-- confirms rows exist. The status filter is closed: anything outside
-- submitted/approved/revoked lists nothing.
--
-- Depends on 1355 (declared in supabase/migrations/DEPENDENCIES.txt).
-- No top-level BEGIN/COMMIT (applier wraps). Re-runnable.

CREATE OR REPLACE FUNCTION public.admin_list_pharmacy_licenses(
  p_status text DEFAULT 'submitted', p_limit integer DEFAULT 50)
 RETURNS TABLE (merchant_id uuid, merchant_name text, status text,
                license_number text, document_path text,
                submitted_at timestamptz, decided_at timestamptz,
                expires_at date, decision_reason text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN;
  END IF;
  IF p_status NOT IN ('submitted', 'approved', 'revoked') THEN
    RETURN;
  END IF;
  RETURN QUERY
    SELECT l.merchant_id, m.name, l.status, l.license_number,
           l.document_path, l.submitted_at, l.decided_at, l.expires_at,
           l.decision_reason
      FROM public.merchant_pharmacy_licenses l
      LEFT JOIN public.merchants m ON m.id = l.merchant_id
     WHERE l.status = p_status
       AND public._pharmacy_license_can_decide(auth.uid(), l.merchant_id)
     ORDER BY COALESCE(l.submitted_at, l.updated_at)
     LIMIT greatest(least(coalesce(p_limit, 50), 200), 1);
END;
$function$;

COMMENT ON FUNCTION public.admin_list_pharmacy_licenses(text, integer) IS
  '1356: the pharmacy-license decision queue by status (submitted by default). A row is listed only when the caller may decide that shop (1355 _pharmacy_license_can_decide); everyone else sees an empty list.';

REVOKE ALL ON FUNCTION public.admin_list_pharmacy_licenses(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_pharmacy_licenses(text, integer) TO authenticated, postgres, service_role;

-- ── postcheck: the file proves what it did ──────────────────────────
DO $post$
DECLARE
  v_def text;
BEGIN
  IF to_regprocedure('public.admin_list_pharmacy_licenses(text,integer)') IS NULL THEN
    RAISE EXCEPTION '1356 postcheck: admin_list_pharmacy_licenses is missing';
  END IF;
  v_def := pg_get_functiondef('public.admin_list_pharmacy_licenses(text,integer)'::regprocedure);
  IF position('_pharmacy_license_can_decide' in v_def) = 0 THEN
    RAISE EXCEPTION '1356 postcheck: the queue is not gated by the decide predicate, so it would list proofs to callers who may not decide them';
  END IF;
  IF position('auth.uid() IS NULL' in v_def) = 0 THEN
    RAISE EXCEPTION '1356 postcheck: an anonymous caller is not refused the queue';
  END IF;
END $post$;
