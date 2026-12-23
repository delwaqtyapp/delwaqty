-- 1419: no API role can TRUNCATE a table in public, and no client can rewrite or delete a POS money row.
--
-- P3, THE ONE THAT IS LIVE TODAY. TRUNCATE is not subject to row-level security: RLS filters rows on
-- SELECT, INSERT, UPDATE and DELETE, and a TRUNCATE runs under the table privilege alone. 000_baseline
-- grants TRUNCATE on 126 tables in public to anon and authenticated - the money tables among them:
-- admin_receiving_wallets, financial_receiving_accounts, platform_settlements, orders, order_items,
-- payment_transactions, merchant_ledger, driver_earnings, pos_sales, platform_receiving_accounts.
-- PostgREST has no verb that maps to TRUNCATE, so the API path is closed today and the grant is inert
-- there. It is not inert anywhere else: any SQL session that authenticates as anon or authenticated has
-- a one-statement wipe of the money model that every policy in this database would otherwise prevent.
--
-- WHY A SWEEP AND NOT A LIST. The tables named in the report are the ones a reader happened to look at.
-- The grant is a baseline-wide default, so the fix has to be a census: every table in public where anon
-- or authenticated actually holds TRUNCATE, found in the catalog at apply time. The log table below
-- records exactly what was taken, so the rollback restores those grants and only those.
--
-- P1, THE FOUR POS TABLES. pos_debt_ledger, pos_price_history, pos_insurance_sales and
-- pos_insurance_companies carry a policy FOR ALL TO authenticated for the merchant owner, and FOR ALL
-- includes UPDATE and DELETE. A policy is a permission, not a guarantee: where the table grant exists, a
-- merchant can rewrite or delete the row that records what they owe the platform. The guard below is the
-- shape this codebase already uses for exactly this problem - orders_guard_sensitive refuses direct
-- client writes to a table the RPCs own, allows the table owner (so DEFINER RPCs and the backend work),
-- and allows an active admin. These four get the same treatment for UPDATE and DELETE, the two verbs
-- that can move money. A trigger rather than a narrower policy, because a narrower policy leaves the
-- grant in place for the next policy someone writes; the trigger refuses the verb whatever the policy says.
--
-- P2, THE CLASS. 1294 measured that supabase_admin grants anon and authenticated eight privileges on
-- every table it creates in public, and built public.assert_table_default_clean to refuse it. Nothing in
-- the tree calls that function. This migration calls it, so a database whose defaults have drifted back
-- refuses here instead of being discovered later by an audit.
--
-- WHAT THIS DOES NOT DO. It does not revoke UPDATE or DELETE on the four tables - the merchant owner
-- policy still allows them through the RPCs, and a revoke would break the RPCs' own path. It does not
-- touch any row-level policy. It does not change what a client can read.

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

DO $sweep$
DECLARE
  r    record;
  v_n  integer := 0;
BEGIN
  FOR r IN
    SELECT n.nspname AS sch,
           c.relname AS tbl,
           g.grantee
      FROM pg_catalog.pg_class c
      JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
      CROSS JOIN (VALUES ('anon'), ('authenticated')) AS g(grantee)
     WHERE c.relkind IN ('r', 'p')
       AND n.nspname = 'public'
       AND c.relname <> 'acl_truncate_revocations'
       AND pg_catalog.has_table_privilege(g.grantee, c.oid, 'TRUNCATE')
     ORDER BY c.relname, g.grantee
  LOOP
    EXECUTE format('REVOKE TRUNCATE ON TABLE %I.%I FROM %I', r.sch, r.tbl, r.grantee);
    INSERT INTO public.acl_truncate_revocations (schema_name, table_name, grantee)
         VALUES (r.sch, r.tbl, r.grantee)
    ON CONFLICT (schema_name, table_name, grantee) DO NOTHING;
    v_n := v_n + 1;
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

DO $guards$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['pos_debt_ledger', 'pos_price_history', 'pos_insurance_sales', 'pos_insurance_companies']
  LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class c
                     JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
                    WHERE n.nspname = 'public' AND c.relname = t AND c.relkind IN ('r','p')) THEN
      RAISE EXCEPTION '1419: expected public.% to exist; the guard is scoped to tables this migration names', t
        USING ERRCODE = '42P01';
    END IF;
    EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.%I', 'zz_1419_client_write_guard', t);
    EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.pos_money_row_client_guard()',
                   'zz_1419_client_write_guard', t);
  END LOOP;
END
$guards$;

DO $defaults$
BEGIN
  PERFORM public.assert_table_default_clean('public', 'supabase_admin');
EXCEPTION WHEN OTHERS THEN
  RAISE EXCEPTION '1419: the default ACLs for supabase_admin in public are not clean: %', SQLERRM
    USING ERRCODE = '42501',
          HINT = 'Run 1294 client_granting_table_defaults() to list them, drop the default with ALTER DEFAULT PRIVILEGES, then re-apply this migration.';
END
$defaults$;
