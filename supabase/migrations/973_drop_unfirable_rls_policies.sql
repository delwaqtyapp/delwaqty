-- 973: drop the RLS policies that can never fire
--
-- A row-security policy does nothing unless the role it names holds the
-- privilege for the policy's own command. These name roles that hold none, so
-- they have never run and never will: weight on every plan, and worse, a false
-- sense of cover for whoever reads the policy list next.
--
-- WHAT THIS FILE IS. The array below is a FLOOR, not an assertion about the
-- world. At run time the migration measures the database it is actually
-- connected to, and then:
--
--   * a dead policy that is NOT on the list -> refuse, and name it. Something
--     is dead that nobody predicted; stop before touching anything.
--   * a policy on the list that is ALIVE here -> leave it alone, and say so in
--     the output. It is not unfirable in this database, so there is nothing to
--     drop and nothing to fear.
--   * a policy on the list that is DEAD here -> drop it. That is the only thing
--     this migration ever drops.
--
-- That asymmetry is deliberate. The list was measured on the test chain, and
-- the test chain is not production: different migration history, a registry
-- that stops at 877, real shops, and ACLs nobody has dumped. A guard that
-- demanded the two match exactly would refuse on production for a reason that
-- has nothing to do with any policy being load-bearing. This one cannot drop
-- anything it did not expect, and it cannot refuse merely because an
-- environment has fewer dead policies than the probe found.
--
-- IT ALSO MOVES ONE PIN, deliberately. Two of the policies on the list sit on
-- public.reservations, and 471 pins that table's whole access surface as an md5
-- over every policy on it. Dropping them moves the pin, so this file re-pins
-- reservations in the same reviewed change, which is what 471's own comment asks
-- for ("a pin update is a deliberate, reviewed act"). It types no md5: the new
-- pin comes from public._cashier_policy_set_md5 at apply time, and the old one
-- is captured before the drop so the rollback can restore the exact value.
--
-- It restores the pin that DESCRIBES the state 973 found, not whatever happens to
-- be stored. If 471's pin for a table this file touches has already drifted when
-- this runs, the stored value is not the value that was right, and adopting it as
-- the baseline would make the rollback restore a state nobody ever pinned. So
-- that case refuses, before anything is dropped, and names the table and both
-- values. It also means this file cannot absorb an unrelated policy, RLS or grant
-- change into the value it records.
--
-- THE MEASUREMENT, for the record. A catalog query over pg_policy, expanding
-- each policy's roles (PUBLIC means anon and authenticated) and keeping the
-- rows where has_table_privilege(role, table, <the policy's own command>) is
-- false for every one of them. Run on the chain that carried this migration
-- (a throwaway probe branch whose tree was master d07d98d6 plus one test file;
-- pgTAP job 146082436111 of run 47649021902). That day: 360 policies on public
-- tables, 36 unfirable.
--
-- THE MEASUREMENT AND THE ARITHMETIC, all from the run that produced the list:
--   29  unfirable policies on public tables, measured with the test below
--        (table-level privilege OR any column privilege for SELECT, INSERT and
--        UPDATE; table-level only for DELETE, which has no column form)
--   -5  of those are the five insurance read policies 918 owns (allowed_extra
--        below), kept separate so this file is correct whether or not 918 has run
--   =24 policies on the list below, on 15 tables
--
-- ROWS THAT LEFT THE FIRST LIST, and why. The first list was measured with a
-- table-level-only test, so it counted policies as dead that fire through
-- COLUMN grants. Each of these is alive in this database and is NOT dropped:
--   cashier_devices|cashier_devices_owner_read|r
--   driver_obligations|driver_obligations_read_own|r
--   merchant_staff|merchant_staff_read|r
--   merchants|Merchants readable by signed-in users|r
--   products|Products are viewable by everyone|r
--   suggestions|admins select suggestions|r
--   suggestions|users select own suggestions|r
--
-- TWO POLICIES THAT LOOK LIKE THESE STAY: products "Merchant owners can manage
-- products" and service_providers "Admins can manage providers". They are
-- multi-command policies whose role holds some of those commands, so they do
-- fire for those writes. They are not on the list and must not be added to it.

-- ── the pin this file moves, captured before it moves ───────────────────────
-- 973 drops two dead insert policies on public.reservations, which 471 pins:
-- that table's pin hashes its whole access surface, so the drop moves it. What
-- is kept here is the pin computed from the state 973 found, before it dropped
-- anything, so the rollback restores the value that describes the pre-973 table
-- instead of recomputing one and hoping it matches. It is read, never typed, and
-- it is only recorded after it has been checked against the stored pin.
CREATE TABLE IF NOT EXISTS public.migration_973_pin_before (
  id boolean PRIMARY KEY DEFAULT true CHECK (id),
  applied_at timestamptz NOT NULL DEFAULT now(),
  pins_before text[] NOT NULL
);
ALTER TABLE public.migration_973_pin_before ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.migration_973_pin_before FROM PUBLIC, anon, authenticated;

DO $apply$
DECLARE
  expected text[] := ARRAY[
    'admin_management|admin_management owner delete|d',
    'admin_management|admin_management owner insert|a',
    'admin_management|admin_management owner update|w',
    'admin_permission_grants|admin_permission_grants owner delete|d',
    'admin_permission_grants|admin_permission_grants owner insert|a',
    'admin_permission_grants|admin_permission_grants owner update|w',
    'admin_region_assignments|admin_region_assignments owner delete|d',
    'admin_region_assignments|admin_region_assignments owner insert|a',
    'admin_region_assignments|admin_region_assignments owner update|w',
    'delivery_batches|delivery_batches_read_driver|r',
    'delivery_batches|delivery_batches_read_merchant|r',
    'driver_commission_accounts|driver_commission_read_own|r',
    'driver_commission_ledger|driver_commission_ledger_read_own|r',
    'driver_tips_ledger|driver_tips_read_own|r',
    'merchant_cash_balances|merchant_cash_balances_read_own|r',
    'merchant_cash_ledger|merchant_cash_ledger_read_own|r',
    'merchant_cash_payout_requests|merchant_cash_payout_requests_read_own|r',
    'reservations|res_user_create|a',
    'reservations|reservations_insert_own|a',
    'service_bookings|Users can create own bookings|a',
    'service_providers|Public can view available providers|r',
    'service_providers|service_providers_select_own|r',
    'settlement_requests|settlement_requests_read_own|r',
    'suggestions|admins insert suggestions|a'
  ];
  allowed_extra text[] := ARRAY[
    'driver_insurance_accounts|driver_insurance_account_read_own|r',
    'driver_insurance_ledger|driver_insurance_ledger_read_own|r',
    'driver_insurance_reservations|driver_insurance_reservations_read_own|r',
    'merchant_insurance_accounts|merchant_insurance_account_read_own|r',
    'merchant_insurance_ledger|merchant_insurance_ledger_read_own|r'
  ];
  live_dead text[];
  unexpected text[];
  kept text[];
  r record;
  n int := 0;
  pins_before text[] := ARRAY[]::text[];
  repinned text[];
  drift text;
  v_stored text;
  v_computed text;
BEGIN
  -- The dead set of THIS database, measured now. One row per dead policy, and
  -- the aggregate sits OUTSIDE the grouped select: aggregating the grouped rows
  -- themselves yields an array of arrays, whose elements render as '{...}' and
  -- match nothing on the list below.
  SELECT coalesce(array_agg(d ORDER BY d), ARRAY[]::text[]) INTO live_dead FROM (
    WITH pol AS (
      SELECT ns.nspname AS sch, c.relname AS tbl, c.oid AS reloid, p.polname, p.polcmd,
             CASE p.polcmd WHEN 'r' THEN ARRAY['SELECT'] WHEN 'a' THEN ARRAY['INSERT']
                           WHEN 'w' THEN ARRAY['UPDATE'] WHEN 'd' THEN ARRAY['DELETE']
                           ELSE ARRAY['SELECT','INSERT','UPDATE','DELETE'] END AS privs,
             CASE WHEN p.polroles = '{0}' THEN ARRAY['anon','authenticated']
                  ELSE (SELECT array_agg(pr.rolname::text) FROM pg_roles pr
                         WHERE pr.oid = ANY(p.polroles)
                           AND NOT pr.rolsuper AND NOT pr.rolbypassrls) END AS roles
        FROM pg_policy p
        JOIN pg_class c ON c.oid = p.polrelid
        JOIN pg_namespace ns ON ns.oid = c.relnamespace
       WHERE ns.nspname = 'public'),
    x AS (
      SELECT pol.*, ro.rolname AS rn,
             -- A role holds a privilege for the policy's own command if it holds it
             -- on the table OR on any column of it. has_table_privilege alone misses
             -- column grants: 556 grants authenticated SELECT(id) on merchants and
             -- products, 879 and 444 do the same on their tables, and 428 grants ten
             -- named columns on suggestions. A policy that fires for a column-granted
             -- read is NOT dead. DELETE has no column form, so it stays table-level.
             (SELECT array_agg(pv) FROM unnest(pol.privs) pv
               WHERE CASE pv
                       WHEN 'DELETE' THEN has_table_privilege(ro.rolname, pol.reloid, pv)
                       ELSE has_table_privilege(ro.rolname, pol.reloid, pv)
                            OR has_any_column_privilege(ro.rolname, pol.reloid, pv)
                     END) AS held
        FROM pol CROSS JOIN LATERAL unnest(pol.roles) ro(rolname))
    SELECT format('%s|%s|%s', tbl, polname, polcmd) AS d
      FROM x
     GROUP BY sch, tbl, polname, polcmd
    HAVING bool_and(held IS NULL)
  ) AS d;

  -- Anything dead that nobody predicted stops the migration.
  SELECT array_agg(l ORDER BY l) INTO unexpected
    FROM unnest(live_dead) l
   WHERE l <> ALL (expected) AND l <> ALL (allowed_extra);
  IF unexpected IS NOT NULL THEN
    RAISE EXCEPTION
      '973 refuses: % unfirable polic(ies) in this database are not on the list: %. Nothing was dropped. '
      'What to do: an unfirable policy outside this list means a table''s privileges changed without this migration knowing. '
      'Run the measurement in this file''s header, decide whether the policy belongs in a follow-up migration, and re-run this one unchanged.',
      cardinality(unexpected), unexpected;
  END IF;

  -- On the list but alive here: leave it, and say which.
  SELECT array_agg(e ORDER BY e) INTO kept
    FROM unnest(expected) e WHERE e <> ALL (live_dead);
  IF kept IS NOT NULL THEN
    RAISE NOTICE '973: % polic(ies) on the list are LIVE in this database and are left in place, not dropped: %',
      cardinality(kept), kept;
  END IF;

  -- The pins this migration is about to move: the pinned tables that carry a
  -- policy on the drop list. Captured before the drop, because afterwards the
  -- pre-973 state is gone and a rollback would have nothing to restore.
  --
  -- The value recorded is the pin COMPUTED from the state this migration found,
  -- not the value stored in the row. Those are the same on a healthy database,
  -- and when they are not, the stored pin was already stale: restoring it would
  -- put back a value that never described anything, and re-pinning over it would
  -- bury a drift nobody explained. So that refuses, before anything is dropped.
  IF to_regclass('public.cashier_policy_pins') IS NOT NULL THEN
    FOR r IN SELECT DISTINCT split_part(e, '|', 1) AS tbl
               FROM unnest(live_dead) e
              WHERE e = ANY (expected)
              ORDER BY 1 LOOP
      SELECT p.pin INTO v_stored
        FROM public.cashier_policy_pins p WHERE p.table_name = r.tbl;
      CONTINUE WHEN v_stored IS NULL;   -- not a pinned table: nothing to move

      v_computed := public._cashier_policy_set_md5(r.tbl);
      IF v_stored <> v_computed THEN
        RAISE EXCEPTION
          '973 refuses: 471''s pin for public.% had already drifted before this migration ran '
          '(stored %, this database computes %). Nothing was dropped. '
          'What to do: find what changed that table''s policies, RLS flags or anon/authenticated grants since 471 pinned it, '
          'decide whether that change was deliberate, and re-pin it in its own reviewed migration before running 973 again. '
          'This file will not adopt a drifted value as the state to restore to.',
          r.tbl, v_stored, v_computed;
      END IF;

      pins_before := pins_before || format('%s|%s', r.tbl, v_computed);
    END LOOP;
  END IF;

  -- Drop exactly the intersection: on the list AND dead here.
  FOR r IN
    SELECT split_part(e, '|', 1) AS tbl, split_part(e, '|', 2) AS pol
      FROM unnest(live_dead) e
     WHERE e = ANY (expected)
  LOOP
    EXECUTE format('DROP POLICY %I ON public.%I', r.pol, r.tbl);
    n := n + 1;
  END LOOP;
  RAISE NOTICE '973: dropped % polic(ies)', n;

  -- Re-pin what the drops moved. 471's pin is an md5 over a table's whole access
  -- surface, so a dropped policy is a deliberate change to it and the pin has to
  -- say so. This is the reviewed act 471 asks for, taken in the file that made
  -- the change.
  IF cardinality(pins_before) > 0 THEN
    INSERT INTO public.migration_973_pin_before(id, pins_before)
    VALUES (true, pins_before)
    ON CONFLICT (id) DO NOTHING;

    FOR r IN SELECT DISTINCT split_part(b, '|', 1) AS tbl FROM unnest(pins_before) b LOOP
      UPDATE public.cashier_policy_pins
         SET pin = public._cashier_policy_set_md5(r.tbl), pinned_at = now()
       WHERE table_name = r.tbl;
      repinned := repinned || r.tbl;
      RAISE NOTICE '973: re-pinned 471''s policy pin for public.% (a dropped policy moves it)', r.tbl;
    END LOOP;

    -- Postcheck: the tables this file re-pinned must not drift any more. It
    -- asserts only the tables it touched, so a drift elsewhere in the database
    -- is not this migration's to refuse, and it still fails if the re-pin did
    -- not take.
    SELECT string_agg(d, ', ' ORDER BY d) INTO drift
      FROM public.cashier_policy_pin_drift() d
     WHERE d = ANY (repinned);
    IF drift IS NOT NULL THEN
      RAISE EXCEPTION '973: 471 pin drift after the re-pin: %', drift;
    END IF;
  END IF;

  -- Postcheck: none of the dropped ones may still exist. Same shape as the
  -- measurement above, for the same reason.
  SELECT coalesce(array_agg(d ORDER BY d), ARRAY[]::text[]) INTO live_dead FROM (
    WITH pol AS (
      SELECT ns.nspname AS sch, c.relname AS tbl, c.oid AS reloid, p.polname, p.polcmd,
             CASE p.polcmd WHEN 'r' THEN ARRAY['SELECT'] WHEN 'a' THEN ARRAY['INSERT']
                           WHEN 'w' THEN ARRAY['UPDATE'] WHEN 'd' THEN ARRAY['DELETE']
                           ELSE ARRAY['SELECT','INSERT','UPDATE','DELETE'] END AS privs,
             CASE WHEN p.polroles = '{0}' THEN ARRAY['anon','authenticated']
                  ELSE (SELECT array_agg(pr.rolname::text) FROM pg_roles pr
                         WHERE pr.oid = ANY(p.polroles)
                           AND NOT pr.rolsuper AND NOT pr.rolbypassrls) END AS roles
        FROM pg_policy p
        JOIN pg_class c ON c.oid = p.polrelid
        JOIN pg_namespace ns ON ns.oid = c.relnamespace
       WHERE ns.nspname = 'public'),
    x AS (
      SELECT pol.*, ro.rolname AS rn,
             -- A role holds a privilege for the policy's own command if it holds it
             -- on the table OR on any column of it. has_table_privilege alone misses
             -- column grants: 556 grants authenticated SELECT(id) on merchants and
             -- products, 879 and 444 do the same on their tables, and 428 grants ten
             -- named columns on suggestions. A policy that fires for a column-granted
             -- read is NOT dead. DELETE has no column form, so it stays table-level.
             (SELECT array_agg(pv) FROM unnest(pol.privs) pv
               WHERE CASE pv
                       WHEN 'DELETE' THEN has_table_privilege(ro.rolname, pol.reloid, pv)
                       ELSE has_table_privilege(ro.rolname, pol.reloid, pv)
                            OR has_any_column_privilege(ro.rolname, pol.reloid, pv)
                     END) AS held
        FROM pol CROSS JOIN LATERAL unnest(pol.roles) ro(rolname))
    SELECT format('%s|%s|%s', tbl, polname, polcmd) AS d
      FROM x
     GROUP BY sch, tbl, polname, polcmd
    HAVING bool_and(held IS NULL)
  ) AS d;
  SELECT array_agg(l ORDER BY l) INTO unexpected
    FROM unnest(live_dead) l WHERE l = ANY (expected);
  IF unexpected IS NOT NULL THEN
    RAISE EXCEPTION '973 postcheck: still dead after the drops: %', unexpected;
  END IF;

  -- This migration must not change any privilege. If a later edit adds a grant,
  -- this catches it: table-level SELECT on suggestions stays absent, which is
  -- what keeps admin_notes, reviewed_at, reviewed_by and linked_url out of an
  -- owner's reach.
  IF has_table_privilege('authenticated', 'public.suggestions', 'SELECT') THEN
    RAISE EXCEPTION '973 postcheck: authenticated holds table-level SELECT on public.suggestions; this migration must not change grants';
  END IF;
END
$apply$;

-- ── no grant changes ─────────────────────────────────────────────────────────
-- An earlier draft granted SELECT on public.suggestions to authenticated, to
-- make "users select own suggestions" fire. That was wrong. 428 already grants
-- SELECT on ten named columns, which is what the owner read needs, and a
-- TABLE-level grant also exposes admin_notes, reviewed_at, reviewed_by and
-- linked_url on the owner's own rows: a row policy limits rows, not columns,
-- and 429 requires authenticated to be unable to read linked_url. That policy
-- was never dead in the first place, and it is not on the list above.
-- So this migration changes no privilege at all. It only drops policies that
-- cannot fire.
