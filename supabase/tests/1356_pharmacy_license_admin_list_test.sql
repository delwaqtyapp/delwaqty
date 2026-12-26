-- 1356: the admin queue lists a proof only to a caller who may
-- decide that shop, and it carries the reviewed document version
-- the decide door names.
--
-- Cases: the owner lists the submitted proof with the shop's name
-- and the version trio (submitted_at, document_path,
-- document_etag) decide_pharmacy_license requires; a delegate
-- holding PHARMACY_LICENSE_APPROVE (unscoped) lists it; an admin
-- without the grant lists nothing; the shop's own owner lists
-- nothing (the queue is the deciders' surface, and a delegate
-- never decides his own shop); a customer lists nothing; the
-- status filter separates submitted from approved; an unknown
-- status lists nothing instead of erroring; the limit clamps; the
-- proof bucket carries the 10 MB jpeg/png/webp/pdf limits.
--
-- On pre-1356 master this file fails at the first list call (the
-- function does not exist): that is the red proof. Against a 1356
-- whose queue omits document_etag, the version-trio select fails
-- (the column does not exist) and the bucket assertion fails (no
-- limits set). Fixtures roll back.

BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $t$
DECLARE
  v_owner uuid := gen_random_uuid();      -- platform owner
  v_shop uuid := gen_random_uuid();       -- shop owner
  v_delegate uuid := gen_random_uuid();   -- admin with the grant
  v_admin uuid := gen_random_uuid();      -- admin without the grant
  v_customer uuid := gen_random_uuid();
  v_mer uuid := gen_random_uuid();        -- the shop under test
  v_mer2 uuid := gen_random_uuid();       -- a second shop, approved
  v_n int;
  v_name text;
  v_etag text;
  v_path text;
  v_sub timestamptz;
  v_limit bigint;
  v_mimes text[];
BEGIN
  -- ── fixtures ────────────────────────────────────────────────────────
  INSERT INTO auth.users(id, email) VALUES
    (v_owner, v_owner::text || '@example.invalid'),
    (v_shop, v_shop::text || '@example.invalid'),
    (v_delegate, v_delegate::text || '@example.invalid'),
    (v_admin, v_admin::text || '@example.invalid'),
    (v_customer, v_customer::text || '@example.invalid');
  INSERT INTO public.users(id, email, role, account_status)
    SELECT id, email, 'customer', 'active' FROM auth.users
     WHERE id IN (v_owner, v_shop, v_delegate, v_admin, v_customer)
    ON CONFLICT (id) DO UPDATE SET account_status = 'active';
  UPDATE public.users SET role = 'owner' WHERE id = v_owner;
  UPDATE public.users SET role = 'admin' WHERE id IN (v_delegate, v_admin);
  UPDATE public.users SET role = 'merchant' WHERE id = v_shop;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
    VALUES (v_delegate, v_owner, true, v_owner), (v_admin, v_owner, true, v_owner);
  -- 1382 G1: the queue gates on _pharmacy_license_can_decide,
  -- which now demands region footprint (648/655). The shops carry
  -- no coordinates (unresolved region), so the delegate needs an
  -- assignment at all beside his unscoped grant.
  INSERT INTO public.regions(id, code, type, name_ar, name_en)
    VALUES ('13560000-0000-0000-0000-0000000000aa', 'T1356R', 'governorate', 'اختبار ١٣٥٦', 'T1356 root')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
    VALUES (v_delegate, '13560000-0000-0000-0000-0000000000aa', 'descendants', v_owner)
    ON CONFLICT DO NOTHING;
  -- the grant goes through the owner-only door, the way 1355's test
  -- grants it: a direct insert would bypass the vocabulary checks
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.grant_admin_permission(v_delegate, 'PHARMACY_LICENSE_APPROVE', NULL);
  PERFORM set_config('role', 'none', true);
  -- 1427: the approved-pharmacy fixture row is a server write; with
  -- the owner's claims still set the guard trigger would (rightly)
  -- refuse planting a pharmacy with no approved proof yet.
  PERFORM set_config('request.jwt.claims', '{}', true);

  INSERT INTO public.merchants(id, owner_user_id, name, type, status)
    VALUES (v_mer, v_shop, '1356 test shop', 'grocery', 'active'),
           (v_mer2, v_shop, '1356 approved shop', 'pharmacy', 'active');
  INSERT INTO public.merchant_pharmacy_licenses
    (merchant_id, status, license_number, document_path, document_etag,
     submitted_by, submitted_at)
    VALUES (v_mer, 'submitted', 'LIC-1356',
            'pharmacy_licenses/' || v_mer::text || '/proof.pdf',
            'etag-1356-proof', v_shop, now());
  INSERT INTO public.merchant_pharmacy_licenses
    (merchant_id, status, license_number, document_path, submitted_by, submitted_at,
     decided_by, decided_at, expires_at)
    VALUES (v_mer2, 'approved', 'LIC-1356-B',
            'pharmacy_licenses/' || v_mer2::text || '/proof.pdf', v_shop, now(),
            v_owner, now(), CURRENT_DATE + 365);

  -- ── the proof bucket carries its limits ────────────────────────────
  SELECT b.file_size_limit, b.allowed_mime_types INTO v_limit, v_mimes
    FROM storage.buckets b WHERE b.id = 'pharmacy-licenses';
  ASSERT v_limit = 10485760
     AND v_mimes = ARRAY['image/jpeg','image/png','image/webp','application/pdf']::text[],
    format('1356: the pharmacy-licenses bucket must cap proofs at 10MB jpeg/png/webp/pdf (limit=%s mimes=%s)', v_limit, v_mimes);

  -- ── the owner lists the submitted proof, with the shop's name ──────
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*), max(merchant_name) INTO v_n, v_name
    FROM public.admin_list_pharmacy_licenses('submitted')
   WHERE merchant_id = v_mer;
  ASSERT v_n = 1 AND v_name = '1356 test shop',
    format('1356: the owner must list the submitted proof with the shop name (n=%s name=%s)', v_n, v_name);
  SELECT count(*) INTO v_n FROM public.admin_list_pharmacy_licenses('submitted')
   WHERE merchant_id = v_mer2;
  ASSERT v_n = 0, '1356: the submitted queue carries the approved shop';
  SELECT count(*) INTO v_n FROM public.admin_list_pharmacy_licenses('approved')
   WHERE merchant_id = v_mer2;
  ASSERT v_n = 1, '1356: the approved filter must list the approved shop';
  SELECT count(*) INTO v_n FROM public.admin_list_pharmacy_licenses('made_up');
  ASSERT v_n = 0, '1356: an unknown status must list nothing, not error';
  SELECT count(*) INTO v_n FROM public.admin_list_pharmacy_licenses('submitted', 0)
   WHERE merchant_id = v_mer;
  ASSERT v_n = 1, '1356: a zero limit clamps to one row, not to an empty queue';

  -- ── the listed row carries the version decide names ────────────────
  SELECT document_etag, document_path, submitted_at
    INTO v_etag, v_path, v_sub
    FROM public.admin_list_pharmacy_licenses('submitted')
   WHERE merchant_id = v_mer;
  ASSERT v_etag = 'etag-1356-proof'
     AND v_path = 'pharmacy_licenses/' || v_mer::text || '/proof.pdf'
     AND v_sub IS NOT NULL,
    format('1356: the queue must carry the reviewed version trio (etag=%s path=%s sub=%s)', v_etag, v_path, v_sub);

  -- ── the delegate with the grant lists it ───────────────────────────
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_delegate, 'role', 'authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.admin_list_pharmacy_licenses('submitted')
   WHERE merchant_id = v_mer;
  ASSERT v_n = 1, '1356: a grant holder must list the proof he may decide';

  -- ── no grant, no queue ─────────────────────────────────────────────
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.admin_list_pharmacy_licenses('submitted');
  ASSERT v_n = 0, '1356: an admin without the grant listed the queue';

  -- ── the shop owner never sees the deciders' queue ──────────────────
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_shop, 'role', 'authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.admin_list_pharmacy_licenses('submitted');
  ASSERT v_n = 0, '1356: the shop owner listed his own proof in the decision queue';

  -- ── a customer sees nothing ────────────────────────────────────────
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_customer, 'role', 'authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.admin_list_pharmacy_licenses('submitted');
  ASSERT v_n = 0, '1356: a customer listed the queue';

  PERFORM set_config('role', 'none', true);
  RAISE NOTICE '1356 test: all assertions passed';
END $t$;

ROLLBACK;
