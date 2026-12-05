-- 844: every permission code a function body or a policy hands to
-- has_permission, admin_has_permission or admin_has_row_permission must be in
-- _valid_permission().
--
-- has_permission() (651:68) returns false for a code outside that list before
-- it reads any grant, so a gate on such a code is closed for every non-owner
-- admin and no grant can open it. 813 shipped one (DISPATCH_MANUAL) and the
-- "an admin without the permission is FORBIDDEN" case passed for the wrong
-- reason: it would have passed for anyone. This test is the only thing between
-- the next typed code and that failure.
--
-- Scans every function in public (pg_proc.prosrc) and every policy
-- (pg_policies.qual and with_check), after stripping `--` comments. A bad code
-- fails with the object name and the code, not a count.
--
-- KNOWN_DEAD is the list of codes that are known to be wrong today, each with
-- the object it sits in and the migration that removes it. An entry is
-- removed in the PR that fixes it. An entry whose code is no longer found
-- fails the test too, so the list can only shrink and cannot go stale.
BEGIN;

DO $$
DECLARE
  -- (object, code): object is 'fn:<name>' or 'policy:<table>.<name>'
  known_dead text[][] := ARRAY[
    ARRAY['fn:assign_order_manual',                    'DISPATCH_MANUAL',        '842 drops the function'],
    ARRAY['policy:driver_locations.driver_locations_select', 'DELIVERY_LOCATION_VIEW', '843 removes the dead arm'],
    ARRAY['fn:update_service_booking_status',          'SERVICE_MANAGE',         '766 drops the arm (MEMBER_MODERATE stays)']
  ];
  re constant text :=
    '(?:admin_has_row_permission|admin_has_permission|has_permission)\s*\(\s*''([A-Za-z0-9_]+)''';
  r record;
  hit record;
  found_pairs text[] := ARRAY[]::text[];
  bad text[] := ARRAY[]::text[];
  scanned int := 0;
  i int;
  src text;
  pair text;
BEGIN
  -- Control 1: the pattern flags a made-up code and passes a real one.
  ASSERT (SELECT count(*) FROM regexp_matches(
            'x := public.admin_has_permission(''NOT_A_REAL_CODE'', NULL);', re, 'g')) = 1,
         '844 control: the pattern missed a plain literal';
  ASSERT (SELECT count(*) FROM regexp_matches(
            'USING (public.has_permission(''ORDER_VIEW''::text, NULL::uuid))', re, 'g')) = 1,
         '844 control: the pattern missed a deparsed ::text literal';
  ASSERT NOT public._valid_permission('NOT_A_REAL_CODE'),
         '844 control: _valid_permission accepted a made-up code';
  ASSERT public._valid_permission('ORDER_VIEW'),
         '844 control: _valid_permission rejected ORDER_VIEW';

  -- functions
  FOR r IN
    SELECT p.proname, p.prosrc
      FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.prokind IN ('f', 'p')
  LOOP
    src := regexp_replace(r.prosrc, '--[^\n]*', '', 'g');
    FOR hit IN SELECT g[1] AS code FROM regexp_matches(src, re, 'g') AS m(g) LOOP
      scanned := scanned + 1;
      IF NOT public._valid_permission(hit.code) THEN
        pair := 'fn:' || r.proname || '|' || hit.code;
        IF NOT pair = ANY (found_pairs) THEN found_pairs := found_pairs || pair; END IF;
      END IF;
    END LOOP;
  END LOOP;

  -- policies
  FOR r IN
    SELECT tablename, policyname,
           coalesce(qual, '') || ' ' || coalesce(with_check, '') AS body
      FROM pg_policies WHERE schemaname = 'public'
  LOOP
    FOR hit IN SELECT g[1] AS code FROM regexp_matches(r.body, re, 'g') AS m(g) LOOP
      scanned := scanned + 1;
      IF NOT public._valid_permission(hit.code) THEN
        pair := 'policy:' || r.tablename || '.' || r.policyname || '|' || hit.code;
        IF NOT pair = ANY (found_pairs) THEN found_pairs := found_pairs || pair; END IF;
      END IF;
    END LOOP;
  END LOOP;

  -- Control 2: the scan actually saw the codebase. A broken scan finds nothing.
  ASSERT scanned >= 20,
         '844 control: only ' || scanned || ' permission literals scanned; the scan is not reading the bodies';

  -- anything invalid and not known-dead fails, by name
  FOREACH pair IN ARRAY found_pairs LOOP
    IF NOT EXISTS (
      SELECT 1 FROM generate_subscripts(known_dead, 1) k
       WHERE known_dead[k][1] || '|' || known_dead[k][2] = pair) THEN
      bad := bad || pair;
    END IF;
  END LOOP;
  IF array_length(bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION '844: permission code outside _valid_permission() (object|code): %. has_permission() is always false for it, so the gate is closed for every non-owner admin. Use a code from _valid_permission(), or add it there on purpose.',
      array_to_string(bad, ', ');
  END IF;

  -- a known-dead entry that is no longer present must leave the list
  FOR i IN 1 .. array_length(known_dead, 1) LOOP
    IF NOT (known_dead[i][1] || '|' || known_dead[i][2]) = ANY (found_pairs) THEN
      RAISE EXCEPTION '844: KNOWN_DEAD entry % with code % is no longer in the database (%): remove it from this test.',
        known_dead[i][1], known_dead[i][2], known_dead[i][3];
    END IF;
  END LOOP;

  RAISE NOTICE '844 permission codes: all assertions passed (% literals scanned, % known-dead)',
    scanned, array_length(known_dead, 1);
END $$;

ROLLBACK;
