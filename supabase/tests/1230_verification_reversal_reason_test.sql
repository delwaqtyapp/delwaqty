-- Run after the migration is applied. Synthetic fixtures, rolled back.
--
-- THIS FILE RUNS IN CI. The pgtap-rls job, step "Run every SQL test under
-- supabase/tests", discovers every .sql file under this directory because it
-- exists - there is no list to register it in - and runs it against a throwaway
-- local Supabase with PGOPTIONS="-c plpgsql.check_asserts=on" and psql -v
-- ON_ERROR_STOP=1, so an ASSERT that fires fails the job. It is not named in the
-- step's exclusion table, and the job's own guard enumerates tests from
-- `git ls-files -- supabase/tests`, so a file that runs nowhere fails the job.
--
-- "DISPOSABLE DATABASE ONLY" means only that: it writes fixtures and rolls them
-- back, so it is safe on a database you can throw away and never on production.
-- To run it by hand:
--   PGOPTIONS="-c plpgsql.check_asserts=on" psql "$DB" -v ON_ERROR_STOP=1 \
--     -f supabase/tests/1230_verification_reversal_reason_test.sql
--
-- NUMBER 1230, ALLOCATED: the keeper's ledger holds 1230 for this branch and it is
-- above master's top (1228 on 2026-12-09). It was carried as 1230 in draft. See the
-- migration header for why a file numbered below the top is silently refused.
--
-- 1230 makes a reversal carry a reason: approving a member whose verification is
-- 'rejected' requires p_reason, and the VERIFICATION_DECIDED audit payload gains
-- prior_status, prior_rejection_reason and reversal_reason.
--
-- What this file proves:
--   A. the function is still the same signature and the grants are unchanged -
--      1230 replaces a body, it does not widen the surface;
--   B. control: a refusal without a reason still raises 'Rejection requires a
--      reason', which 1230 did not touch;
--   C. a refusal with a reason stores it on the row, so the screen has something
--      to show and the reversal has something to overturn;
--   D. the rule: approving that refused member with no reason raises, and the row
--      is still 'rejected' afterwards - the refusal is not half-undone;
--   E. the reversal with a reason succeeds, clears the customer-facing
--      rejection_reason, and the audit row carries both halves: the reason that
--      was overturned and the reason for overturning it;
--   F. control: an ordinary approval of a member who was never refused needs no
--      reason - the rule is about reversals, not about approvals;
--   G. control: an approved member cannot be decided again;
--   H. the authority rule is 803's, not a default matrix: an active admin whose
--      only claim to MEMBER_MODERATE is the default matrix is refused with
--      SQLSTATE 42501 and the member does not move;
--   I. a member with no region on the row and no region preference is country
--      scope, not unapprovable: an admin with an explicit grant approves them.
--      H and I are the two cases that would have caught the draft this file was
--      first written against, which replaced 803's explicit grant with
--      has_permission and the resolver with the newest region preference.
--
-- E and F identify their audit row by its own content - the exact reason string
-- that scenario passed, and exactly one such row - not by "newest row for this
-- member", because a row that happens to be newest is not a row this call wrote.
--
-- Every fixture is inserted inside this file's transaction and the file ends in
-- ROLLBACK, so a failing run leaves nothing behind.

BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

CREATE TEMP TABLE t1230 AS
SELECT gen_random_uuid() AS admin_id,
       gen_random_uuid() AS refused_id,
       gen_random_uuid() AS fresh_id,
       gen_random_uuid() AS approved_id,
       gen_random_uuid() AS matrix_admin_id,
       gen_random_uuid() AS grant_admin_id,
       gen_random_uuid() AS country_admin_id,
       gen_random_uuid() AS pref_id,
       gen_random_uuid() AS noregion_id,
       (SELECT public._ops_scope_region(NULL)) AS root_region;
GRANT SELECT ON t1230 TO PUBLIC;

INSERT INTO auth.users(id, email, raw_user_meta_data)
SELECT admin_id, 'zz1230-admin@example.invalid', '{"user_type":"owner"}'::jsonb FROM t1230 UNION ALL
SELECT refused_id, 'zz1230-refused@example.invalid', '{"user_type":"customer"}'::jsonb FROM t1230 UNION ALL
SELECT fresh_id, 'zz1230-fresh@example.invalid', '{"user_type":"customer"}'::jsonb FROM t1230 UNION ALL
SELECT approved_id, 'zz1230-approved@example.invalid', '{"user_type":"customer"}'::jsonb FROM t1230;

UPDATE public.users SET role='owner', user_type='owner', verification_status='approved'
 WHERE id = (SELECT admin_id FROM t1230);
UPDATE public.users SET verification_status='pending'
 WHERE id IN (SELECT refused_id FROM t1230 UNION ALL SELECT fresh_id FROM t1230);
UPDATE public.users SET verification_status='approved'
 WHERE id = (SELECT approved_id FROM t1230);

-- H and I fixtures. A synthetic governorate, three active admins, two members.
--   matrix_admin   assigned to region A, no explicit grant row
--   grant_admin    assigned to region A, unscoped MEMBER_MODERATE grant
--   country_admin  assigned to the root region, unscoped MEMBER_MODERATE grant
--   pref_member    users.region_id NULL, one region preference = region A
--   noregion_member users.region_id NULL, no preference row
INSERT INTO public.regions(id, code, type, name_ar, name_en)
SELECT '12300000-0000-4000-8000-00000000000a'::uuid, '1230A', 'governorate', '1230A', '1230 Region A'
WHERE NOT EXISTS (SELECT 1 FROM public.regions WHERE id = '12300000-0000-4000-8000-00000000000a'::uuid);

INSERT INTO auth.users(id, email, raw_user_meta_data)
SELECT matrix_admin_id,  'zz1230-matrix-admin@example.invalid',  '{"user_type":"admin"}'::jsonb FROM t1230 UNION ALL
SELECT grant_admin_id,   'zz1230-grant-admin@example.invalid',   '{"user_type":"admin"}'::jsonb FROM t1230 UNION ALL
SELECT country_admin_id, 'zz1230-country-admin@example.invalid', '{"user_type":"admin"}'::jsonb FROM t1230 UNION ALL
SELECT pref_id,          'zz1230-pref@example.invalid',          '{"user_type":"customer"}'::jsonb FROM t1230 UNION ALL
SELECT noregion_id,      'zz1230-noregion@example.invalid',      '{"user_type":"customer"}'::jsonb FROM t1230;

UPDATE public.users SET role='admin', user_type='admin', account_status='active'
 WHERE id IN (SELECT matrix_admin_id FROM t1230 UNION ALL SELECT grant_admin_id FROM t1230
              UNION ALL SELECT country_admin_id FROM t1230);
UPDATE public.users SET verification_status='pending', region_id=NULL
 WHERE id IN (SELECT pref_id FROM t1230 UNION ALL SELECT noregion_id FROM t1230);
DELETE FROM public.user_region_preferences
 WHERE user_id IN (SELECT pref_id FROM t1230 UNION ALL SELECT noregion_id FROM t1230);

INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
SELECT a.admin_id, t.admin_id, true
  FROM t1230 t,
       LATERAL (SELECT matrix_admin_id AS admin_id FROM t1230
                UNION ALL SELECT grant_admin_id FROM t1230
                UNION ALL SELECT country_admin_id FROM t1230) a;

INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
SELECT matrix_admin_id, '12300000-0000-4000-8000-00000000000a'::uuid, 'self' FROM t1230 UNION ALL
SELECT grant_admin_id,  '12300000-0000-4000-8000-00000000000a'::uuid, 'self' FROM t1230;

INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
SELECT country_admin_id, root_region, 'self' FROM t1230 WHERE root_region IS NOT NULL;

INSERT INTO public.admin_permission_grants(admin_id, permission, region_id)
SELECT grant_admin_id, 'MEMBER_MODERATE', NULL::uuid FROM t1230 UNION ALL
SELECT country_admin_id, 'MEMBER_MODERATE', NULL::uuid FROM t1230;

INSERT INTO public.user_region_preferences(user_id, region_id, source)
SELECT pref_id, '12300000-0000-4000-8000-00000000000a'::uuid, 'verified' FROM t1230;

-- A: existence and grants, unchanged by 1230.
DO $t$
BEGIN
  ASSERT to_regprocedure('public.decide_user_verification(uuid,text,text)') IS NOT NULL,
    'A: function missing';
  ASSERT NOT has_function_privilege('anon', 'public.decide_user_verification(uuid,text,text)', 'EXECUTE'),
    'A: anon cannot execute';
  ASSERT has_function_privilege('authenticated', 'public.decide_user_verification(uuid,text,text)', 'EXECUTE'),
    'A: authenticated can execute';
END $t$;

SET LOCAL ROLE authenticated;

-- B: a refusal still needs a reason.
DO $t$
DECLARE t record;
BEGIN
  SELECT * INTO t FROM t1230;
  PERFORM pg_temp.as_user(t.admin_id);
  BEGIN
    PERFORM public.decide_user_verification(t.refused_id, 'reject', NULL);
    RAISE EXCEPTION 'B: a refusal without a reason was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Rejection requires a reason' THEN
      RAISE EXCEPTION 'B: wrong refusal message: %', SQLERRM;
    END IF;
  END;
END $t$;

-- C: a refusal with a reason stores it.
DO $t$
DECLARE t record; v_status text; v_reason text;
BEGIN
  SELECT * INTO t FROM t1230;
  PERFORM pg_temp.as_user(t.admin_id);
  PERFORM public.decide_user_verification(t.refused_id, 'reject', 'id card unreadable');
  SELECT verification_status, rejection_reason INTO v_status, v_reason
    FROM public.users WHERE id = t.refused_id;
  ASSERT v_status = 'rejected', 'C: status is ' || coalesce(v_status,'null');
  ASSERT v_reason = 'id card unreadable', 'C: reason is ' || coalesce(v_reason,'null');
END $t$;

-- D: the rule. Approving that refused member with no reason raises, and nothing
--    about the row changes.
DO $t$
DECLARE t record; v_status text; v_reason text;
BEGIN
  SELECT * INTO t FROM t1230;
  PERFORM pg_temp.as_user(t.admin_id);
  BEGIN
    PERFORM public.decide_user_verification(t.refused_id, 'approve', NULL);
    RAISE EXCEPTION 'D: a reversal without a reason was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Reversing a refusal requires a reason' THEN
      RAISE EXCEPTION 'D: wrong reversal message: %', SQLERRM;
    END IF;
  END;
  SELECT verification_status, rejection_reason INTO v_status, v_reason
    FROM public.users WHERE id = t.refused_id;
  ASSERT v_status = 'rejected', 'D: the refused row moved to ' || coalesce(v_status,'null');
  ASSERT v_reason = 'id card unreadable', 'D: the refusal reason was cleared by a refused reversal';
END $t$;

-- E: the reversal with a reason, and the audit holding both halves.
DO $t$
DECLARE t record; v_status text; v_reason text; v_details jsonb; v_rows int;
BEGIN
  SELECT * INTO t FROM t1230;
  PERFORM pg_temp.as_user(t.admin_id);
  PERFORM public.decide_user_verification(t.refused_id, 'approve', 'customer resent a clear id card');
  SELECT verification_status, rejection_reason INTO v_status, v_reason
    FROM public.users WHERE id = t.refused_id;
  ASSERT v_status = 'approved', 'E: status is ' || coalesce(v_status,'null');
  ASSERT v_reason IS NULL, 'E: the customer-facing refusal reason survived the approval';

  -- identified by its own content: the reason this scenario passed, exactly once.
  -- The value is taken from the single aggregated row rather than by max(): jsonb
  -- has no btree operator class, so max(jsonb) does not exist, and "largest audit
  -- payload" is not what this case means. The count assertion below is what
  -- establishes there is exactly one row, and it runs before the value is used.
  SELECT count(*), (array_agg(details))[1] INTO v_rows, v_details
    FROM public.activity_logs
   WHERE action = 'VERIFICATION_DECIDED'
     AND resource_id = t.refused_id::text
     AND details->>'reversal_reason' = 'customer resent a clear id card';
  ASSERT v_rows = 1, 'E: ' || v_rows || ' audit rows carry this reversal reason, expected exactly 1';
  ASSERT v_details IS NOT NULL, 'E: no audit row for the reversal';
  ASSERT v_details->>'prior_status' = 'rejected', 'E: prior_status is ' || coalesce(v_details->>'prior_status','null');
  ASSERT v_details->>'prior_rejection_reason' = 'id card unreadable',
    'E: prior_rejection_reason is ' || coalesce(v_details->>'prior_rejection_reason','null');
  ASSERT v_details->>'reversal_reason' = 'customer resent a clear id card',
    'E: reversal_reason is ' || coalesce(v_details->>'reversal_reason','null');
END $t$;

-- F: an ordinary approval of a never-refused member needs no reason.
DO $t$
DECLARE t record; v_status text; v_details jsonb; v_rows int;
BEGIN
  SELECT * INTO t FROM t1230;
  PERFORM pg_temp.as_user(t.admin_id);
  PERFORM public.decide_user_verification(t.fresh_id, 'approve', NULL);
  SELECT verification_status INTO v_status FROM public.users WHERE id = t.fresh_id;
  ASSERT v_status = 'approved', 'F: status is ' || coalesce(v_status,'null');

  SELECT count(*), (array_agg(details))[1] INTO v_rows, v_details
    FROM public.activity_logs
   WHERE action = 'VERIFICATION_DECIDED'
     AND resource_id = t.fresh_id::text
     AND details->>'prior_status' = 'pending';
  ASSERT v_rows = 1, 'F: ' || v_rows || ' audit rows carry prior_status=pending, expected exactly 1';
  ASSERT v_details->>'prior_status' = 'pending', 'F: prior_status is ' || coalesce(v_details->>'prior_status','null');
  ASSERT v_details->>'reversal_reason' IS NULL, 'F: an ordinary approval recorded a reversal_reason';
END $t$;

-- G: an approved member cannot be decided again.
DO $t$
DECLARE t record;
BEGIN
  SELECT * INTO t FROM t1230;
  PERFORM pg_temp.as_user(t.admin_id);
  BEGIN
    PERFORM public.decide_user_verification(t.approved_id, 'reject', 'late change of mind');
    RAISE EXCEPTION 'G: a decided verification was decided again';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Verification already decided' THEN
      RAISE EXCEPTION 'G: wrong message: %', SQLERRM;
    END IF;
  END;
END $t$;

-- H: the widening a 361-based re-emission introduces, asserted against. A
--    zero-grant admin assigned to region A, on a member whose only region signal
--    is a preference row for region A. The default matrix says yes; 803's rule
--    says no. This is the case 803's own T4 covers, restated here so this file
--    cannot pass if the authority rule is ever swapped back.
DO $t$
DECLARE t record; v_allowed boolean := false; v_sqlstate text; v_status text;
BEGIN
  SELECT * INTO t FROM t1230;
  PERFORM pg_temp.as_user(t.matrix_admin_id);
  ASSERT public.has_permission('MEMBER_MODERATE', '12300000-0000-4000-8000-00000000000a'::uuid),
    'H: premise failed - the default matrix does not grant MEMBER_MODERATE in region A, so this section cannot tell the two rules apart';
  BEGIN
    PERFORM public.decide_user_verification(t.pref_id, 'approve', NULL);
    v_allowed := true;
  EXCEPTION WHEN OTHERS THEN
    v_sqlstate := SQLSTATE;
  END;
  ASSERT NOT v_allowed, 'H: an admin with no explicit grant approved a verification';
  ASSERT v_sqlstate = '42501', 'H: refused with SQLSTATE ' || coalesce(v_sqlstate,'null') || ', expected 42501';
  SELECT verification_status INTO v_status FROM public.users WHERE id = t.pref_id;
  ASSERT v_status = 'pending', 'H: the refused call still moved the member to ' || coalesce(v_status,'null');
END $t$;

-- I: a member with no region on the row and no preference row is country scope,
--    not unapprovable. The resolver is 803's, and a grant holder scoped at the
--    root region decides them. A preference-only lookup refuses this member to
--    everyone but the owner, which is the narrow half of the same defect.
DO $t$
DECLARE t record; v_status text; v_prefs int;
BEGIN
  SELECT * INTO t FROM t1230;
  ASSERT t.root_region IS NOT NULL, 'I: no root region in this database, so the resolver cannot be exercised';
  SELECT count(*) INTO v_prefs FROM public.user_region_preferences WHERE user_id = t.noregion_id;
  ASSERT v_prefs = 0, 'I: the fixture member has ' || v_prefs || ' region preferences, expected 0';
  PERFORM pg_temp.as_user(t.country_admin_id);
  PERFORM public.decide_user_verification(t.noregion_id, 'approve', NULL);
  SELECT verification_status INTO v_status FROM public.users WHERE id = t.noregion_id;
  ASSERT v_status = 'approved', 'I: a member with no region was not approvable, status ' || coalesce(v_status,'null');
END $t$;

ROLLBACK;
