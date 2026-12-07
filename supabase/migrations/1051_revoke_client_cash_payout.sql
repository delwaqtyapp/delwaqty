-- 1051_revoke_client_cash_payout.sql
--
-- WHAT THIS CLOSES
--   MONEY. 749 creates merchant_request_cash_payout(numeric,text,uuid) and
--   owner_review_merchant_cash_payout(uuid,boolean,text), then revokes PUBLIC and
--   anon and GRANTs EXECUTE to authenticated on both (749:4486-4487, 749:4531-4532).
--   A grant to authenticated is reach from the client SDK, not from a screen, so any
--   signed-in merchant can call the request RPC directly with no screen in the app.
--
--   What that request is bounded by today: amount > 0, the merchant_cash_balances
--   balance, and one pending request per merchant. Nothing caps the amount and
--   nothing counts a day. The owner-only approval does not bound the request - it
--   decides what to do with whatever arrives. The merchant payout the app actually
--   calls is the other pair (merchant_request_payout / admin_review_payout), and its
--   caps are 1023's, not this file's.
--
--   So this file takes the client's reach away until a screen exists for the path:
--   PUBLIC, anon and authenticated lose EXECUTE, service_role keeps it. No body
--   changes and nothing is dropped, so the functions keep their definitions, their
--   guards and their tests, and the path still works from a server role. When a
--   screen is built it comes back with the caps: 5,000 per request and 10,000 per
--   Cairo day, the same numbers 1023 enforces on the ledger pair.
--
-- PROOF THAT NOTHING USES IT (CONTRIBUTING, "Revoking, dropping or renaming because
-- nothing uses it")
--   1. pg_depend, at apply time: no policy, view, trigger, column default or
--      constraint depends on either function. The file refuses by name if one does.
--   2. prosrc, at apply time: no function body mentions either name. The check is
--      position(lower(name) in lower(prosrc)), not a LIKE pattern: an underscore is a
--      single-character wildcard in LIKE and ILIKE, so 'merchant_request_cash_payout'
--      written as a pattern also matches merchantXrequest_cash_payout and every other
--      one-character substitution. position() has no pattern semantics, so the guard
--      tests the literal name it prints. Case folding is kept, because SQL does not
--      care about case and a body calling MERCHANT_REQUEST_CASH_PAYOUT is the same
--      call.
--   3. the client tree: `git grep -n -i -E 'merchant_request_cash_payout|
--      owner_review_merchant_cash_payout' -- lib pos supabase/functions` at master
--      15c29dae returns no matches. The only references in the whole tree are 749's
--      own test, which now calls both as service_role (this file's revoke made that
--      necessary and the test is updated in the same PR), and one comment in 851.
--
--   What a clean grep cannot see, written down rather than implied: a name assembled
--   at runtime, a call made by another service or another repository, and an RPC
--   reached through a generic dispatcher that never spells the name.
--
-- THE PENDING-REQUEST QUESTION, DECIDED RATHER THAN LEFT TO BE REDISCOVERED
--   After this file, no client can approve a pending cash payout either: the approval
--   RPC is revoked on the same terms as the request. A request left pending at the
--   moment this applies would therefore have no client path to resolution, and a
--   merchant would see 'pending' on a request nobody could act on.
--
--   That state is not accepted, and it is not left to the rollback to discover. The
--   money argument for acting now is that a pending request has moved nothing - the
--   balance is untouched until approval, which is the behaviour 749's own test pins -
--   so waiting costs a merchant nothing but a visible row. The operational argument
--   is that the resolution door after this file is service_role, which is exactly the
--   role an operator or an ops console holds, and the rollback restores the client
--   path if one is needed before a screen exists.
--
--   So the file refuses to apply while any request is pending, and says how many and
--   what to do. A chain built from empty tables (CI, a fresh database) passes without
--   the operator doing anything; a database with a live pending row stops, and a
--   person approves or rejects it through service_role first. A silent strand is the
--   one outcome this file will not produce.
--
-- THE ROLLBACK'S PRE-IMAGE IS RECORDED, NOT ASSUMED
--   749 left service_role WITHOUT EXECUTE on these functions; this file grants it.
--   A rollback that simply revoked service_role would restore a state it never
--   measured - right only if the assumption holds, silently wrong if some later grant
--   existed. So before changing anything, this file records the pre-image ACL of each
--   function in a COMMENT ON FUNCTION under the marker '1051 acl pre-image:', and the
--   rollback reads that comment, refuses when it is absent, verifies the ACL is the
--   state this file produced, and restores exactly the flags that were recorded. Any
--   comment the function already carried is kept after the marker and put back
--   untouched. A comment rather than a table because a new table in public needs an
--   RLS and revoke decision that is not this file's to make.
--
-- Apply order: after 749, which creates both functions. Depends on nothing else,
-- re-emits no body, and changes no signature.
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
  v_pending integer;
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

    -- position(), not LIKE: an underscore is a wildcard in a pattern and this must
    -- match the literal name it prints. Case folded, because the call is the same
    -- whatever case it is written in.
    SELECT p.oid::regprocedure::text INTO v_body
      FROM pg_proc p
     WHERE p.oid <> v_t::regprocedure
       AND EXISTS (SELECT 1 FROM unnest(v_names) n
                    WHERE position(lower(n) in lower(p.prosrc)) > 0)
     LIMIT 1;
    IF v_body IS NOT NULL THEN
      RAISE EXCEPTION '1051 refusing to revoke %: % mentions it', v_t, v_body;
    END IF;
  END LOOP;

  -- a pending request would have no client path to resolution once this applies
  SELECT count(*) INTO v_pending
    FROM public.merchant_cash_payout_requests
   WHERE status = 'pending';
  IF v_pending > 0 THEN
    RAISE EXCEPTION '1051 aborted: % pending merchant cash payout request(s) exist. Approve or reject them through service_role before revoking the client approval path, because after this file no client can reach it and the request would sit pending with nobody able to act on it.', v_pending;
  END IF;
END
$guard$;

-- ─── record the pre-image ACL, so the rollback restores what was there ────
DO $record$
DECLARE
  v_targets text[] := ARRAY['public.merchant_request_cash_payout(numeric,text,uuid)',
                            'public.owner_review_merchant_cash_payout(uuid,boolean,text)'];
  v_t      text;
  v_flags  jsonb;
  v_old    text;
  v_marker text := '1051 acl pre-image: ';
BEGIN
  FOREACH v_t IN ARRAY v_targets LOOP
    v_flags := jsonb_build_object(
      'authenticated', has_function_privilege('authenticated', v_t::regprocedure, 'EXECUTE'),
      'anon',          has_function_privilege('anon',          v_t::regprocedure, 'EXECUTE'),
      'service_role',  has_function_privilege('service_role',  v_t::regprocedure, 'EXECUTE'),
      -- PUBLIC is not a role, so it is read from the ACL itself: a NULL proacl means
      -- the default, which grants EXECUTE to PUBLIC. Measured, not assumed, because
      -- 749 revoked it here and the rollback must not put it back if it was not there.
      'public',        COALESCE((SELECT CASE WHEN p.proacl IS NULL THEN true
                                              ELSE EXISTS (SELECT 1 FROM aclexplode(p.proacl) a
                                                            WHERE a.grantee = 0
                                                              AND a.privilege_type = 'EXECUTE')
                                         END
                                   FROM pg_proc p WHERE p.oid = v_t::regprocedure), false));
    v_old := COALESCE(obj_description(v_t::regprocedure, 'pg_proc'), '');
    -- A second application must NOT overwrite the pre-image: by then the ACL is the
    -- state this file produced, and recording that as the pre-image would make the
    -- rollback restore a world where authenticated never had EXECUTE at all.
    IF position(v_marker in split_part(v_old, E'\n', 1)) = 1 THEN
      RAISE NOTICE '1051: % already carries a pre-image; keeping the one recorded when the revoke first applied', v_t;
      CONTINUE;
    END IF;
    EXECUTE format('COMMENT ON FUNCTION %s IS %L', v_t, v_marker || v_flags::text || E'\n' || v_old);
  END LOOP;
END
$record$;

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
    IF position('1051 acl pre-image: ' in COALESCE(obj_description(v_t::regprocedure, 'pg_proc'), '')) = 0 THEN
      RAISE EXCEPTION '1051 postcheck: the pre-image comment is missing on %', v_t;
    END IF;
  END LOOP;
END
$post$;
