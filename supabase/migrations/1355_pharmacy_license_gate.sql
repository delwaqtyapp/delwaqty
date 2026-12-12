-- 1355: a licensed pharmacy, and only a licensed pharmacy, may use the cashier.
--
-- Number: 1355 by the recorded procedure (CONTRIBUTING "Migration numbers",
-- read live on master a587015e): highest on master is 1354; the claimed set
-- is listed in the PR body from the full open-PR scan of 2026-12-12.
-- Provisional until merge, as the procedure states; the merge-time
-- allocator settles it. No installed body reads its own number; the
-- /* 1355 */ markers in patched bodies are comments, so a renumber is a
-- rename plus a marker edit, nothing more.
--
-- Founder decision (Elsayed, 2026-12-12 11:27 EET, verbatim):
-- «أيوه — صيدلية مرخصة بس وبإثبات ترخيص» — a licensed pharmacy only, and
-- with license proof. The design this implements is
-- pharmacy-license-gate-design-2026-12-12.md (read on master 1b5bf063).
--
-- What the decision opens and what it does not:
--   * A pharmacy merchant may use the cashier (catalogue, sale, sync)
--     only while an approved license proof is on record for that shop.
--   * Without approved proof nothing changes: the #1868 medicine
--     refusal stands, now also on the server, so a modified client
--     cannot walk past the till's own gate.
--   * Medicine sales to customer apps stay closed until company
--     registration. Approval opens the cashier only; every customer
--     read and order path excludes medicine unconditionally.
--   * Revoking the approval closes the gate on the server at once.
--
-- State machine (one row per merchant; no row = 'none'):
--   none|revoked -> submitted   shop owner submits proof (document path
--                               in the private pharmacy-licenses bucket
--                               + license number). Gate stays closed.
--   submitted -> approved       owner, or an active admin holding an
--                               explicit PHARMACY_LICENSE_APPROVE grant
--                               (owner-only to grant, 603 inversion;
--                               the default matrix never counts, 658).
--                               Approval also sets merchants.type =
--                               'pharmacy'; the type alone opens nothing.
--   submitted -> none           rejection, reason required; the row is
--                               deleted and the event history keeps it.
--   approved -> revoked         reason required; immediate server
--                               effect, medicine products are bumped so
--                               the next pull removes them from tills.
--   approved -> submitted       resubmission (renewal) closes the gate
--                               until a new decision. Continuity across
--                               renewal is a separate owner question.
--   Expiry: expires_at is optional (read off the document by the
--   decider). The gate is open only while approved AND (expires_at IS
--   NULL OR expires_at >= CURRENT_DATE). The founder did not mention
--   expiry; the column is optional and changes no state.
--
-- Enforcement points (server first; the till mirrors):
--   1. products trigger: is_medicine, or a name that declares medicine
--      (the till's MedicineGate terms, same normalization), needs an
--      approved proof, else PHARMACY_LICENSE_REQUIRED. A medicine name
--      flags the row on write, and rows written before 1355 (no server
--      name gate existed) are backfilled to is_medicine=true before the
--      trigger is created, so no unflagged medicine row survives.
--   2. cashier_license_issue: a type='pharmacy' shop gets no cashier
--      licence (trial or paid) without approved proof.
--   3. cashier_sync_push sale op: a medicine line (flagged product,
--      declared flag, drug_catalog_id, or a medicine name) without
--      approved proof refuses the whole op as a final refusal
--      (PHARMACY_LICENSE_REQUIRED / PHARMACY_LICENSE_REVOKED). Return
--      lines (qty <= 0) and voids are not gated: correcting a sale
--      made while approved stays possible after a revoke.
--   4. pos_create_sale (mobile till): same refusal before pricing.
--   5. cashier_sync_pull: returns the license state, carries
--      is_medicine per product, excludes medicine products while
--      unapproved and reports them as removals.
--   6. Customer surface: a restrictive SELECT policy hides medicine
--      products (flag or medicine name) from anon/authenticated
--      non-owners; orders and order_items triggers refuse pharmacy
--      merchants and medicine products outright; nearby_merchants
--      never lists a pharmacy; and the views the customer app
--      actually reads (products_public, merchants_public - owner-
--      executed, so the table policies do not reach them) carry the
--      same exclusion in their own bodies.
--   7. The proof document is bound to the decision: a submission
--      whose document object does not exist is refused; the
--      decision names the reviewed version (submitted_at,
--      document_path, document fingerprint) and refuses a changed
--      one; the approved document cannot be replaced under the
--      approval, and the approval predicate itself re-checks the
--      fingerprint, so a tampered document closes the gate.
--
-- The system does not verify a license with any government body; no
-- such integration exists. Approval is a recorded human decision by
-- the owner or his explicit delegate.
--
-- Idempotent anchor patches (1353/1252 pattern): each patch skips when
-- its end state is already present and raises when its anchor is not
-- found exactly once. No top-level BEGIN/COMMIT.

-- ── 0. preflight: every object this file patches or calls must exist ──
DO $m1355_pre$
BEGIN
  IF to_regclass('public.merchants') IS NULL
     OR to_regclass('public.products') IS NULL
     OR to_regclass('public.orders') IS NULL
     OR to_regclass('public.order_items') IS NULL
     OR to_regclass('public.admin_permission_grants') IS NULL
     OR to_regclass('storage.buckets') IS NULL
     OR to_regclass('storage.objects') IS NULL
     OR to_regclass('public.products_public') IS NULL
     OR to_regclass('public.merchants_public') IS NULL THEN
    RAISE EXCEPTION '1355 aborted: a table this migration needs is missing';
  END IF;
  IF to_regprocedure('public._valid_permission(text)') IS NULL
     OR to_regprocedure('public._owner_only_permission(text)') IS NULL
     OR to_regprocedure('public._is_owner_uid(uuid)') IS NULL
     OR to_regprocedure('public._is_active_admin_uid(uuid)') IS NULL
     OR to_regprocedure('public._is_merchant_owner_only(uuid)') IS NULL
     OR to_regprocedure('public._merchant_region_id(uuid)') IS NULL
     OR to_regprocedure('public._region_within(uuid,uuid)') IS NULL
     OR to_regprocedure('public._storage_uuid_segment(text,integer)') IS NULL
     OR to_regprocedure('public.write_audit(text,text,text,jsonb)') IS NULL
     OR to_regprocedure('public.is_admin()') IS NULL
     OR to_regprocedure('public.cashier_license_issue(uuid,text,integer,boolean)') IS NULL
     OR to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)') IS NULL
     OR to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)') IS NULL
     OR to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)') IS NULL
     OR to_regprocedure('public.nearby_merchants(numeric,numeric,integer)') IS NULL THEN
    RAISE EXCEPTION '1355 aborted: a function this migration patches or calls is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'orders'
                    AND column_name = 'merchant_id')
     OR NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'order_items'
                    AND column_name = 'product_id')
     OR NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'products'
                    AND column_name = 'name_ar') THEN
    RAISE EXCEPTION '1355 aborted: orders.merchant_id / order_items.product_id / products.name_ar drift';
  END IF;
END $m1355_pre$;

-- ── 1. products.is_medicine ──────────────────────────────────────────
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS is_medicine boolean NOT NULL DEFAULT false;

DO $m1355_col$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'products'
                    AND column_name = 'is_medicine'
                    AND data_type = 'boolean' AND is_nullable = 'NO') THEN
    RAISE EXCEPTION '1355 aborted: products.is_medicine is not a NOT NULL boolean';
  END IF;
END $m1355_col$;

-- ── 2. license state + append-only history ───────────────────────────
CREATE TABLE IF NOT EXISTS public.merchant_pharmacy_licenses (
  merchant_id    uuid PRIMARY KEY REFERENCES public.merchants(id) ON DELETE CASCADE,
  status         text NOT NULL CHECK (status IN ('submitted', 'approved', 'revoked')),
  license_number text NOT NULL CHECK (char_length(btrim(license_number)) >= 3),
  document_path  text NOT NULL CHECK (char_length(btrim(document_path)) > 0),
  document_etag  text,
  submitted_by   uuid NOT NULL REFERENCES public.users(id),
  submitted_at   timestamptz NOT NULL DEFAULT now(),
  decided_by     uuid REFERENCES public.users(id),
  decided_at     timestamptz,
  decision_reason text,
  expires_at     date,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  CHECK (status <> 'approved' OR (decided_by IS NOT NULL AND decided_at IS NOT NULL)),
  CHECK (status <> 'revoked' OR (decided_by IS NOT NULL AND decided_at IS NOT NULL
         AND char_length(btrim(COALESCE(decision_reason, ''))) >= 3))
);

CREATE TABLE IF NOT EXISTS public.merchant_pharmacy_license_events (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  merchant_id    uuid NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  from_status    text NOT NULL CHECK (from_status IN ('none', 'submitted', 'approved', 'revoked')),
  to_status      text NOT NULL CHECK (to_status IN ('none', 'submitted', 'approved', 'revoked')),
  actor_id       uuid NOT NULL REFERENCES public.users(id),
  reason         text,
  document_path  text,
  document_etag  text,
  license_number text,
  created_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS merchant_pharmacy_license_events_merchant_idx
  ON public.merchant_pharmacy_license_events (merchant_id, created_at);

-- The fingerprint columns, for a table an earlier 1355 apply created.
ALTER TABLE public.merchant_pharmacy_licenses
  ADD COLUMN IF NOT EXISTS document_etag text;
ALTER TABLE public.merchant_pharmacy_license_events
  ADD COLUMN IF NOT EXISTS document_etag text;

-- No client access at all: RLS on, no policies, no client grants. The
-- RPCs below (SECURITY DEFINER) are the only doors, the same shape as
-- merchant_penalties. Events are append-only for every client role.
ALTER TABLE public.merchant_pharmacy_licenses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_pharmacy_license_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.merchant_pharmacy_licenses FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.merchant_pharmacy_license_events FROM PUBLIC, anon, authenticated;
REVOKE UPDATE, DELETE ON TABLE public.merchant_pharmacy_license_events FROM service_role;

-- ── 3. the name match: the till's MedicineGate, on the server ────────
-- Same strong terms and the same Arabic normalization as
-- pos/Delwaqty.Pos.Core/Sales/MedicineGate.cs, so a name the till
-- refuses cannot be created or sold by a modified client, and a name
-- the till allows (دوار الشمس) is allowed here too.
CREATE OR REPLACE FUNCTION public._medicine_name_normalize(p_text text)
 RETURNS text LANGUAGE sql IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT translate(
           regexp_replace(lower(btrim(COALESCE(p_text, ''))),
                          '[' || chr(1611) || '-' || chr(1631) || chr(1648) || chr(1600) || ']',
                          '', 'g'),
           'أإآٱةى', 'ااااهي');
$function$;
-- The two match functions are pure IMMUTABLE text functions (no table
-- reads, search_path pinned) and the customer policies below call the
-- match by name, so anon/authenticated hold EXECUTE: without it every
-- customer product read would fail on the policy's own privilege.
REVOKE ALL ON FUNCTION public._medicine_name_normalize(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._medicine_name_normalize(text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION public._medicine_name_match(p_name text)
 RETURNS boolean LANGUAGE sql IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT CASE WHEN btrim(COALESCE(p_name, '')) = '' THEN false
    ELSE public._medicine_name_normalize(p_name) LIKE ANY (ARRAY[
           '%دواء%', '%ادويه%', '%روشته%', '%صيدليه%', '%مضاد حيوي%', '%برشام%',
           '%medicine%', '%prescription%', '%pharmacy%', '%antibiotic%'])
      OR EXISTS (SELECT 1
                   FROM unnest(regexp_split_to_array(
                          public._medicine_name_normalize(p_name),
                          -- The till gate's exact split set (space, tab, CR,
                          -- LF, - _ / ( ) . ,), spelled with chr() so no
                          -- regex escape reading can drift from it.
                          '[' || chr(32) || chr(9) || chr(13) || chr(10)
                              || '\-_/().,]+')) AS w(word)
                  WHERE w.word IN ('دوا', 'الدوا'))
  END;
$function$;
REVOKE ALL ON FUNCTION public._medicine_name_match(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._medicine_name_match(text) TO anon, authenticated;

-- ── 4. the gate predicate: fail closed on every absence ──────────────
CREATE OR REPLACE FUNCTION public._pharmacy_license_status(p_merchant_id uuid)
 RETURNS text LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE((SELECT l.status FROM public.merchant_pharmacy_licenses l
                    WHERE l.merchant_id = p_merchant_id), 'none');
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_license_status(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._pharmacy_license_approved(p_merchant_id uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- The COALESCE wraps the subquery (1353): a missing row is false,
  -- never NULL, so `IF NOT _pharmacy_license_approved(...)` fires.
  SELECT COALESCE((SELECT l.status = 'approved'
                     AND (l.expires_at IS NULL OR l.expires_at >= CURRENT_DATE)
                     AND m.status = 'active'
                     -- The approval is bound to the document that was
                     -- decided: if the approved proof object is gone
                     -- or its fingerprint no longer matches the one
                     -- recorded at decision time, the gate closes.
                     AND l.document_etag IS NOT NULL
                     AND public._pharmacy_license_document_etag(l.document_path)
                         = l.document_etag
                     FROM public.merchant_pharmacy_licenses l
                     JOIN public.merchants m ON m.id = l.merchant_id
                    WHERE l.merchant_id = p_merchant_id), false);
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_license_approved(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._pharmacy_license_state_json(p_merchant_id uuid)
 RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT jsonb_build_object(
    'status', public._pharmacy_license_status(p_merchant_id),
    'approved', public._pharmacy_license_approved(p_merchant_id),
    'expires_at', (SELECT l.expires_at FROM public.merchant_pharmacy_licenses l
                    WHERE l.merchant_id = p_merchant_id));
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_license_state_json(uuid) FROM PUBLIC, anon, authenticated;

-- Who may decide: the owner, or an active admin holding an explicit
-- PHARMACY_LICENSE_APPROVE grant covering the merchant's region. The
-- default permission matrix never counts (658); a merchant with no
-- resolvable region is decidable only by the owner or an unscoped
-- (country-level) grant. A delegate never decides his own shop.
CREATE OR REPLACE FUNCTION public._pharmacy_license_can_decide(p_actor uuid, p_merchant_id uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT CASE
    WHEN p_actor IS NULL THEN false
    WHEN public._is_owner_uid(p_actor) THEN true
    WHEN NOT public._is_active_admin_uid(p_actor) THEN false
    WHEN EXISTS (SELECT 1 FROM public.merchants m
                  WHERE m.id = p_merchant_id AND m.owner_user_id = p_actor) THEN false
    ELSE EXISTS (SELECT 1 FROM public.admin_permission_grants g
                  WHERE g.admin_id = p_actor
                    AND g.permission = 'PHARMACY_LICENSE_APPROVE'
                    AND (g.region_id IS NULL
                         OR (public._merchant_region_id(p_merchant_id) IS NOT NULL
                             AND public._region_within(g.region_id,
                                   public._merchant_region_id(p_merchant_id)))))
  END;
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_license_can_decide(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- The proof document's fingerprint: the storage eTag when the object
-- carries one, else a hash of the object's identity and last write -
-- either way a value that changes when the object is replaced.
-- NULL means no such object: a submission naming it is refused, and
-- an approval bound to a vanished document closes. SECURITY DEFINER
-- because storage.objects is not readable by the calling roles; the
-- function answers only about the one path it is given.
CREATE OR REPLACE FUNCTION public._pharmacy_license_document_etag(p_path text)
 RETURNS text LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(o.metadata->>'eTag',
                  md5(o.id::text || '|' || COALESCE(o.updated_at::text, '')))
    FROM storage.objects o
   WHERE o.bucket_id = 'pharmacy-licenses' AND o.name = p_path;
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_license_document_etag(text) FROM PUBLIC, anon, authenticated;

-- Is this document the approved proof of some shop? The bucket UPDATE
-- policy asks it so the owner cannot replace the evidence under an
-- approval. Policy-facing like the path helpers below: definer,
-- granted to authenticated, answers only about the path given.
CREATE OR REPLACE FUNCTION public._pharmacy_license_document_locked(p_name text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.merchant_pharmacy_licenses l
                  WHERE l.document_path = p_name AND l.status = 'approved');
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_license_document_locked(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._pharmacy_license_document_locked(text) TO authenticated;

-- Policy-facing helpers. An RLS policy expression reads the tables it
-- names with the querying role's privileges, and authenticated holds
-- no SELECT on merchants: a bare EXISTS there answered "permission
-- denied for table merchants" to unrelated product reads and storage
-- writes (the 593/669/478 class). These three are SECURITY DEFINER,
-- granted to authenticated - the only role the policies below serve -
-- so a policy can ask its question without needing the table. They
-- answer only about the caller (auth.uid()), never about anyone else.
CREATE OR REPLACE FUNCTION public._pharmacy_merchant_owner(p_merchant_id uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.merchants m
                  WHERE m.id = p_merchant_id AND m.owner_user_id = auth.uid());
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_merchant_owner(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._pharmacy_merchant_owner(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public._pharmacy_license_path_owner(p_name text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT public._pharmacy_merchant_owner(public._storage_uuid_segment(p_name, 2));
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_license_path_owner(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._pharmacy_license_path_owner(text) TO authenticated;

CREATE OR REPLACE FUNCTION public._pharmacy_license_path_decider(p_name text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT public._pharmacy_license_can_decide(
           auth.uid(), public._storage_uuid_segment(p_name, 2));
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_license_path_decider(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._pharmacy_license_path_decider(text) TO authenticated;

-- ── 5. the permission code joins the vocabulary ──────────────────────
-- _owner_only_permission is NOT _delegable_permission (603), so the
-- new code is owner-only to grant the moment it is valid; no second
-- patch is needed there, and the postcheck below proves it.
DO $m1355_valid$
DECLARE
  v_def text;
  v_anchor constant text := $A$    'VERIFICATION_GRANT'
  );$A$;
  v_insert constant text := $I$    'VERIFICATION_GRANT', 'PHARMACY_LICENSE_APPROVE' /* 1355 */
  );$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public._valid_permission(text)'));
  IF position('PHARMACY_LICENSE_APPROVE' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1355 aborted: _valid_permission anchor not found exactly once - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public._valid_permission(text)'));
  IF position('PHARMACY_LICENSE_APPROVE' in v_def) = 0 THEN
    RAISE EXCEPTION '1355 postcheck failed for _valid_permission';
  END IF;
END $m1355_valid$;

-- ── 6. the three doors: submit, decide, revoke (+ state read) ────────
CREATE OR REPLACE FUNCTION public.submit_pharmacy_license(p_merchant_id uuid, p_license_number text, p_document_path text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_from text;
  v_etag text;
BEGIN
  IF v_actor IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  IF char_length(btrim(COALESCE(p_license_number, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_LICENSE_NUMBER');
  END IF;
  -- The proof must live under this shop's own storage prefix, the same
  -- shape the bucket policies enforce; a path naming another shop is
  -- not this shop's proof.
  IF COALESCE(p_document_path, '') NOT LIKE 'pharmacy_licenses/' || p_merchant_id::text || '/%' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DOCUMENT_PATH');
  END IF;
  -- The document must exist, not merely be well-shaped: the shape
  -- check alone would let a submission point at nothing and be
  -- approved on an empty proof. The fingerprint taken here is the
  -- version the decision later names.
  v_etag := public._pharmacy_license_document_etag(p_document_path);
  IF v_etag IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DOCUMENT_NOT_FOUND');
  END IF;
  SELECT l.status INTO v_from FROM public.merchant_pharmacy_licenses l
   WHERE l.merchant_id = p_merchant_id FOR UPDATE;
  v_from := COALESCE(v_from, 'none');
  INSERT INTO public.merchant_pharmacy_licenses AS l
    (merchant_id, status, license_number, document_path, document_etag, submitted_by, submitted_at,
     decided_by, decided_at, decision_reason, expires_at, updated_at)
  VALUES (p_merchant_id, 'submitted', btrim(p_license_number), p_document_path, v_etag,
          v_actor, now(), NULL, NULL, NULL, NULL, now())
  ON CONFLICT (merchant_id) DO UPDATE
    SET status = 'submitted', license_number = EXCLUDED.license_number,
        document_path = EXCLUDED.document_path, document_etag = EXCLUDED.document_etag,
        submitted_by = EXCLUDED.submitted_by,
        submitted_at = now(), decided_by = NULL, decided_at = NULL,
        decision_reason = NULL, expires_at = NULL, updated_at = now();
  INSERT INTO public.merchant_pharmacy_license_events
    (merchant_id, from_status, to_status, actor_id, document_path, document_etag, license_number)
  VALUES (p_merchant_id, v_from, 'submitted', v_actor, p_document_path, v_etag, btrim(p_license_number));
  PERFORM public.write_audit('PHARMACY_LICENSE_SUBMIT', 'merchant_pharmacy_licenses',
    p_merchant_id::text, jsonb_build_object('license_number', btrim(p_license_number),
                                            'from_status', v_from));
  RETURN jsonb_build_object('ok', true, 'status', 'submitted');
END;
$function$;
REVOKE ALL ON FUNCTION public.submit_pharmacy_license(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_pharmacy_license(uuid, text, text) TO authenticated, service_role;

-- The decision names the version reviewed (submitted_at,
-- document_path, document fingerprint, as merchant_pharmacy_license_state
-- reports them). Without that, a resubmission landing between the
-- decider's read and this lock would be approved unreviewed: the row
-- lock serializes the writes, but only the named version proves the
-- decider saw what he is approving.
DROP FUNCTION IF EXISTS public.decide_pharmacy_license(uuid, boolean, text, date);
CREATE OR REPLACE FUNCTION public.decide_pharmacy_license(
  p_merchant_id uuid, p_approve boolean, p_reason text DEFAULT NULL,
  p_expires_at date DEFAULT NULL,
  p_expected_submitted_at timestamptz DEFAULT NULL,
  p_expected_document_path text DEFAULT NULL,
  p_expected_document_etag text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_status text;
  v_doc text;
  v_num text;
  v_sub_at timestamptz;
  v_etag text;
  v_current_etag text;
BEGIN
  IF NOT public._pharmacy_license_can_decide(v_actor, p_merchant_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  IF p_approve IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  SELECT l.status, l.document_path, l.license_number, l.submitted_at, l.document_etag
    INTO v_status, v_doc, v_num, v_sub_at, v_etag
    FROM public.merchant_pharmacy_licenses l
   WHERE l.merchant_id = p_merchant_id FOR UPDATE;
  IF v_status IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_SUBMITTED');
  END IF;
  IF v_status <> 'submitted' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_DECIDED', 'status', v_status);
  END IF;
  IF p_expected_submitted_at IS NULL OR p_expected_document_path IS NULL
     OR p_expected_document_etag IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'VERSION_REQUIRED',
      'submitted_at', v_sub_at, 'document_path', v_doc, 'document_etag', v_etag);
  END IF;
  -- The document object is re-read under the lock: a same-path
  -- replacement after submission changes the fingerprint even though
  -- the row did not move, and that too is a changed version.
  v_current_etag := public._pharmacy_license_document_etag(v_doc);
  IF v_sub_at IS DISTINCT FROM p_expected_submitted_at
     OR v_doc IS DISTINCT FROM p_expected_document_path
     OR v_etag IS DISTINCT FROM p_expected_document_etag
     OR v_etag IS NULL
     OR v_current_etag IS DISTINCT FROM v_etag THEN
    RETURN jsonb_build_object('ok', false, 'code', 'VERSION_CHANGED',
      'submitted_at', v_sub_at, 'document_path', v_doc, 'document_etag', v_etag);
  END IF;
  IF p_approve THEN
    IF p_expires_at IS NOT NULL AND p_expires_at < CURRENT_DATE THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INVALID_EXPIRY');
    END IF;
    UPDATE public.merchant_pharmacy_licenses
       SET status = 'approved', decided_by = v_actor, decided_at = now(),
           decision_reason = NULLIF(btrim(COALESCE(p_reason, '')), ''),
           expires_at = p_expires_at, document_etag = v_current_etag, updated_at = now()
     WHERE merchant_id = p_merchant_id;
    -- The type records what the shop is; the license state, never the
    -- type, is the gate. Same transaction, so the two cannot disagree.
    UPDATE public.merchants SET type = 'pharmacy', updated_at = now()
     WHERE id = p_merchant_id AND type <> 'pharmacy';
    -- Medicine rows the pull excluded while the gate was closed carry an
    -- old updated_at; stamp them so the next incremental pull sends them
    -- back to the till instead of waiting for a full pull.
    UPDATE public.products SET updated_at = now()
     WHERE merchant_id = p_merchant_id AND is_medicine;
    INSERT INTO public.merchant_pharmacy_license_events
      (merchant_id, from_status, to_status, actor_id, reason, document_path, document_etag, license_number)
    VALUES (p_merchant_id, 'submitted', 'approved', v_actor,
            NULLIF(btrim(COALESCE(p_reason, '')), ''), v_doc, v_current_etag, v_num);
    PERFORM public.write_audit('PHARMACY_LICENSE_APPROVE', 'merchant_pharmacy_licenses',
      p_merchant_id::text, jsonb_build_object('license_number', v_num,
                                              'expires_at', p_expires_at));
    RETURN jsonb_build_object('ok', true, 'status', 'approved');
  END IF;
  -- Rejection: the reason is the merchant's to read, so it is required.
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REASON');
  END IF;
  DELETE FROM public.merchant_pharmacy_licenses WHERE merchant_id = p_merchant_id;
  INSERT INTO public.merchant_pharmacy_license_events
    (merchant_id, from_status, to_status, actor_id, reason, document_path, document_etag, license_number)
  VALUES (p_merchant_id, 'submitted', 'none', v_actor, btrim(p_reason), v_doc, v_etag, v_num);
  PERFORM public.write_audit('PHARMACY_LICENSE_REJECT', 'merchant_pharmacy_licenses',
    p_merchant_id::text, jsonb_build_object('license_number', v_num, 'reason', btrim(p_reason)));
  RETURN jsonb_build_object('ok', true, 'status', 'none');
END;
$function$;
REVOKE ALL ON FUNCTION public.decide_pharmacy_license(uuid, boolean, text, date, timestamptz, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decide_pharmacy_license(uuid, boolean, text, date, timestamptz, text, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.revoke_pharmacy_license(p_merchant_id uuid, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_status text;
  v_doc text;
  v_num text;
  v_etag text;
BEGIN
  IF NOT public._pharmacy_license_can_decide(v_actor, p_merchant_id) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REASON');
  END IF;
  SELECT l.status, l.document_path, l.license_number, l.document_etag
    INTO v_status, v_doc, v_num, v_etag
    FROM public.merchant_pharmacy_licenses l
   WHERE l.merchant_id = p_merchant_id FOR UPDATE;
  IF v_status IS DISTINCT FROM 'approved' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_APPROVED', 'status', COALESCE(v_status, 'none'));
  END IF;
  UPDATE public.merchant_pharmacy_licenses
     SET status = 'revoked', decided_by = v_actor, decided_at = now(),
         decision_reason = btrim(p_reason), updated_at = now()
   WHERE merchant_id = p_merchant_id;
  -- The bump is what makes the next incremental pull report these
  -- products as removals (the pull's gone arm keys on updated_at).
  UPDATE public.products SET updated_at = now()
   WHERE merchant_id = p_merchant_id AND is_medicine;
  INSERT INTO public.merchant_pharmacy_license_events
    (merchant_id, from_status, to_status, actor_id, reason, document_path, document_etag, license_number)
  VALUES (p_merchant_id, 'approved', 'revoked', v_actor, btrim(p_reason), v_doc, v_etag, v_num);
  PERFORM public.write_audit('PHARMACY_LICENSE_REVOKE', 'merchant_pharmacy_licenses',
    p_merchant_id::text, jsonb_build_object('license_number', v_num, 'reason', btrim(p_reason)));
  RETURN jsonb_build_object('ok', true, 'status', 'revoked');
END;
$function$;
REVOKE ALL ON FUNCTION public.revoke_pharmacy_license(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.revoke_pharmacy_license(uuid, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.merchant_pharmacy_license_state(p_merchant_id uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_row public.merchant_pharmacy_licenses%ROWTYPE;
BEGIN
  IF v_actor IS NULL
     OR NOT (public._is_merchant_owner_only(p_merchant_id)
             OR public._pharmacy_license_can_decide(v_actor, p_merchant_id)) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_row FROM public.merchant_pharmacy_licenses l
   WHERE l.merchant_id = p_merchant_id;
  RETURN jsonb_build_object(
    'status', COALESCE(v_row.status, 'none'),
    'approved', public._pharmacy_license_approved(p_merchant_id),
    'license_number', v_row.license_number,
    'document_path', v_row.document_path,
    'document_etag', v_row.document_etag,
    'expires_at', v_row.expires_at,
    'decision_reason', COALESCE(v_row.decision_reason,
      (SELECT e.reason FROM public.merchant_pharmacy_license_events e
        WHERE e.merchant_id = p_merchant_id AND e.to_status = 'none'
        ORDER BY e.created_at DESC LIMIT 1)),
    'submitted_at', v_row.submitted_at,
    'decided_at', v_row.decided_at);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_pharmacy_license_state(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_pharmacy_license_state(uuid) TO authenticated, service_role;

-- ── 7. product writes: medicine needs approved proof ─────────────────
-- Legacy rows first: before 1355 the server had no name gate (only the
-- till did), so a shop can hold a medicine-named product whose new
-- is_medicine column sits at its false default. Flag every
-- name-matched row now, before the guard trigger exists to refuse the
-- UPDATE for an unapproved shop; on a re-apply the trigger is disabled
-- around the same UPDATE and re-enabled after. updated_at is bumped so
-- the next incremental pull reports each flagged row as a removal to
-- tills that already hold it.
DO $m1355_backfill$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_trigger
              WHERE tgrelid = 'public.products'::regclass
                AND tgname = 'products_pharmacy_license_guard'
                AND NOT tgisinternal) THEN
    ALTER TABLE public.products DISABLE TRIGGER products_pharmacy_license_guard;
  END IF;
  UPDATE public.products
     SET is_medicine = true, updated_at = now()
   WHERE NOT is_medicine
     AND (public._medicine_name_match(name)
          OR public._medicine_name_match(name_ar));
  IF EXISTS (SELECT 1 FROM pg_trigger
              WHERE tgrelid = 'public.products'::regclass
                AND tgname = 'products_pharmacy_license_guard'
                AND NOT tgisinternal) THEN
    ALTER TABLE public.products ENABLE TRIGGER products_pharmacy_license_guard;
  END IF;
END $m1355_backfill$;

CREATE OR REPLACE FUNCTION public._products_pharmacy_license_guard()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- Flag-or-name is the definition of medicine everywhere in 1355, so
  -- a medicine name flags the row on write: the flag-only readers
  -- (pull, the till) can then never meet an unflagged medicine row
  -- written after this migration.
  IF public._medicine_name_match(NEW.name)
     OR public._medicine_name_match(NEW.name_ar) THEN
    NEW.is_medicine := true;
  END IF;
  IF NEW.is_medicine
     AND NOT public._pharmacy_license_approved(NEW.merchant_id) THEN
    RAISE EXCEPTION 'PHARMACY_LICENSE_REQUIRED' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._products_pharmacy_license_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS products_pharmacy_license_guard ON public.products;
CREATE TRIGGER products_pharmacy_license_guard
  BEFORE INSERT OR UPDATE OF is_medicine, name, name_ar, merchant_id ON public.products
  FOR EACH ROW EXECUTE FUNCTION public._products_pharmacy_license_guard();

-- Customer reads: medicine products are invisible to anon and to
-- authenticated callers who are not the shop's owner or an admin.
-- Restrictive, so it ANDs with whatever permissive policies exist;
-- SECURITY DEFINER readers (pull, pricing) run as the owner and are
-- not addressed by a policy written TO anon/authenticated.
-- Two restrictive policies, not one: the anon form reads no other
-- table and calls only the pure IMMUTABLE name match (EXECUTE granted
-- in section 3), so an anonymous catalogue read can never fail on a
-- privilege the policy itself needs; the authenticated form asks the
-- definer helpers (_pharmacy_merchant_owner and friends), never a bare
-- subquery on merchants, whose SELECT the querying role may not hold
-- (that shape answered "permission denied for table merchants" to
-- every product read). Both forms exclude flag-or-name, the same
-- definition the guard enforces, so a medicine row is hidden even if
-- its flag were ever lost.
DROP POLICY IF EXISTS products_no_medicine_to_customers ON public.products;
DROP POLICY IF EXISTS products_no_medicine_to_anon ON public.products;
CREATE POLICY products_no_medicine_to_anon ON public.products
  AS RESTRICTIVE FOR SELECT TO anon
  USING (NOT is_medicine
         AND NOT public._medicine_name_match(name)
         AND NOT public._medicine_name_match(name_ar));
CREATE POLICY products_no_medicine_to_customers ON public.products
  AS RESTRICTIVE FOR SELECT TO authenticated
  USING ((NOT is_medicine
          AND NOT public._medicine_name_match(name)
          AND NOT public._medicine_name_match(name_ar))
         OR public._is_owner_uid(auth.uid())
         OR public.is_admin()
         OR public._pharmacy_merchant_owner(products.merchant_id));

-- ── 8. customer orders: never a pharmacy, never a medicine ───────────
CREATE OR REPLACE FUNCTION public._orders_pharmacy_guard()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF EXISTS (SELECT 1 FROM public.merchants m
              WHERE m.id = NEW.merchant_id AND m.type = 'pharmacy') THEN
    RAISE EXCEPTION 'PHARMACY_NOT_ORDERABLE' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._orders_pharmacy_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS orders_pharmacy_guard ON public.orders;
CREATE TRIGGER orders_pharmacy_guard
  BEFORE INSERT ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public._orders_pharmacy_guard();

CREATE OR REPLACE FUNCTION public._order_items_medicine_guard()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.product_id IS NOT NULL AND EXISTS (
       SELECT 1 FROM public.products p
        WHERE p.id = NEW.product_id
          AND (p.is_medicine
               OR public._medicine_name_match(p.name)
               OR public._medicine_name_match(p.name_ar))) THEN
    RAISE EXCEPTION 'MEDICINE_NOT_ORDERABLE' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._order_items_medicine_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS order_items_medicine_guard ON public.order_items;
CREATE TRIGGER order_items_medicine_guard
  BEFORE INSERT ON public.order_items
  FOR EACH ROW EXECUTE FUNCTION public._order_items_medicine_guard();

-- ── 9. cashier licence issue: no activation without proof ────────────
DO $m1355_issue$
DECLARE
  v_def text;
  v_anchor constant text := $A$  IF NOT public._merchant_owner_or_scoped_admin(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;$A$;
  v_insert constant text := $I$  IF NOT public._merchant_owner_or_scoped_admin(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  -- 1355: a pharmacy shop activates the cashier only with an approved
  -- license proof on record (founder decision 2026-12-12). Trial and
  -- paid plans both pass this door. /* 1355 */
  IF EXISTS (SELECT 1 FROM public.merchants m
              WHERE m.id = p_merchant_id AND m.type = 'pharmacy')
     AND NOT public._pharmacy_license_approved(p_merchant_id) THEN
    RAISE EXCEPTION 'PHARMACY_LICENSE_REQUIRED';
  END IF;$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_license_issue(uuid,text,integer,boolean)'));
  IF position('/* 1355 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1355 aborted: cashier_license_issue anchor not found exactly once - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_license_issue(uuid,text,integer,boolean)'));
  IF position('/* 1355 */' in v_def) = 0
     OR position('PAID_PLANS_REQUIRE_OWNER' in v_def) = 0 THEN
    RAISE EXCEPTION '1355 postcheck failed for cashier_license_issue';
  END IF;
END $m1355_issue$;

-- ── 10. sync push: a medicine sale line refuses the whole op ─────────
DO $m1355_push$
DECLARE
  v_def text;
  v_had_1252 boolean;
  v_anchor_decl constant text := $A$  v_foreign boolean;$A$;
  v_insert_decl constant text := $I$  v_foreign boolean;
  v_med boolean; /* 1355 */$I$;
  v_anchor_sale constant text := $A$        IF v_foreign THEN
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
            'reason', 'FOREIGN_PRODUCT');
          CONTINUE;
        END IF;$A$;
  v_insert_sale constant text := $I$        IF v_foreign THEN
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
            'reason', 'FOREIGN_PRODUCT');
          CONTINUE;
        END IF;
        -- 1355: a medicine line needs an approved pharmacy license
        -- proof. The refusal is the whole op, final, in the same shape
        -- as FOREIGN_PRODUCT: totals and payments do not split safely.
        -- Return lines (qty <= 0) are not gated - correcting a sale
        -- made while approved stays possible after a revoke. /* 1355 */
        v_med := false;
        FOR v_item IN SELECT * FROM jsonb_array_elements(v_op->'payload'->'items') LOOP
          IF COALESCE((v_item->>'qty')::numeric, 0) > 0 THEN
            v_prod := NULLIF(v_item->>'product_id','')::uuid;
            IF NULLIF(v_item->>'drug_catalog_id','') IS NOT NULL
               OR COALESCE((v_item->>'declared_medicine')::boolean, false)
               OR public._medicine_name_match(v_item->>'name')
               OR (v_prod IS NOT NULL AND EXISTS (
                     SELECT 1 FROM public.products mp
                      WHERE mp.id = v_prod AND mp.merchant_id = p_merchant_id
                        AND (mp.is_medicine
                             OR public._medicine_name_match(mp.name)
                             OR public._medicine_name_match(mp.name_ar)))) THEN
              v_med := true;
              EXIT;
            END IF;
          END IF;
        END LOOP;
        IF v_med AND NOT public._pharmacy_license_approved(p_merchant_id) THEN
          v_results := v_results || jsonb_build_object('op_id', v_op_id, 'ok', false,
            'reason', CASE WHEN public._pharmacy_license_status(p_merchant_id) = 'revoked'
                           THEN 'PHARMACY_LICENSE_REVOKED'
                           ELSE 'PHARMACY_LICENSE_REQUIRED' END);
          CONTINUE;
        END IF;$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)'));
  IF position('/* 1355 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  v_had_1252 := position('PAYMENT_SUM_OVER' in v_def) > 0;
  IF (length(v_def) - length(replace(v_def, v_anchor_decl, ''))) / length(v_anchor_decl) <> 1
     OR (length(v_def) - length(replace(v_def, v_anchor_sale, ''))) / length(v_anchor_sale) <> 1 THEN
    RAISE EXCEPTION '1355 aborted: cashier_sync_push anchors not found exactly once - reconcile drift before patching';
  END IF;
  v_def := replace(v_def, v_anchor_decl, v_insert_decl);
  v_def := replace(v_def, v_anchor_sale, v_insert_sale);
  EXECUTE v_def;
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)'));
  IF position('/* 1355 */' in v_def) = 0
     OR position('PHARMACY_LICENSE_REVOKED' in v_def) = 0
     OR (v_had_1252 AND position('PAYMENT_SUM_OVER' in v_def) = 0) THEN
    RAISE EXCEPTION '1355 postcheck failed for cashier_sync_push';
  END IF;
END $m1355_push$;

-- ── 11. mobile till sale: same refusal before pricing ────────────────
DO $m1355_pos$
DECLARE
  v_def text;
  v_anchor constant text := $A$  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array'
     OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'EMPTY_CART';
  END IF;$A$;
  v_insert constant text := $I$  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array'
     OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'EMPTY_CART';
  END IF;

  -- 1355: a medicine line needs an approved pharmacy license proof.
  -- Checked after the replay lookup (a replay is not a new sale) and
  -- before the pricing loop decrements any stock. /* 1355 */
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    IF public._medicine_name_match(v_item->>'name')
       OR EXISTS (SELECT 1 FROM public.products mp
                   WHERE mp.id = NULLIF(v_item->>'product_id','')::uuid
                     AND mp.merchant_id = p_merchant_id
                     AND (mp.is_medicine
                          OR public._medicine_name_match(mp.name)
                          OR public._medicine_name_match(mp.name_ar))) THEN
      IF NOT public._pharmacy_license_approved(p_merchant_id) THEN
        -- Plain literals, one per code: 1190 reads the raised literals out
        -- of this body and a '%', CASE form hides both codes from it.
        IF public._pharmacy_license_status(p_merchant_id) = 'revoked' THEN
          RAISE EXCEPTION 'PHARMACY_LICENSE_REVOKED';
        END IF;
        RAISE EXCEPTION 'PHARMACY_LICENSE_REQUIRED';
      END IF;
      EXIT;
    END IF;
  END LOOP;$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'));
  IF position('/* 1355 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1355 aborted: pos_create_sale anchor not found exactly once - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'));
  IF position('/* 1355 */' in v_def) = 0
     OR position('MERCHANT_SUSPENDED' in v_def) = 0 THEN
    RAISE EXCEPTION '1355 postcheck failed for pos_create_sale';
  END IF;
END $m1355_pos$;

-- ── 12. pull: license state out, medicine products gated ─────────────
DO $m1355_pull$
DECLARE
  v_def text;
  v_a1 constant text := $A$           COALESCE(p.is_available, true) AS is_available,
           p.reorder_level, p.barcode, p.updated_at$A$;
  v_i1 constant text := $I$           COALESCE(p.is_available, true) AS is_available,
           p.is_medicine, /* 1355 */
           p.reorder_level, p.barcode, p.updated_at$I$;
  v_a2 constant text := $A$       AND COALESCE(p.is_available, true)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)
  ), gone AS ($A$;
  v_i2 constant text := $I$       AND COALESCE(p.is_available, true)
       AND (NOT p.is_medicine OR public._pharmacy_license_approved(p_merchant_id)) /* 1355 */
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)
  ), gone AS ($I$;
  v_a3 constant text := $A$       AND NOT COALESCE(p.is_available, true)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)
  )$A$;
  v_i3 constant text := $I$       AND NOT COALESCE(p.is_available, true)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)
    UNION ALL
    -- 1355: medicine products leave the till while the license proof
    -- is not approved. Revoke bumps their updated_at, so this arm
    -- delivers the removal on the next incremental pull.
    SELECT p.id, COALESCE(p.updated_at, now())
      FROM public.products p
     WHERE p.merchant_id = p_merchant_id
       AND p.is_medicine
       AND NOT public._pharmacy_license_approved(p_merchant_id)
       AND (v_boundary IS NULL OR p.updated_at >= v_boundary)
  )$I$;
  v_a4 constant text := $A$             'barcode', barcode, 'updated_at', updated_at$A$;
  v_i4 constant text := $I$             'barcode', barcode, 'is_medicine', is_medicine, 'updated_at', updated_at$I$;
  v_a5 constant text := $A$    'ok', true,
    'server_time', now(),$A$;
  v_i5 constant text := $I$    'ok', true,
    'server_time', now(),
    'pharmacy_license', public._pharmacy_license_state_json(p_merchant_id), /* 1355 */$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)'));
  IF position('/* 1355 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1
     OR (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1
     OR (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1
     OR (length(v_def) - length(replace(v_def, v_a4, ''))) / length(v_a4) <> 1
     OR (length(v_def) - length(replace(v_def, v_a5, ''))) / length(v_a5) <> 1 THEN
    RAISE EXCEPTION '1355 aborted: cashier_sync_pull anchors not found exactly once - reconcile drift before patching';
  END IF;
  v_def := replace(v_def, v_a1, v_i1);
  v_def := replace(v_def, v_a2, v_i2);
  v_def := replace(v_def, v_a3, v_i3);
  v_def := replace(v_def, v_a4, v_i4);
  v_def := replace(v_def, v_a5, v_i5);
  EXECUTE v_def;
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)'));
  IF position('pharmacy_license' in v_def) = 0
     OR position('is_medicine' in v_def) = 0 THEN
    RAISE EXCEPTION '1355 postcheck failed for cashier_sync_pull';
  END IF;
END $m1355_pull$;

-- ── 13. customer directory: a pharmacy is never listed ───────────────
DO $m1355_nearby$
DECLARE
  v_def text;
  v_anchor constant text := $A$       WHERE p_latitude IS NOT NULL AND p_longitude IS NOT NULL$A$;
  v_insert constant text := $I$       WHERE v.type <> 'pharmacy' /* 1355: customer apps never list a pharmacy */
         AND p_latitude IS NOT NULL AND p_longitude IS NOT NULL$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.nearby_merchants(numeric,numeric,integer)'));
  IF position('/* 1355' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1355 aborted: nearby_merchants anchor not found exactly once - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.nearby_merchants(numeric,numeric,integer)'));
  IF position('/* 1355' in v_def) = 0 THEN
    RAISE EXCEPTION '1355 postcheck failed for nearby_merchants';
  END IF;
END $m1355_nearby$;

-- ── 13b. the views the customer app actually reads ───────────────────
-- products_public / merchants_public are owner-executed views
-- (security_barrier, no security_invoker): the restrictive policies
-- on public.products do not reach them, and the customer app reads
-- products through products_public, not the table. The exclusion
-- therefore lives in the view bodies themselves: medicine flag-or-
-- name and pharmacy merchants' products out of products_public,
-- pharmacies out of merchants_public. Column lists stay byte-for-
-- byte the live ones (910 §E / 726), so OR REPLACE keeps dependents
-- (product_images_public) and grants; a drifted shape raises.
DO $m1355_views$
DECLARE
  v_cols text[];
  v_target text[] := ARRAY['id','merchant_id','category','name','name_ar',
    'description','description_ar','price','compare_at_price','image_url',
    'is_available','is_featured','sort_order','tags','created_at','updated_at',
    'base_unit_kind','min_money_amount','selling_units'];
BEGIN
  SELECT array_agg(a.attname::text ORDER BY a.attnum) INTO v_cols
    FROM pg_attribute a
   WHERE a.attrelid = to_regclass('public.products_public')
     AND a.attnum > 0 AND NOT a.attisdropped;
  IF v_cols IS DISTINCT FROM v_target THEN
    RAISE EXCEPTION '1355 aborted: products_public drifted from the 910 shape - reconcile before patching';
  END IF;
  IF pg_get_viewdef('public.merchants_public'::regclass, true) NOT LIKE '%fulfillment_type%'
     OR pg_get_viewdef('public.merchants_public'::regclass, true) NOT LIKE '%busy_until%' THEN
    RAISE EXCEPTION '1355 aborted: merchants_public drifted from the 726 shape - reconcile before patching';
  END IF;
END $m1355_views$;

CREATE OR REPLACE VIEW public.products_public
WITH (security_barrier = true) AS
SELECT p.id, p.merchant_id, p.category, p.name, p.name_ar, p.description,
       p.description_ar, p.price, p.compare_at_price, p.image_url,
       p.is_available, p.is_featured, p.sort_order, p.tags, p.created_at,
       p.updated_at,
       p.base_unit_kind,
       p.min_money_amount,
       coalesce(
         (SELECT jsonb_agg(
            jsonb_build_object(
              'id', u.id,
              'unit_kind', u.unit_kind,
              'grams', u.grams,
              'amount_egp', u.amount_egp,
              'item_count', u.item_count,
              'liters', u.liters,
              'fixed_price_egp', u.fixed_price_egp,
              'approx_weight_grams', u.approx_weight_grams,
              'label_ar', u.label_ar,
              'is_default', u.is_default,
              'sort_order', u.sort_order)
            ORDER BY u.sort_order, u.id)
          FROM public.product_selling_units u
          WHERE u.product_id = p.id AND u.is_active),
         '[]'::jsonb) AS selling_units
  FROM public.products p
 WHERE p.merchant_id IN (SELECT m.id FROM public.merchants m
                          WHERE m.status = 'active' AND m.type <> 'pharmacy')
   AND NOT p.is_medicine
   AND NOT public._medicine_name_match(p.name)
   AND NOT public._medicine_name_match(p.name_ar);

CREATE OR REPLACE VIEW public.merchants_public
WITH (security_barrier = true) AS
SELECT id, name, type, status, description, logo_url, cover_url, phone,
       address, latitude, longitude, rating, total_reviews, total_orders,
       delivery_fee, min_order, delivery_time_min, is_featured, is_open,
       created_at, updated_at,
       CASE WHEN busy_until > now() THEN busy_until ELSE NULL::timestamp with time zone END AS busy_until,
       fulfillment_type
  FROM public.merchants
 WHERE status = 'active'
   AND type <> 'pharmacy'
   AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false));

GRANT SELECT ON public.products_public TO anon, authenticated;
GRANT SELECT ON public.merchants_public TO anon, authenticated;
GRANT ALL ON public.merchants_public TO service_role;

-- ── 14. the proof documents: private bucket, owner-scoped paths ──────
-- Path shape pharmacy_licenses/<merchant_id>/<file> (segment 2 is the
-- merchant), the 412 pattern. The shop owner writes and reads his own
-- proof; a decider reads it to decide. No DELETE policy (412 parity).
INSERT INTO storage.buckets (id, name, public)
VALUES ('pharmacy-licenses', 'pharmacy-licenses', false)
ON CONFLICT (id) DO NOTHING;
UPDATE storage.buckets SET public = false
 WHERE id = 'pharmacy-licenses' AND public IS DISTINCT FROM false;

DROP POLICY IF EXISTS pharmacy_licenses_insert_owner ON storage.objects;
CREATE POLICY pharmacy_licenses_insert_owner ON storage.objects
  AS PERMISSIVE FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'pharmacy-licenses'::text
    AND public._pharmacy_license_path_owner(name)
  );

DROP POLICY IF EXISTS pharmacy_licenses_update_owner ON storage.objects;
-- An approved proof is evidence: its owner may not replace it under
-- the approval. Replacing a still-submitted document is allowed and
-- is caught at decision time by the fingerprint check; replacing an
-- approved one needs a resubmission and a new decision.
CREATE POLICY pharmacy_licenses_update_owner ON storage.objects
  AS PERMISSIVE FOR UPDATE TO authenticated
  USING (
    bucket_id = 'pharmacy-licenses'::text
    AND public._pharmacy_license_path_owner(name)
    AND NOT public._pharmacy_license_document_locked(name)
  )
  WITH CHECK (
    bucket_id = 'pharmacy-licenses'::text
    AND public._pharmacy_license_path_owner(name)
    AND NOT public._pharmacy_license_document_locked(name)
  );

DROP POLICY IF EXISTS pharmacy_licenses_select_owner ON storage.objects;
CREATE POLICY pharmacy_licenses_select_owner ON storage.objects
  AS PERMISSIVE FOR SELECT TO authenticated
  USING (
    bucket_id = 'pharmacy-licenses'::text
    AND public._pharmacy_license_path_owner(name)
  );

DROP POLICY IF EXISTS pharmacy_licenses_select_decider ON storage.objects;
CREATE POLICY pharmacy_licenses_select_decider ON storage.objects
  AS PERMISSIVE FOR SELECT TO authenticated
  USING (
    bucket_id = 'pharmacy-licenses'::text
    AND public._pharmacy_license_path_decider(name)
  );

-- ── 15. postchecks: the gate proves itself on the live bodies ────────
-- ── 11. the refusals name what clears them (1190) ───────────────────
-- pos_create_sale can now raise two codes it could not before; the
-- clearing table is compared against that body in both directions, so
-- the rows land in the same migration as the raises.
INSERT INTO public.cashier_refusal_clearing (code, entry, clears_with, clears_with_rpc, note) VALUES
  ('PHARMACY_LICENSE_REQUIRED', 'pos_create_sale',
   'Remove the medicine lines from the sale, then retry; medicine sells again only after an approved pharmacy license proof is on record for the shop',
   'pos_create_sale',
   'Refused before pricing or stock writes, so the retry starts from nothing. The proof is decided by the owner or a PHARMACY_LICENSE_APPROVE holder, never at the till.'),
  ('PHARMACY_LICENSE_REVOKED', 'pos_create_sale',
   'Remove the medicine lines from the sale, then retry; the license approval was revoked or expired and must be restored before medicine sells again',
   'pos_create_sale',
   'The same door as PHARMACY_LICENSE_REQUIRED; the code differs so the till can say the approval was lost, not merely missing.')
ON CONFLICT (code, entry) DO UPDATE
  SET clears_with = EXCLUDED.clears_with,
      clears_with_rpc = EXCLUDED.clears_with_rpc,
      note = EXCLUDED.note;

-- ── 12. re-pin the access surface this file changed (471) ────────────
-- products gained a column and two restrictive policies, so its pin
-- moves. A pin update is a deliberate, reviewed act (471), taken here
-- after every grant above is final, the same idiom as 1242. The
-- license tables are not pinned: the pin set is the cashier client
-- surface (906 names it exactly), and the license tables have no
-- client surface at all - RLS on, no policies, no client grants.
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

DO $m1355_post$
BEGIN
  IF NOT public._valid_permission('PHARMACY_LICENSE_APPROVE') THEN
    RAISE EXCEPTION '1355 postcheck: PHARMACY_LICENSE_APPROVE is not a valid permission';
  END IF;
  IF NOT public._owner_only_permission('PHARMACY_LICENSE_APPROVE') THEN
    RAISE EXCEPTION '1355 postcheck: PHARMACY_LICENSE_APPROVE is delegable - the 603 inversion no longer holds';
  END IF;
  IF public._pharmacy_license_approved('00000000-0000-0000-0000-000000000000'::uuid) IS DISTINCT FROM false THEN
    RAISE EXCEPTION '1355 postcheck: approval predicate is not false for an unknown merchant';
  END IF;
  IF public._pharmacy_license_status('00000000-0000-0000-0000-000000000000'::uuid) <> 'none' THEN
    RAISE EXCEPTION '1355 postcheck: status of an unknown merchant is not none';
  END IF;
  -- Each case named, so a disagreement with the till gate says which
  -- name drifted instead of failing as one opaque boolean.
  IF NOT public._medicine_name_match('دواء كحة') THEN
    RAISE EXCEPTION '1355 postcheck: name match misses دواء كحة';
  END IF;
  IF NOT public._medicine_name_match('أدوية') THEN
    RAISE EXCEPTION '1355 postcheck: name match misses أدوية (hamza/teh spellings)';
  END IF;
  IF NOT public._medicine_name_match('مضاد حيوى') THEN
    RAISE EXCEPTION '1355 postcheck: name match misses مضاد حيوى (alef maksura spelling)';
  END IF;
  IF NOT public._medicine_name_match('دوا كحة') THEN
    RAISE EXCEPTION '1355 postcheck: name match misses whole-word دوا';
  END IF;
  IF public._medicine_name_match('دوار الشمس') THEN
    RAISE EXCEPTION '1355 postcheck: name match refuses دوار الشمس (sunflower seeds)';
  END IF;
  IF public._medicine_name_match('عصير برتقال') THEN
    RAISE EXCEPTION '1355 postcheck: name match refuses عصير برتقال (groceries)';
  END IF;
  IF public._medicine_name_match(NULL) THEN
    RAISE EXCEPTION '1355 postcheck: name match accepts NULL';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.products'::regclass
                    AND tgname = 'products_pharmacy_license_guard' AND NOT tgisinternal)
     OR NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.orders'::regclass
                    AND tgname = 'orders_pharmacy_guard' AND NOT tgisinternal)
     OR NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.order_items'::regclass
                    AND tgname = 'order_items_medicine_guard' AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1355 postcheck: a guard trigger is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policy
                  WHERE polrelid = 'public.products'::regclass
                    AND polname = 'products_no_medicine_to_customers'
                    AND NOT polpermissive)
     OR NOT EXISTS (SELECT 1 FROM pg_policy
                  WHERE polrelid = 'public.products'::regclass
                    AND polname = 'products_no_medicine_to_anon'
                    AND NOT polpermissive) THEN
    RAISE EXCEPTION '1355 postcheck: a restrictive customer policy is missing';
  END IF;
  -- Legacy rows: the backfill flagged every pre-1355 medicine-named
  -- product, and the guard flags on write, so no unflagged
  -- medicine-named row may remain - the customer exclusion keys on
  -- the flag in the pull and must never meet one.
  IF EXISTS (SELECT 1 FROM public.products
              WHERE NOT is_medicine
                AND (public._medicine_name_match(name)
                     OR public._medicine_name_match(name_ar))) THEN
    RAISE EXCEPTION '1355 postcheck: an unflagged medicine-named product remains after the backfill';
  END IF;
  IF position('is_medicine := true' in
       pg_get_functiondef('public._products_pharmacy_license_guard()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck: the guard does not flag medicine-named rows on write';
  END IF;
  IF (SELECT count(*) FROM pg_policies
       WHERE schemaname = 'public' AND tablename = 'products'
         AND policyname IN ('products_no_medicine_to_customers',
                            'products_no_medicine_to_anon')
         AND qual LIKE '%_medicine_name_match%') <> 2 THEN
    RAISE EXCEPTION '1355 postcheck: a customer policy lost the flag-or-name exclusion';
  END IF;
  IF position('_medicine_name_match' in
       pg_get_functiondef('public._order_items_medicine_guard()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck: the order_items guard lost the flag-or-name exclusion';
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '1355 postcheck: 471 policy pin drift after the re-pin';
  END IF;
  IF (SELECT count(*) FROM pg_proc
       WHERE pronamespace = 'public'::regnamespace AND prosecdef
         AND proname IN ('_pharmacy_merchant_owner',
                         '_pharmacy_license_path_owner',
                         '_pharmacy_license_path_decider')) <> 3 THEN
    RAISE EXCEPTION '1355 postcheck: a policy helper is missing or not SECURITY DEFINER';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM storage.buckets
                  WHERE id = 'pharmacy-licenses' AND public = false) THEN
    RAISE EXCEPTION '1355 postcheck: the pharmacy-licenses bucket is missing or public';
  END IF;
  -- The views the customer app reads carry the exclusion in their
  -- live bodies (owner-executed views bypass the table policies).
  IF position('is_medicine' in pg_get_viewdef('public.products_public'::regclass, true)) = 0
     OR position('_medicine_name_match' in pg_get_viewdef('public.products_public'::regclass, true)) = 0
     OR position('pharmacy' in pg_get_viewdef('public.products_public'::regclass, true)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck: products_public lost the medicine exclusion';
  END IF;
  IF position('pharmacy' in pg_get_viewdef('public.merchants_public'::regclass, true)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck: merchants_public lost the pharmacy exclusion';
  END IF;
  -- The document binding: existence at submit, named version at
  -- decide, fingerprint in the predicate and in the events.
  IF position('DOCUMENT_NOT_FOUND' in
       pg_get_functiondef('public.submit_pharmacy_license(uuid,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck: submit does not verify the document exists';
  END IF;
  IF position('VERSION_CHANGED' in
       pg_get_functiondef('public.decide_pharmacy_license(uuid,boolean,text,date,timestamptz,text,text)'::regprocedure)) = 0
     OR position('VERSION_REQUIRED' in
       pg_get_functiondef('public.decide_pharmacy_license(uuid,boolean,text,date,timestamptz,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck: decide does not name the reviewed version';
  END IF;
  IF position('_pharmacy_license_document_etag' in
       pg_get_functiondef('public._pharmacy_license_approved(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1355 postcheck: the approval predicate lost the document binding';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'storage' AND tablename = 'objects'
                    AND policyname = 'pharmacy_licenses_update_owner'
                    AND qual LIKE '%_pharmacy_license_document_locked%') THEN
    RAISE EXCEPTION '1355 postcheck: the approved document is not locked against replacement';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public'
                    AND table_name = 'merchant_pharmacy_license_events'
                    AND column_name = 'document_etag') THEN
    RAISE EXCEPTION '1355 postcheck: events do not record the document fingerprint';
  END IF;
END $m1355_post$;

-- ACLs stated explicitly so a fresh apply and a re-apply agree.
REVOKE ALL ON FUNCTION public._medicine_name_normalize(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._medicine_name_normalize(text) TO anon, authenticated;
REVOKE ALL ON FUNCTION public._medicine_name_match(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._medicine_name_match(text) TO anon, authenticated;
REVOKE ALL ON FUNCTION public._pharmacy_license_status(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._pharmacy_license_approved(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._pharmacy_license_state_json(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._pharmacy_license_can_decide(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._pharmacy_merchant_owner(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._pharmacy_merchant_owner(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public._pharmacy_license_path_owner(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._pharmacy_license_path_owner(text) TO authenticated;
REVOKE ALL ON FUNCTION public._pharmacy_license_path_decider(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._pharmacy_license_path_decider(text) TO authenticated;
REVOKE ALL ON FUNCTION public.submit_pharmacy_license(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_pharmacy_license(uuid, text, text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public._pharmacy_license_document_etag(text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._pharmacy_license_document_locked(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._pharmacy_license_document_locked(text) TO authenticated;
REVOKE ALL ON FUNCTION public.decide_pharmacy_license(uuid, boolean, text, date, timestamptz, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decide_pharmacy_license(uuid, boolean, text, date, timestamptz, text, text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.revoke_pharmacy_license(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.revoke_pharmacy_license(uuid, text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.merchant_pharmacy_license_state(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_pharmacy_license_state(uuid) TO authenticated, service_role;
