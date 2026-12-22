-- 1364: every auth method defaults to OFF, and the sign-up gate refuses a method nobody enabled.
--
-- THE HOLE, IN TWO PLACES. public.auth_methods() (467:22) falls back to hardcoded values per key -
-- email false, facebook false, google TRUE - plus a UNION ALL fallback row that allows google. Those
-- are not display defaults: before_user_created gates sign-ups on the same source, so a `true`
-- fallback is a server-side ALLOW for a provider nobody configured.
--
-- AND THE FALLBACK IS NOT THE ONLY PERMISSION. The composed before_user_created_phone_guard (md5
-- c8d8d65b2c420fdf0a207d0fc92ef9fe / 2729 characters, from 388+467+472+476) reads auth_methods for
-- facebook and for email, and then, for every other provider, falls through at its last line to
--     RETURN public._legacy_phone_signup_guard(event);
-- That legacy function is 388's original body, renamed by 467:58, md5
-- db8eb4893d6e733da7a29bf6dfda3013 / 5082, and it permits google with a hardcoded allow-list:
--     if v_provider in ('google') then return '{}'::jsonb; end if;
-- So a Google sign-up never consults auth_methods at all. A file that only made the fallback false
-- would report a closed door while the door stayed open: the original defect inverted, and worse,
-- because it reads as a fix. That is why this file changes two functions and not one.
--
-- THE LEGACY BRANCH STAYS. `if v_provider in ('google')` is NOT removed from
-- _legacy_phone_signup_guard. Removing it would change what that function does for any other caller
-- and would erase the record of what it was doing. Instead the explicit google branch goes in front
-- of the delegation, in the gate, and the legacy line becomes unreachable for a google event - which
-- the postcheck asserts by comparing positions in the composed body, so the closure is proved rather
-- than assumed.
--
-- THE VALUE MUST BE A BOOLEAN, AND THE FIRST DRAFT OF THIS FILE DID NOT CHECK THAT. It compared the
-- extracted TEXT against 'true'/'false', so the JSON string "true" and the JSON boolean true were the
-- same text and both opened the method. Measured on the live engine against the candidate inputs, the
-- text comparison accepted exactly one value it should not: the string "true". Everything else was
-- already false - "1", "yes", "TRUE", " true" with a leading space, 1, {"x":true}, [true], an absent
-- key, and an auth_methods key that is itself the string "true" - and boolean false and the string
-- "false" were false, as they should be. So one non-boolean reached the permissive branch, and one is
-- enough: a gate whose contract says boolean must not open for a string, because the next writer of
-- that row (a migration, a script, an operator typing JSON) does not get to widen the contract by
-- accident. The gate is now jsonb_typeof(...) = 'boolean' before the cast, so the type is checked
-- before the value is read.
--
-- IT IS LIVE ON PRODUCTION, NOT LATENT. Read at 2026-12-11 10:05 EET: platform_settings.feature_flags
-- for id='default' carries auth_methods = {"email": true} and nothing else, so the effective answer is
-- {"email": true, "google": true, "facebook": false} - google reaches the hardcoded true and is
-- stopped only if the Google provider is disabled in the project's own auth settings. Measured
-- against that row, the answer after this file is {"email": true, "google": false, "facebook": false}:
-- email survives because the row sets it explicitly and the new body still reads the row before it
-- falls back, and only google moves.
--
-- 467'S TEST IS REPLACED IN THIS CHANGE, NOT RELAXED. 467_email_facebook_signup_test.sql asserted
-- that an absent or malformed auth_methods map yields google:true and that the gate ADMITS a google
-- event (its 1a, 1b and 2c). Those assertions were correct about the code and wrong about the
-- intent: they encoded the fallback this file removes, and they passed for months because they
-- asserted what the code did. The same inputs now assert every method off and the gate returning
-- SIGNUP_PROVIDER_NOT_ALLOWED for a google event. Leaving 1a/1b/2c alone would make this change's
-- only effect on that file to turn it red, and the next person in a hurry would fix that by
-- reverting the default. 2c is a mutant: remove the google branch below and it goes red, because
-- the event then reaches the legacy allow-list.
-- 476's test is corrected with it for the same reason: its case 3 sends a google event and
-- asserts the gate admits it, which held only because the fallback allowed google. Google is now
-- turned on explicitly in that case, so it measures the email cap it was written to measure
-- instead of the provider allow-list it was silently relying on.
--
-- THE CLIENT IS CORRECTED WITH IT. AuthMethods in lib/features/_shared/auth/presentation/
-- auth_provider.dart defaulted google to true and read an omitted key as true, and the register
-- page's closed-signup card passed `?? true` - so a failed or unreadable RPC recommended a Google
-- sign-up the server would then refuse. All three now read false when the server has not said yes.
-- The welcome page's Google button stays unconditional on purpose: it is the SIGN-IN path, and an
-- existing Google account still signs in when the lookup failed, because before_user_created only
-- runs when a user is created.
--
-- WHAT THIS FILE DOES NOT DO. It sets no method to true and does not touch production's
-- feature_flags - turning a method on is one key in one row, deliberately, not a migration. It does
-- not change _legacy_phone_signup_guard at all.
--
-- RE-CUT ON MASTER 78b319ee (2026-12-14, Lane B G-batch; predecessor #1828 head
-- 2ddbacbb). The two functions this file touches are unchanged on master since
-- the first cut's base: no migration added in between names auth_methods or
-- before_user_created_phone_guard (checked over all 22 added migrations), so
-- the composed gate this file anchors beside - md5 c8d8d65b... / 2729 from
-- 388+467+472+476 - is still the body the chain installs, and the anchor and
-- postchecks stand as written. The production snapshot above was read
-- 2026-12-11; it is the record of the live hole at first cut, and the keeper
-- re-reads the row at apply time (this file sets no method to true either
-- way, so a changed row changes only which methods stay on, never opens one).
-- On the client side, register_page.dart gained #1889's referral removal
-- since the base; the re-cut merges this change's two hunks onto that version
-- (disjoint: the closed-card default and its doc comment). auth_provider.dart
-- and auth_flags.dart are unchanged on master, so their first-cut versions
-- apply as-is. Number 1364 is free on master (top migration 1379) and below
-- the production high-water: merging does not apply it.
--
-- ROLLBACK: supabase/rollback/1364_auth_methods_default_to_false_rollback.sql
-- No top-level BEGIN/COMMIT here; the applier wraps the batch.
CREATE OR REPLACE FUNCTION public.auth_methods()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT jsonb_build_object(
    'email', COALESCE(CASE WHEN jsonb_typeof(feature_flags #> '{auth_methods,email}') = 'boolean' THEN (feature_flags #>> '{auth_methods,email}')::boolean END, false),
    'facebook', COALESCE(CASE WHEN jsonb_typeof(feature_flags #> '{auth_methods,facebook}') = 'boolean' THEN (feature_flags #>> '{auth_methods,facebook}')::boolean END, false),
    'google', COALESCE(CASE WHEN jsonb_typeof(feature_flags #> '{auth_methods,google}') = 'boolean' THEN (feature_flags #>> '{auth_methods,google}')::boolean END, false))
    FROM public.platform_settings WHERE id = 'default'
  UNION ALL SELECT '{"email":false,"facebook":false,"google":false}'::jsonb
  LIMIT 1;
$$;

DO $check1364$
DECLARE
  v_def text;
  v_gate text;
  v_res jsonb;
  v_gate_oid oid := 'public.before_user_created_phone_guard(jsonb)'::regprocedure;
  c_fb constant text := 'IF v_provider = ''facebook'' THEN';
  c_google constant text :=
    'IF v_provider = ''google'' THEN' || chr(10) ||
    '    IF (v_methods ->> ''google'')::boolean THEN' || chr(10) ||
    '      RETURN ''{}''::jsonb;' || chr(10) ||
    '    END IF;' || chr(10) ||
    '    RETURN jsonb_build_object(''error'', jsonb_build_object(' || chr(10) ||
    '      ''message'', ''SIGNUP_PROVIDER_NOT_ALLOWED: this sign-in method is not available.'', ''http_code'', 400));' || chr(10) ||
    '  END IF;' || chr(10) || chr(10) || '  ';
BEGIN
  -- 1. auth_methods: no fallback may be true, in the per-key defaults or the fallback row.
  v_def := pg_get_functiondef('public.auth_methods()'::regprocedure);
  IF position(', true)' in v_def) > 0 THEN
    RAISE EXCEPTION '1364 postcheck: auth_methods still carries a true fallback';
  END IF;
  IF position('jsonb_typeof(feature_flags #> ''{auth_methods,google}'')' in v_def) = 0 THEN
    RAISE EXCEPTION '1364 postcheck: auth_methods does not check the JSON type before reading the value, so a string "true" would open the method';
  END IF;
  IF position('"google":true' in v_def) > 0 THEN
    RAISE EXCEPTION '1364 postcheck: the fallback row still allows google';
  END IF;
  IF position('"google":false' in v_def) = 0 THEN
    RAISE EXCEPTION '1364 postcheck: the fallback row does not deny google';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = 'public.auth_methods()'::regprocedure AND prosecdef) THEN
    RAISE EXCEPTION '1364 postcheck: auth_methods lost SECURITY DEFINER';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = 'public.auth_methods()'::regprocedure
                  AND 'search_path=public, pg_temp' = ANY (proconfig)) THEN
    RAISE EXCEPTION '1364 postcheck: auth_methods lost its pinned search_path';
  END IF;

  -- 2. the gate: an explicit google branch, in front of the legacy delegation.
  v_gate := pg_get_functiondef(v_gate_oid);
  IF position(c_fb in v_gate) = 0 THEN
    RAISE EXCEPTION '1364: the gate does not carry the facebook branch this file anchors beside; nothing has been changed by this attempt';
  END IF;
  IF position('_legacy_phone_signup_guard(event)' in v_gate) = 0 THEN
    RAISE EXCEPTION '1364: the gate no longer delegates to the legacy guard, so this file is running against a body it does not understand; nothing has been changed by this attempt';
  END IF;
  IF position('v_provider = ''google''' in v_gate) = 0 THEN
    EXECUTE replace(v_gate, '  ' || c_fb, '  ' || c_google || c_fb);
  END IF;

  v_gate := pg_get_functiondef(v_gate_oid);
  IF position('(v_methods ->> ''google'')::boolean' in v_gate) = 0 THEN
    RAISE EXCEPTION '1364 postcheck: the gate does not refuse a google sign-up on auth_methods';
  END IF;
  -- The closure, proved by position rather than by reading: the google branch must come before the
  -- legacy delegation, so a google event can no longer reach the legacy allow-list.
  IF position('v_provider = ''google''' in v_gate) > position('_legacy_phone_signup_guard(event)' in v_gate) THEN
    RAISE EXCEPTION '1364 postcheck: the gate still reaches the legacy allow-list before it reaches the google branch';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = v_gate_oid AND prosecdef) THEN
    RAISE EXCEPTION '1364 postcheck: the gate lost SECURITY DEFINER';
  END IF;

  -- 3. the grants both functions need: the hook runs as supabase_auth_admin, and a replace that
  -- dropped that grant would deny every sign-up rather than allow one.
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p, aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
     WHERE p.oid = 'public.auth_methods()'::regprocedure
       AND a.grantee = (SELECT oid FROM pg_roles WHERE rolname = 'supabase_auth_admin')
       AND a.privilege_type = 'EXECUTE') THEN
    RAISE EXCEPTION '1364 postcheck: supabase_auth_admin can no longer execute auth_methods, so the sign-up hook would deny everyone';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p, aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
     WHERE p.oid = v_gate_oid
       AND a.grantee = (SELECT oid FROM pg_roles WHERE rolname = 'supabase_auth_admin')
       AND a.privilege_type = 'EXECUTE') THEN
    RAISE EXCEPTION '1364 postcheck: supabase_auth_admin can no longer execute the gate, so every sign-up would be denied';
  END IF;

  v_res := public.auth_methods();
  IF jsonb_typeof(v_res -> 'email') <> 'boolean'
     OR jsonb_typeof(v_res -> 'facebook') <> 'boolean'
     OR jsonb_typeof(v_res -> 'google') <> 'boolean' THEN
    RAISE EXCEPTION '1364 postcheck: auth_methods did not return three booleans: %', v_res::text;
  END IF;

  RAISE NOTICE '1364: every auth method defaults to off, and the gate refuses a google sign-up unless it is set; current answer %', v_res::text;
END $check1364$;
