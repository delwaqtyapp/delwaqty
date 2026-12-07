-- Run after 1007. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1007: _ops_scope_region must refuse to guess which root region a region-less
-- entity belongs to. Proves:
--   A. the file starts from a database with exactly one root region, so the
--      assertions below are about the mapping and not about today's data;
--   B. with one root, NULL still resolves to it - the behaviour every scoped
--      policy depends on is unchanged, and this is the assertion that would fail
--      if the fix had replaced the mapping instead of guarding it;
--   C. an explicit region is returned unchanged and does not read the table;
--   D. with a second root present, NULL raises; the message starts with the code
--      SCOPE_UNRESOLVED so a client can classify it, names the function so a log
--      line can be found from it, says how many roots it found, and names both of
--      them by id - the person mid-deploy has to know which rows to look at, and
--      an unnamed refusal is not usable;
--   E. the refusal is about the absence of a single root, not about the function:
--      with two roots present, an explicit region still passes through, so nothing
--      that passes a region today breaks on the day someone adds a second root;
--   F. once the second root is gone, NULL resolves again.
--
-- The second root is inserted inside this file's transaction and removed before the
-- end of it. The rollback at the bottom is the guarantee; the delete in F is there
-- so the assertions run in the order a reader expects, not as the safety net.
--
-- 1007's own preflight - refusing to run before 361, and refusing to overwrite a
-- definition it does not recognise - is not exercised here, because it needs the
-- function absent or replaced and this file must leave both alone. It is proved by
-- running the migration in those two states and reading the refusal.

BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  v_roots uuid[];
  v_root uuid;
  v_new uuid := gen_random_uuid();
  v_out uuid;
  v_err text;
  v_state text;
BEGIN
  SELECT array_agg(r.id ORDER BY r.created_at, r.id) INTO v_roots
    FROM public.regions r WHERE r.parent_region_id IS NULL;

  ASSERT v_roots IS NOT NULL AND array_length(v_roots, 1) = 1,
    'A: this test needs exactly one root region to start from, found '
    || coalesce(array_length(v_roots, 1)::text, 'none')
    || ' - if a second root now exists on this database, that is the condition 1007 refuses on and this file needs to say so instead';
  v_root := v_roots[1];

  -- B. the single-root mapping is unchanged
  v_out := public._ops_scope_region(NULL);
  ASSERT v_out IS NOT DISTINCT FROM v_root,
    'B: with one root, NULL must still resolve to it (' || v_root::text || '), got ' || coalesce(v_out::text, 'NULL');

  -- C. an explicit region passes through untouched
  v_out := public._ops_scope_region(v_root);
  ASSERT v_out IS NOT DISTINCT FROM v_root,
    'C: an explicit region must be returned unchanged, got ' || coalesce(v_out::text, 'NULL');

  -- D. a second root makes the mapping ambiguous and the function must refuse
  -- 1081 puts a DEFERRABLE single-root constraint on public.regions. Deferring it is
  -- what lets this case build the two-root state it proves the refusal with; without
  -- 1081 the constraint is absent and there is nothing to defer, which is why the
  -- deferral is guarded rather than assumed. It is not a way to keep a second root:
  -- the check runs at commit, and 1081's own test proves that by forcing it early.
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conname = 'regions_single_root'
                AND conrelid = 'public.regions'::regclass) THEN
    SET CONSTRAINTS regions_single_root DEFERRED;
  END IF;
  INSERT INTO public.regions(id, code, parent_region_id, country_code, type, name_ar, name_en)
  VALUES (v_new, 'TEST-ROOT-' || substr(v_new::text, 1, 8), NULL, 'EG', 'country',
          'جذر اختبار', 'Test second root');

  BEGIN
    v_out := public._ops_scope_region(NULL);
    ASSERT false,
      'D: with two root regions, _ops_scope_region(NULL) must raise and instead returned '
      || coalesce(v_out::text, 'NULL') || ' - that is the silent pick this file exists to remove';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_err = MESSAGE_TEXT, v_state = RETURNED_SQLSTATE;
    ASSERT v_state = 'P0001',
      'D: the refusal must be a plain raise (P0001), got ' || coalesce(v_state, 'NULL');
    ASSERT v_err LIKE 'SCOPE_UNRESOLVED:%',
      'D: the refusal must start with the code so a client can classify it, got: ' || v_err;
    ASSERT v_err LIKE '%ops_scope_region%',
      'D: the refusal must name the function so it can be found from a log line, got: ' || v_err;
    ASSERT v_err LIKE '%2 root regions%',
      'D: the refusal must say how many roots it found, got: ' || v_err;
    ASSERT v_err LIKE '%' || v_root::text || '%',
      'D: the refusal must name the existing root ' || v_root::text || ', got: ' || v_err;
    ASSERT v_err LIKE '%' || v_new::text || '%',
      'D: the refusal must name the second root ' || v_new::text || ', got: ' || v_err;
  END;

  -- E. the refusal is about the absence of a single root, not about the function
  v_out := public._ops_scope_region(v_root);
  ASSERT v_out IS NOT DISTINCT FROM v_root,
    'E: an explicit region must still pass through with two roots present, got ' || coalesce(v_out::text, 'NULL');

  -- F. the mapping returns once the ambiguity is gone
  DELETE FROM public.regions WHERE id = v_new;
  v_out := public._ops_scope_region(NULL);
  ASSERT v_out IS NOT DISTINCT FROM v_root,
    'F: with one root again, NULL must resolve to it (' || v_root::text || '), got ' || coalesce(v_out::text, 'NULL');
END $$;
ROLLBACK;
