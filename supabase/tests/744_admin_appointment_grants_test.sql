-- Run after migration 744. Fixtures rolled back.
-- Verifies (DESIGN.md §5 + DT-09 brief):
--   S.  Structure: table + columns, uni_admin_appt_grant (unique expression
--       index, 603 pattern), FORCE RLS, authenticated write revokes + SELECT
--       kept, _finance_admin_code set, the 24 delegable codes, RPC execute
--       posture, 744 markers present in both patched bodies (649 marker kept).
--   B.  (b) Owner can grant/revoke an appointment right; a delegate cannot
--       (42501); revoke of a missing right, unknown permission, and a
--       non-admin target fail P0001; granting the same right twice is
--       idempotent (one row).
--   C.  (c) A delegate cannot create an appointment row by direct INSERT
--       (42501), and neither can the owner while acting as authenticated
--       (the INSERT revoke bites regardless of uid).
--   A.  (a) R1: a delegate without an appointment row cannot grant; an
--       appointment row scoped to another region does not cover the grant;
--       an unscoped row and a row scoped to a covering region do.
--   J.  (j) Positive controls: the owner grants without an appointment row;
--       a delegate WITH an appointment row CAN grant the covered code.
--   R5. (g) A grant that would leave the target with a permission set equal
--       to the grantor's is refused; a strictly-smaller grant succeeds.
--   R6. (h) A non-finance code to a target holding a finance code is
--       refused; a delegate WITHOUT an appointment right for a finance
--       code is refused at R1 (G4 carve-out: the five finance codes are
--       out of the owner-only gate, so R1 is the gate for them — a
--       supervisor the owner authorised CAN grant them, D-63); a
--       delegate WITH the right and holding the code CAN grant one
--       (R6-2b); PLATFORM_REVENUE stays refused at the owner-only gate
--       even with the right (R6-2c); the owner stays exempt from the
--       shape rule.
--   R5-TOCTOU. Grants to the same target serialise on an advisory xact
--       lock (namespace 744); a lock held after a grant proves the
--       serialisation is in place (true concurrency cannot be shown
--       in a single-session pgTAP test).
--   D.  (d)(e)(f)(j) _admin_exec_create: skipped level refused (R3);
--       peer-region create refused (R3); the appointer's own region
--       refused (R3); supervisor != appointer refused (R4); a delegate
--       CAN create a direct-child-region admin; the owner can create at
--       any level, including region-less.
--   K.  (k) RLS SELECT: an admin sees only his own appointment rows; the
--       owner sees all rows.
--   I.  (i) Backfill: the migration's backfill ran at apply time, BEFORE
--       these fixtures existed, so no test fixture can observe its
--       apply-time rows. This section instead re-runs the migration's H4
--       statement verbatim against the fixture grants and asserts it
--       produces exactly the rows the apply-time run would have produced
--       for them. That proves the backfill QUERY correct; it does NOT
--       prove the apply-time run (nothing in a post-apply test can).
-- Fixture region tree: country r0 -> governorate r1 -> center r1c ->
-- village r1v; second governorate r2 -> center r2c (peer branch).
-- _admin_exec_create takes p_actor as a parameter (no impersonation
-- needed); grant_admin_permission and the appointment RPCs read
-- auth.uid(), so they use the 603 impersonation pattern (pg_temp.as_user).
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

-- Runs a statement that MUST fail with the expected SQLSTATE (default 42501,
-- insufficient_privilege); success or a different error aborts the test.
CREATE FUNCTION pg_temp.must_fail(stmt text, label text, st text DEFAULT '42501') RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> st THEN
      RAISE EXCEPTION 'wrong error for %: got % (%), expected %', label, SQLSTATE, SQLERRM, st;
    END IF;
    RETURN;
  END;
  RAISE EXCEPTION 'expected failure but succeeded: %', label;
END $f$;

DO $$
DECLARE
  o       uuid := gen_random_uuid();   -- owner
  c1      uuid := gen_random_uuid();   -- creator delegate (ADMIN_CREATE, assigned r1)
  g1      uuid := gen_random_uuid();   -- grantor, unscoped ORDER_VIEW right
  g2      uuid := gen_random_uuid();   -- grantor, NO appointment row (R1 negative)
  g3      uuid := gen_random_uuid();   -- grantor, MEMBER_VIEW right (R5)
  g4      uuid := gen_random_uuid();   -- grantor, ORDER_VIEW right (R6)
  g5      uuid := gen_random_uuid();   -- grantor, ORDER_VIEW right scoped to r2 (R1 negative)
  g6      uuid := gen_random_uuid();   -- grantor, ORDER_VIEW right scoped to r1 (R1 positive)
  s1      uuid := gen_random_uuid();   -- subordinate of g1
  s2      uuid := gen_random_uuid();   -- subordinate of g2
  s3      uuid := gen_random_uuid();   -- subordinate of g3, already holds ORDER_VIEW
  s4      uuid := gen_random_uuid();   -- subordinate of g3, holds nothing
  s5      uuid := gen_random_uuid();   -- subordinate of g4, holds FINANCIAL_VIEW
  s6      uuid := gen_random_uuid();   -- holds ORDER_VIEW (owner R6-exemption target)
  s7      uuid := gen_random_uuid();   -- subordinate of g5
  s8      uuid := gen_random_uuid();   -- subordinate of g6
  s9      uuid := gen_random_uuid();   -- subordinate of g4, holds nothing (G4)
  b1      uuid := gen_random_uuid();   -- backfill subject
  w1      uuid := gen_random_uuid();   -- RPC-test admin (throwaway)
  t_sup   uuid := gen_random_uuid();   -- create target, R4 case
  t_skip  uuid := gen_random_uuid();   -- create target, R3 skip case
  t_peer  uuid := gen_random_uuid();   -- create target, R3 peer case
  t_own   uuid := gen_random_uuid();   -- create target, R3 own-region case
  t_child uuid := gen_random_uuid();   -- create target, direct-child positive
  t_vil   uuid := gen_random_uuid();   -- create target, owner village-direct
  t_null  uuid := gen_random_uuid();   -- create target, owner region-less
  cX      uuid := gen_random_uuid();   -- plain customer, never an admin (B7)
  r0      uuid := gen_random_uuid();   -- country
  r1      uuid := gen_random_uuid();   -- governorate 1 (child of r0)
  r1c     uuid := gen_random_uuid();   -- center 1 (child of r1)
  r1v     uuid := gen_random_uuid();   -- village 1 (child of r1c)
  r2      uuid := gen_random_uuid();   -- governorate 2 (child of r0)
  r2c     uuid := gen_random_uuid();   -- center 2 (child of r2)
  n int;
  v_role text;
  v_code text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(c1,c1::text||'@example.invalid'),
    (g1,g1::text||'@example.invalid'),(g2,g2::text||'@example.invalid'),
    (g3,g3::text||'@example.invalid'),(g4,g4::text||'@example.invalid'),
    (g5,g5::text||'@example.invalid'),(g6,g6::text||'@example.invalid'),
    (s1,s1::text||'@example.invalid'),(s2,s2::text||'@example.invalid'),
    (s3,s3::text||'@example.invalid'),(s4,s4::text||'@example.invalid'),
    (s5,s5::text||'@example.invalid'),(s6,s6::text||'@example.invalid'),
    (s7,s7::text||'@example.invalid'),(s8,s8::text||'@example.invalid'),
    (s9,s9::text||'@example.invalid'),
    (b1,b1::text||'@example.invalid'),(w1,w1::text||'@example.invalid'),
    (t_sup,t_sup::text||'@example.invalid'),(t_skip,t_skip::text||'@example.invalid'),
    (t_peer,t_peer::text||'@example.invalid'),(t_own,t_own::text||'@example.invalid'),
    (t_child,t_child::text||'@example.invalid'),(t_vil,t_vil::text||'@example.invalid'),
    (t_null,t_null::text||'@example.invalid'),(cX,cX::text||'@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users
    WHERE id IN (o,c1,g1,g2,g3,g4,g5,g6,s1,s2,s3,s4,s5,s6,s7,s8,s9,b1,w1,
                 t_sup,t_skip,t_peer,t_own,t_child,t_vil,t_null,cX)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin'
    WHERE id IN (c1,g1,g2,g3,g4,g5,g6,s1,s2,s3,s4,s5,s6,s7,s8,s9,b1,w1);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES
    (c1,o,true,o),(g1,o,true,o),(g2,o,true,o),(g3,o,true,o),
    (g4,o,true,o),(g5,o,true,o),(g6,o,true,o),
    (s1,g1,true,o),(s2,g2,true,o),(s3,g3,true,o),(s4,g3,true,o),
    (s5,g4,true,o),(s6,o,true,o),(s7,g5,true,o),(s8,g6,true,o),
    (s9,g4,true,o),
    (b1,o,true,o),(w1,o,true,o);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r0,'T744-0','country','اختبار ٠',NULL),
    (r1,'T744-1','governorate','اختبار ١',r0),
    (r1c,'T744-1C','markaz','اختبار ١ج',r1),
    (r1v,'T744-1V','village','اختبار ١ق',r1c),
    (r2,'T744-2','governorate','اختبار ٢',r0),
    (r2c,'T744-2C','markaz','اختبار ٢ج',r2);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope) VALUES
    (c1,r1,o,'descendants'),
    (g1,r1,o,'descendants'),(g2,r1,o,'descendants'),(g3,r1,o,'descendants'),(g4,r1,o,'descendants'),(g5,r1,o,'descendants'),(g6,r1,o,'descendants'),
    (s1,r1c,o,'descendants'),(s2,r1c,o,'descendants'),(s3,r1c,o,'descendants'),(s4,r1c,o,'descendants'),
    (s5,r1c,o,'descendants'),(s6,r1c,o,'descendants'),(s7,r1c,o,'descendants'),(s8,r1c,o,'descendants'),(s9,r1c,o,'descendants');
  -- Explicit permission seeds (direct inserts, as in 603/649 fixtures).
  -- Each grantor holds ORDER_VIEW + MEMBER_VIEW scoped to r1 (which covers
  -- r1c via _region_within); c1 holds unscoped ADMIN_CREATE.
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by) VALUES
    (c1,'ADMIN_CREATE',NULL,o),
    (g1,'ORDER_VIEW',r1,o),(g1,'MEMBER_VIEW',r1,o),
    (g2,'ORDER_VIEW',r1,o),(g2,'MEMBER_VIEW',r1,o),
    (g3,'ORDER_VIEW',r1,o),(g3,'MEMBER_VIEW',r1,o),
    (g4,'ORDER_VIEW',r1,o),(g4,'MEMBER_VIEW',r1,o),(g4,'FINANCIAL_VIEW',r1,o),
    (g5,'ORDER_VIEW',r1,o),(g5,'MEMBER_VIEW',r1,o),
    (g6,'ORDER_VIEW',r1,o),(g6,'MEMBER_VIEW',r1,o),
    (s3,'ORDER_VIEW',r1c,o),
    (s5,'FINANCIAL_VIEW',r1c,o),
    (s6,'ORDER_VIEW',r1c,o),
    (b1,'ORDER_VIEW',r1,o),(b1,'MEMBER_VIEW',NULL,o),(b1,'FINANCIAL_VIEW',r1c,o);
  -- Appointment rights, granted by the owner through the RPC (g2: none).
  PERFORM pg_temp.as_user(o);
  PERFORM public.grant_appointment_right(g1, 'ORDER_VIEW', NULL);
  PERFORM public.grant_appointment_right(g3, 'MEMBER_VIEW', NULL);
  PERFORM public.grant_appointment_right(g4, 'ORDER_VIEW', NULL);
  PERFORM public.grant_appointment_right(g4, 'FINANCIAL_VIEW', NULL);
  PERFORM public.grant_appointment_right(g5, 'ORDER_VIEW', r2);
  PERFORM public.grant_appointment_right(g6, 'ORDER_VIEW', r1);

  -- ===================== S. structure =====================
  -- S1: table + columns
  IF to_regclass('public.admin_appointment_grants') IS NULL THEN
    RAISE EXCEPTION '744 S1: admin_appointment_grants must exist';
  END IF;
  SELECT count(*) INTO n FROM pg_attribute
   WHERE attrelid = 'public.admin_appointment_grants'::regclass
     AND attname IN ('admin_id','permission','region_id','granted_by','granted_at')
     AND NOT attisdropped;
  IF n <> 5 THEN RAISE EXCEPTION '744 S1: admin_appointment_grants must have all five columns, got %', n; END IF;
  -- S2: unique expression index (603 §A shape) + duplicate behaviour.
  -- Postgres forbids a UNIQUE constraint on an expression index (42809),
  -- so 744 keeps the rule in uni_admin_appt_grant and asserts it instead.
  IF NOT EXISTS (
    SELECT 1 FROM pg_index i
     WHERE i.indexrelid = 'public.uni_admin_appt_grant'::regclass
       AND i.indrelid = 'public.admin_appointment_grants'::regclass
       AND i.indisunique AND i.indisvalid
       AND pg_get_indexdef(i.indexrelid) LIKE '%COALESCE(region_id, ''00000000-0000-0000-0000-000000000000''::uuid)%'
  ) THEN
    RAISE EXCEPTION '744 S2: uni_admin_appt_grant must be a valid unique index on (admin_id, permission, COALESCE(region_id, nil))';
  END IF;
  INSERT INTO public.admin_appointment_grants(admin_id,permission,region_id,granted_by)
    VALUES (w1, 'ORDER_VIEW', r1, o);
  PERFORM pg_temp.must_fail(
    format('INSERT INTO public.admin_appointment_grants(admin_id,permission,region_id,granted_by) VALUES (%L,%L,%L,%L)', w1, 'ORDER_VIEW', r1, o),
    '744 S2: duplicate scoped appointment row', '23505');
  INSERT INTO public.admin_appointment_grants(admin_id,permission,region_id,granted_by)
    VALUES (w1, 'ORDER_VIEW', NULL, o);
  PERFORM pg_temp.must_fail(
    format('INSERT INTO public.admin_appointment_grants(admin_id,permission,region_id,granted_by) VALUES (%L,%L,%L,%L)', w1, 'ORDER_VIEW', '00000000-0000-0000-0000-000000000000', o),
    '744 S2: nil-uuid row beside unscoped row', '23505');
  DELETE FROM public.admin_appointment_grants WHERE admin_id = w1;
  -- S3: FORCE RLS
  SELECT count(*) INTO n FROM pg_class c JOIN pg_namespace nsp ON nsp.oid = c.relnamespace
   WHERE nsp.nspname = 'public' AND c.relname = 'admin_appointment_grants'
     AND c.relrowsecurity AND c.relforcerowsecurity;
  IF n <> 1 THEN RAISE EXCEPTION '744 S3: FORCE RLS must be on for admin_appointment_grants'; END IF;
  -- S4: authenticated holds no writes; SELECT stays (the appointment screen reads it)
  IF has_table_privilege('authenticated', 'public.admin_appointment_grants', 'INSERT, UPDATE, DELETE') THEN
    RAISE EXCEPTION '744 S4: authenticated must not hold writes on admin_appointment_grants';
  END IF;
  IF NOT has_table_privilege('authenticated', 'public.admin_appointment_grants', 'SELECT') THEN
    RAISE EXCEPTION '744 S4: SELECT on admin_appointment_grants must stay (appointment screen reads it)';
  END IF;
  -- S5: the finance-admin bundle is exactly the five DT-07 codes
  IF NOT (public._finance_admin_code('FINANCIAL_VIEW')
      AND public._finance_admin_code('FINANCIAL_SETTLEMENT_APPROVE')
      AND public._finance_admin_code('FINANCIAL_TOPUP_APPROVE')
      AND public._finance_admin_code('FINANCIAL_WALLET_MANAGE')
      AND public._finance_admin_code('FINANCIAL_COLLECT')) THEN
    RAISE EXCEPTION '744 S5: all five finance-admin codes must be finance codes';
  END IF;
  IF public._finance_admin_code('PLATFORM_REVENUE') THEN
    RAISE EXCEPTION '744 S5: PLATFORM_REVENUE must NOT be a finance-admin code (owner-only, DT-07)';
  END IF;
  IF public._finance_admin_code('ORDER_VIEW') THEN
    RAISE EXCEPTION '744 S5: ORDER_VIEW must not be a finance code';
  END IF;
  IF public._finance_admin_code('SOME_FUTURE_CODE') THEN
    RAISE EXCEPTION '744 S5: an unknown code must not be a finance code (fail closed)';
  END IF;
  -- S6: the 24 delegable codes (603 allowlist), no more, no fewer
  FOREACH v_code IN ARRAY ARRAY['MEMBER_VIEW','MEMBER_VIEW_COMPLAINTS','MEMBER_VIEW_TIMELINE',
    'MEMBER_WARN','MEMBER_RESTRICT','MEMBER_SUSPEND','EMERGENCY_VIEW',
    'OFFER_CREATE','OFFER_REVIEW','ORDER_VIEW','ORDER_MANAGE','ORDER_DISPATCH',
    'MERCHANT_VIEW','MERCHANT_APPROVE','MERCHANT_SUSPEND','MERCHANT_EDIT',
    'DRIVER_VIEW','DRIVER_APPROVE','DRIVER_VERIFY','DRIVER_SUSPEND',
    'ESCALATION_VIEW','ESCALATION_RESOLVE','SETTINGS_VIEW','ANALYTICS_VIEW'] LOOP
    IF NOT public._delegable_permission(v_code) THEN
      RAISE EXCEPTION '744 S6: % must be delegable', v_code;
    END IF;
  END LOOP;
  IF public._delegable_permission('FINANCIAL_VIEW') THEN
    RAISE EXCEPTION '744 S6: FINANCIAL_VIEW must not be delegable';
  END IF;
  -- S6b: FINANCIAL_VIEW is not _delegable, and since 1353 it is not
  -- grantable by a delegate either: the financial code is given by the
  -- owner alone, so the G4 carve-out must be ABSENT from the live gate
  -- text, and PLATFORM_REVENUE must stay owner-only.
  IF position('AND NOT public._finance_admin_code(p_permission)' in pg_get_functiondef('public.grant_admin_permission(uuid,text,uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '744 S6: the G4 carve-out must be absent since 1353 (owner alone grants financial codes)';
  END IF;
  IF NOT public._owner_only_permission('PLATFORM_REVENUE') THEN
    RAISE EXCEPTION '744 S6: PLATFORM_REVENUE must stay owner-only';
  END IF;
  -- S7: RPC execute posture (owner-only by check inside, callable by authenticated)
  IF NOT has_function_privilege('authenticated','public.grant_appointment_right(uuid,text,uuid)','EXECUTE') THEN
    RAISE EXCEPTION '744 S7: grant_appointment_right must be callable by authenticated';
  END IF;
  IF NOT has_function_privilege('authenticated','public.revoke_appointment_right(uuid,text,uuid,timestamptz)','EXECUTE') THEN
    RAISE EXCEPTION '744 S7: revoke_appointment_right must be callable by authenticated';
  END IF;
  IF has_function_privilege('anon','public.grant_appointment_right(uuid,text,uuid)','EXECUTE') THEN
    RAISE EXCEPTION '744 S7: grant_appointment_right must stay closed to anon';
  END IF;
  IF has_function_privilege('anon','public.revoke_appointment_right(uuid,text,uuid,timestamptz)','EXECUTE') THEN
    RAISE EXCEPTION '744 S7: revoke_appointment_right must stay closed to anon';
  END IF;
  -- S8: the 744 markers are in the patched bodies; the 649 block survived
  IF position('/* 744 R3/R4 */' in pg_get_functiondef('public._admin_exec_create(uuid,uuid,uuid,uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '744 S8: /* 744 R3/R4 */ must be present in _admin_exec_create';
  END IF;
  IF position('/* 744 R1 */' in pg_get_functiondef('public.grant_admin_permission(uuid,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '744 S8: /* 744 R1 */ must be present in grant_admin_permission';
  END IF;
  IF position('/* 744 R5/R6 */' in pg_get_functiondef('public.grant_admin_permission(uuid,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '744 S8: /* 744 R5/R6 */ must be present in grant_admin_permission';
  END IF;
  IF position('/* 1353 G4 */' in pg_get_functiondef('public.grant_admin_permission(uuid,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '744 S8: /* 1353 G4 */ must be present in grant_admin_permission (carve-out removed)';
  END IF;
  IF position('/* 649 */' in pg_get_functiondef('public._admin_exec_create(uuid,uuid,uuid,uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '744 S8: 744 must not clobber the 649 block in _admin_exec_create';
  END IF;

  -- ===================== B. owner-only RPCs =====================
  -- B1: owner grants a right (row + audit)
  PERFORM pg_temp.as_user(o);
  PERFORM public.grant_appointment_right(w1, 'MEMBER_VIEW', NULL);
  IF NOT EXISTS (SELECT 1 FROM public.admin_appointment_grants
                  WHERE admin_id = w1 AND permission = 'MEMBER_VIEW'
                    AND region_id IS NULL AND granted_by = o) THEN
    RAISE EXCEPTION '744 B1: owner grant_appointment_right must insert the row';
  END IF;
  SELECT count(*) INTO n FROM public.activity_logs
   WHERE action = 'ADMIN_APPOINTMENT_RIGHT_GRANTED' AND resource_id = w1::text;
  IF n < 1 THEN RAISE EXCEPTION '744 B1: granting a right must audit once, got %', n; END IF;
  -- B2: a delegate cannot grant a right
  PERFORM pg_temp.as_user(g1);
  PERFORM pg_temp.must_fail(
    format('SELECT public.grant_appointment_right(%L,%L,NULL)', w1, 'ORDER_VIEW'),
    '744 B2: delegate grant_appointment_right');
  -- B3: owner revokes a right (row gone + audit)
  PERFORM pg_temp.as_user(o);
  -- 917: the revoke names the grant it was confirmed against
  PERFORM public.revoke_appointment_right(w1, 'MEMBER_VIEW', NULL,
    (SELECT granted_at FROM public.admin_appointment_grants
      WHERE admin_id = w1 AND permission = 'MEMBER_VIEW' AND region_id IS NULL));
  IF EXISTS (SELECT 1 FROM public.admin_appointment_grants
              WHERE admin_id = w1 AND permission = 'MEMBER_VIEW') THEN
    RAISE EXCEPTION '744 B3: owner revoke_appointment_right must delete the row';
  END IF;
  SELECT count(*) INTO n FROM public.activity_logs
   WHERE action = 'ADMIN_APPOINTMENT_RIGHT_REVOKED' AND resource_id = w1::text;
  IF n <> 1 THEN RAISE EXCEPTION '744 B3: revoking a right must audit once, got %', n; END IF;
  -- B4: a delegate cannot revoke a right
  PERFORM pg_temp.as_user(g1);
  PERFORM pg_temp.must_fail(
    format('SELECT public.revoke_appointment_right(%L,%L,NULL,now())', w1, 'MEMBER_VIEW'),
    '744 B4: delegate revoke_appointment_right');
  -- B5: revoking a right that does not exist fails (P0001, not 42501)
  PERFORM pg_temp.as_user(o);
  PERFORM pg_temp.must_fail(
    format('SELECT public.revoke_appointment_right(%L,%L,NULL,now())', w1, 'ORDER_VIEW'),
    '744 B5: revoke a right that does not exist', 'P0001');
  -- B6: unknown permission fails
  PERFORM pg_temp.must_fail(
    format('SELECT public.grant_appointment_right(%L,%L,NULL)', w1, 'NOT_A_CODE'),
    '744 B6: grant a right for an unknown permission', 'P0001');
  -- B7: target must be an active admin
  PERFORM pg_temp.must_fail(
    format('SELECT public.grant_appointment_right(%L,%L,NULL)', cX, 'ORDER_VIEW'),
    '744 B7: grant a right to a non-admin', 'P0001');
  -- B8: granting the same right twice is idempotent (one row)
  PERFORM public.grant_appointment_right(w1, 'ORDER_VIEW', NULL);
  PERFORM public.grant_appointment_right(w1, 'ORDER_VIEW', NULL);
  SELECT count(*) INTO n FROM public.admin_appointment_grants
   WHERE admin_id = w1 AND permission = 'ORDER_VIEW' AND region_id IS NULL;
  IF n <> 1 THEN RAISE EXCEPTION '744 B8: a repeated grant must leave exactly one row, got %', n; END IF;
  -- B9: tidy up the throwaway right (w1 must hold no rights afterwards)
  PERFORM public.revoke_appointment_right(w1, 'ORDER_VIEW', NULL,
    (SELECT granted_at FROM public.admin_appointment_grants
      WHERE admin_id = w1 AND permission = 'ORDER_VIEW' AND region_id IS NULL));
  IF EXISTS (SELECT 1 FROM public.admin_appointment_grants WHERE admin_id = w1) THEN
    RAISE EXCEPTION '744 B9: w1 must hold no appointment rows after cleanup';
  END IF;

  -- ===================== C. no direct writes =====================
  -- C1: a delegate cannot INSERT an appointment row directly
  PERFORM pg_temp.as_user(g1);
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.must_fail(
    format('INSERT INTO public.admin_appointment_grants(admin_id,permission,region_id,granted_by) VALUES (%L,%L,NULL,%L)', g1, 'ORDER_VIEW', o),
    '744 C1: delegate direct appointment-row insert');
  RESET ROLE;
  -- C2: neither can the owner while acting as authenticated (revoke bites any uid)
  PERFORM pg_temp.as_user(o);
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.must_fail(
    format('INSERT INTO public.admin_appointment_grants(admin_id,permission,region_id,granted_by) VALUES (%L,%L,NULL,%L)', o, 'ORDER_VIEW', o),
    '744 C2: owner-as-authenticated direct appointment-row insert');
  RESET ROLE;

  -- ===================== A. R1: granting needs the appointment right =====================
  -- A1: g2 holds ORDER_VIEW and is s2's supervisor, but holds no
  -- appointment row at all -> refused (R1, not the holds-P check).
  PERFORM pg_temp.as_user(g2);
  PERFORM pg_temp.must_fail(
    format('SELECT public.grant_admin_permission(%L,%L,%L)', s2, 'ORDER_VIEW', r1c),
    '744 A1: delegate without an appointment row');
  -- A2: g5 holds an ORDER_VIEW row scoped to r2, which does not cover r1c.
  PERFORM pg_temp.as_user(g5);
  PERFORM pg_temp.must_fail(
    format('SELECT public.grant_admin_permission(%L,%L,%L)', s7, 'ORDER_VIEW', r1c),
    '744 A2: appointment row scoped to another region');
  -- A3: g1 holds an unscoped ORDER_VIEW row -> the grant lands.
  PERFORM pg_temp.as_user(g1);
  PERFORM public.grant_admin_permission(s1, 'ORDER_VIEW', r1c);
  IF NOT EXISTS (SELECT 1 FROM public.admin_permission_grants
                  WHERE admin_id = s1 AND permission = 'ORDER_VIEW' AND region_id = r1c) THEN
    RAISE EXCEPTION '744 A3: a delegate WITH an appointment row must be able to grant the covered code';
  END IF;
  -- A4: g6 holds an ORDER_VIEW row scoped to r1, which covers r1c -> lands.
  PERFORM pg_temp.as_user(g6);
  PERFORM public.grant_admin_permission(s8, 'ORDER_VIEW', r1c);
  IF NOT EXISTS (SELECT 1 FROM public.admin_permission_grants
                  WHERE admin_id = s8 AND permission = 'ORDER_VIEW' AND region_id = r1c) THEN
    RAISE EXCEPTION '744 A4: an appointment row scoped to a covering region must allow the grant';
  END IF;

  -- ===================== J. owner positive control =====================
  -- J1: the owner grants without any appointment row (owner path unchanged).
  PERFORM pg_temp.as_user(o);
  PERFORM public.grant_admin_permission(s2, 'ORDER_VIEW', r1c);
  IF NOT EXISTS (SELECT 1 FROM public.admin_permission_grants
                  WHERE admin_id = s2 AND permission = 'ORDER_VIEW' AND region_id = r1c) THEN
    RAISE EXCEPTION '744 J1: the owner must be able to grant without an appointment row';
  END IF;

  -- ===================== R5: strictly fewer permissions =====================
  -- R5-1: g3 holds {ORDER_VIEW, MEMBER_VIEW}; s3 already holds ORDER_VIEW,
  -- so granting MEMBER_VIEW would equalise the sets -> refused.
  PERFORM pg_temp.as_user(g3);
  PERFORM pg_temp.must_fail(
    format('SELECT public.grant_admin_permission(%L,%L,%L)', s3, 'MEMBER_VIEW', r1c),
    '744 R5-1: grant that would equalise the permission set');
  -- R5-2: s4 holds nothing, so the same grant leaves a strictly smaller set.
  PERFORM public.grant_admin_permission(s4, 'MEMBER_VIEW', r1c);
  IF NOT EXISTS (SELECT 1 FROM public.admin_permission_grants
                  WHERE admin_id = s4 AND permission = 'MEMBER_VIEW' AND region_id = r1c) THEN
    RAISE EXCEPTION '744 R5-2: a grant leaving a strictly smaller set must succeed';
  END IF;
  -- R5-TOCTOU: the grant serialised on the advisory xact lock — a
  -- 744-namespaced advisory lock is held for this transaction.
  SELECT count(*) INTO n FROM pg_locks
   WHERE locktype = 'advisory' AND pid = pg_backend_pid()
     AND classid = 744 AND granted;
  IF n < 1 THEN RAISE EXCEPTION '744 R5-TOCTOU: a 744 advisory lock must be held after a grant'; END IF;

  -- ===================== R6: finance-admin shape =====================
  -- R6-1: g4 grants ORDER_VIEW (non-finance) to s5, who holds
  -- FINANCIAL_VIEW -> refused. (R5 passes first: g4 also holds
  -- MEMBER_VIEW, which s5 lacks, so R6 is the gate that fires.)
  PERFORM pg_temp.as_user(g4);
  PERFORM pg_temp.must_fail(
    format('SELECT public.grant_admin_permission(%L,%L,%L)', s5, 'ORDER_VIEW', r1c),
    '744 R6-1: non-finance code to a finance-code holder');
  -- R6-2: a delegate WITHOUT an appointment right for a finance code is
  -- refused at R1 — the G4 carve-out takes the five finance codes out of
  -- the owner-only gate, so R1 is the gate for them (g1 holds no
  -- FINANCIAL_VIEW appointment row; he does not hold the code either,
  -- but R1 fires first).
  PERFORM pg_temp.as_user(g1);
  PERFORM pg_temp.must_fail(
    format('SELECT public.grant_admin_permission(%L,%L,%L)', s1, 'FINANCIAL_VIEW', r1c),
    '744 R6-2: delegate without a finance appointment right');
  -- R6-2c: PLATFORM_REVENUE stays refused at the owner-only gate even
  -- when the delegate holds the code AND an appointment right for it.
  -- s9 holds nothing, so R1/R5/R6 would all pass — the gate is the only
  -- refusal left. (The owner grants g4 the code and the right first.)
  PERFORM pg_temp.as_user(o);
  PERFORM public.grant_admin_permission(g4, 'PLATFORM_REVENUE', r1);
  PERFORM public.grant_appointment_right(g4, 'PLATFORM_REVENUE', NULL);
  PERFORM pg_temp.as_user(g4);
  PERFORM pg_temp.must_fail(
    format('SELECT public.grant_admin_permission(%L,%L,%L)', s9, 'PLATFORM_REVENUE', r1c),
    '744 R6-2c: PLATFORM_REVENUE stays owner-only');
  IF EXISTS (SELECT 1 FROM public.admin_permission_grants
              WHERE admin_id = s9 AND permission = 'PLATFORM_REVENUE') THEN
    RAISE EXCEPTION '744 R6-2c: the refused PLATFORM_REVENUE grant must not land';
  END IF;
  -- R6-2b (1353, owner alone): g4 holds FINANCIAL_VIEW (seeded, r1) and
  -- an unscoped appointment right for it, and still CANNOT grant it to
  -- s9: the financial code is given by the owner alone. The owner-only
  -- gate is the refusal, and nothing lands.
  PERFORM pg_temp.as_user(g4);
  PERFORM pg_temp.must_fail(
    format('SELECT public.grant_admin_permission(%L,%L,%L)', s9, 'FINANCIAL_VIEW', r1c),
    '744 R6-2b: a delegate must not grant a finance code since 1353');
  IF EXISTS (SELECT 1 FROM public.admin_permission_grants
              WHERE admin_id = s9 AND permission = 'FINANCIAL_VIEW' AND region_id = r1c) THEN
    RAISE EXCEPTION '744 R6-2b: the refused finance grant must not land';
  END IF;
  -- R6-3: the owner stays exempt from the shape rule (owner can compose
  -- anything; the UI warns).
  PERFORM pg_temp.as_user(o);
  PERFORM public.grant_admin_permission(s6, 'FINANCIAL_VIEW', r1c);
  IF NOT EXISTS (SELECT 1 FROM public.admin_permission_grants
                  WHERE admin_id = s6 AND permission = 'FINANCIAL_VIEW' AND region_id = r1c) THEN
    RAISE EXCEPTION '744 R6-3: the owner must stay exempt from the finance-admin shape';
  END IF;

  -- ===================== D. R3/R4: creating admins =====================
  -- D1 (R4): supervisor is the owner, not the appointer -> refused, even
  -- though the region (r1c) is a direct child of the appointer's region.
  PERFORM pg_temp.must_fail(
    format('SELECT public._admin_exec_create(%L,%L,%L,%L,%L)', c1, t_sup, o, r1c, 'descendants'),
    '744 D1: supervisor must be the appointer');
  -- D2 (R3): village r1v is a grandchild of the appointer's region r1
  -- (skipped level: governorate -> village, no markaz in between).
  PERFORM pg_temp.must_fail(
    format('SELECT public._admin_exec_create(%L,%L,%L,%L,%L)', c1, t_skip, c1, r1v, 'descendants'),
    '744 D2: skipped level refused');
  -- D3 (R3): center r2c is under governorate r2, a peer branch.
  PERFORM pg_temp.must_fail(
    format('SELECT public._admin_exec_create(%L,%L,%L,%L,%L)', c1, t_peer, c1, r2c, 'descendants'),
    '744 D3: peer region refused');
  -- D4 (R3): the appointer's own region r1 is not its own direct child.
  PERFORM pg_temp.must_fail(
    format('SELECT public._admin_exec_create(%L,%L,%L,%L,%L)', c1, t_own, c1, r1, 'descendants'),
    '744 D4: the appointer''s own region refused');
  -- D5: direct child r1c, supervisor is the appointer -> succeeds.
  PERFORM public._admin_exec_create(c1, t_child, c1, r1c, 'descendants');
  IF NOT EXISTS (SELECT 1 FROM public.admin_management
                  WHERE admin_id = t_child AND supervisor_id = c1) THEN
    RAISE EXCEPTION '744 D5: a delegate must be able to create a direct-child-region admin';
  END IF;
  SELECT role INTO v_role FROM public.users WHERE id = t_child;
  IF v_role <> 'admin' THEN RAISE EXCEPTION '744 D5: the created user must have role admin, got %', v_role; END IF;
  -- D6: the owner creates directly in the village (any level).
  PERFORM public._admin_exec_create(o, t_vil, NULL, r1v, 'descendants');
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = t_vil) THEN
    RAISE EXCEPTION '744 D6: the owner must be able to create at any level';
  END IF;
  -- D7: the owner creates region-less (649 D pattern).
  PERFORM public._admin_exec_create(o, t_null, NULL, NULL, 'descendants');
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = t_null) THEN
    RAISE EXCEPTION '744 D7: the owner must be able to create region-less';
  END IF;

  -- ===================== K. RLS SELECT policy =====================
  -- K1: g1 sees only his own rows (exactly one: ORDER_VIEW, unscoped).
  PERFORM pg_temp.as_user(g1);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.admin_appointment_grants;
  IF n <> 1 THEN RAISE EXCEPTION '744 K1: an admin must see only his own rows, got %', n; END IF;
  SELECT count(*) INTO n FROM public.admin_appointment_grants WHERE admin_id = g3;
  IF n <> 0 THEN RAISE EXCEPTION '744 K1: an admin must not see another admin''s rows, got %', n; END IF;
  RESET ROLE;
  -- K2: s1 holds no appointment rows and sees none.
  PERFORM pg_temp.as_user(s1);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.admin_appointment_grants;
  IF n <> 0 THEN RAISE EXCEPTION '744 K2: an admin with no rights must see zero rows, got %', n; END IF;
  RESET ROLE;
  -- K3: the owner sees every row.
  PERFORM pg_temp.as_user(o);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.admin_appointment_grants;
  RESET ROLE;
  IF n <> (SELECT count(*) FROM public.admin_appointment_grants) THEN
    RAISE EXCEPTION '744 K3: the owner must see all appointment rows, saw %', n;
  END IF;

  -- ===================== I. backfill (LAST — see header note) =====================
  -- Re-run the migration's H4 statement verbatim (v_owner is o here, the
  -- only owner; the migration takes the earliest owner by created_at).
  INSERT INTO public.admin_appointment_grants (admin_id, permission, region_id, granted_by)
  SELECT g.admin_id, g.permission, g.region_id, o
    FROM public.admin_permission_grants g
    JOIN public.admin_management m ON m.admin_id = g.admin_id AND m.is_active
    JOIN public.users u ON u.id = g.admin_id AND u.role = 'admin'
   WHERE public._delegable_permission(g.permission)
  ON CONFLICT DO NOTHING;
  -- I1: b1's two delegable grants mirror into appointment rows, region-scoped
  -- as the grants are, granted by the owner.
  SELECT count(*) INTO n FROM public.admin_appointment_grants
   WHERE admin_id = b1 AND permission IN ('ORDER_VIEW','MEMBER_VIEW');
  IF n <> 2 THEN RAISE EXCEPTION '744 I1: backfill must mirror the two delegable grants, got %', n; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.admin_appointment_grants
                  WHERE admin_id = b1 AND permission = 'ORDER_VIEW'
                    AND region_id = r1 AND granted_by = o) THEN
    RAISE EXCEPTION '744 I1: backfill must keep the grant''s region scope (ORDER_VIEW in r1)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.admin_appointment_grants
                  WHERE admin_id = b1 AND permission = 'MEMBER_VIEW'
                    AND region_id IS NULL AND granted_by = o) THEN
    RAISE EXCEPTION '744 I1: backfill must keep an unscoped grant unscoped (MEMBER_VIEW)';
  END IF;
  -- I2: no backfill row for the owner-only code b1 holds.
  IF EXISTS (SELECT 1 FROM public.admin_appointment_grants
              WHERE admin_id = b1 AND permission = 'FINANCIAL_VIEW') THEN
    RAISE EXCEPTION '744 I2: backfill must not create a row for an owner-only code';
  END IF;
END $$;

ROLLBACK;
