-- Run after migration 917. Fixtures rolled back.
-- Verifies:
--   S.  Structure: the 3-argument revoke is gone, the versioned one exists,
--       authenticated can execute it and anon cannot.
--   A.  The confirmation removes the grant it names.
--   B.  Revoke, grant again in the same scope, then use the OLD confirmation:
--       refused with APPOINTMENT_GRANT_CHANGED and the replacement survives.
--       This is the finding: before 917 the delete matched on scope alone, so
--       the stale confirmation removed the replacement silently.
--   C.  A grant that is simply gone keeps its own answer (No such appointment
--       right), so the owner can tell "already removed" from "replaced".
--   D.  A revoke with no version is refused rather than falling back to the
--       scope-only delete.
--   E.  A non-owner is still refused with 42501 before anything is read.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

DO $$
DECLARE
  o   uuid := gen_random_uuid();   -- owner
  a   uuid := gen_random_uuid();   -- admin whose rights are edited
  d   uuid := gen_random_uuid();   -- a second admin, not the owner (E)
  r0  uuid := gen_random_uuid();   -- country
  r1  uuid := gen_random_uuid();   -- governorate
  t1  timestamptz;
  t2  timestamptz;
  n   int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(a,a::text||'@example.invalid'),
    (d,d::text||'@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users
     WHERE id IN (o,a,d) ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id IN (a,d);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r0,'T917-R0','country','دولة',NULL),
    (r1,'T917-R1','governorate','محافظة',r0);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES
    (a,o,true,o),(d,o,true,o);

  -- ===================== S. structure =====================
  IF to_regprocedure('public.revoke_appointment_right(uuid,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '917 S1: the 3-argument revoke still exists, so the version check can be skipped';
  END IF;
  IF to_regprocedure('public.revoke_appointment_right(uuid,text,uuid,timestamptz)') IS NULL THEN
    RAISE EXCEPTION '917 S1: the versioned revoke is missing';
  END IF;
  IF NOT has_function_privilege('authenticated','public.revoke_appointment_right(uuid,text,uuid,timestamptz)','EXECUTE') THEN
    RAISE EXCEPTION '917 S2: the versioned revoke must be callable by authenticated';
  END IF;
  IF has_function_privilege('anon','public.revoke_appointment_right(uuid,text,uuid,timestamptz)','EXECUTE') THEN
    RAISE EXCEPTION '917 S2: the versioned revoke must stay closed to anon';
  END IF;

  -- ===================== A. the confirmed grant goes =====================
  PERFORM pg_temp.as_user(o);
  PERFORM public.grant_appointment_right(a, 'ADMIN_CREATE', r1);
  SELECT granted_at INTO t1 FROM public.admin_appointment_grants
   WHERE admin_id = a AND permission = 'ADMIN_CREATE';
  IF t1 IS NULL THEN
    RAISE EXCEPTION '917 A: the fixture grant did not land';
  END IF;
  PERFORM public.revoke_appointment_right(a, 'ADMIN_CREATE', r1, t1);
  SELECT count(*) INTO n FROM public.admin_appointment_grants
   WHERE admin_id = a AND permission = 'ADMIN_CREATE';
  IF n <> 0 THEN
    RAISE EXCEPTION '917 A: the confirmed revoke left % row(s) behind', n;
  END IF;

  -- ===================== A2. the version survives the trip ==============
  -- The client sends back the string the server returned. A value with
  -- microseconds and a non-UTC offset has to compare equal to the stored row:
  -- that is the shape a round trip through a millisecond parser breaks, and the
  -- failure would look like a grant that changed when it did not.
  PERFORM public.grant_appointment_right(a, 'ADMIN_CREATE', r1);
  UPDATE public.admin_appointment_grants
     SET granted_at = '2026-12-06 07:01:23.456789+02'::timestamptz
   WHERE admin_id = a AND permission = 'ADMIN_CREATE';
  PERFORM public.revoke_appointment_right(a, 'ADMIN_CREATE', r1,
    '2026-12-06 07:01:23.456789+02'::timestamptz);
  IF EXISTS (SELECT 1 FROM public.admin_appointment_grants
              WHERE admin_id = a AND permission = 'ADMIN_CREATE') THEN
    RAISE EXCEPTION '917 A2: a version with microseconds and an offset did not match its own row';
  END IF;

  -- ===================== B. the stale confirmation is refused ============
  PERFORM public.grant_appointment_right(a, 'ADMIN_CREATE', r1);
  SELECT granted_at INTO t2 FROM public.admin_appointment_grants
   WHERE admin_id = a AND permission = 'ADMIN_CREATE';
  IF t2 IS NOT DISTINCT FROM t1 THEN
    RAISE EXCEPTION '917 B: the re-grant reused the old granted_at, so the version cannot tell them apart';
  END IF;
  BEGIN
    PERFORM public.revoke_appointment_right(a, 'ADMIN_CREATE', r1, t1);
    RAISE EXCEPTION '917 B: a confirmation raised against the old grant removed the replacement';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'APPOINTMENT_GRANT_CHANGED' THEN
      RAISE EXCEPTION '917 B: the stale confirmation was refused with %, expected APPOINTMENT_GRANT_CHANGED', SQLERRM;
    END IF;
  END;
  IF NOT EXISTS (
    SELECT 1 FROM public.admin_appointment_grants
     WHERE admin_id = a AND permission = 'ADMIN_CREATE' AND granted_at = t2
  ) THEN
    RAISE EXCEPTION '917 B: the replacement grant is gone after the refused revoke';
  END IF;

  -- ===================== C. gone is not the same as replaced =============
  PERFORM public.revoke_appointment_right(a, 'ADMIN_CREATE', r1, t2);
  BEGIN
    PERFORM public.revoke_appointment_right(a, 'ADMIN_CREATE', r1, t2);
    RAISE EXCEPTION '917 C: revoking a grant that is already gone succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'No such appointment right' THEN
      RAISE EXCEPTION '917 C: refused with %, expected No such appointment right', SQLERRM;
    END IF;
  END;

  -- ===================== D. no version, no delete ========================
  PERFORM public.grant_appointment_right(a, 'MEMBER_VIEW', NULL);
  BEGIN
    PERFORM public.revoke_appointment_right(a, 'MEMBER_VIEW', NULL, NULL::timestamptz);
    RAISE EXCEPTION '917 D: a revoke with no version was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'APPOINTMENT_GRANT_VERSION_REQUIRED' THEN
      RAISE EXCEPTION '917 D: refused with %, expected APPOINTMENT_GRANT_VERSION_REQUIRED', SQLERRM;
    END IF;
  END;
  IF NOT EXISTS (
    SELECT 1 FROM public.admin_appointment_grants
     WHERE admin_id = a AND permission = 'MEMBER_VIEW' AND region_id IS NULL
  ) THEN
    RAISE EXCEPTION '917 D: the version-less revoke deleted the row anyway';
  END IF;

  -- ===================== E. a non-owner is refused first =================
  PERFORM pg_temp.as_user(d);
  BEGIN
    PERFORM public.revoke_appointment_right(a, 'MEMBER_VIEW', NULL,
      (SELECT granted_at FROM public.admin_appointment_grants
        WHERE admin_id = a AND permission = 'MEMBER_VIEW'));
    RAISE EXCEPTION '917 E: a non-owner revoked an appointment right';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> '42501' THEN
      RAISE EXCEPTION '917 E: refused with % (%), expected 42501', SQLSTATE, SQLERRM;
    END IF;
  END;
END $$;

ROLLBACK;
