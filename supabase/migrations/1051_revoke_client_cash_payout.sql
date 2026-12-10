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
--   state this file produced, and restores exactly the grants that were recorded. The
--   record is of DIRECT grants read from pg_proc.proacl, not of effective privilege:
--   a role that inherited EXECUTE through PUBLIC is recorded as not holding it, so the
--   rollback does not turn an inherited grant into a direct one. Any comment the
--   function already carried is kept after the marker and put back untouched. A
--   comment rather than a table because a new table in public needs an RLS and revoke
--   decision that is not this file's to make.
--
--   What this file will not do is record a pre-image that is already the state it
--   produces. If the comment is lost while the grants stay restricted, re-applying
--   would capture the restricted ACL as the original, the rollback would restore it,
--   and its own postchecks would pass because they verify against what it just
--   restored. That is a rollback that derives its target from the state it finds, and
--   the only defence is a recorded original: so the record block refuses by name when
--   the ACL already looks like this file's output, and names the override for the
--   operator who genuinely had that state before the revoke.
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
  v_acl    aclitem[];
  v_marker text := '1051 acl pre-image: ';
  -- The override is a custom GUC, and PostgreSQL requires every component of a
  -- custom parameter name to be a simple identifier: a component may not begin with
  -- a digit. Measured on PostgreSQL 16.2, the version this was tested on:
  --   select set_config('1051.record_preimage','force',false);
  --   ERROR:  invalid configuration parameter name "1051.record_preimage"
  --   DETAIL:  Custom parameter names must be two or more simple identifiers separated by dots.
  --   SET "1051.record_preimage" = 'force';   -- the same error
  -- The first form of the name this file used was therefore unsettable, which made
  -- this override a setting that could never be true while the refusal below told an
  -- operator to set it. 'delwaqty.1051_record_preimage' is equally invalid, for the
  -- same reason, so the numeric part moves off the front of the component.
  v_force  boolean := COALESCE(current_setting('delwaqty.p1051_record_preimage', true), '') = 'force';
BEGIN
  FOREACH v_t IN ARRAY v_targets LOOP
    SELECT p.proacl INTO v_acl FROM pg_proc p WHERE p.oid = v_t::regprocedure;
    -- Direct grants, read from the ACL itself. has_function_privilege would report the
    -- EFFECTIVE privilege, so a role that inherited EXECUTE through PUBLIC would be
    -- recorded as holding it directly; the rollback would then grant it directly and
    -- the privilege would arrive by a different route than it left by. A NULL proacl
    -- is the default, which is EXECUTE to PUBLIC and to nobody else.
    -- The grant option is recorded with the grant. A pre-image that granted EXECUTE
    -- WITH GRANT OPTION and a rollback that restored it without would silently remove
    -- a delegation capability and report success, and the comparison below would not
    -- notice because both sides would say "holds EXECUTE".
    v_flags := jsonb_build_object(
      'public',        EXISTS (SELECT 1 FROM aclexplode(v_acl) a
                                WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE'),
      'anon',          EXISTS (SELECT 1 FROM aclexplode(v_acl) a
                                WHERE a.grantee = 'anon'::regrole::oid AND a.privilege_type = 'EXECUTE'),
      'authenticated', EXISTS (SELECT 1 FROM aclexplode(v_acl) a
                                WHERE a.grantee = 'authenticated'::regrole::oid AND a.privilege_type = 'EXECUTE'),
      'service_role',  EXISTS (SELECT 1 FROM aclexplode(v_acl) a
                                WHERE a.grantee = 'service_role'::regrole::oid AND a.privilege_type = 'EXECUTE'),
      'public_grant_option',        EXISTS (SELECT 1 FROM aclexplode(v_acl) a
                                WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE' AND a.is_grantable),
      'anon_grant_option',          EXISTS (SELECT 1 FROM aclexplode(v_acl) a
                                WHERE a.grantee = 'anon'::regrole::oid AND a.privilege_type = 'EXECUTE' AND a.is_grantable),
      'authenticated_grant_option', EXISTS (SELECT 1 FROM aclexplode(v_acl) a
                                WHERE a.grantee = 'authenticated'::regrole::oid AND a.privilege_type = 'EXECUTE' AND a.is_grantable),
      'service_role_grant_option',  EXISTS (SELECT 1 FROM aclexplode(v_acl) a
                                WHERE a.grantee = 'service_role'::regrole::oid AND a.privilege_type = 'EXECUTE' AND a.is_grantable));
    IF v_acl IS NULL THEN
      v_flags := v_flags || jsonb_build_object('public', true);
    END IF;

    v_old := COALESCE(obj_description(v_t::regprocedure, 'pg_proc'), '');
    -- A second application must NOT overwrite the pre-image: by then the ACL is the
    -- state this file produced, and recording that as the pre-image would make the
    -- rollback restore a world where authenticated never had EXECUTE at all.
    IF position(v_marker in split_part(v_old, E'\n', 1)) = 1 THEN
      RAISE NOTICE '1051: % already carries a pre-image; keeping the one recorded when the revoke first applied', v_t;
      CONTINUE;
    END IF;

    -- And a pre-image that already looks exactly like the state this file leaves is not
    -- a pre-image: it is this file's own output, seen after its comment was lost. The
    -- rollback would then restore the restricted state as if it were the original and
    -- pass its own postchecks, because they verify against what it just restored.
    IF NOT v_force
       AND NOT (v_flags ->> 'public')::boolean
       AND NOT (v_flags ->> 'anon')::boolean
       AND NOT (v_flags ->> 'authenticated')::boolean
       AND (v_flags ->> 'service_role')::boolean THEN
      RAISE EXCEPTION '1051 aborted: % already has the ACL this file produces (no PUBLIC, anon or authenticated EXECUTE; service_role only), so there is no pre-image here to record. The pre-image comment was most likely lost after 1051 applied, and re-recording now would make the rollback restore this restricted state as if it were the original. Restore the grants from a source that can be verified independently (a pg_proc.proacl from before 1051, or the grant 749 installs) and say so - or, if this really was the state before the revoke, set delwaqty.p1051_record_preimage = ''force'' in this transaction. (The name this message used to give, 1051.record_preimage, is not a settable parameter: PostgreSQL rejects a custom name whose component begins with a digit, so the override it described could never take effect.)', v_t;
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
  v_acl aclitem[];
BEGIN
  FOREACH v_t IN ARRAY v_targets LOOP
    -- Read the ACL, not the effective privilege. has_function_privilege answers "can
    -- this role call it", which is a different question and can be wrong in both
    -- directions here: a role that inherits EXECUTE through another role would fail
    -- this check on a target whose grants are exactly what this file installs. The
    -- question this postcheck asks is what the grants are.
    SELECT p.proacl INTO v_acl FROM pg_proc p WHERE p.oid = v_t::regprocedure;
    -- PUBLIC first, and on its own. A revoke from PUBLIC is the grant that covers every role
    -- nobody enumerated, so it is the one that must not be inferred from the roles this file
    -- thought to name; and a combined "PUBLIC, anon or authenticated" predicate fails as one
    -- line that names none of them. aclexplode reports PUBLIC as grantee 0, and a NULL proacl
    -- is the default ACL - EXECUTE to PUBLIC - so NULL fails here instead of reading as
    -- "nothing granted".
    IF v_acl IS NULL
       OR EXISTS (SELECT 1 FROM aclexplode(v_acl) a
                   WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE') THEN
      RAISE EXCEPTION '1051 postcheck: % still grants EXECUTE to PUBLIC, either directly or through the default ACL that a NULL proacl means', v_t;
    END IF;
    IF EXISTS (SELECT 1 FROM aclexplode(v_acl) a
                WHERE a.privilege_type = 'EXECUTE'
                  AND (a.grantee = 'anon'::regrole::oid
                       OR a.grantee = 'authenticated'::regrole::oid)) THEN
      RAISE EXCEPTION '1051 postcheck: % still grants EXECUTE to anon or authenticated', v_t;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM aclexplode(v_acl) a
                    WHERE a.privilege_type = 'EXECUTE'
                      AND a.grantee = 'service_role'::regrole::oid) THEN
      RAISE EXCEPTION '1051 postcheck: service_role has no direct EXECUTE on %', v_t;
    END IF;
    IF position('1051 acl pre-image: ' in COALESCE(obj_description(v_t::regprocedure, 'pg_proc'), '')) = 0 THEN
      RAISE EXCEPTION '1051 postcheck: the pre-image comment is missing on %', v_t;
    END IF;
  END LOOP;
END
$post$;
