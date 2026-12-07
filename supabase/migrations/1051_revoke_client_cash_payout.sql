-- 1051: close the client-reachable, uncapped cash-payout pair.
--
-- MONEY. merchant_request_cash_payout(numeric,text,uuid) and
-- owner_review_merchant_cash_payout(uuid,boolean,text) are 749's cash-balance
-- payout path: a merchant asks for cash against merchant_cash_balances and the
-- owner approves. 749:4486-4487 and 749:4531-4532 revoke PUBLIC and anon and
-- then GRANT EXECUTE to authenticated on both, so any signed-in merchant can call
-- the request RPC from the client SDK with no screen in the app at all.
--
-- What that request is bounded by today: amount > 0, the merchant_cash_balances
-- balance, and one pending request per merchant. Nothing caps the amount and
-- nothing counts a day. The owner-only approval does not bound the request - it
-- decides what to do with whatever arrives. The merchant payout the app actually
-- calls is the other pair (merchant_request_payout / admin_review_payout), and
-- its caps are 1023's, not this file's.
--
-- So this file takes the client's reach away until a screen exists for the path:
-- PUBLIC, anon and authenticated lose EXECUTE, service_role keeps it. No body
-- changes and nothing is dropped, so the functions keep their definitions, their
-- guards and their tests, and the path still works from a server role. When a
-- screen is built it comes back with the caps: 5,000 per request and 10,000 per
-- Cairo day, the same numbers 1023 enforces on the ledger pair.
--
-- Proof that nothing uses it, in the three places CONTRIBUTING asks for
-- ("Revoking, dropping or renaming because nothing uses it"):
--
--   1. pg_depend: no policy, view, trigger, column default or constraint depends
--      on either function. Checked at apply time below; the file refuses by name
--      if one appears, and a refusal is the finding, not an obstacle.
--   2. prosrc: no function body in the database mentions either name. Also
--      checked at apply time, case-insensitively, refusing by name.
--   3. the client tree: `git grep -n -i -E 'merchant_request_cash_payout|
--      owner_review_merchant_cash_payout' -- lib pos supabase/functions` at
--      master 15c29dae returns no matches. The only references in the whole tree
--      are 749's own test, which calls both as the connecting superuser, and one
--      comment in 851 that names the function in a description.
--
-- What a clean grep cannot see, written down rather than implied: a name
-- assembled at runtime, a call made by another service or another repository, and
-- an RPC reached through a generic dispatcher that never spells the name. A
-- revoke that needed more certainty than these three give would be a revoke for a
-- second pair of eyes, not a longer regex.
--
-- Apply order: after 749, which creates both functions. This file depends on
-- nothing else, re-emits no body, and changes no signature.
-- Rollback: supabase/rollback/1051_revoke_client_cash_payout_rollback.sql

-- ─── the three-place proof, before anything is revoked ────────────────────
DO $guard$
DECLARE
  v_targets text[] := ARRAY['public.merchant_request_cash_payout(numeric,text,uuid)',
                            'public.owner_review_merchant_cash_payout(uuid,boolean,text)'];
  -- exactly the two objects being closed, and nothing wider: a common word here
  -- would match unrelated bodies and refuse a revoke that is sound
  v_names   text[] := ARRAY['merchant_request_cash_payout',
                            'owner_review_merchant_cash_payout'];
  v_t       text;
  v_dep     text;
  v_body    text;
BEGIN
  FOREACH v_t IN ARRAY v_targets LOOP
    IF to_regprocedure(v_t) IS NULL THEN
      RAISE EXCEPTION '1051: % does not exist; 749 creates it, apply 749 first', v_t;
    END IF;

    SELECT d.classid::regclass::text INTO v_dep
      FROM pg_depend d
     WHERE d.refobjid = v_t::regprocedure
     LIMIT 1;
    IF v_dep IS NOT NULL THEN
      RAISE EXCEPTION '1051 refusing to revoke %: a % depends on it', v_t, v_dep;
    END IF;

    SELECT p.oid::regprocedure::text INTO v_body
      FROM pg_proc p
     WHERE p.oid <> v_t::regprocedure
       AND EXISTS (SELECT 1 FROM unnest(v_names) n WHERE p.prosrc ILIKE '%' || n || '%')
     LIMIT 1;
    IF v_body IS NOT NULL THEN
      RAISE EXCEPTION '1051 refusing to revoke %: % mentions it', v_t, v_body;
    END IF;
  END LOOP;
END
$guard$;

-- ─── the close ────────────────────────────────────────────────────────────
REVOKE ALL ON FUNCTION public.merchant_request_cash_payout(numeric, text, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.owner_review_merchant_cash_payout(uuid, boolean, text) FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.merchant_request_cash_payout(numeric, text, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.owner_review_merchant_cash_payout(uuid, boolean, text) TO service_role;

-- ─── postcheck: the ACL is what this file says it is ──────────────────────
DO $post$
DECLARE
  v_targets text[] := ARRAY['public.merchant_request_cash_payout(numeric,text,uuid)',
                            'public.owner_review_merchant_cash_payout(uuid,boolean,text)'];
  v_t text;
BEGIN
  FOREACH v_t IN ARRAY v_targets LOOP
    IF has_function_privilege('authenticated', v_t::regprocedure, 'EXECUTE') THEN
      RAISE EXCEPTION '1051 postcheck: authenticated can still execute %', v_t;
    END IF;
    IF has_function_privilege('anon', v_t::regprocedure, 'EXECUTE') THEN
      RAISE EXCEPTION '1051 postcheck: anon can still execute %', v_t;
    END IF;
    IF NOT has_function_privilege('service_role', v_t::regprocedure, 'EXECUTE') THEN
      RAISE EXCEPTION '1051 postcheck: service_role cannot execute %', v_t;
    END IF;
  END LOOP;
END
$post$;
