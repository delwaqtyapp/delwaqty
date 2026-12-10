-- 1302: writes on the three admin tables are owner-only, and a country admin's
-- reads are scoped by the row.
--
-- WHAT THIS FILE CAN AND CANNOT SHOW, because a test that says "the policy
-- refused it" when the grant refused it is the defect this file exists to avoid:
--
--   * On a fresh supported chain `authenticated` holds NO write privilege on
--     these tables - 603:279-281 revoked all nine - so a direct write is refused
--     by the privilege system before any policy is consulted. Half 2 asserts
--     exactly that, and names it as the privilege refusal it is.
--   * To exercise the policies themselves, half 3 restores the three write
--     privileges inside this transaction and disables 534's `aa_owner_write_guard`
--     trigger, so RLS is the only control left. That is the only way to reach the
--     policy on this chain, and it is the assertion this file is for.
--   * Half 1 is the catalog: the shape of the policy set, which is what a
--     refusal cannot show and what the next commit that adds an unscoped policy
--     will fail.
--   * Half 4 is the read scope, which needs no grant changes.
--   * Half 5 is the owner, so a policy that refuses everyone is caught.
--
-- The premises are asserted before any refusal, so a fixture that is not a
-- country admin, or a scope that already includes the other root, fails loudly
-- instead of making every assertion below pass for the wrong reason.
--
-- Rolled back. Fixtures are named zz1302w.

BEGIN;

DO $$
DECLARE
  v_orig   text := current_user;
  v_owner  uuid := gen_random_uuid();
  v_admin1 uuid := gen_random_uuid();   -- country admin of root A
  v_admin2 uuid := gen_random_uuid();   -- country admin of root B
  v_roota  uuid := gen_random_uuid();
  v_a_child uuid := gen_random_uuid();
  v_a_grand uuid := gen_random_uuid();
  v_rootb  uuid := gen_random_uuid();
  v_state  text;
  v_err    text;
  v_rows   bigint;
  v_seen   bigint;
  v_bool   boolean;
  v_bad    text;
  v_fail   text[] := '{}';
BEGIN
  -- ── fixtures, as the connecting role ───────────────────────────────────────
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,  v_owner::text  || '@zz1302w.invalid'),
    (v_admin1, v_admin1::text || '@zz1302w.invalid'),
    (v_admin2, v_admin2::text || '@zz1302w.invalid')
    ON CONFLICT DO NOTHING;

  -- the signup trigger has created all three rows as customers; only roles move
  UPDATE public.users SET role = 'owner' WHERE id = v_owner;
  UPDATE public.users SET role = 'admin' WHERE id IN (v_admin1, v_admin2);

  INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id) VALUES
    (v_roota,   'zz1302w-a',  'country',     'zz1302w A',  'zz1302w A',  NULL),
    (v_a_child, 'zz1302w-a1', 'governorate', 'zz1302w A1', 'zz1302w A1', v_roota),
    (v_a_grand, 'zz1302w-a2', 'city',        'zz1302w A2', 'zz1302w A2', v_a_child),
    (v_rootb,   'zz1302w-b',  'country',     'zz1302w B',  'zz1302w B',  NULL);

  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by) VALUES
    (v_admin1, v_owner, true, v_owner),
    (v_admin2, v_owner, true, v_owner);

  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES
    (v_admin1, v_roota,   'descendants', v_owner),
    (v_admin2, v_a_child, 'descendants', v_owner),
    (v_admin2, v_rootb,   'descendants', v_owner);

  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id) VALUES
    (v_admin2, 'MEMBER_VIEW', v_owner, v_a_child),
    (v_admin2, 'ORDER_VIEW',  v_owner, v_rootb),
    (v_admin2, 'DRIVER_VIEW', v_owner, NULL);

  -- ── half 1: the object, from the catalog ───────────────────────────────────
  -- The same comparison the migration's postcheck makes, run from the test's own
  -- connection: every policy on the three tables against the exact text this file
  -- writes, including the roles it applies to. The comparison is a signature of
  -- each expression - its tokens in order, each annotated with its nesting depth,
  -- as token@depth, with whitespace and the `public.` qualifier normalised - so a
  -- policy recreated `TO public`, with a term added, or with its boolean
  -- structure reassociated fails here and in the postcheck.
  WITH expect(tablename, policyname, cmd, qual, chk) AS (
    VALUES
      ('admin_management', 'admin_management owner all', 'ALL',
       'public._is_owner_uid(auth.uid())', 'public._is_owner_uid(auth.uid())'),
      ('admin_permission_grants', 'admin_permission_grants owner all', 'ALL',
       'public._is_owner_uid(auth.uid())', 'public._is_owner_uid(auth.uid())'),
      ('admin_region_assignments', 'admin_region_assignments owner all', 'ALL',
       'public._is_owner_uid(auth.uid())', 'public._is_owner_uid(auth.uid())'),
      ('admin_region_assignments', 'admin_region_assignments country admin select', 'SELECT',
       'public._is_owner_uid(auth.uid()) OR (region_id IS NOT NULL AND public._is_country_admin_uid(auth.uid()) AND public._region_in_scope(auth.uid(), region_id))',
       ''),
      ('admin_permission_grants', 'admin_permission_grants country admin select', 'SELECT',
       'public._is_owner_uid(auth.uid()) OR (region_id IS NOT NULL AND public._is_country_admin_uid(auth.uid()) AND public._region_in_scope(auth.uid(), region_id))',
       ''),
      ('admin_management', 'admin_management self read', 'SELECT',
       'admin_id = auth.uid()', ''),
      ('admin_region_assignments', 'admin_region_assignments self read', 'SELECT',
       'admin_id = auth.uid()', '')
  ),
  expr AS (
    SELECT 'expected' AS side, e.tablename, e.policyname, e.cmd, NULL::text AS roles,
           e.qual AS expr, 'qual' AS col
      FROM expect e
    UNION ALL
    SELECT 'expected', e.tablename, e.policyname, e.cmd, NULL, e.chk, 'chk'
      FROM expect e
    UNION ALL
    SELECT 'actual', p.tablename, p.policyname, p.cmd::text, array_to_string(p.roles, ','),
           coalesce(p.qual, ''), 'qual'
      FROM pg_policies p
     WHERE p.schemaname = 'public'
       AND p.tablename IN ('admin_management', 'admin_permission_grants', 'admin_region_assignments')
    UNION ALL
    SELECT 'actual', p.tablename, p.policyname, p.cmd::text, array_to_string(p.roles, ','),
           coalesce(p.with_check, ''), 'chk'
      FROM pg_policies p
     WHERE p.schemaname = 'public'
       AND p.tablename IN ('admin_management', 'admin_permission_grants', 'admin_region_assignments')
  ),
  tok AS (
    SELECT x.side, x.tablename, x.policyname, x.cmd, x.roles, x.col, i.i AS pos, a.arr[i.i] AS tok,
           array_to_string(a.arr[1:(i.i - 1)], '') AS prefix
      FROM expr x
      CROSS JOIN LATERAL (
        SELECT string_to_array(
                 trim(regexp_replace(replace(lower(x.expr), 'public.', ''), '([(),])', ' \1 ', 'g')),
                 ' ') AS arr
      ) a
      CROSS JOIN LATERAL generate_subscripts(a.arr, 1) AS i(i)
     WHERE a.arr[i.i] <> ''
  ),
  sig AS (
    SELECT side, tablename, policyname, cmd, roles, col,
           string_agg(tok || '@' || (
             (length(prefix) - length(replace(prefix, '(', '')))
             - (length(prefix) - length(replace(prefix, ')', '')))
           ), ' ' ORDER BY pos) AS sig
      FROM tok
     GROUP BY side, tablename, policyname, cmd, roles, col
  ),
  per_policy AS (
    SELECT side, tablename, policyname,
           max(cmd) AS cmd, max(roles) AS roles,
           max(sig) FILTER (WHERE col = 'qual') AS qual,
           max(sig) FILTER (WHERE col = 'chk')  AS chk
      FROM sig
     GROUP BY side, tablename, policyname
  )
  SELECT string_agg(
           format('%s.%s %s', coalesce(n.tablename, a.tablename), coalesce(n.policyname, a.policyname),
             CASE
               WHEN n.tablename IS NULL THEN 'is on the table and this file does not create it'
               WHEN a.tablename IS NULL THEN 'is created by this file and is not on the table'
               WHEN a.cmd IS DISTINCT FROM n.cmd THEN 'has cmd ' || a.cmd || ', expected ' || n.cmd
               WHEN a.roles IS DISTINCT FROM 'authenticated' THEN
                 'applies to roles {' || coalesce(a.roles, '') || '}, expected {authenticated}'
               WHEN a.qual IS DISTINCT FROM n.qual THEN
                 'USING is ' || coalesce(nullif(a.qual, ''), '<none>') || ', expected ' || coalesce(nullif(n.qual, ''), '<none>')
               ELSE 'WITH CHECK is ' || coalesce(nullif(a.chk, ''), '<none>') || ', expected ' || coalesce(nullif(n.chk, ''), '<none>')
             END), ' | ')
    INTO v_bad
    FROM (SELECT * FROM per_policy WHERE side = 'expected') n
    FULL JOIN (SELECT * FROM per_policy WHERE side = 'actual') a
      ON a.tablename = n.tablename AND a.policyname = n.policyname
   WHERE n.tablename IS NULL
      OR a.tablename IS NULL
      OR a.cmd IS DISTINCT FROM n.cmd
      OR a.roles IS DISTINCT FROM 'authenticated'
      OR a.qual IS DISTINCT FROM n.qual
      OR a.chk IS DISTINCT FROM n.chk;
  IF v_bad IS NOT NULL THEN
    v_fail := v_fail || format('1302: a policy on an admin table is not the one this file writes: %s', v_bad);
  END IF;

  -- 603 revoked the nine write privileges from authenticated, so this is the
  -- state the chain ships. Asserted so that a later re-grant is visible here.
  SELECT count(*) INTO v_seen
    FROM unnest(ARRAY['INSERT','UPDATE','DELETE']) v
    CROSS JOIN unnest(ARRAY['public.admin_management',
                            'public.admin_permission_grants',
                            'public.admin_region_assignments']) t
   WHERE has_table_privilege('authenticated', t, v);
  IF v_seen <> 0 THEN
    v_fail := v_fail || format('1302: authenticated holds %s of the 9 write privileges 603 revoked on the three tables - half 2 is then measuring the grant, not the policy, and half 3 restores them anyway', v_seen);
  END IF;

  -- ── half 2: the belt, as the chain ships it ────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', v_admin1::text, true);
  PERFORM set_config('role', 'authenticated', true);

  -- premises: a refusal below only means something if these hold
  SELECT public._is_country_admin_uid(auth.uid()) INTO v_bool;
  IF v_bool IS DISTINCT FROM true THEN
    v_fail := v_fail || '1302: premise failed - the fixture is not a country admin, so every refusal below proves nothing';
  END IF;
  SELECT public._region_in_scope(auth.uid(), v_a_child) INTO v_bool;
  IF v_bool IS DISTINCT FROM true THEN
    v_fail := v_fail || '1302: premise failed - the child region is not in the fixture admin''s scope, so the read half would pass by hiding everything';
  END IF;
  SELECT public._region_in_scope(auth.uid(), v_rootb) INTO v_bool;
  IF v_bool IS DISTINCT FROM false THEN
    v_fail := v_fail || '1302: premise failed - the other root is already in scope, so the scoping is not what this file is testing';
  END IF;

  v_state := NULL; v_err := NULL;
  BEGIN
    INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
    VALUES (v_admin1, v_rootb, 'descendants', v_admin1);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_fail := v_fail || format('1302: a country admin of root A could INSERT a descendants assignment on root B (state %s, error %s)',
                               coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  ELSIF v_err NOT LIKE '%permission denied for table%' THEN
    v_fail := v_fail || format('1302: the insert was refused, but not by the privilege system this chain ships (%s) - that is a different control than the one half 2 describes', v_err);
  END IF;

  -- ── half 3: the braces, with the grant restored and the trigger off ────────
  -- 534's trigger would refuse this before RLS was consulted, so it is disabled
  -- for the length of the transaction. Both are restored below and rolled back.
  PERFORM set_config('role', v_orig, true);
  GRANT INSERT, UPDATE, DELETE ON public.admin_management TO authenticated;
  GRANT INSERT, UPDATE, DELETE ON public.admin_permission_grants TO authenticated;
  GRANT INSERT, UPDATE, DELETE ON public.admin_region_assignments TO authenticated;
  ALTER TABLE public.admin_management DISABLE TRIGGER aa_owner_write_guard;
  ALTER TABLE public.admin_permission_grants DISABLE TRIGGER aa_owner_write_guard;
  ALTER TABLE public.admin_region_assignments DISABLE TRIGGER aa_owner_write_guard;

  PERFORM set_config('role', 'authenticated', true);

  v_state := NULL; v_err := NULL;
  BEGIN
    INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
    VALUES (v_admin1, v_rootb, 'descendants', v_admin1);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_fail := v_fail || format('1302: with the grant restored, a country admin of root A could INSERT a descendants assignment on root B (state %s, error %s) - the widening path is open',
                               coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  ELSIF v_err NOT LIKE '%row-level security%' THEN
    v_fail := v_fail || format('1302: the insert was refused, but not by the policy (%s)', v_err);
  END IF;

  v_state := NULL; v_err := NULL;
  BEGIN
    INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
    VALUES (v_admin1, 'ADMIN_ROLE_ASSIGN', v_admin1, NULL);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_fail := v_fail || format('1302: with the grant restored, a country admin could INSERT a permission grant for themselves (state %s, error %s)',
                               coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  ELSIF v_err NOT LIKE '%row-level security%' THEN
    v_fail := v_fail || format('1302: the self-grant was refused, but not by the policy (%s)', v_err);
  END IF;

  v_state := NULL; v_rows := -1;
  BEGIN
    UPDATE public.admin_management SET is_active = false WHERE admin_id = v_admin2;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1302: the UPDATE on admin_management raised %s (%s) instead of updating zero rows', v_state, v_err);
  ELSIF v_rows <> 0 THEN
    v_fail := v_fail || format('1302: a country admin could UPDATE another admin''s management row (%s rows)', v_rows);
  END IF;

  v_state := NULL; v_rows := -1;
  BEGIN
    DELETE FROM public.admin_management WHERE admin_id = v_admin2;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1302: the DELETE on admin_management raised %s (%s)', v_state, v_err);
  ELSIF v_rows <> 0 THEN
    v_fail := v_fail || format('1302: a country admin could DELETE another admin''s management row (%s rows)', v_rows);
  END IF;

  -- ── half 4: reads, scoped by the row ───────────────────────────────────────
  SELECT count(*) INTO v_seen FROM public.admin_region_assignments;
  IF v_seen <> 2 THEN
    v_fail := v_fail || format('1302: a country admin of root A sees %s assignment rows, expected 2 (their own root-A row and the root-A child row) - root B must not be visible', v_seen);
  END IF;
  SELECT count(*) INTO v_seen FROM public.admin_region_assignments WHERE region_id = v_rootb;
  IF v_seen <> 0 THEN
    v_fail := v_fail || format('1302: a country admin of root A can read %s assignment rows on root B', v_seen);
  END IF;
  SELECT count(*) INTO v_seen FROM public.admin_permission_grants;
  IF v_seen <> 1 THEN
    v_fail := v_fail || format('1302: a country admin of root A sees %s grant rows, expected 1 (the root-A child row); root B and the unscoped row must not be visible', v_seen);
  END IF;
  SELECT count(*) INTO v_seen FROM public.admin_management;
  IF v_seen <> 1 THEN
    v_fail := v_fail || format('1302: a country admin of root A sees %s management rows, expected 1 (their own self-read)', v_seen);
  END IF;

  -- ── half 5: the owner does all of it ───────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  v_state := NULL;
  BEGIN
    INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
    VALUES (v_owner, v_rootb, 'descendants', v_owner);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1302: the owner could not INSERT an assignment (state %s, error %s) - a policy that refuses everyone would pass every assertion above', v_state, v_err);
  END IF;

  v_state := NULL; v_rows := -1;
  BEGIN
    UPDATE public.admin_management SET is_active = true WHERE admin_id = v_admin2;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1302: the owner could not UPDATE admin_management (state %s, error %s)', v_state, v_err);
  ELSIF v_rows <> 1 THEN
    v_fail := v_fail || format('1302: the owner''s UPDATE affected %s rows, expected 1', v_rows);
  END IF;

  SELECT count(*) INTO v_seen FROM public.admin_region_assignments;
  IF v_seen <> 4 THEN
    v_fail := v_fail || format('1302: the owner sees %s assignment rows, expected 4', v_seen);
  END IF;
  SELECT count(*) INTO v_seen FROM public.admin_permission_grants;
  IF v_seen <> 3 THEN
    v_fail := v_fail || format('1302: the owner sees %s grant rows, expected 3', v_seen);
  END IF;
  SELECT count(*) INTO v_seen FROM public.admin_management;
  IF v_seen <> 2 THEN
    v_fail := v_fail || format('1302: the owner sees %s management rows, expected 2', v_seen);
  END IF;

  -- ── back to the connecting role: restore what half 3 changed, then check ───
  PERFORM set_config('role', v_orig, true);
  ALTER TABLE public.admin_management ENABLE TRIGGER aa_owner_write_guard;
  ALTER TABLE public.admin_permission_grants ENABLE TRIGGER aa_owner_write_guard;
  ALTER TABLE public.admin_region_assignments ENABLE TRIGGER aa_owner_write_guard;
  REVOKE INSERT, UPDATE, DELETE ON public.admin_management FROM authenticated;
  REVOKE INSERT, UPDATE, DELETE ON public.admin_permission_grants FROM authenticated;
  REVOKE INSERT, UPDATE, DELETE ON public.admin_region_assignments FROM authenticated;

  SELECT count(*) INTO v_seen FROM public.admin_management WHERE admin_id = v_admin2 AND is_active;
  IF v_seen <> 1 THEN
    v_fail := v_fail || '1302: the country admin''s UPDATE or DELETE changed admin_management after all - zero rows reported, but the row is not what it was';
  END IF;
  SELECT count(*) INTO v_seen
    FROM public.admin_region_assignments WHERE admin_id = v_admin1 AND region_id = v_rootb;
  IF v_seen <> 0 THEN
    v_fail := v_fail || '1302: the country admin''s refused insert left a row behind';
  END IF;

  IF array_length(v_fail, 1) IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'assert_failure',
      MESSAGE = format('1302: %s assertion(s) failed', array_length(v_fail, 1)),
      DETAIL  = array_to_string(v_fail, E'\n');
  END IF;
END
$$;

ROLLBACK;
