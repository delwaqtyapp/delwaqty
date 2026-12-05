-- 845: the region rules every regional admin gate rests on, asserted directly.
-- Read from the function bodies (356, 358, baseline), not from a comment:
--   _is_country_admin_uid: an active admin with a scope = 'descendants'
--     assignment on a region whose parent_region_id IS NULL. A NULL-parent
--     check, not a depth, and a 'self' assignment on a root does not count.
--   _admin_covers_region: 'self' covers exactly the assigned region;
--     'descendants' covers it and everything below it, found by a recursive walk
--     DOWN from the assigned region. Never the parent, never a sibling.
--   _admin_write_scope: owner true; inactive false; country admin true (even for
--     a NULL entity region); an admin with no assignment at all false for every
--     region ("unassigned admins get nothing"); otherwise a NULL region is false
--     and a real region is _admin_covers_region.
-- Tree: root R > A > A1, and root R > B. Called as `authenticated`.
BEGIN;

CREATE TEMP TABLE t845 (own uuid, ctry uuid, rself uuid, adesc uuid, aself uuid, una uuid, inact uuid,
                        r uuid, a uuid, a1 uuid, b uuid) ON COMMIT DROP;
INSERT INTO t845 SELECT gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid();

INSERT INTO auth.users(id, email)
  SELECT x, 'z845.' || k || '@example.invalid'
    FROM t845, LATERAL (VALUES ('own', own), ('ctry', ctry), ('rself', rself), ('adesc', adesc),
                               ('aself', aself), ('una', una), ('inact', inact)) AS v(k, x);

-- handle_new_user makes every row 'customer'; roles are an UPDATE
UPDATE public.users SET role = 'owner' WHERE id = (SELECT own FROM t845);
UPDATE public.users SET role = 'admin'
 WHERE id IN (SELECT ctry FROM t845 UNION SELECT rself FROM t845 UNION SELECT adesc FROM t845
              UNION SELECT aself FROM t845 UNION SELECT una FROM t845 UNION SELECT inact FROM t845);

INSERT INTO public.regions(id, code, type, name_ar, name_en)
  SELECT r, 'T845R', 'governorate', 'اختبار ٨٤٥ جذر', 'T845 root' FROM t845;
INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id)
  SELECT a, 'T845A', 'city', 'اختبار ٨٤٥ أ', 'T845 A', r FROM t845
  UNION ALL SELECT b, 'T845B', 'city', 'اختبار ٨٤٥ ب', 'T845 B', r FROM t845;
INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id)
  SELECT a1, 'T845A1', 'district', 'اختبار ٨٤٥ أ١', 'T845 A1', a FROM t845;

INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
  SELECT ctry, own, true, own FROM t845 UNION ALL SELECT rself, own, true, own FROM t845
  UNION ALL SELECT adesc, own, true, own FROM t845 UNION ALL SELECT aself, own, true, own FROM t845
  UNION ALL SELECT una, own, true, own FROM t845 UNION ALL SELECT inact, own, false, own FROM t845;

-- ctry: descendants on the root. rself: self on the root. adesc: descendants on A.
-- aself: self on A. inact: descendants on the root, but inactive. una: nothing.
INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
  SELECT ctry, r, 'descendants', own FROM t845 UNION ALL SELECT rself, r, 'self', own FROM t845
  UNION ALL SELECT adesc, a, 'descendants', own FROM t845 UNION ALL SELECT aself, a, 'self', own FROM t845
  UNION ALL SELECT inact, r, 'descendants', own FROM t845;

SELECT set_config('z845.' || k, x::text, true)
  FROM t845, LATERAL (VALUES ('own', own), ('ctry', ctry), ('rself', rself), ('adesc', adesc),
                             ('aself', aself), ('una', una), ('inact', inact),
                             ('r', r), ('a', a), ('a1', a1), ('b', b)) AS v(k, x);

CREATE TEMP TABLE r845 (who text, region text, ok boolean, country boolean) ON COMMIT DROP;
GRANT ALL ON r845 TO authenticated;

DO $$
DECLARE
  w text;
  g text;
  v_reg uuid;
  v_ok boolean;
  v_country boolean;
BEGIN
  ASSERT public._is_active_admin_uid(current_setting('z845.una')::uuid),
         '845 fixture: the unassigned admin must be an active admin before a refusal is asserted';
  ASSERT NOT public._is_active_admin_uid(current_setting('z845.inact')::uuid),
         '845 fixture: the inactive admin must be inactive';
  FOREACH w IN ARRAY ARRAY['own', 'ctry', 'rself', 'adesc', 'aself', 'una', 'inact'] LOOP
    PERFORM set_config('request.jwt.claims',
      json_build_object('sub', current_setting('z845.' || w), 'role', 'authenticated')::text, true);
    PERFORM set_config('request.jwt.claim.sub', current_setting('z845.' || w), true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    v_country := public._is_country_admin_uid(current_setting('z845.' || w)::uuid);
    FOREACH g IN ARRAY ARRAY['r', 'a', 'a1', 'b', 'null'] LOOP
      v_reg := CASE WHEN g = 'null' THEN NULL ELSE current_setting('z845.' || g)::uuid END;
      v_ok := public._admin_write_scope(v_reg);
      INSERT INTO r845 VALUES (w, g, v_ok, v_country);
    END LOOP;
    EXECUTE 'RESET ROLE';
  END LOOP;
END $$;

DO $$
DECLARE
  w text; g text; want boolean; got boolean;
  -- who -> the regions it must pass, in order r, a, a1, b, null
  m constant jsonb := '{
    "own":   [true,  true,  true,  true,  true ],
    "ctry":  [true,  true,  true,  true,  true ],
    "rself": [true,  false, false, false, false],
    "adesc": [false, true,  true,  false, false],
    "aself": [false, true,  false, false, false],
    "una":   [false, false, false, false, false],
    "inact": [false, false, false, false, false]
  }';
  regs constant text[] := ARRAY['r', 'a', 'a1', 'b', 'null'];
  i int;
BEGIN
  FOREACH w IN ARRAY ARRAY['own', 'ctry', 'rself', 'adesc', 'aself', 'una', 'inact'] LOOP
    FOR i IN 1 .. 5 LOOP
      g := regs[i];
      want := (m -> w ->> (i - 1))::boolean;
      SELECT ok INTO got FROM r845 WHERE who = w AND region = g;
      ASSERT got IS NOT DISTINCT FROM want,
        format('845: _admin_write_scope for %s on region %s = %s, expected %s', w, g, got, want);
    END LOOP;
  END LOOP;

  -- the country rule itself: a 'descendants' assignment on a parentless region,
  -- active admin only; 'self' on the same region does not make a country admin
  ASSERT (SELECT country FROM r845 WHERE who = 'ctry' LIMIT 1),
         '845: descendants on a parentless region must be a country admin';
  ASSERT NOT (SELECT country FROM r845 WHERE who = 'rself' LIMIT 1),
         '845: self on a parentless region must NOT be a country admin';
  ASSERT NOT (SELECT country FROM r845 WHERE who = 'adesc' LIMIT 1),
         '845: descendants on a child region must NOT be a country admin';
  ASSERT NOT (SELECT country FROM r845 WHERE who = 'inact' LIMIT 1),
         '845: an inactive admin must NOT be a country admin';
  ASSERT NOT (SELECT country FROM r845 WHERE who = 'una' LIMIT 1),
         '845: an unassigned admin must NOT be a country admin';

  RAISE NOTICE '845 admin region scope: all assertions passed (35 cases)';
END $$;

ROLLBACK;
