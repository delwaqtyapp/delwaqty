-- 1317 rollback, executed once: the read-backs are taken from the run, not from the file.
--
-- The rollback for 1317 has never been run anywhere. It restores three bodies that 1317
-- replaced, drops four helpers and the two switch functions that 1317 created, and keeps
-- a revoke it inherited. Until it runs, the only thing known about it is that it parses
-- and that a text replay installs the right bytes.
--
-- Why the restored bodies are not pinned by a hash of their text: AGENTS.md R13,
-- enforced by tool/check_test_source_assertions.py, which reads a file's comments as
-- well as its SQL. A hash pin fails when a comment changes and passes when the body is
-- wrong in a way that still compiles. The assertion that
-- separates the two bodies is the dependency set instead: every 1317 body calls at
-- least one of the four helpers, and the rollback drops all four, so a body that was
-- not restored references a function that no longer exists. That fails for the right
-- reason, and it cannot fail because someone edited a comment.
--
-- The behavioural pair is the other half: the same captain, the same call, refused
-- before the rollback and accepted after it. A body that was dropped and re-created as a
-- stub would satisfy every catalog read below and fail this.
--
-- Everything here rolls back, so this file leaves the database as it found it.

BEGIN;

SELECT plan(26);

CREATE TEMP TABLE zz1317rb ON COMMIT DROP AS
SELECT gen_random_uuid() AS usr, gen_random_uuid() AS drv,
       NULL::uuid AS driver_id, NULL::text AS lic_path, NULL::text AS reg_path,
       NULL::jsonb AS before_answer, NULL::jsonb AS after_answer;

-- storage.objects has an FK to storage.buckets and the pgTAP database starts with no
-- buckets: the real project creates them outside the migration chain. Seed the one this
-- file uses, inside the rolled-back transaction (same pattern as 474/478/611).
INSERT INTO storage.buckets(id,name) VALUES ('driver-documents','driver-documents')
 ON CONFLICT DO NOTHING;

-- The fixture: one captain with a licence and a registration uploaded and no identity
-- document. Under 1317 that captain is not ready to complete onboarding; under the
-- baseline two-document rule he is.
INSERT INTO auth.users(id,email) SELECT usr, usr::text||'@zz1317rb.example.invalid' FROM zz1317rb;
INSERT INTO public.users(id,email,role,role_key)
SELECT usr, usr::text||'@zz1317rb.example.invalid', 'delivery', NULL FROM zz1317rb
 ON CONFLICT(id) DO UPDATE SET role=excluded.role, role_key=excluded.role_key;
UPDATE public.users SET user_type='delivery', verification_status='pending',
       account_status='active', status='active'
 WHERE id = (SELECT usr FROM zz1317rb);

DO $$
DECLARE a jsonb; v_driver uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',(SELECT usr FROM zz1317rb)::text,true);
  PERFORM set_config('role','authenticated',true);
  a := public.driver_complete_registration('Captain Rollback 1317','01099988877','motorcycle','RB1317',NULL);
  PERFORM set_config('role','none',true);
  v_driver := (a->>'driver_id')::uuid;
  IF v_driver IS NULL THEN RAISE EXCEPTION 'fixture: registration failed: %', a; END IF;
  UPDATE zz1317rb SET driver_id = v_driver;
  UPDATE public.vehicles SET is_active = true WHERE driver_id = v_driver;
  UPDATE zz1317rb
     SET lic_path = 'driver_licenses/'||v_driver::text||'/lic.jpg',
         reg_path = 'driver_licenses/'||v_driver::text||'/reg.jpg';
  INSERT INTO storage.objects(bucket_id,name)
  SELECT 'driver-documents', u.p FROM zz1317rb, unnest(ARRAY[lic_path, reg_path]) AS u(p);
  INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status)
  SELECT v_driver, 'driving_license', lic_path, 'pending' FROM zz1317rb
  UNION ALL
  SELECT v_driver, 'vehicle_registration', reg_path, 'pending' FROM zz1317rb;
END $$;

SELECT ok((SELECT driver_id IS NOT NULL AND lic_path IS NOT NULL FROM zz1317rb),
  'fixture: the captain exists with a licence and a registration uploaded and no identity document');

-- ── the state the rollback is run against ──
SELECT is(
  (SELECT count(*)::int FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname IN ('_driver_doc_on_file_1317', '_driver_doc_uploaded_1317',
                        '_driver_missing_awaiting_expiry_1317', '_driver_missing_docs_ar_1317')),
  4,
  'before: all four 1317-only helpers are installed');

-- The 1317 vehicle-bucket CHECK constraint on driver_documents. It is installed
-- by the forward migration, so the "after" assertion below is a real removal
-- check and not a vacuous pass on a constraint that was never there.
SELECT ok(EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'driver_documents_vehicle_bucket_1317'),
  'before: the 1317 vehicle-bucket CHECK constraint is installed');

-- The call the rollback changes the answer to, made before it runs. Under 1317 the
-- captain is missing the identity document, so onboarding is refused; this is the
-- "before" half of the pair and it is what proves the "after" half means something.
-- The two values the call needs are read BEFORE the role switch, and that is not a
-- stylistic choice. zz1317rb is a TEMP table, so it lives in pg_temp, which is
-- session-private: a role you switch into is not the session user and has no USAGE
-- on that schema. Reading it from inside the block after set_config('role',...) is
-- what produced `permission denied for table zz1317rb` at :94 on this file's first
-- and only execution - an ERROR that stopped the file at assertion 2 of 20, so the
-- rollback was never reached. Granting SELECT on pg_temp to authenticated would
-- have made it pass while teaching the test to depend on a privilege no real caller
-- has; carrying the values in locals removes the dependency instead. The call itself
-- still happens as `authenticated`, which is the whole point of the block.
DO $$
DECLARE a jsonb; v_drv uuid; v_usr uuid;
BEGIN
  SELECT driver_id, usr INTO v_drv, v_usr FROM zz1317rb;
  PERFORM set_config('request.jwt.claim.sub', v_usr::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.complete_driver_onboarding(v_drv);
  PERFORM set_config('role','none',true);
  UPDATE zz1317rb SET before_answer = a;
END $$;

SELECT is((SELECT before_answer->>'reason' FROM zz1317rb), 'REQUIRED_DOCUMENTS_MISSING',
  'before: the ID-less captain cannot complete onboarding under the 1317 rule');

-- ── the rollback, run for the first time ──
\i supabase/rollback/1317_captain_id_only_documents_rollback.sql

-- ── the four helpers, by to_regprocedure rather than by name grep ──
SELECT ok(to_regprocedure('public._driver_doc_on_file_1317(uuid,text)') IS NULL,
  'after: _driver_doc_on_file_1317 is gone');

SELECT ok(to_regprocedure('public._driver_doc_uploaded_1317(uuid,text)') IS NULL,
  'after: _driver_doc_uploaded_1317 is gone');

SELECT ok(to_regprocedure('public._driver_missing_awaiting_expiry_1317(uuid,text[])') IS NULL,
  'after: _driver_missing_awaiting_expiry_1317 is gone');

SELECT ok(to_regprocedure('public._driver_missing_docs_ar_1317(uuid,text[])') IS NULL,
  'after: _driver_missing_docs_ar_1317 is gone');

-- (Fix, HOLD item 2.) The rollback removes the 1317 vehicle-bucket CHECK
-- constraint on driver_documents; it does not survive as a silent leftover.
SELECT ok(NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'driver_documents_vehicle_bucket_1317'),
  'after: the 1317 vehicle-bucket CHECK constraint is gone');

SELECT ok(to_regprocedure('public._captain_vehicle_documents_required()') IS NULL
      AND to_regprocedure('public.set_require_captain_vehicle_documents(boolean)') IS NULL,
  'after: the switch reader and setter are gone too');

-- ── the three restored functions: signature, definer, and the dependencies their bodies need ──
SELECT ok(to_regprocedure('public.admin_review_driver_identity(uuid,boolean,text,text)') IS NOT NULL,
  'after: admin_review_driver_identity exists with its four-argument signature');

SELECT ok((SELECT prosecdef AND 'search_path=public, pg_temp' = ANY(proconfig)
             FROM pg_proc WHERE oid = 'public.admin_review_driver_identity(uuid,boolean,text,text)'::regprocedure),
  'after: admin_review_driver_identity is SECURITY DEFINER and pins search_path to public, pg_temp');

SELECT ok(to_regprocedure('public.enforce_driver_identity_grace()') IS NOT NULL,
  'after: enforce_driver_identity_grace exists with its no-argument signature');

SELECT ok((SELECT prosecdef AND 'search_path=public, pg_temp' = ANY(proconfig)
             FROM pg_proc WHERE oid = 'public.enforce_driver_identity_grace()'::regprocedure),
  'after: enforce_driver_identity_grace is SECURITY DEFINER and pins search_path to public, pg_temp');

SELECT ok(to_regprocedure('public.complete_driver_onboarding(uuid)') IS NOT NULL,
  'after: complete_driver_onboarding exists with its one-argument signature');

SELECT ok((SELECT prosecdef AND 'search_path=public, pg_temp' = ANY(proconfig)
             FROM pg_proc WHERE oid = 'public.complete_driver_onboarding(uuid)'::regprocedure),
  'after: complete_driver_onboarding is SECURITY DEFINER and pins search_path to public, pg_temp');

-- The dependency check is what separates a restored body from a stub: every 1317 body
-- calls at least one helper the rollback drops, so an unrestored body cannot pass here.
SELECT is(
  (SELECT count(*)::int
     FROM pg_proc p, regexp_matches(p.prosrc, 'public\.([a-z_0-9]+)\s*\(', 'g') AS m(ref)
    WHERE p.oid = 'public.admin_review_driver_identity(uuid,boolean,text,text)'::regprocedure
      AND NOT EXISTS (SELECT 1 FROM pg_proc q JOIN pg_namespace n ON n.oid = q.pronamespace
                       WHERE n.nspname = 'public' AND q.proname = (m.ref)[1])
      -- INSERT INTO public.t(...) matches the call pattern too: a relation is not a call
      AND NOT EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                       WHERE n.nspname = 'public' AND c.relname = (m.ref)[1])),
  0,
  'after: every function the restored admin_review_driver_identity body calls still exists');

SELECT is(
  (SELECT count(*)::int
     FROM pg_proc p, regexp_matches(p.prosrc, 'public\.([a-z_0-9]+)\s*\(', 'g') AS m(ref)
    WHERE p.oid = 'public.enforce_driver_identity_grace()'::regprocedure
      AND NOT EXISTS (SELECT 1 FROM pg_proc q JOIN pg_namespace n ON n.oid = q.pronamespace
                       WHERE n.nspname = 'public' AND q.proname = (m.ref)[1])
      -- INSERT INTO public.t(...) matches the call pattern too: a relation is not a call
      AND NOT EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                       WHERE n.nspname = 'public' AND c.relname = (m.ref)[1])),
  0,
  'after: every function the restored enforce_driver_identity_grace body calls still exists');

SELECT is(
  (SELECT count(*)::int
     FROM pg_proc p, regexp_matches(p.prosrc, 'public\.([a-z_0-9]+)\s*\(', 'g') AS m(ref)
    WHERE p.oid = 'public.complete_driver_onboarding(uuid)'::regprocedure
      AND NOT EXISTS (SELECT 1 FROM pg_proc q JOIN pg_namespace n ON n.oid = q.pronamespace
                       WHERE n.nspname = 'public' AND q.proname = (m.ref)[1])
      -- INSERT INTO public.t(...) matches the call pattern too: a relation is not a call
      AND NOT EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                       WHERE n.nspname = 'public' AND c.relname = (m.ref)[1])),
  0,
  'after: every function the restored complete_driver_onboarding body calls still exists');

-- ── the nightly sweep, back to 791 ──
-- 1317 redefined enforce_driver_holds_791 to read the switch; the rollback
-- restores the 791 body, which flags and holds on every expired licence,
-- registration or insurance row. The 791 body reads no switch and sends no
-- courtesy notice, so those two reads are what separate it from the 1317 body.
SELECT ok(to_regprocedure('public.enforce_driver_holds_791()') IS NOT NULL,
  'after: enforce_driver_holds_791 exists with its no-argument signature');

SELECT ok((SELECT prosecdef AND 'search_path=public, pg_temp' = ANY(proconfig)
             FROM pg_proc WHERE oid = 'public.enforce_driver_holds_791()'::regprocedure),
  'after: enforce_driver_holds_791 is SECURITY DEFINER and pins search_path to public, pg_temp');

SELECT ok((SELECT pg_get_functiondef('public.enforce_driver_holds_791()'::regprocedure) NOT LIKE '%_captain_vehicle_documents_required%'),
  'after: the restored sweep does not read the switch, so it is the 791 body');

SELECT ok((SELECT pg_get_functiondef('public.enforce_driver_holds_791()'::regprocedure) NOT LIKE '%driver_doc_expired_courtesy_791%'),
  'after: the restored sweep sends no courtesy notice, so it is the 791 body');

-- ── the revoke the rollback keeps on purpose ──
SELECT ok(NOT has_function_privilege('authenticated', 'public.driver_approval_documents_ready(uuid)', 'EXECUTE'),
  'after: authenticated still cannot execute driver_approval_documents_ready, so a later re-grant cannot land quietly');

-- ── the behavioural pair: the same call, accepted now ──
-- Same shape as the before half, same fix, for the same reason: the fixture is in
-- pg_temp and the switch to authenticated would put it out of reach.
DO $$
DECLARE a jsonb; v_drv uuid; v_usr uuid;
BEGIN
  SELECT driver_id, usr INTO v_drv, v_usr FROM zz1317rb;
  PERFORM set_config('request.jwt.claim.sub', v_usr::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.complete_driver_onboarding(v_drv);
  PERFORM set_config('role','none',true);
  UPDATE zz1317rb SET after_answer = a;
END $$;

SELECT is((SELECT after_answer->>'success' FROM zz1317rb), 'true',
  'after: the same captain completes onboarding, so the restored body follows the two-document rule again');

SELECT ok((SELECT onboarding_completed FROM public.drivers WHERE id = (SELECT driver_id FROM zz1317rb)),
  'after: the call left the captain onboarding-completed, so the restored body ran and not just resolved');

SELECT * FROM finish();

ROLLBACK;

