-- Rollback of 1051: restore the client EXECUTE the revoke removed, from the
-- pre-image 1051 recorded rather than from an assumption about what it was.
--
-- What this restores is a client-reachable, uncapped payout request: any signed-in
-- merchant can call merchant_request_cash_payout from the SDK, and the only bound is
-- the balance and one pending request. It exists so the pair can be rolled back, not
-- because that state is safe.
--
-- The pre-image lives in a COMMENT ON FUNCTION under the marker '1051 acl pre-image:',
-- written by the first application of 1051 before it changed anything. It records
-- DIRECT grants, read from pg_proc.proacl, for PUBLIC, anon, authenticated and
-- service_role - not effective privilege. The difference matters twice over: a role
-- that inherited EXECUTE through PUBLIC is recorded as not holding it, and is not
-- granted it here, so the privilege arrives by the route it left by; and a role that
-- held it directly is granted it directly, which is what a later REVOKE will act on.
--
-- This file refuses when the marker is absent, and refuses when the ACL is not the
-- state 1051 left. It does not derive a target from what it finds: with no recorded
-- original there is nothing here that can be trusted to restore, and a restore that
-- lands the right privilege by a different route passes an equality check while
-- changing what the next revoke does. So a lost pre-image is a stop, not a guess.
--
-- Run it only through scripts/run_rollback.sh; this file carries no BEGIN/COMMIT.

DO $verify$
DECLARE
  v_targets text[] := ARRAY['public.merchant_request_cash_payout(numeric,text,uuid)',
                            'public.owner_review_merchant_cash_payout(uuid,boolean,text)'];
  v_t text;
  v_comment text;
BEGIN
  FOREACH v_t IN ARRAY v_targets LOOP
    v_comment := COALESCE(obj_description(v_t::regprocedure, 'pg_proc'), '');
    IF position('1051 acl pre-image: ' in v_comment) = 0 THEN
      RAISE EXCEPTION '1051 rollback: % carries no pre-image comment, so this rollback has no recorded original to restore and will not invent one. Do not re-apply 1051 to re-record it: the grants are restricted now, and that would record the restricted state as the original. Restore the grants from a source that can be verified independently (a pg_proc.proacl from before 1051, or the grant 749 installs), state what you restored, and only then treat this pair as rolled back.', v_t;
    END IF;
    IF has_function_privilege('authenticated', v_t::regprocedure, 'EXECUTE')
       OR has_function_privilege('anon', v_t::regprocedure, 'EXECUTE')
       OR NOT has_function_privilege('service_role', v_t::regprocedure, 'EXECUTE') THEN
      RAISE EXCEPTION '1051 rollback: % is not in the state 1051 left, so this is not the database this rollback was written for', v_t;
    END IF;
  END LOOP;
END
$verify$;

DO $restore$
DECLARE
  v_targets text[] := ARRAY['public.merchant_request_cash_payout(numeric,text,uuid)',
                            'public.owner_review_merchant_cash_payout(uuid,boolean,text)'];
  v_t text;
  v_comment text;
  v_flags jsonb;
  v_old text;
  v_acl aclitem[];
  v_direct jsonb;
  v_marker text := '1051 acl pre-image: ';
BEGIN
  FOREACH v_t IN ARRAY v_targets LOOP
    v_comment := COALESCE(obj_description(v_t::regprocedure, 'pg_proc'), '');
    v_flags := substr(split_part(v_comment, E'\n', 1), length(v_marker) + 1)::jsonb;
    v_old := substr(v_comment, position(E'\n' in v_comment) + 1);

    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated, service_role', v_t);

    IF (v_flags ->> 'public')::boolean THEN
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO PUBLIC', v_t);
    END IF;
    IF (v_flags ->> 'anon')::boolean THEN
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO anon', v_t);
    END IF;
    IF (v_flags ->> 'authenticated')::boolean THEN
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', v_t);
    END IF;
    IF (v_flags ->> 'service_role')::boolean THEN
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', v_t);
    END IF;

    EXECUTE format('COMMENT ON FUNCTION %s IS %L', v_t, NULLIF(v_old, ''));

    -- verified against the grants this rollback just restored, read the same way they
    -- were recorded: direct grants from the ACL, not effective privilege. A database
    -- where service_role held EXECUTE before 1051 must still hold it after the
    -- rollback, and a role that held EXECUTE only through PUBLIC must not come back
    -- holding it directly.
    SELECT p.proacl INTO v_acl FROM pg_proc p WHERE p.oid = v_t::regprocedure;
    v_direct := jsonb_build_object(
      'public',        EXISTS (SELECT 1 FROM aclexplode(v_acl) a
                                WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE'),
      'anon',          EXISTS (SELECT 1 FROM aclexplode(v_acl) a
                                WHERE a.grantee = 'anon'::regrole::oid AND a.privilege_type = 'EXECUTE'),
      'authenticated', EXISTS (SELECT 1 FROM aclexplode(v_acl) a
                                WHERE a.grantee = 'authenticated'::regrole::oid AND a.privilege_type = 'EXECUTE'),
      'service_role',  EXISTS (SELECT 1 FROM aclexplode(v_acl) a
                                WHERE a.grantee = 'service_role'::regrole::oid AND a.privilege_type = 'EXECUTE'));
    IF v_acl IS NULL THEN
      v_direct := v_direct || jsonb_build_object('public', true);
    END IF;

    IF (v_direct ->> 'public')::boolean IS DISTINCT FROM (v_flags ->> 'public')::boolean
       OR (v_direct ->> 'anon')::boolean IS DISTINCT FROM (v_flags ->> 'anon')::boolean
       OR (v_direct ->> 'authenticated')::boolean IS DISTINCT FROM (v_flags ->> 'authenticated')::boolean
       OR (v_direct ->> 'service_role')::boolean IS DISTINCT FROM (v_flags ->> 'service_role')::boolean THEN
      RAISE EXCEPTION '1051 rollback postcheck: the direct grants on % are % and the recorded pre-image is %', v_t, v_direct::text, v_flags::text;
    END IF;

    -- the effective privilege follows from the direct grants; this says the restore
    -- actually took effect, not that it took the route it was meant to
    IF has_function_privilege('authenticated', v_t::regprocedure, 'EXECUTE') IS DISTINCT FROM
         ((v_flags ->> 'authenticated')::boolean OR (v_flags ->> 'public')::boolean) THEN
      RAISE EXCEPTION '1051 rollback postcheck: authenticated''s effective EXECUTE on % does not follow from the recorded grants', v_t;
    END IF;

    IF position(v_marker in COALESCE(obj_description(v_t::regprocedure, 'pg_proc'), '')) > 0 THEN
      RAISE EXCEPTION '1051 rollback postcheck: the pre-image comment is still on %', v_t;
    END IF;
  END LOOP;
END
$restore$;
