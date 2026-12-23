-- 1419: no API role can TRUNCATE a table in public, and no client can rewrite or delete a POS money row.
--
-- P3, THE ONE THAT IS LIVE TODAY. TRUNCATE is not subject to row-level security: RLS filters rows on
-- SELECT, INSERT, UPDATE and DELETE, and a TRUNCATE runs under the table privilege alone. 000_baseline
-- grants TRUNCATE on 95 tables in public to anon or authenticated - the money tables among them:
-- admin_receiving_wallets, financial_receiving_accounts, platform_settlements, orders, order_items,
-- payment_transactions, merchant_ledger, driver_earnings, pos_sales, platform_receiving_accounts.
-- A further 31 public tables carry TRUNCATE for postgres or service_role only, and that half is the
-- server side's own privilege rather than a client grant; 95 + 31 = 126, which is the any-role count and
-- not the client-exposed one. PostgREST has no verb that maps to TRUNCATE, so the API path is closed
-- today and the grant is inert there. It is not inert anywhere else: any SQL session that authenticates
-- as anon or authenticated has a one-statement wipe of the money model that every policy in this
-- database would otherwise prevent.
--
-- WHY A SWEEP AND NOT A LIST. The tables named in the report are the ones a reader happened to look at.
-- The grant is a baseline-wide default, so the fix has to be a census: every table in public where anon
-- or authenticated actually holds TRUNCATE, found in the catalog at apply time. The log table below
-- records exactly what was taken, so the rollback restores those grants and only those.
--
-- WHY THIS FILE IS AMENDED RATHER THAN SUPERSEDED, AND WHAT THAT RESTS ON. The rule is that a migration
-- which has been applied is never edited, because the applier records a version and its statements with no
-- checksum and refuses an already-recorded version without comparing the file to what ran - so an edit in
-- place is invisible to any database that already ran the old text. The rule's precondition is that such a
-- database exists. It does not, and it cannot, as of 2026-12-23 03:48 EET, and each fact below carries
-- how it was measured, when, and where the measurement is recorded, because a claim about the world ages
-- and a reader a month out has to re-check it rather than trust it:
--   * production's registry high-water is 1406. That is a read of supabase_migrations.schema_migrations -
--     721 rows - taken in the 09:00 EET session of 2026-12-22 and anchored to a2ea6f919; it is recorded at
--     docs/MIGRATION_NUMBERS.md under THE LINE, which also prints the query. This file is 1419, so
--     production cannot have applied it.
--   * this file reached master at 03:29 EET on 2026-12-23. Nothing in this repository applies migrations to
--     any environment: every file under .github/workflows/ was read on 2026-12-23 and none invokes
--     tool/apply_migration.py against a real environment, and harness-suites.yml runs the chain against a
--     template URL rather than a deployment.
--   * staging has a 434 row - verified read-only on 2026-11-25 and recorded at docs/migration-deployment.md
--     under "Before applying anything" and "Staging" - so 442 and 443 abort there by design and it cannot
--     take this file at all until it is rebuilt from 000_baseline.sql plus the full chain. A rebuild runs
--     the text this file carries now.
-- So the set of databases carrying the earlier text is empty rather than unproven, and with that
-- precondition absent the edit is the only shape that makes a fresh apply correct. A rule that exists to
-- prevent silent divergence should not force a knowingly wrong fresh apply when the divergence it guards
-- against cannot exist.
--
-- **THE SIGNAL, BECAUSE THIS IS THE ONE PLACE WHERE AN OPERATOR'S READING OF A REFUSAL DECIDES WHETHER THIS
-- IS SAFE.** An apply refused because the version is already recorded, on a version at or above the 1406
-- high-water, means that database applied a text this file no longer describes: it carries the unlogged
-- PUBLIC revoke and the applier will keep refusing it. Find out what that database holds and reset it -
-- rebuild it from 000_baseline.sql plus the full chain - rather than retrying, and rather than applying
-- anything else on top of it. A refusal is the only message that database will ever give.
--
-- WHY NOT A LATER MIGRATION. A migration numbered after this one can never close a gap this one creates:
-- the number is the order, so 1419 applies first, its sweep revokes the PUBLIC grant and records nothing,
-- and a later file that refuses to run without 1419's log table finds the grant already gone. That shape
-- was built and run: 1421's apply-time sweep recorded 0 pairs, and 1419's own sweep in the same run
-- printed "1419: revoked TRUNCATE on 0 (table, grantee) pairs". It is correct code with nothing left to
-- act on. The correction has to be here or it cannot be anywhere.
--
-- P1, TWO OF THE FOUR POS TABLES. pos_debt_ledger, pos_price_history, pos_insurance_sales and
-- pos_insurance_companies all carry a policy FOR ALL TO authenticated for the merchant owner, and FOR ALL
-- includes UPDATE and DELETE. The guard below covers pos_debt_ledger and pos_price_history ONLY. The
-- other two are not covered, and that is deliberate rather than an oversight: they are merchant-writable
-- by policy on purpose - their granting policy is (_is_merchant_owner_only AND _cashier_has_pro) OR
-- _admin_write_scope - and supabase/tests/419_cashier_license_gate_test.sql writes pos_insurance_companies
-- as a client and expects it to work. Guarding a path the policy grants is how a correct-sounding fix
-- breaks a feature.
--
-- On the two tables this file does guard, production holds no client INSERT, UPDATE or DELETE at all, so
-- the guard is not closing a live hole there either: it is a standing defence on the two tables that hold
-- the platform's own record of what a merchant owes and what a price was, so that a grant added later
-- cannot quietly open one.
--
-- The guard is the shape this codebase already uses for exactly this problem - orders_guard_sensitive
-- refuses direct client writes to a table the RPCs own, allows the table owner (so DEFINER RPCs and the
-- backend work), and allows an active admin. A trigger rather than a narrower policy, because a narrower
-- policy leaves the grant in place for the next policy someone writes; the trigger refuses the verb
-- whatever the policy says.
--
-- P2, THE CLASS. 1294 measured that supabase_admin grants anon and authenticated eight privileges on
-- every table it creates in public, and built public.assert_table_default_clean to refuse it. That
-- refusal cannot be this file's, because the owner whose defaults are dirty is one this session cannot
-- act as: 1410 measured on production that the editor runs as postgres, SET ROLE supabase_admin returns
-- 42501, and postgres is not a member. An unconditional assert here raises on the only database where
-- the defect is live, rolls back the sweep and the guard above with it, and aborts every later migration
-- in the same run - a migration that closes a hole would block the chain that closes it. The shape this
-- file takes instead is the one 1412 already uses: refuse a default this session can change, print the
-- one it cannot, and say what would have to change for it to be reachable.
--
-- WHAT THIS DOES NOT DO. It does not revoke UPDATE or DELETE on any of the four tables - the merchant
-- owner policy still allows them through the RPCs, and a revoke would break the RPCs' own path. It does not
-- touch any row-level policy. It does not change what a client can read.
--
-- It does not guard INSERT, only UPDATE and DELETE. That is inert today because authenticated holds no
-- INSERT on either table, so there is no client insert for a guard to refuse. Whoever adds INSERT should
-- read this first: check the security mode of every writer before adding it. If any writer runs as
-- authenticated rather than as the table owner, the guard would refuse the RPC's own insert - the same
-- shape v5 corrected, where a guard refused a client path the product grants on purpose.

-- WHY THE PREDICATE IS NARROW. The refusal below refuses TRUNCATE on tables and nothing else, because
-- the other privileges are granted to authenticated by the baseline on purpose: new tables get SELECT for
-- authenticated by default, and each migration that creates a sensitive table writes its own REVOKE.
-- Refusing that design would refuse the platform's standing choice, and a guard that refuses the design
-- gets switched off by the first person who hits it. This file asserts only the privilege the design does
-- not grant. Measured on production 2026-12-22: supabase_admin's public default carries TRUNCATE for anon
-- and authenticated, 24 rows; postgres's carries SELECT, MAINTAIN, REFERENCES, TRIGGER and the sequence
-- privileges, and no TRUNCATE. A wider predicate refuses on every database in the tree.
--
-- WHAT THE SWEEP COVERS. Every table in public, including the log table this file creates - the log is
-- a table like any other and skipping it in the loop while the test counted it is how a skip that lived
-- only in a loop condition would have hidden itself. It excludes spatial_ref_sys by name - PostGIS's
-- table, owned by the extension's role and not this migration's to change - which is the same table and
-- the same reason redteam_pgtap_negative_rls.sql excludes. The exclusion is in the loop's WHERE, so the
-- sweep never visits it and the apply does not warn about a table it cannot alter.
--
-- WHAT THE SWEEP CANNOT DO. It protects the tables that exist when it runs. A table created afterwards by
-- supabase_admin inherits client TRUNCATE, and no credential this repository holds can revoke that
-- default - so the WARNING below is the only thing that will ever notice, and it has to keep noticing.
--
-- THE WARNING, AND WHAT THE LOG RECORDS. The WARNING prints on every apply in production by design: it
-- reports a default this repository cannot change, so it keeps reporting it for as long as that is true,
-- and a warning that repeats is the intended behaviour rather than a defect to silence.
--
-- The log records an outcome, not an intention. The sweep revokes from PUBLIC first, then from each named
-- role, and writes a row only after re-reading the catalogue and finding the privilege actually gone; a
-- privilege that survives is warned about and not logged. A grant taken from PUBLIC is logged under the
-- grantee name PUBLIC, and the rollback restores it with GRANT ... TO PUBLIC, so the two halves agree on
-- every class of grant the sweep can take. That ordering is the fix for an earlier version
-- of this file that logged what the REVOKE statement asked for, which would have let the rollback GRANT to
-- a named role a privilege the platform had only ever given through PUBLIC. No table in the tree holds
-- TRUNCATE through PUBLIC today, and the code no longer depends on that being true.

CREATE TABLE IF NOT EXISTS public.acl_truncate_revocations (
  schema_name text        NOT NULL,
  table_name  text        NOT NULL,
  grantee     text        NOT NULL,
  revoked_at  timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT acl_truncate_revocations_pkey PRIMARY KEY (schema_name, table_name, grantee)
);

COMMENT ON TABLE public.acl_truncate_revocations IS
  '1419: one row per (table, grantee) TRUNCATE privilege this migration actually revoked. The rollback reads it and re-grants exactly these, so a table that never held the grant does not gain one on the way back.';

ALTER TABLE public.acl_truncate_revocations ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.acl_truncate_revocations FROM PUBLIC;
REVOKE ALL ON TABLE public.acl_truncate_revocations FROM anon;
REVOKE ALL ON TABLE public.acl_truncate_revocations FROM authenticated;

-- The two operations the sweep and the rollback share, as functions rather than as inline blocks, so a
-- test can drive them directly. The sweep runs once, at apply time, against whatever the schema happens
-- to contain: a path it takes only for a table that carries a PUBLIC-derived grant cannot be exercised
-- by creating such a table afterwards, because by then the sweep has already run. A test that cannot
-- reach the code is a test that certifies the shape of the text, so the code is callable here.
CREATE OR REPLACE FUNCTION public._acl_truncate_revoke(p_schema text, p_table text, p_grantee text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp
AS $revoke$
DECLARE
  v_rel oid;
BEGIN
  v_rel := format('%I.%I', p_schema, p_table)::regclass;

  IF p_grantee = 'PUBLIC' THEN
    -- grantee 0 is PUBLIC in an aclitem, and a NULL relacl is a table with no explicit grants at all,
    -- which aclexplode turns into no rows rather than into an error.
    IF NOT EXISTS (SELECT 1
                     FROM pg_catalog.aclexplode(
                            (SELECT relacl FROM pg_catalog.pg_class WHERE oid = v_rel)) a
                    WHERE a.grantee = 0 AND a.privilege_type = 'TRUNCATE') THEN
      RETURN false;                    -- never held it through PUBLIC; nothing to take, nothing to log
    END IF;
    EXECUTE format('REVOKE TRUNCATE ON TABLE %I.%I FROM PUBLIC', p_schema, p_table);
    IF EXISTS (SELECT 1
                 FROM pg_catalog.aclexplode(
                        (SELECT relacl FROM pg_catalog.pg_class WHERE oid = v_rel)) a
                WHERE a.grantee = 0 AND a.privilege_type = 'TRUNCATE') THEN
      RAISE WARNING '1419: PUBLIC still holds TRUNCATE on %.% after the REVOKE and is not logged', p_schema, p_table;
      RETURN false;
    END IF;
  ELSE
    IF NOT pg_catalog.has_table_privilege(p_grantee, v_rel, 'TRUNCATE') THEN
      RETURN false;                    -- never held it; nothing to take and nothing to log
    END IF;
    EXECUTE format('REVOKE TRUNCATE ON TABLE %I.%I FROM %I', p_schema, p_table, p_grantee);
    IF pg_catalog.has_table_privilege(p_grantee, v_rel, 'TRUNCATE') THEN
      RAISE WARNING '1419: % still holds TRUNCATE on %.% after the REVOKE and is not logged', p_grantee, p_schema, p_table;
      RETURN false;
    END IF;
  END IF;

  -- Log the outcome, not the intention: this line is reached only when the catalogue above says the
  -- privilege is gone.
  INSERT INTO public.acl_truncate_revocations (schema_name, table_name, grantee)
       VALUES (p_schema, p_table, p_grantee)
  ON CONFLICT (schema_name, table_name, grantee) DO NOTHING;
  RETURN true;
END
$revoke$;

COMMENT ON FUNCTION public._acl_truncate_revoke(text, text, text) IS
  '1419: revoke TRUNCATE from one grantee and record it, or record nothing and warn if the catalogue says the privilege survived. Returns true only when a row was written.';

-- The other half, and the reason the log has to carry PUBLIC as a grantee name: this is what the
-- rollback calls per row. `TO PUBLIC` is a keyword form, not a role, so it cannot go through %I.
CREATE OR REPLACE FUNCTION public._acl_truncate_restore(p_schema text, p_table text, p_grantee text)
RETURNS void
LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp
AS $restore$
BEGIN
  IF p_grantee = 'PUBLIC' THEN
    EXECUTE format('GRANT TRUNCATE ON TABLE %I.%I TO PUBLIC', p_schema, p_table);
  ELSE
    EXECUTE format('GRANT TRUNCATE ON TABLE %I.%I TO %I', p_schema, p_table, p_grantee);
  END IF;
END
$restore$;

COMMENT ON FUNCTION public._acl_truncate_restore(text, text, text) IS
  '1419: put back one TRUNCATE grant the sweep took, including a PUBLIC-derived one. The rollback calls this per row of acl_truncate_revocations.';

-- Neither function is for clients: they run DDL. The sweep runs as the migration's owner and the
-- rollback as the applier, and nothing else should be able to call either.
REVOKE ALL ON FUNCTION public._acl_truncate_revoke(text, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._acl_truncate_revoke(text, text, text) FROM anon;
REVOKE ALL ON FUNCTION public._acl_truncate_revoke(text, text, text) FROM authenticated;
REVOKE ALL ON FUNCTION public._acl_truncate_restore(text, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._acl_truncate_restore(text, text, text) FROM anon;
REVOKE ALL ON FUNCTION public._acl_truncate_restore(text, text, text) FROM authenticated;

DO $sweep$
DECLARE
  r         record;
  v_n       integer := 0;
  v_grantee text;
BEGIN
  FOR r IN
    SELECT n.nspname AS sch,
           c.relname AS tbl,
           c.oid     AS rel
      FROM pg_catalog.pg_class c
      JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
     WHERE c.relkind IN ('r', 'p')
       AND n.nspname = 'public'
       -- spatial_ref_sys is PostGIS's table, owned by the extension's role and not this migration's to
       -- change, and redteam_pgtap_negative_rls.sql excludes it for the same reason. A REVOKE on a
       -- table this session does not own is a WARNING ("no privileges could be revoked") rather than an
       -- error, so the loop would not fail on it - it would warn three times on every apply, once for
       -- PUBLIC and once per named role, and leave the privilege exactly where it found it. Excluded
       -- here so the migration and its test agree on the same table for the same stated reason.
       AND c.relname <> 'spatial_ref_sys'
       AND (pg_catalog.has_table_privilege('anon', c.oid, 'TRUNCATE')
         OR pg_catalog.has_table_privilege('authenticated', c.oid, 'TRUNCATE'))
     ORDER BY c.relname
  LOOP
    -- PUBLIC first: a grant that arrives that way is not removed by revoking the named roles, and those
    -- roles keep holding it through PUBLIC until it goes. That is the case that left a table still
    -- granting TRUNCATE after the first version of this sweep ran.
    --
    -- The PUBLIC revoke is recorded like any other, under the grantee name PUBLIC, and only when the
    -- catalogue confirms it is gone. Without that row the rollback cannot restore it: the rollback
    -- re-grants from this table, so a class of grant this sweep took and did not record is a class the
    -- rollback silently cannot put back - and the promise "restore exactly what was taken" would be true
    -- only for the named roles. No table in the tree holds TRUNCATE through PUBLIC today, which is
    -- exactly why an unrecorded path would stay unfound until a restore needed it.
    IF public._acl_truncate_revoke(r.sch, r.tbl, 'PUBLIC') THEN
      v_n := v_n + 1;
    END IF;

    FOREACH v_grantee IN ARRAY ARRAY['anon', 'authenticated']
    LOOP
      CONTINUE WHEN NOT pg_catalog.has_table_privilege(v_grantee, r.rel, 'TRUNCATE');
      IF public._acl_truncate_revoke(r.sch, r.tbl, v_grantee) THEN
        v_n := v_n + 1;
      END IF;
    END LOOP;
  END LOOP;

  RAISE NOTICE '1419: revoked TRUNCATE on % (table, grantee) pairs', v_n;
END
$sweep$;

CREATE OR REPLACE FUNCTION public.pos_money_row_client_guard()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp
AS $fn$
BEGIN
  IF current_user NOT IN ('authenticated', 'anon') THEN
    RETURN COALESCE(NEW, OLD);
  END IF;
  IF public._is_active_admin_uid(auth.uid()) THEN
    RETURN COALESCE(NEW, OLD);
  END IF;
  RAISE EXCEPTION '1419: % rows are written by the POS RPCs, not by a client %', TG_TABLE_NAME, TG_OP
    USING ERRCODE = '42501';
END
$fn$;

COMMENT ON FUNCTION public.pos_money_row_client_guard() IS
  '1419: BEFORE UPDATE OR DELETE on the POS money tables. A client session cannot rewrite or delete a row that records what a merchant owes; the table owner (DEFINER RPCs) and an active admin can.';

-- The admin branch calls public._is_active_admin_uid as the INVOKING role, not as the definer, so a
-- client session reaching this guard must hold EXECUTE on that function or the refusal becomes a
-- permission error about a different function than the one being refused. It does hold it - the chain is
-- green with this file applied - but open #2108 (1420) revokes EXECUTE on three helpers of that same
-- class. This function is deliberately not one of them: revoking it would turn the admin branch of this
-- guard into a 42501 for the admin it exists to allow. Anyone reading the two files together should see
-- a choice rather than an omission.

DO $guards$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['pos_debt_ledger', 'pos_price_history']
  LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class c
                     JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
                    WHERE n.nspname = 'public' AND c.relname = t AND c.relkind IN ('r','p')) THEN
      RAISE EXCEPTION '1419: expected public.% to exist; the guard is scoped to tables this migration names', t
        USING ERRCODE = '42P01';
    END IF;
    EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.%I', 'pos_money_row_client_write_guard', t);
    EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.pos_money_row_client_guard()',
                   'pos_money_row_client_write_guard', t);
  END LOOP;
END
$guards$;

DO $defaults$
DECLARE
  v_mine  text;
  v_admin text;
BEGIN
  -- Refuse only what this session can actually change. 1412 gates the same judgement on pg_has_role,
  -- because a guard that refuses a default its caller cannot alter blocks the very chain that would
  -- close the hole.
  SELECT pg_catalog.string_agg(DISTINCT
           format('%s owned by %s grants %s %s',
                  COALESCE(n.nspname, '<global>'),
                  pg_catalog.pg_get_userbyid(d.defaclrole),
                  CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_catalog.pg_get_userbyid(a.grantee) END,
                  a.privilege_type), '; ')
    INTO v_mine
    FROM pg_catalog.pg_default_acl d
    LEFT JOIN pg_catalog.pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL pg_catalog.aclexplode(d.defaclacl) a
   WHERE pg_catalog.pg_has_role(current_user, d.defaclrole, 'USAGE')
     AND d.defaclobjtype = 'r'
     AND a.privilege_type = 'TRUNCATE'
     AND (n.nspname = 'public' OR d.defaclnamespace = 0)
     AND (CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_catalog.pg_get_userbyid(a.grantee) END)
         IN ('anon', 'authenticated', 'PUBLIC');

  IF v_mine IS NOT NULL THEN
    RAISE EXCEPTION '1419: a table default ACL this session can change grants a client role, so every table created from now on inherits it: %', v_mine
      USING ERRCODE = '42501',
            HINT = 'ALTER DEFAULT PRIVILEGES FOR ROLE <owner> IN SCHEMA public REVOKE ALL ON TABLES FROM anon, authenticated; then re-apply this migration.';
  END IF;

  -- supabase_admin's defaults are measured here and printed, never refused: 1410 measured on production
  -- that the editor runs as postgres, SET ROLE supabase_admin returns 42501, and postgres is not a
  -- member. A refusal would roll back the sweep above and abort every later migration in the same run,
  -- leaving the grants this file exists to remove exactly where they were.
  SELECT pg_catalog.string_agg(DISTINCT
           format('%s grants %s %s', c.acl_owner, c.grantee, c.privilege_type), '; ')
    INTO v_admin
    FROM public.client_granting_default_privileges() c
   WHERE c.object_type = 'table'
     AND c.acl_owner = 'supabase_admin';

  IF v_admin IS NOT NULL THEN
    RAISE WARNING '1419: table defaults owned by supabase_admin still grant a client role and this file cannot reach them: %', v_admin
      USING HINT = 'ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin needs a session that is supabase_admin. 1410 measured on production 2026-12-21: the dashboard editor runs as postgres, SET ROLE supabase_admin returns 42501, and postgres is not a member. Until a credential that can act as supabase_admin exists, these defaults stay, and the census in client_granting_default_privileges() is the only thing that will notice a table created under them.';
  END IF;
END
$defaults$;
