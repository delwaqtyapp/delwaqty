-- 1356: the admin queue for pharmacy license proofs, and the proof
-- bucket's upload limits.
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
-- The queue carries the reviewed document version (submitted_at,
-- document_path, document_etag): 1355's decide door refuses any
-- decision that does not name the version the decider saw
-- (VERSION_REQUIRED, and VERSION_CHANGED when it moved), so a queue
-- without the fingerprint would list proofs no one could decide.
--
-- The bucket 1355 created takes the same limits the driver-documents
-- bucket carries (863): 10 MB, jpeg/png/webp/pdf only. A proof is a
-- license scan; anything else is storage abuse the decider would
-- have to open. The limit lives on the bucket, not in the client: a
-- client check is a courtesy sentence, the bucket is the wall.
--
-- Depends on 1355 (declared in supabase/migrations/DEPENDENCIES.txt).
-- No top-level BEGIN/COMMIT (applier wraps). Re-runnable: the return
-- type carries document_etag, so the old shape is dropped first.

DROP FUNCTION IF EXISTS public.admin_list_pharmacy_licenses(text, integer);
CREATE OR REPLACE FUNCTION public.admin_list_pharmacy_licenses(
  p_status text DEFAULT 'submitted', p_limit integer DEFAULT 50)
 RETURNS TABLE (merchant_id uuid, merchant_name text, status text,
                license_number text, document_path text,
                document_etag text,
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
           l.document_path, l.document_etag, l.submitted_at,
           l.decided_at, l.expires_at, l.decision_reason
      FROM public.merchant_pharmacy_licenses l
      LEFT JOIN public.merchants m ON m.id = l.merchant_id
     WHERE l.status = p_status
       AND public._pharmacy_license_can_decide(auth.uid(), l.merchant_id)
     ORDER BY COALESCE(l.submitted_at, l.updated_at)
     LIMIT greatest(least(coalesce(p_limit, 50), 200), 1);
END;
$function$;

COMMENT ON FUNCTION public.admin_list_pharmacy_licenses(text, integer) IS
  '1356: the pharmacy-license decision queue by status (submitted by default). A row is listed only when the caller may decide that shop (1355 _pharmacy_license_can_decide); everyone else sees an empty list. Each row carries the reviewed document version (submitted_at, document_path, document_etag) the decide door names.';

REVOKE ALL ON FUNCTION public.admin_list_pharmacy_licenses(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_pharmacy_licenses(text, integer) TO authenticated, postgres, service_role;

-- ── the proof bucket's limits (863 shape) ────────────────────────────
-- Record what the bucket had before the settings below are applied,
-- so the difference is in the log rather than in someone's memory.
DO $notice$
DECLARE
  v_public boolean;
  v_limit bigint;
  v_mimes text[];
BEGIN
  SELECT b.public, b.file_size_limit, b.allowed_mime_types
    INTO v_public, v_limit, v_mimes
    FROM storage.buckets b WHERE b.id = 'pharmacy-licenses';
  IF v_public IS DISTINCT FROM false
     OR v_limit IS DISTINCT FROM 10485760
     OR v_mimes IS DISTINCT FROM ARRAY['image/jpeg','image/png','image/webp','application/pdf']::text[] THEN
    RAISE NOTICE '1356: pharmacy-licenses pre-existing settings public=% limit=% mimes=% - setting the intended state (private, 10MB, jpeg/png/webp/pdf)',
      v_public, v_limit, v_mimes;
  END IF;
END $notice$;

-- The intended state. public = false is restated because it is the
-- one setting that decides whether a license proof is readable by
-- anyone with the URL; the size cap and the mime list are what keep
-- arbitrary files out of the decider's viewer.
UPDATE storage.buckets
   SET public = false,
       file_size_limit = 10485760,
       allowed_mime_types = ARRAY['image/jpeg','image/png','image/webp','application/pdf']::text[]
 WHERE id = 'pharmacy-licenses';

-- ── verification: the file proves what it did ────────────────────────
-- Catalog and behavior, not body substrings: the predicate proof is
-- behavioral in supabase/tests/1356_pharmacy_license_admin_list_test.sql
-- (a caller who may decide nothing lists nothing, with rows present),
-- and the returns chain certifies the installed body carries
-- _pharmacy_license_can_decide. What this block can fail on at apply
-- time: the function missing, not security-definer/stable, anon able
-- to execute it, authenticated unable to, the status filter open, an
-- anonymous call listing rows, the queue not carrying
-- document_etag, or the bucket not private with its limits.
DO $verify$
DECLARE
  v_definer boolean;
  v_volatile "char";
BEGIN
  IF to_regprocedure('public.admin_list_pharmacy_licenses(text,integer)') IS NULL THEN
    RAISE EXCEPTION '1356 verify: admin_list_pharmacy_licenses is missing';
  END IF;
  SELECT p.prosecdef, p.provolatile INTO v_definer, v_volatile
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.admin_list_pharmacy_licenses(text,integer)');
  IF NOT v_definer OR v_volatile <> 's' THEN
    RAISE EXCEPTION '1356 verify: admin_list_pharmacy_licenses is not stable security definer';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
     WHERE p.oid = to_regprocedure('public.admin_list_pharmacy_licenses(text,integer)')
       AND 'document_etag' = ANY (p.proargnames)) THEN
    RAISE EXCEPTION '1356 verify: the queue does not carry document_etag, so no decision can name the reviewed version';
  END IF;
  IF has_function_privilege('anon', 'public.admin_list_pharmacy_licenses(text,integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '1356 verify: anon can execute the decision queue';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.admin_list_pharmacy_licenses(text,integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '1356 verify: authenticated cannot execute the decision queue';
  END IF;
  IF (SELECT count(*) FROM public.admin_list_pharmacy_licenses('not-a-status')) > 0 THEN
    RAISE EXCEPTION '1356 verify: an unknown status lists rows';
  END IF;
  IF auth.uid() IS NULL
     AND (SELECT count(*) FROM public.admin_list_pharmacy_licenses('submitted')) > 0 THEN
    RAISE EXCEPTION '1356 verify: an anonymous call lists proofs';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM storage.buckets
     WHERE id = 'pharmacy-licenses'
       AND public = false
       AND file_size_limit = 10485760
       AND allowed_mime_types = ARRAY['image/jpeg','image/png','image/webp','application/pdf']::text[]) THEN
    RAISE EXCEPTION '1356 verify: the pharmacy-licenses bucket is not private with the 10MB jpeg/png/webp/pdf limits';
  END IF;
END $verify$;
