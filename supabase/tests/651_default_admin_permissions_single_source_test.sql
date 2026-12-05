-- Run after migration 651. Fixtures rolled back.
--   A. _default_admin_permissions has 22 codes, no ADMIN_CREATE, all valid;
--   B. get_admin_permissions for an active admin lists every default code
--      (display matches what has_permission grants);
--   C. get_permission_matrix: admins only, 50 codes, the three buckets are
--      right. The vocabulary grew from 49 to 50 in 766, which added SETTLE as
--      a canonical code, and 766 also split the matrix: owner_only is now
--      "not delegable and not a finance code", the five finance codes live in
--      appointment_only, and a delegable non-finance code such as ORDER_VIEW
--      is in neither. The pin moves with the vocabulary, not before it.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

DO $$
DECLARE
  o  uuid := gen_random_uuid();
  a1 uuid := gen_random_uuid();
  c1 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  d text[];
  c text;
  j jsonb;
  ok boolean;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(a1,a1::text||'@example.invalid'),(c1,c1::text||'@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users WHERE id IN (o,a1,c1)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id = a1;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES (a1,o,true,o);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES (r1,'T651-1','city','اختبار',NULL);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope) VALUES (a1,r1,o,'descendants');

  d := public._default_admin_permissions();
  IF array_length(d,1) <> 22 THEN
    RAISE EXCEPTION '651 A: expected 22 default codes, got %', array_length(d,1);
  END IF;
  IF 'ADMIN_CREATE' = ANY(d) THEN
    RAISE EXCEPTION '651 A: ADMIN_CREATE must not be a default (649)';
  END IF;
  FOREACH c IN ARRAY d LOOP
    IF NOT public._valid_permission(c) THEN
      RAISE EXCEPTION '651 A: default code % is not a valid permission', c;
    END IF;
  END LOOP;

  -- B. the admin sees exactly its defaults as effective
  PERFORM pg_temp.as_user(a1);
  j := public.get_admin_permissions(a1);
  FOREACH c IN ARRAY d LOOP
    IF NOT (j->'effective') ? c THEN
      RAISE EXCEPTION '651 B: effective set is missing default code %', c;
    END IF;
  END LOOP;
  IF jsonb_array_length(j->'effective') <> 22 THEN
    RAISE EXCEPTION '651 B: expected 22 effective codes, got %', jsonb_array_length(j->'effective');
  END IF;
  -- and has_permission agrees for a default code in the admin's region
  IF NOT public.has_permission('ORDER_VIEW', r1) THEN
    RAISE EXCEPTION '651 B: has_permission must grant a default code in scope';
  END IF;
  IF public.has_permission('ADMIN_CREATE', r1) THEN
    RAISE EXCEPTION '651 B: has_permission must not grant ADMIN_CREATE by default';
  END IF;

  -- C. matrix
  j := public.get_permission_matrix();
  IF jsonb_array_length(j->'all') <> 50 THEN
    RAISE EXCEPTION '651 C: expected 50 codes, got %', jsonb_array_length(j->'all');
  END IF;
  -- 766 split the matrix into three buckets and this assertion moves with it:
  -- owner_only is "not delegable and not a finance code", the five finance
  -- codes are appointment_only (a delegate may grant and hold them once the
  -- owner has given an appointment right, 744 G4 + R1), and a delegable
  -- non-finance code such as ORDER_VIEW is in neither bucket.
  IF ((j->'owner_only') ? 'FINANCIAL_VIEW') OR ((j->'owner_only') ? 'ORDER_VIEW') THEN
    RAISE EXCEPTION '651 C: owner_only still holds a finance or delegable code';
  END IF;
  IF (SELECT array_agg(x ORDER BY x) FROM jsonb_array_elements_text(j->'appointment_only') x)
     IS DISTINCT FROM ARRAY['FINANCIAL_COLLECT','FINANCIAL_SETTLEMENT_APPROVE',
                            'FINANCIAL_TOPUP_APPROVE','FINANCIAL_VIEW',
                            'FINANCIAL_WALLET_MANAGE'] THEN
    RAISE EXCEPTION '651 C: appointment_only must be exactly the five finance codes, got %',
      j->'appointment_only';
  END IF;
  -- The subquery alias is x, not c: c is this block's text variable, and a
  -- bare c in the WHERE would be an ambiguous reference at compile time.
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements_text(j->'owner_only') x
     WHERE (j->'appointment_only') ? x
  ) THEN
    RAISE EXCEPTION '651 C: a code is in both owner_only and appointment_only';
  END IF;
  -- ORDER_VIEW is the third bucket's witness: delegable, so in neither key.
  IF ((j->'appointment_only') ? 'ORDER_VIEW') THEN
    RAISE EXCEPTION '651 C: a delegable code must not be in appointment_only';
  END IF;
  -- The three buckets partition the vocabulary, so the two keys together can
  -- never hold more codes than the vocabulary does, and neither may hold a
  -- code the vocabulary does not know.
  IF jsonb_array_length(j->'owner_only') + jsonb_array_length(j->'appointment_only')
     > jsonb_array_length(j->'all') THEN
    RAISE EXCEPTION '651 C: the buckets hold more codes than the vocabulary';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements_text(j->'owner_only') x
     WHERE NOT ((j->'all') ? x)
    UNION ALL
    SELECT 1 FROM jsonb_array_elements_text(j->'appointment_only') x
     WHERE NOT ((j->'all') ? x)
  ) THEN
    RAISE EXCEPTION '651 C: a bucket holds a code outside the vocabulary';
  END IF;
  -- the single-source assertion, kept: the matrix does not carry its own copy
  -- of the defaults, it reports the function that owns them
  IF (j->'defaults') IS DISTINCT FROM to_jsonb(public._default_admin_permissions()) THEN
    RAISE EXCEPTION '651 C: the matrix defaults drifted from _default_admin_permissions';
  END IF;
  PERFORM pg_temp.as_user(c1);
  BEGIN
    PERFORM public.get_permission_matrix();
    RAISE EXCEPTION '651 C: a non-admin must be refused';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END $$;

ROLLBACK;
