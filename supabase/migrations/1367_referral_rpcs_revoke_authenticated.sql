-- 1367: referrals are hidden, so the referral RPCs stop being executable by a
-- signed-in user.
--
-- THE INSTRUCTION, AND THE HALF THAT WAS LEFT OPEN
-- Owner, 2026-12-09 16:18: referrals are not to be switched on - there is no
-- liquidity to pay anyone yet - so hide them at signup and everywhere else
-- until he needs them. The screen half was cut as #1721 and landed as #1889
-- (2026-12-12): the invite field came out of register_page, _InviteCodeCard
-- out of profile_page, referral_api.dart deleted, keys deleted rather than
-- flag-gated. That leaves the API half, and
-- it is the half that decides whether the feature is hidden or closed:
-- 941_invite_code_referral.sql grants EXECUTE to authenticated on four
-- functions (:144, :296, :332, :357), so with the card deleted the feature
-- would be invisible in the app and still callable by any signed-in user
-- holding the anon key and their own JWT. A screen that is gone is not a door
-- that is shut.
--
-- WHAT THIS FILE DOES
-- Four REVOKEs from PUBLIC, anon and authenticated, on the four RPCs that
-- reach the referral feature:
--   public.register_referral(text)          the invitee's signup call
--   public.referral_status()                the card's read
--   public.get_or_create_referral_code()    mints the inviter's code
--   public.referral_free_delivery_enabled() the kill-switch read
-- Nothing else changes: no function body is touched, no table privilege moves,
-- and the referral tables stay readable by authenticated so that a re-enable
-- is a grant and not a rebuild.
--
-- WHY ALL FOUR, INCLUDING TWO THE INSTRUCTION DID NOT NAME BY NAME
-- The instruction was "hidden everywhere", and hidden has to mean not
-- callable, not merely not rendered. get_or_create_referral_code() creates
-- state - a code that can be shared - which is a real capability; the fourth
-- is a read, and a read alone would not have been worth a revoke. Nothing in
-- the tree calls either one: rg over lib/, supabase/functions/ and
-- supabase/migrations/ for both names returns only 941, its rollback, its
-- test and this file. A SQL caller running as the function owner is unaffected
-- by a revoke from authenticated, and the only chain that reaches one -
-- create_order -> referral_weekly_free_available -> referral_free_delivery_enabled
-- - is SECURITY DEFINER at every step (941:200, :338), so it runs as postgres
-- and keeps working. If something later needs one of these, it is re-granted
-- deliberately, in a migration that says why.
--
-- CALLERS IN THE TREE, which is the question any grant removal has to answer.
-- At the first cut the client still called two of the RPCs
-- (referral_api.dart rpc referral_status / register_referral, the register
-- page's invite field, the profile card), and both call sites swallowed
-- their errors, so the revoke could not break signup. RE-CUT INVENTORY at
-- master 78b319ee (2026-12-14): the UI half has since landed - #1889
-- (merged 2026-12-12, superseding #1721) removed the referral UI and API
-- completely. referral_api.dart no longer exists, register_page.dart and
-- profile_page.dart carry no referral or invite strings, and code search
-- over lib/ and supabase/functions/ returns zero calls to any of the four
-- RPCs. The revoke now breaks no client call because there is none left to
-- break; it closes the direct-RPC door the screen removal left open.
--   supabase/tests/941_invite_code_referral_test.sql called register_referral
--   and referral_status as authenticated at seventeen sites, and
--   get_or_create_referral_code at three more. That file is updated in this
--   change to reach them through wrappers owned by the test role, because the
--   client role no longer reaches them. Its subject was always what the RPCs
--   do; this change's own test carries the privilege claim. (The re-cut
--   merges that update onto master's 941 test, which gained a
--   latitude/longitude fixture hunk for 1374 after the first cut.)
-- No other SQL in the tree calls any of the four: code search over the
-- whole repo returns 941, its rollback, its test, ADR-172, and this file.
--
-- ORDERING. This lands with or after the UI removal, not before it: before
-- it, the signup form would still ask for an invite code and silently do
-- nothing with it. That condition is met - #1889 merged 2026-12-12.
--
-- PRODUCTION. 941 has never applied there - SELECT on
-- platform_settings.referral_free_delivery_enabled answers 42703 and
-- referral_waiver_arm answers 42P01 on the production project - so on that
-- target all four functions are absent and this file prints a NOTICE and does
-- nothing. It is written to be a no-op there rather than a failure.
--
-- NUMBER: 1367, re-cut on master 78b319ee (2026-12-14, Lane B G-batch;
-- predecessor #1837 head 312534c4). Verified at re-cut: master carries no
-- 1367 (its top migration is 1379), so the number does not collide. It sits
-- below the production high-water, so merging does not apply it -
-- application, and any renumbering the keeper wants, stays with the DB
-- keeper channel. No DEPENDENCIES entry is declared for 941 on purpose:
-- this file is written to no-op on a target where 941 never applied
-- (production), and a `requires 941` edge would turn that no-op into an
-- applier refusal on exactly that target.
--
-- No top-level BEGIN/COMMIT: the applier wraps each file in one transaction.

SET LOCAL lock_timeout = '10s';

DO $do$
DECLARE
  v_sigs text[] := ARRAY[
    'public.register_referral(text)',
    'public.referral_status()',
    'public.get_or_create_referral_code()',
    'public.referral_free_delivery_enabled()'
  ];
  v_svc_before boolean[] := ARRAY[]::boolean[];
  v_svc_after  boolean;
  v_sig        text;
  v_i          int := 0;
  v_acl        text;
  v_present    int := 0;
BEGIN
  FOREACH v_sig IN ARRAY v_sigs LOOP
    IF to_regprocedure(v_sig) IS NOT NULL THEN
      v_present := v_present + 1;
    END IF;
  END LOOP;

  IF v_present = 0 THEN
    RAISE NOTICE '1367: none of the four referral RPCs exists on this target (941 has not applied here); nothing to revoke';
    RETURN;
  END IF;

  -- Pre-image, printed so the run book carries a before and an after rather
  -- than only an after. service_role is captured because this file must not
  -- take it away: the instruction is that referrals keep working for the role
  -- that is allowed to call them.
  FOREACH v_sig IN ARRAY v_sigs LOOP
    v_svc_before := v_svc_before || has_function_privilege('service_role', v_sig, 'EXECUTE');
  END LOOP;

  FOREACH v_sig IN ARRAY v_sigs LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      RAISE NOTICE '1367 pre-image: % absent, skipped', v_sig;
    ELSE
      SELECT coalesce(array_to_string(proacl, ' | '), 'NULL') INTO v_acl
        FROM pg_proc WHERE oid = v_sig::regprocedure;
      RAISE NOTICE '1367 pre-image %: authenticated=% anon=% service_role=% acl=%',
        v_sig,
        has_function_privilege('authenticated', v_sig, 'EXECUTE'),
        has_function_privilege('anon', v_sig, 'EXECUTE'),
        has_function_privilege('service_role', v_sig, 'EXECUTE'),
        v_acl;
    END IF;
  END LOOP;

  IF to_regprocedure('public.register_referral(text)') IS NOT NULL THEN
    REVOKE ALL ON FUNCTION public.register_referral(text) FROM PUBLIC, anon, authenticated;
  END IF;
  IF to_regprocedure('public.referral_status()') IS NOT NULL THEN
    REVOKE ALL ON FUNCTION public.referral_status() FROM PUBLIC, anon, authenticated;
  END IF;
  IF to_regprocedure('public.get_or_create_referral_code()') IS NOT NULL THEN
    REVOKE ALL ON FUNCTION public.get_or_create_referral_code() FROM PUBLIC, anon, authenticated;
  END IF;
  IF to_regprocedure('public.referral_free_delivery_enabled()') IS NOT NULL THEN
    REVOKE ALL ON FUNCTION public.referral_free_delivery_enabled() FROM PUBLIC, anon, authenticated;
  END IF;

  -- Postcheck, both halves. The negative is the point of the file; the
  -- positives are what a revoke that was too wide would break.
  FOREACH v_sig IN ARRAY v_sigs LOOP
    v_i := v_i + 1;
    IF to_regprocedure(v_sig) IS NULL THEN
      CONTINUE;
    END IF;
    IF has_function_privilege('authenticated', v_sig, 'EXECUTE') THEN
      RAISE EXCEPTION '1367: authenticated can still execute %', v_sig;
    END IF;
    IF has_function_privilege('anon', v_sig, 'EXECUTE') THEN
      RAISE EXCEPTION '1367: anon can still execute %', v_sig;
    END IF;
    -- The function still exists and is still SECURITY DEFINER: this file only
    -- moves a privilege, and a revoke that dropped or rewrote a body would be a
    -- different change wearing the same number.
    IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_sig::regprocedure) THEN
      RAISE EXCEPTION '1367: % is no longer SECURITY DEFINER - this file only revokes a privilege', v_sig;
    END IF;
    -- service_role is measured against its own pre-image rather than asserted
    -- true, because a revoke from PUBLIC is exactly how a role can lose a
    -- privilege it never held directly.
    v_svc_after := has_function_privilege('service_role', v_sig, 'EXECUTE');
    IF v_svc_after IS DISTINCT FROM v_svc_before[v_i] THEN
      RAISE EXCEPTION '1367: service_role lost EXECUTE on % - the revoke was too wide', v_sig;
    END IF;
    SELECT coalesce(array_to_string(proacl, ' | '), 'NULL') INTO v_acl
      FROM pg_proc WHERE oid = v_sig::regprocedure;
    RAISE NOTICE '1367 post-image %: acl=%', v_sig, v_acl;
  END LOOP;

  RAISE NOTICE '1367 postcheck: all % present referral RPC(s) revoked from authenticated and anon; service_role unchanged on every one; referral tables untouched', v_present;
END
$do$;
