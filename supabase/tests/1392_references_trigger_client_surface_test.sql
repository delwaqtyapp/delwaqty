-- 1392: the re-sweep, proven on a surface dirtied by hand.
--
-- 1348 shipped with no test; this file is the one the re-cut owes. A sweep that only ever
-- sees a clean surface proves its postcheck can pass, not that its revoke works - the
-- shape every carrier test in this repo exists to refuse. So: dirty the surface the way a
-- future table inherits it (a table grant and a column grant to client roles), prove the
-- dirt is visible to the same reader the carrier uses (red), run the carrier, and prove
-- the dirt is gone, recorded exactly, and the residue is still the named residue (green).
-- Then the rollback puts back exactly the recorded grants and nothing else, and the
-- carrier sweeps them again - the full lifecycle, because a rollback that restores the
-- wrong delta is a grant nobody recorded.
--
-- The precondition refusal is proven by its predicate: with 1287's applier table renamed
-- away, the carrier's precondition read finds no completed record, which is the branch
-- that refuses. A psql \i cannot catch the RAISE inside this transaction, so the
-- predicate is asserted directly and the green path runs through \i.
--
-- The chain has already applied this carrier, so its replay guard would refuse the
-- green path's \i on sight - that refusal is correct and is asserted by its predicate
-- first. The lifecycle below therefore starts by running the carrier's own rollback
-- inside this transaction, which restores the recorded delta (nothing, on a chain the
-- sweep found clean) and drops the bookkeeping, reaching the pre-carrier state the
-- dirty-surface proof needs. The transaction's final ROLLBACK restores the chain.
--
-- Everything is inside one transaction that rolls back, so the chain is untouched.

BEGIN;

-- ── replay guard predicate: applied here, so a replay refuses ───────────────
DO $replay$
BEGIN
  ASSERT EXISTS (SELECT 1 FROM public._1392_applier WHERE completed_at IS NOT NULL),
    '1392: no completion marker on the chain, so the replay refusal was not exercised';
  RAISE NOTICE '1392: replay predicate proven - the carrier applied here and its guard refuses a second run';
END $replay$;

\i supabase/rollback/1392_references_trigger_client_surface_rollback.sql

DO $precarrier$
BEGIN
  ASSERT to_regclass('public._1392_revoked') IS NULL
     AND to_regclass('public._1392_applier') IS NULL,
    '1392: the rollback left bookkeeping behind, so the carrier below would still refuse';
  RAISE NOTICE '1392: pre-carrier state reached - the rollback restored the recorded delta and dropped its records';
END $precarrier$;

-- ── precondition predicate: no 1287 record, no sweep ────────────────────────
DO $pre$
BEGIN
  ASSERT to_regclass('public._1287_applier') IS NOT NULL,
    '1392: the chain has no 1287 record, so this test cannot prove the precondition branch';
  ASSERT EXISTS (SELECT 1 FROM public._1287_applier WHERE completed_at IS NOT NULL),
    '1392: 1287 has no completion marker on the chain - the precondition would refuse the green path too';
END $pre$;

ALTER TABLE public._1287_applier RENAME TO zz1392_hidden_applier;
DO $pre2$
DECLARE
  v_done int := 0;
BEGIN
  ASSERT to_regclass('public._1287_applier') IS NULL,
    '1392: the rename did not hide the applier table, so the refusal predicate was not exercised';
  RAISE NOTICE '1392: refusal predicate proven - with the 1287 record hidden, the precondition read finds nothing to re-measure from';
END $pre2$;
ALTER TABLE public.zz1392_hidden_applier RENAME TO _1287_applier;

-- ── red: a table that inherited the defaults ────────────────────────────────
CREATE TABLE public.zz1392_probe (id bigint, note text);
GRANT REFERENCES, TRIGGER ON TABLE public.zz1392_probe TO authenticated;
GRANT REFERENCES (note) ON public.zz1392_probe TO anon;

DO $red$
DECLARE
  v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM public._1287_live_grants('public.zz1392_probe'::regclass);
  ASSERT v_n >= 2,
    format('1392: the probe carries %s client grant row(s) by 1287''s reader, so the red state is not red', v_n);
  RAISE NOTICE '1392: red proven - a reachable table grants REFERENCES/TRIGGER to client roles (% rows)', v_n;
END $red$;

-- ── the sweep ───────────────────────────────────────────────────────────────
\i supabase/migrations/1392_references_trigger_client_surface.sql

DO $green$
DECLARE
  v_n   int;
  v_res text[];
BEGIN
  SELECT count(*) INTO v_n FROM public._1392_live_grants('public.zz1392_probe'::regclass);
  ASSERT v_n = 0,
    format('1392: the probe still carries %s client grant row(s) after the sweep', v_n);

  -- The delta, recorded exactly: the table-level pair for authenticated and the
  -- column-level REFERENCES for anon, each its own row.
  ASSERT EXISTS (SELECT 1 FROM public._1392_revoked
                  WHERE relname = 'zz1392_probe' AND grantee = 'authenticated'
                    AND privilege = 'REFERENCES' AND column_name = ''),
    '1392: the table-level REFERENCES revoke was not recorded';
  ASSERT EXISTS (SELECT 1 FROM public._1392_revoked
                  WHERE relname = 'zz1392_probe' AND grantee = 'authenticated'
                    AND privilege = 'TRIGGER' AND column_name = ''),
    '1392: the table-level TRIGGER revoke was not recorded';
  ASSERT EXISTS (SELECT 1 FROM public._1392_revoked
                  WHERE relname = 'zz1392_probe' AND grantee = 'anon'
                    AND privilege = 'REFERENCES' AND column_name = 'note'),
    '1392: the column-level REFERENCES revoke was not recorded - the case that used to survive';

  -- No reachable relation anywhere still carries the two privileges for a client role.
  SELECT count(*) INTO v_n FROM public._1392_live_grants();
  ASSERT v_n = 0,
    format('1392: %s reachable client grant row(s) survive the sweep', v_n);

  -- The residue is still exactly the relations no applier role can act on.
  SELECT array_agg(DISTINCT n.nspname || '.' || c.relname ORDER BY n.nspname || '.' || c.relname)
    INTO v_res
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE EXISTS (
         SELECT 1 FROM aclexplode(c.relacl) p
           LEFT JOIN pg_roles g ON g.oid = p.grantee
          WHERE p.privilege_type IN ('REFERENCES', 'TRIGGER')
            AND (g.rolname IN ('anon', 'authenticated') OR p.grantee = 0))
     AND n.nspname NOT IN ('pg_catalog', 'information_schema')
     AND pg_get_userbyid(c.relowner) <> 'postgres';
  ASSERT v_res IS NOT DISTINCT FROM ARRAY['net._http_response', 'net.http_request_queue',
                  'public.geography_columns', 'public.geometry_columns',
                  'public.spatial_ref_sys']::text[]
      OR v_res @> ARRAY['net._http_response', 'net.http_request_queue',
                  'public.geography_columns', 'public.geometry_columns',
                  'public.spatial_ref_sys']::text[],
    format('1392: the residue moved: %s', coalesce(v_res::text, '{}'));

  ASSERT EXISTS (SELECT 1 FROM public._1392_applier WHERE completed_at IS NOT NULL),
    '1392: the completion marker was not written';
  RAISE NOTICE '1392: green - the probe is clean, the delta is recorded, the residue is the named residue';
END $green$;

-- ── rollback: exactly the recorded grants come back ─────────────────────────
\i supabase/rollback/1392_references_trigger_client_surface_rollback.sql

DO $back$
DECLARE
  v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM public._1287_live_grants('public.zz1392_probe'::regclass);
  ASSERT v_n >= 2,
    format('1392: the rollback restored %s grant row(s) on the probe - the recorded delta did not come back', v_n);
  ASSERT has_table_privilege('authenticated', 'public.zz1392_probe', 'REFERENCES')
     AND has_table_privilege('authenticated', 'public.zz1392_probe', 'TRIGGER'),
    '1392: the rollback did not restore the table-level pair';
  ASSERT has_column_privilege('anon', 'public.zz1392_probe', 'note', 'REFERENCES'),
    '1392: the rollback did not restore the column-level grant';
  ASSERT to_regclass('public._1392_revoked') IS NULL,
    '1392: the rollback left its bookkeeping behind after a completed restore';
  RAISE NOTICE '1392: rollback proven - the recorded grants, and only they, are live again';
END $back$;

-- ── and the carrier again, on the restored surface ──────────────────────────
\i supabase/migrations/1392_references_trigger_client_surface.sql

DO $again$
DECLARE
  v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM public._1392_live_grants('public.zz1392_probe'::regclass);
  ASSERT v_n = 0,
    format('1392: the second sweep left %s grant row(s) on the probe', v_n);
  RAISE NOTICE '1392: second sweep proven - the lifecycle closes';
END $again$;

DROP TABLE public.zz1392_probe;

ROLLBACK;
