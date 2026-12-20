-- Run after 1407. Synthetic fixtures, rolled back.
--
-- The view's predicate is what is under test here, so the licence rows are
-- written directly: 1355's own test covers the submit/decide doors and the
-- state machine. Every fixture is one pharmacy shape the founder's directory
-- must either show or hide.
--
-- Cases:
--   A. an approved, active, unexpired pharmacy is listed, with exactly the
--      seven columns and the phone the card will dial.
--   B. a revoked licence drops it out even though type stays 'pharmacy'.
--   C. an expired licence drops it out.
--   D. a submitted (undecided) proof drops it out.
--   E. a pharmacy with no proof row at all is never listed.
--   F. an approved proof whose document no longer matches the recorded
--      fingerprint drops it out (1355's document binding).
--   G. a suspended merchant drops out even with an approved proof.
--   H. a grocery is not listed.
--   I. is_open is the effective answer: a busy window in the future reads
--      false, a passed one reads true, and is_open=false reads false.
--   J. the view is read-only for clients, carries security_barrier and NOT
--      security_invoker, anon and authenticated can select it, neither can
--      UPDATE or DELETE it, and service_role can still select it.
--   K. nothing was loosened: the pharmacy is still absent from
--      merchants_public, and both a medicine product and an ordinary product on
--      it are absent from products_public - one for each of its two exclusion
--      clauses - while an ordinary grocery product is still there.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $t$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_a uuid := gen_random_uuid();   -- approved: the positive case
  v_b uuid := gen_random_uuid();   -- revoked
  v_c uuid := gen_random_uuid();   -- expired
  v_d uuid := gen_random_uuid();   -- submitted
  v_e uuid := gen_random_uuid();   -- pharmacy, no proof row
  v_f uuid := gen_random_uuid();   -- approved, document replaced
  v_g uuid := gen_random_uuid();   -- approved, merchant suspended
  v_groc uuid := gen_random_uuid();-- grocery
  v_med uuid := gen_random_uuid();
  v_plain uuid := gen_random_uuid();
  v_pharm_plain uuid := gen_random_uuid();
  v_cols text[];
  v_phone text;
  v_open boolean;
  n int;
BEGIN
  INSERT INTO auth.users(id, email)
  VALUES (v_owner, v_owner::text || '@example.invalid');
  -- auth.users carries on_auth_user_created AFTER INSERT (000_baseline.sql:19451),
  -- which has already written the matching public.users row. A plain INSERT here
  -- collides with users_email_key and aborts the block before any assertion runs;
  -- 1355's own test writes the fixture the same way for the same reason.
  INSERT INTO public.users(id, email, role, account_status)
    SELECT id, email, 'owner', 'active' FROM auth.users WHERE id = v_owner
    ON CONFLICT (id) DO UPDATE SET role = 'owner', account_status = 'active';

  INSERT INTO public.merchants
    (id, name, type, status, address, latitude, longitude, phone, is_open)
  VALUES
    (v_a,    'zz1407 approved pharmacy',   'pharmacy', 'active',    '1 Nile St', 30.01, 31.01, '+201000000001', true),
    (v_b,    'zz1407 revoked pharmacy',    'pharmacy', 'active',    '2 Nile St', 30.02, 31.02, '+201000000002', true),
    (v_c,    'zz1407 expired pharmacy',    'pharmacy', 'active',    '3 Nile St', 30.03, 31.03, '+201000000003', true),
    (v_d,    'zz1407 submitted pharmacy',  'pharmacy', 'active',    '4 Nile St', 30.04, 31.04, '+201000000004', true),
    (v_e,    'zz1407 unproven pharmacy',   'pharmacy', 'active',    '5 Nile St', 30.05, 31.05, '+201000000005', true),
    (v_f,    'zz1407 stale-doc pharmacy',  'pharmacy', 'active',    '6 Nile St', 30.06, 31.06, '+201000000006', true),
    (v_g,    'zz1407 suspended pharmacy',  'pharmacy', 'suspended', '7 Nile St', 30.07, 31.07, '+201000000007', true),
    (v_groc, 'zz1407 grocery',             'food',     'active',    '8 Nile St', 30.08, 31.08, '+201000000008', true);

  -- The proof documents the licence rows name. The gate reads the object's
  -- eTag; F's row records a fingerprint the object no longer carries.
  INSERT INTO storage.objects(bucket_id, name, metadata) VALUES
    ('pharmacy-licenses', 'pharmacy_licenses/' || v_a::text || '/a.pdf',
     jsonb_build_object('eTag', 'etag-a', 'size', 11)),
    ('pharmacy-licenses', 'pharmacy_licenses/' || v_b::text || '/b.pdf',
     jsonb_build_object('eTag', 'etag-b', 'size', 12)),
    ('pharmacy-licenses', 'pharmacy_licenses/' || v_c::text || '/c.pdf',
     jsonb_build_object('eTag', 'etag-c', 'size', 13)),
    ('pharmacy-licenses', 'pharmacy_licenses/' || v_d::text || '/d.pdf',
     jsonb_build_object('eTag', 'etag-d', 'size', 14)),
    ('pharmacy-licenses', 'pharmacy_licenses/' || v_f::text || '/f.pdf',
     jsonb_build_object('eTag', 'etag-f-new', 'size', 15)),
    ('pharmacy-licenses', 'pharmacy_licenses/' || v_g::text || '/g.pdf',
     jsonb_build_object('eTag', 'etag-g', 'size', 16));

  INSERT INTO public.merchant_pharmacy_licenses
    (merchant_id, status, license_number, document_path, document_etag,
     submitted_by, submitted_at, decided_by, decided_at, decision_reason,
     expires_at)
  VALUES
    (v_a, 'approved', 'LIC-1407-A',
     'pharmacy_licenses/' || v_a::text || '/a.pdf', 'etag-a',
     v_owner, now(), v_owner, now(), NULL, NULL),
    (v_b, 'revoked', 'LIC-1407-B',
     'pharmacy_licenses/' || v_b::text || '/b.pdf', 'etag-b',
     v_owner, now(), v_owner, now(), 'licence withdrawn', NULL),
    (v_c, 'approved', 'LIC-1407-C',
     'pharmacy_licenses/' || v_c::text || '/c.pdf', 'etag-c',
     v_owner, now(), v_owner, now(), NULL, CURRENT_DATE - 1),
    (v_d, 'submitted', 'LIC-1407-D',
     'pharmacy_licenses/' || v_d::text || '/d.pdf', 'etag-d',
     v_owner, now(), NULL, NULL, NULL, NULL),
    (v_f, 'approved', 'LIC-1407-F',
     'pharmacy_licenses/' || v_f::text || '/f.pdf', 'etag-f-old',
     v_owner, now(), v_owner, now(), NULL, NULL),
    (v_g, 'approved', 'LIC-1407-G',
     'pharmacy_licenses/' || v_g::text || '/g.pdf', 'etag-g',
     v_owner, now(), v_owner, now(), NULL, NULL);

  -- ── A. the positive case ────────────────────────────────────────────
  SELECT count(*) INTO n FROM public.pharmacies_public WHERE id = v_a;
  ASSERT n = 1, '1407 A: an approved, active pharmacy is not in pharmacies_public';

  SELECT phone INTO v_phone FROM public.pharmacies_public WHERE id = v_a;
  ASSERT v_phone = '+201000000001',
    format('1407 A: the card phone is %s, not the shop phone', v_phone);

  SELECT array_agg(a.attname::text ORDER BY a.attnum) INTO v_cols
    FROM pg_attribute a
   WHERE a.attrelid = 'public.pharmacies_public'::regclass
     AND a.attnum > 0 AND NOT a.attisdropped;
  ASSERT v_cols = ARRAY['id', 'name', 'address', 'latitude', 'longitude',
                        'phone', 'is_open']::text[],
    format('1407 A: the view shape is %s, the card needs exactly seven columns', v_cols);

  -- ── B-F. every way a licence stops qualifying ───────────────────────
  SELECT count(*) INTO n FROM public.pharmacies_public WHERE id = v_b;
  ASSERT n = 0, '1407 B: a revoked licence still lists the pharmacy';

  SELECT count(*) INTO n FROM public.pharmacies_public WHERE id = v_c;
  ASSERT n = 0, '1407 C: an expired licence still lists the pharmacy';

  SELECT count(*) INTO n FROM public.pharmacies_public WHERE id = v_d;
  ASSERT n = 0, '1407 D: a submitted (undecided) proof still lists the pharmacy';

  SELECT count(*) INTO n FROM public.pharmacies_public WHERE id = v_e;
  ASSERT n = 0, '1407 E: a pharmacy with no proof row is listed';

  SELECT count(*) INTO n FROM public.pharmacies_public WHERE id = v_f;
  ASSERT n = 0, '1407 F: an approved proof whose document was replaced still lists the pharmacy';

  -- ── G. a suspended merchant ─────────────────────────────────────────
  SELECT count(*) INTO n FROM public.pharmacies_public WHERE id = v_g;
  ASSERT n = 0, '1407 G: a suspended merchant is listed';

  -- ── H. a grocery ────────────────────────────────────────────────────
  SELECT count(*) INTO n FROM public.pharmacies_public WHERE id = v_groc;
  ASSERT n = 0, '1407 H: a grocery is listed as a pharmacy';

  -- ── I. is_open is the effective state ───────────────────────────────
  UPDATE public.merchants SET busy_until = now() + interval '1 hour' WHERE id = v_a;
  SELECT is_open INTO v_open FROM public.pharmacies_public WHERE id = v_a;
  ASSERT v_open IS FALSE, '1407 I: a shop inside its busy window reads open';

  UPDATE public.merchants SET busy_until = now() - interval '1 hour' WHERE id = v_a;
  SELECT is_open INTO v_open FROM public.pharmacies_public WHERE id = v_a;
  ASSERT v_open IS TRUE, '1407 I: a shop past its busy window does not read open';

  UPDATE public.merchants SET is_open = false WHERE id = v_a;
  SELECT is_open INTO v_open FROM public.pharmacies_public WHERE id = v_a;
  ASSERT v_open IS FALSE, '1407 I: is_open=false reads open';

  UPDATE public.merchants SET is_open = true, busy_until = NULL WHERE id = v_a;

  -- ── J. shape of the object itself ───────────────────────────────────
  ASSERT has_table_privilege('anon', 'public.pharmacies_public', 'SELECT'),
    '1407 J: anon lost SELECT on pharmacies_public';
  ASSERT has_table_privilege('authenticated', 'public.pharmacies_public', 'SELECT'),
    '1407 J: authenticated lost SELECT on pharmacies_public';
  ASSERT NOT has_table_privilege('anon', 'public.pharmacies_public', 'INSERT'),
    '1407 J: anon can write pharmacies_public';
  ASSERT NOT has_table_privilege('authenticated', 'public.pharmacies_public', 'INSERT'),
    '1407 J: authenticated can write pharmacies_public';
  ASSERT coalesce((SELECT reloptions::text FROM pg_class
                    WHERE oid = 'public.pharmacies_public'::regclass), '')
           LIKE '%security_barrier=true%',
    '1407 J: pharmacies_public has no security_barrier';
  ASSERT NOT has_table_privilege('anon', 'public.pharmacies_public', 'UPDATE'),
    '1407 J: anon can UPDATE pharmacies_public';
  ASSERT NOT has_table_privilege('anon', 'public.pharmacies_public', 'DELETE'),
    '1407 J: anon can DELETE pharmacies_public';
  ASSERT NOT has_table_privilege('authenticated', 'public.pharmacies_public', 'UPDATE'),
    '1407 J: authenticated can UPDATE pharmacies_public';
  ASSERT NOT has_table_privilege('authenticated', 'public.pharmacies_public', 'DELETE'),
    '1407 J: authenticated can DELETE pharmacies_public';
  ASSERT has_table_privilege('service_role', 'public.pharmacies_public', 'SELECT'),
    '1407 J: service_role lost SELECT on pharmacies_public';
  -- security_invoker would not tighten this view, it would break it: anon holds
  -- no EXECUTE on _pharmacy_license_approved (1355:307) and no SELECT on
  -- merchants (556), so the owner's rights are what make the read work. The
  -- security_barrier assertion above still passes with both options set, which
  -- is why this one has to exist separately.
  ASSERT coalesce((SELECT reloptions::text FROM pg_class
                    WHERE oid = 'public.pharmacies_public'::regclass), '')
           NOT LIKE '%security_invoker%',
    '1407 J: pharmacies_public carries security_invoker, which breaks the directory for anon';

  -- ── K. nothing was loosened ─────────────────────────────────────────
  SELECT count(*) INTO n FROM public.merchants_public WHERE id = v_a;
  ASSERT n = 0, '1407 K: the pharmacy came back into merchants_public';

  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available, is_medicine)
  VALUES (v_med, v_a, 'zz1407 medicine', 20, 10, true, true),
         (v_pharm_plain, v_a, 'zz1407 pharmacy bread', 7, 10, true, false),
         (v_plain, v_groc, 'zz1407 bread', 5, 10, true, false);

  SELECT count(*) INTO n FROM public.products_public WHERE id = v_med;
  ASSERT n = 0, '1407 K: a pharmacy medicine product came back into products_public';

  -- The medicine row above is excluded by is_medicine alone, so on its own it
  -- would still pass if products_public lost its merchant-type clause. This row
  -- is an ordinary product on the same approved pharmacy, and the only thing
  -- that can exclude it is `m.type <> 'pharmacy'` - the other half of the
  -- claim, which nothing else here tested.
  SELECT count(*) INTO n FROM public.products_public WHERE id = v_pharm_plain;
  ASSERT n = 0, '1407 K: a non-medicine product on a pharmacy came back into products_public';

  -- The medicine exclusion itself is untouched: a medicine row cannot be
  -- created on an unlicensed shop at all (1355), so the guard here is the
  -- view body, which must still carry the is_medicine predicate.
  ASSERT pg_get_viewdef('public.products_public'::regclass, true) LIKE '%is_medicine%',
    '1407 K: products_public lost its is_medicine exclusion';

  SELECT count(*) INTO n FROM public.products_public WHERE id = v_plain;
  ASSERT n = 1, '1407 K: an ordinary grocery product left products_public';
END $t$;

ROLLBACK;
