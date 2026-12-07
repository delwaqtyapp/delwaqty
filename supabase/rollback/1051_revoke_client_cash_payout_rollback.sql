-- Rollback of 1051: restore the client EXECUTE the revoke removed, from the
-- pre-image 1051 recorded rather than from an assumption about what it was.
--
-- What this restores is a client-reachable, uncapped payout request: any signed-in
-- merchant can call merchant_request_cash_payout from the SDK, and the only bound is
-- the balance and one pending request. It exists so the pair can be rolled back, not
-- because that state is safe.
--
-- The pre-image lives in a COMMENT ON FUNCTION under the marker '1051 acl pre-image:',
-- written by the first application of 1051 before it changed anything. This file
-- refuses when the marker is absent, refuses when the ACL is not the state 1051 left,
-- and then restores exactly the flags that were recorded - including service_role,
-- which 749 left without EXECUTE and 1051 granted, but which may have held it for a
-- reason of its own. A rollback that revoked service_role unconditionally would be
-- restoring a state it never measured.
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
      RAISE EXCEPTION '1051 rollback: % carries no pre-image comment. This rollback restores what 1051 measured and will not guess at it; re-apply 1051 to record the pre-image, or restore the grants by hand and say so.', v_t;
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
  v_public_now boolean;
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

    -- verified against the flags this rollback just restored, not against what 749
    -- happens to leave: a database where service_role held EXECUTE before 1051 must
    -- still hold it after the rollback, and this is the assertion that says so
    IF has_function_privilege('authenticated', v_t::regprocedure, 'EXECUTE') IS DISTINCT FROM (v_flags ->> 'authenticated')::boolean THEN
      RAISE EXCEPTION '1051 rollback postcheck: authenticated is not back to the recorded pre-image on %', v_t;
    END IF;
    IF has_function_privilege('anon', v_t::regprocedure, 'EXECUTE') IS DISTINCT FROM (v_flags ->> 'anon')::boolean THEN
      RAISE EXCEPTION '1051 rollback postcheck: anon is not back to the recorded pre-image on %', v_t;
    END IF;
    IF has_function_privilege('service_role', v_t::regprocedure, 'EXECUTE') IS DISTINCT FROM (v_flags ->> 'service_role')::boolean THEN
      RAISE EXCEPTION '1051 rollback postcheck: service_role is not back to the recorded pre-image on %', v_t;
    END IF;
    SELECT COALESCE((SELECT CASE WHEN p.proacl IS NULL THEN true
                                 ELSE EXISTS (SELECT 1 FROM aclexplode(p.proacl) a
                                               WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')
                            END
                      FROM pg_proc p WHERE p.oid = v_t::regprocedure), false)
      INTO v_public_now;
    IF v_public_now IS DISTINCT FROM (v_flags ->> 'public')::boolean THEN
      RAISE EXCEPTION '1051 rollback postcheck: PUBLIC is not back to the recorded pre-image on %', v_t;
    END IF;
    IF position(v_marker in COALESCE(obj_description(v_t::regprocedure, 'pg_proc'), '')) > 0 THEN
      RAISE EXCEPTION '1051 rollback postcheck: the pre-image comment is still on %', v_t;
    END IF;
  END LOOP;
END
$restore$;
