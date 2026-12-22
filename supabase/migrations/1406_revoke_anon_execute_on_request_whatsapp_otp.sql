-- 1406: request_whatsapp_otp and whatsapp_otp_status lose their anon and authenticated
--       execute grants. service_role and postgres keep theirs.
--
-- WHAT IS GRANTED TODAY, READ FROM THE TREE. Two functions, four grants, and the same pattern in
-- both: a REVOKE from PUBLIC followed by explicit grants to anon, authenticated and service_role.
--
--   public.request_whatsapp_otp(text,text)
--     000_baseline.sql:24700-24703  grant execute to anon, authenticated, postgres, service_role
--     387_whatsapp_otp_challenge_and_reset.sql:79-83  revoke from PUBLIC, then the same four
--     388:330, 403:563, 414:25 and 473:45  replace the body with CREATE OR REPLACE, which does
--       not touch an ACL; 473:29 says so: "Grants unchanged (anon, authenticated, service_role)"
--
--   public.whatsapp_otp_status(text,text,uuid)
--     386_whatsapp_otp_cutover.sql:100-103  the two-argument original, granted the same way
--     387_whatsapp_otp_challenge_and_reset.sql:86  DROP FUNCTION IF EXISTS ...(text, text) -
--       so the two-argument overload is gone and exactly one signature remains
--     387:141-144  revoke from PUBLIC, grant execute to anon, authenticated, service_role
--
-- A sweep of supabase/migrations for a REVOKE naming either function finds only those FROM PUBLIC
-- lines (plus their copies in 000_baseline); there is no blanket "ON ALL FUNCTIONS IN SCHEMA"
-- statement anywhere in the chain that could have swept either grant up. So both functions are
-- anon-executable on master today, and both are SECURITY DEFINER.
--
-- WHAT AN ANON CALLER CAN ACTUALLY DO, stated precisely, because the first draft of this header
-- got it wrong and the file has to be usable by whoever reads it next.
--
-- request_whatsapp_otp sends nothing. Its body normalises the phone, checks the platform's
-- WhatsApp number is configured, applies the per-number (3/hour, 10/day) and global (1000/24h)
-- caps, expires that phone's open unverified rows, inserts one row with a fresh six-digit code and
-- a challenge, and RETURNS the code to the caller (473:45-149). The message runs the other way: the
-- sheet shows the user that code and the user sends it from their own WhatsApp to the platform
-- number, and the webhook marks the row verified
-- (supabase/functions/whatsapp-password-reset/index.ts:1-13). So this is not an outbound-message
-- cannon, and a code handed to an anon caller is useless on its own: it is only accepted from the
-- phone it was minted for, which the caller does not control.
--
-- What the grant does buy an anon caller is the budget. Anyone holding the app's public anon key
-- can mint rows for arbitrary phone numbers, and the caps are per number, not per caller: the only
-- per-caller control is 414's ten-per-hour IP bucket, which an attacker with a handful of
-- addresses walks around. The global cap is 1000 codes per rolling 24 hours with the last 300
-- reserved for signed-in purposes (473:98-107), so a sustained anon caller drives the platform
-- into that reserve and refuses 'register' and 'password_reset' to everyone else - the two
-- purposes a signed-out user needs. That is a denial of the signup and reset paths, reachable with
-- a public key.
--
-- whatsapp_otp_status is the quieter half: it takes a phone and a challenge and answers 'none',
-- 'pending', 'verified' or 'expired' (387:88-139). It never returns a code, and it only answers
-- about a challenge the caller already holds, so it is not a lookup of other people's state - but
-- a challenge is what request_whatsapp_otp hands out, and the pair together let an anon caller
-- mint a challenge and then poll it. Neither has a client after #1989.
--
-- WHY IT IS SAFE TO REMOVE. The only caller of either function in the app was
-- whatsapp_otp_sheet.dart (request at :117-118, status at :262-263), and #1989 deleted that file.
-- Nothing else in lib/, test/ or integration_test/ names either RPC except that file's own widget
-- tests, which went with it.
--
-- THE ORDERING CONSTRAINT, SATISFIED - kept here as history rather than as a live warning, because
-- a constraint that reads as live when it is not is how a later reader waits for nothing. This file
-- was written against master 8829d61, when the sheet was still shipped and called both functions
-- from a signed-out session, that is, as anon; applying the revoke first would have broken the
-- signup and password-reset OTP sheets in the app, so the file was held behind #1989.
--
-- #1989 landed on 19 December 2026, on master 0335197fe47aed4421c2ed3967575d2dba7d51ad, and deleted
-- whatsapp_otp_sheet.dart together with its two goldens; `git ls-tree -r origin/master | grep
-- whatsapp_otp_sheet` returns nothing. Nothing is left to wait for, and this file merges on its own.
--
-- RE-READ AT THE NEW BASE, not carried over from the old one: no file under supabase/migrations or
-- supabase/tests changed between 8829d61 and 0335197f - the 67 files in that diff are tool/, ci.yml,
-- the ARB register and the goldens - so the grant picture above is identical at both bases, and
-- nothing that landed tonight adds a grant to either function.
--
-- WHAT THIS FILE DOES NOT DO. It does not touch either body (no CREATE OR REPLACE, so no body pin:
-- a body this file does not change is not a body this file can assert). It does not revoke
-- postgres, which 387:82 grants on request_whatsapp_otp and which owns these functions on every
-- target this chain builds. It does not touch consume_whatsapp_reset_challenge or
-- verify_whatsapp_otp, which already carry service_role only (387:196-198 and 388:270-272;
-- 388:217).
--
-- REVERSAL. There is no rollback file with this migration, by instruction: the reversal is the same
-- four statements with GRANT in place of REVOKE. Rolling it back reopens the budget lever and the
-- polling oracle above; roll back only with that named.

DO $otp_grant_pre$
DECLARE
  v_fn text;
  v_owner text;
begin
  FOREACH v_fn IN ARRAY ARRAY[
    'public.request_whatsapp_otp(text,text)',
    'public.whatsapp_otp_status(text,text,uuid)'
  ]
  LOOP
    IF to_regprocedure(v_fn) IS NULL THEN
      RAISE EXCEPTION '1406 pre: % is not present, so there is no grant to revoke', v_fn;
    END IF;

    -- A revoke is only as real as the applier's authority over the function. Where the function
    -- is owned by someone else and the applier is not a superuser, REVOKE is a silent no-op that
    -- leaves the grant in place, and the postcheck below would then be asserting a change nobody
    -- performed. 1150's header is the long version of this lesson; this is the short one.
    SELECT pg_get_userbyid(p.proowner) INTO v_owner
      FROM pg_proc p
     WHERE p.oid = v_fn::regprocedure;
    IF v_owner <> current_user
       AND NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = current_user AND rolsuper) THEN
      RAISE EXCEPTION '1406 pre: % is owned by % and the applier is %; a revoke here would be a silent no-op, so this file refuses instead of pretending',
        v_fn, v_owner, current_user;
    END IF;
  END LOOP;

  -- The pre-state, so the postcheck proves a delta this file made rather than a state it found.
  PERFORM set_config('delwaqty.otp_1406_rwo_anon_before',
    has_function_privilege('anon', 'public.request_whatsapp_otp(text,text)', 'EXECUTE')::text, true);
  PERFORM set_config('delwaqty.otp_1406_rwo_authenticated_before',
    has_function_privilege('authenticated', 'public.request_whatsapp_otp(text,text)', 'EXECUTE')::text, true);
  PERFORM set_config('delwaqty.otp_1406_rwo_service_role_before',
    has_function_privilege('service_role', 'public.request_whatsapp_otp(text,text)', 'EXECUTE')::text, true);
  PERFORM set_config('delwaqty.otp_1406_rwo_postgres_before',
    has_function_privilege('postgres', 'public.request_whatsapp_otp(text,text)', 'EXECUTE')::text, true);
  PERFORM set_config('delwaqty.otp_1406_status_anon_before',
    has_function_privilege('anon', 'public.whatsapp_otp_status(text,text,uuid)', 'EXECUTE')::text, true);
  PERFORM set_config('delwaqty.otp_1406_status_authenticated_before',
    has_function_privilege('authenticated', 'public.whatsapp_otp_status(text,text,uuid)', 'EXECUTE')::text, true);
  PERFORM set_config('delwaqty.otp_1406_status_service_role_before',
    has_function_privilege('service_role', 'public.whatsapp_otp_status(text,text,uuid)', 'EXECUTE')::text, true);
  PERFORM set_config('delwaqty.otp_1406_status_postgres_before',
    has_function_privilege('postgres', 'public.whatsapp_otp_status(text,text,uuid)', 'EXECUTE')::text, true);
end
$otp_grant_pre$;

REVOKE EXECUTE ON FUNCTION public.request_whatsapp_otp(p_phone text, p_purpose text) FROM anon;
REVOKE EXECUTE ON FUNCTION public.request_whatsapp_otp(p_phone text, p_purpose text) FROM authenticated;
REVOKE EXECUTE ON FUNCTION public.whatsapp_otp_status(p_phone text, p_purpose text, p_challenge uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public.whatsapp_otp_status(p_phone text, p_purpose text, p_challenge uuid) FROM authenticated;

DO $otp_grant_post$
DECLARE
  v_rwo_anon boolean;
  v_rwo_authenticated boolean;
  v_rwo_service_role boolean;
  v_rwo_postgres boolean;
  v_status_anon boolean;
  v_status_authenticated boolean;
  v_status_service_role boolean;
  v_status_postgres boolean;
  v_def text;
begin
  IF current_setting('delwaqty.otp_1406_rwo_anon_before', true) IS NULL
     OR current_setting('delwaqty.otp_1406_status_anon_before', true) IS NULL THEN
    RAISE EXCEPTION '1406 postcheck: the pre-state this file recorded is not visible in this transaction, so it is not running inside one and the postcheck cannot prove anything. Apply it in a single transaction.';
  END IF;

  v_rwo_anon := has_function_privilege('anon', 'public.request_whatsapp_otp(text,text)', 'EXECUTE');
  v_rwo_authenticated := has_function_privilege('authenticated', 'public.request_whatsapp_otp(text,text)', 'EXECUTE');
  v_rwo_service_role := has_function_privilege('service_role', 'public.request_whatsapp_otp(text,text)', 'EXECUTE');
  v_rwo_postgres := has_function_privilege('postgres', 'public.request_whatsapp_otp(text,text)', 'EXECUTE');
  v_status_anon := has_function_privilege('anon', 'public.whatsapp_otp_status(text,text,uuid)', 'EXECUTE');
  v_status_authenticated := has_function_privilege('authenticated', 'public.whatsapp_otp_status(text,text,uuid)', 'EXECUTE');
  v_status_service_role := has_function_privilege('service_role', 'public.whatsapp_otp_status(text,text,uuid)', 'EXECUTE');
  v_status_postgres := has_function_privilege('postgres', 'public.whatsapp_otp_status(text,text,uuid)', 'EXECUTE');

  -- What this file performed. has_function_privilege resolves inheritance, so a false here also
  -- proves PUBLIC does not hand the privilege back to either role.
  IF v_rwo_anon THEN
    RAISE EXCEPTION '1406 postcheck: anon still holds execute on request_whatsapp_otp after the revoke';
  END IF;
  IF v_rwo_authenticated THEN
    RAISE EXCEPTION '1406 postcheck: authenticated still holds execute on request_whatsapp_otp after the revoke';
  END IF;
  IF v_status_anon THEN
    RAISE EXCEPTION '1406 postcheck: anon still holds execute on whatsapp_otp_status after the revoke';
  END IF;
  IF v_status_authenticated THEN
    RAISE EXCEPTION '1406 postcheck: authenticated still holds execute on whatsapp_otp_status after the revoke';
  END IF;

  -- What this file deliberately keeps, checked against the pre-state rather than assumed: a
  -- target where service_role never held a grant is a target this file did not make worse, and a
  -- target where it held one is one where it must still hold it.
  IF current_setting('delwaqty.otp_1406_rwo_service_role_before') = 'true' AND NOT v_rwo_service_role THEN
    RAISE EXCEPTION '1406 postcheck: service_role held execute on request_whatsapp_otp before this file and does not hold it after; the revoke went too wide';
  END IF;
  IF current_setting('delwaqty.otp_1406_rwo_postgres_before') = 'true' AND NOT v_rwo_postgres THEN
    RAISE EXCEPTION '1406 postcheck: postgres held execute on request_whatsapp_otp before this file and does not hold it after; the revoke went too wide';
  END IF;
  IF current_setting('delwaqty.otp_1406_status_service_role_before') = 'true' AND NOT v_status_service_role THEN
    RAISE EXCEPTION '1406 postcheck: service_role held execute on whatsapp_otp_status before this file and does not hold it after; the revoke went too wide';
  END IF;
  IF current_setting('delwaqty.otp_1406_status_postgres_before') = 'true' AND NOT v_status_postgres THEN
    RAISE EXCEPTION '1406 postcheck: postgres held execute on whatsapp_otp_status before this file and does not hold it after; the revoke went too wide';
  END IF;

  -- Recorded, not asserted: the bodies this file does not touch, so the next reader can see which
  -- bodies the revoke landed on without a pin this file cannot measure before it runs.
  v_def := pg_get_functiondef('public.request_whatsapp_otp(text,text)'::regprocedure);
  RAISE NOTICE '1406: request_whatsapp_otp(text,text) execute is now anon=%, authenticated=%, service_role=%, postgres=%. Body untouched: md5 % / % bytes.',
    v_rwo_anon, v_rwo_authenticated, v_rwo_service_role, v_rwo_postgres, md5(v_def), length(v_def);
  v_def := pg_get_functiondef('public.whatsapp_otp_status(text,text,uuid)'::regprocedure);
  RAISE NOTICE '1406: whatsapp_otp_status(text,text,uuid) execute is now anon=%, authenticated=%, service_role=%, postgres=%. Body untouched: md5 % / % bytes.',
    v_status_anon, v_status_authenticated, v_status_service_role, v_status_postgres, md5(v_def), length(v_def);
end
$otp_grant_post$;
