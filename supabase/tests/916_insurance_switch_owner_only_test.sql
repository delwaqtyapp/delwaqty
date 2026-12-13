-- 916: the insurance switch is the owner's alone, and the record says what changed.
--
-- Fixtures are built inside this transaction and rolled back at the end.
--
-- A. both switches refuse a non-owner with PLATFORM_FEATURE_OWNER_ONLY, and the
--    refusal is the named code rather than the bare FORBIDDEN - asked of a country
--    admin and of a governorate admin, because "not a region admin" is the rule.
-- B. the owner flips it, and the log row carries the state before the flip as well
--    as after it, with the actor.
-- C. the same record appears when the owner uses 749's path
--    (owner_set_insurance_enabled), because the audit hangs off the row and not off
--    the RPC.
-- D. PLATFORM_FEATURE_TOGGLE is a permission: valid, owner-only, in no level's
--    default set, and refused by grant_admin_permission.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

DO $$
DECLARE
  o        uuid := gen_random_uuid();
  ca       uuid := gen_random_uuid();   -- country admin
  ga       uuid := gen_random_uuid();   -- governorate admin
  rc       uuid := gen_random_uuid();
  rg       uuid := gen_random_uuid();
  v_start  boolean;
  v_now    boolean;
  v_before boolean;
  v_actor  uuid;
  v_settings boolean;
  n        int;
  r        record;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[o,ca,ga]) x;
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users WHERE id = ANY (ARRAY[o,ca,ga])
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id = ANY (ARRAY[ca,ga]);

  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (rc,'T916-C','country','دولة',NULL),
    (rg,'T916-G','governorate','محافظة',rc);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES
    (ca,o,true,o),(ga,ca,true,o);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope) VALUES
    (ca,rc,o,'descendants'),(ga,rg,o,'descendants');

  SELECT enabled INTO v_start FROM public.platform_features WHERE key = 'insurance';
  IF v_start IS NULL THEN
    RAISE EXCEPTION '916 A: the insurance switch row is missing';
  END IF;

  -- A. a non-owner, at two different levels, on both RPCs
  PERFORM pg_temp.as_user(ca);
  BEGIN
    PERFORM public.set_platform_feature('insurance', NOT v_start, '916 test');
    RAISE EXCEPTION '916 A: a country admin flipped the insurance switch';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'PLATFORM_FEATURE_OWNER_ONLY' THEN
      RAISE EXCEPTION '916 A: country admin refused with %, expected PLATFORM_FEATURE_OWNER_ONLY', SQLERRM;
    END IF;
  END;

  PERFORM pg_temp.as_user(ga);
  BEGIN
    PERFORM public.owner_set_insurance_enabled(NOT v_start, '916 test');
    RAISE EXCEPTION '916 A: a governorate admin flipped insurance through the 749 RPC';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'PLATFORM_FEATURE_OWNER_ONLY' THEN
      RAISE EXCEPTION '916 A: governorate admin refused with %, expected PLATFORM_FEATURE_OWNER_ONLY', SQLERRM;
    END IF;
  END;

  IF (SELECT enabled FROM public.platform_features WHERE key = 'insurance') IS DISTINCT FROM v_start THEN
    RAISE EXCEPTION '916 A: a refused attempt changed the switch';
  END IF;

  -- B. the owner flips it, and the row keeps the transition
  PERFORM pg_temp.as_user(o);
  PERFORM public.set_platform_feature('insurance', NOT v_start, '916 owner flip');
  SELECT l.enabled, l.prev_enabled, l.actor_id INTO v_now, v_before, v_actor
    FROM public.platform_feature_log l
   WHERE l.feature_key = 'insurance'
   ORDER BY l.created_at DESC, l.id DESC LIMIT 1;
  IF (v_now IS DISTINCT FROM (NOT v_start)) THEN
    RAISE EXCEPTION '916 B: the log row does not carry the new state';
  END IF;
  IF (v_before IS DISTINCT FROM v_start) THEN
    RAISE EXCEPTION '916 B: the log row does not carry the state before the flip';
  END IF;
  IF v_actor IS DISTINCT FROM o THEN
    RAISE EXCEPTION '916 B: the log row does not carry the owner as the actor';
  END IF;

  -- and back the other way
  PERFORM public.set_platform_feature('insurance', v_start, '916 owner flip back');
  SELECT l.enabled, l.prev_enabled INTO v_now, v_before
    FROM public.platform_feature_log l
   WHERE l.feature_key = 'insurance'
   ORDER BY l.created_at DESC, l.id DESC LIMIT 1;
  IF (v_now IS DISTINCT FROM v_start)
     OR (v_before IS DISTINCT FROM (NOT v_start)) THEN
    RAISE EXCEPTION '916 B: the second flip did not record its transition';
  END IF;

  -- C. the 749 path writes the same record: the audit hangs off the row
  SELECT insurance_enabled INTO v_settings FROM public.insurance_settings WHERE id = 1;
  PERFORM public.owner_set_insurance_enabled(NOT v_settings, '916 owner 749');
  SELECT l.enabled, l.prev_enabled INTO v_now, v_before
    FROM public.platform_feature_log l
   WHERE l.feature_key = 'insurance'
   ORDER BY l.created_at DESC, l.id DESC LIMIT 1;
  IF (v_now IS DISTINCT FROM (NOT v_settings))
     OR (v_before IS DISTINCT FROM v_settings) THEN
    RAISE EXCEPTION '916 C: the 749 path did not record the transition (% -> %)', v_before, v_now;
  END IF;

  -- D. the code in the permission model
  IF NOT public._valid_permission('PLATFORM_FEATURE_TOGGLE') THEN
    RAISE EXCEPTION '916 D: PLATFORM_FEATURE_TOGGLE is not a valid permission';
  END IF;
  IF NOT public._owner_only_permission('PLATFORM_FEATURE_TOGGLE') THEN
    RAISE EXCEPTION '916 D: PLATFORM_FEATURE_TOGGLE is not owner-only';
  END IF;
  IF public._delegable_permission('PLATFORM_FEATURE_TOGGLE') THEN
    RAISE EXCEPTION '916 D: PLATFORM_FEATURE_TOGGLE is delegable';
  END IF;
  FOR r IN SELECT unnest(ARRAY['country','governorate','center','village']) AS lvl LOOP
    IF 'PLATFORM_FEATURE_TOGGLE' = ANY (public._level_default_permissions(r.lvl)) THEN
      RAISE EXCEPTION '916 D: the % level defaults carry PLATFORM_FEATURE_TOGGLE', r.lvl;
    END IF;
  END LOOP;

  PERFORM pg_temp.as_user(ca);
  IF public.has_permission('PLATFORM_FEATURE_TOGGLE', NULL) THEN
    RAISE EXCEPTION '916 D: a country admin holds PLATFORM_FEATURE_TOGGLE by default';
  END IF;
  -- the guard sits after the rules that decide whether this caller may be asking at
  -- all, and before the actor-dependent ones. So: asking to grant it to yourself is
  -- still refused as self-granting, and only then does the ownership refusal answer.
  -- This case fails if the guard is ever moved in front of the self-grant check.
  BEGIN
    PERFORM public.grant_admin_permission(ca, 'PLATFORM_FEATURE_TOGGLE', rg);
    RAISE EXCEPTION '916 D: a country admin granted PLATFORM_FEATURE_TOGGLE to himself';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Cannot grant a permission to yourself' THEN
      RAISE EXCEPTION '916 D: the self-grant was refused with %, expected the self-grant refusal', SQLERRM;
    END IF;
  END;

  -- and this case fails if the guard is ever moved behind the owner-only branch,
  -- which would answer a non-owner with the generic owner-only refusal instead
  BEGIN
    PERFORM public.grant_admin_permission(ga, 'PLATFORM_FEATURE_TOGGLE', rg);
    RAISE EXCEPTION '916 D: PLATFORM_FEATURE_TOGGLE was granted to an admin';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'PLATFORM_FEATURE_TOGGLE_IS_OWNERSHIP' THEN
      RAISE EXCEPTION '916 D: granting it was refused with %, expected PLATFORM_FEATURE_TOGGLE_IS_OWNERSHIP', SQLERRM;
    END IF;
  END;
  PERFORM pg_temp.as_user(o);
  IF NOT public.has_permission('PLATFORM_FEATURE_TOGGLE', NULL) THEN
    RAISE EXCEPTION '916 D: the owner does not hold PLATFORM_FEATURE_TOGGLE';
  END IF;

  -- and the owner cannot hand it to an admin: the switch is ownership, not a grant
  BEGIN
    PERFORM public.grant_admin_permission(ga, 'PLATFORM_FEATURE_TOGGLE', rg);
    RAISE EXCEPTION '916 D: the owner granted PLATFORM_FEATURE_TOGGLE to an admin';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'PLATFORM_FEATURE_TOGGLE_IS_OWNERSHIP' THEN
      RAISE EXCEPTION '916 D: the owner grant was refused with %, expected PLATFORM_FEATURE_TOGGLE_IS_OWNERSHIP', SQLERRM;
    END IF;
  END;
  IF EXISTS (SELECT 1 FROM public.admin_permission_grants
              WHERE admin_id = ga AND permission = 'PLATFORM_FEATURE_TOGGLE') THEN
    RAISE EXCEPTION '916 D: a refused grant left a row behind';
  END IF;

  -- the column is nullable on purpose: rows written before 916 keep the truth, which
  -- is that nothing recorded the previous state
  SELECT count(*) INTO n FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'platform_feature_log'
     AND column_name = 'prev_enabled' AND is_nullable = 'YES';
  IF n <> 1 THEN
    RAISE EXCEPTION '916 D: prev_enabled is missing or not nullable';
  END IF;
END $$;

ROLLBACK;
