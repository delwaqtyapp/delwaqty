-- 667: the default ACL matches prod, and the write grants 448/449 could not
--      reach are closed.
--
-- One cause, two symptoms. This project's default ACL was never the hardened
-- one:
--
--   (1) Every table created after 448/449 is born open. The stock Supabase
--       init grants anon and authenticated arwdDxtm on new tables for the
--       postgres role, and the baseline's supabase_admin block does the same
--       again; 448's guarded default-privileges revoke only named
--       INSERT/UPDATE/DELETE/TRUNCATE/TRIGGER and only for supabase_admin, so
--       the postgres-role default kept handing anon the full set to every new
--       table. Prod was hardened by hand. The chain was not.
--   (2) 448 and 449 swept the tables that existed when they ran. The 43
--       objects created afterwards still carry anon writes, and 25 of them
--       carry 207 authenticated write grants prod does not have (security's
--       divergence report, prod vs a fresh chain at 652).
--
-- CI note: the first chain run of this file found 3 target grants still in the
-- ACL after the targeted REVOKEs. The file therefore retries every surviving
-- snapshot row - first as its original grantor, then as the applier - before
-- the survivor check aborts, and the abort names exactly what is left. That
-- keeps the guard (a grant that truly cannot be removed still fails the apply)
-- instead of narrowing the expectation to whatever the chain happens to hold.
-- The builder's CI log names the 3 rows; the retry is written to clear them
-- without assuming which cause it is.
--
-- This file also re-pins the 13 tables 471 pinned (cashier_policy_pins) after
-- the sweep: it changes their anon/authenticated access surface, so every pin
-- would otherwise drift and 471's pgTAP test would fail on a fresh chain. The
-- postcheck fails the apply if any pin still drifts.
--
-- Both snapshot tables are permanent (the rollback reads them), so both carry
-- ENABLE ROW LEVEL SECURITY with no policies: redteam_pgtap_negative_rls.sql
-- asserts that every table in public has RLS, and a snapshot table that only
-- the owner can read is exactly what is wanted. They are also REVOKE ALL from
-- PUBLIC, anon and authenticated.
--
-- What this file does
--   (a) Rewrites the postgres/public default ACL to prod's hardened rows:
--       tables -> authenticated rxtm (SELECT, REFERENCES, TRIGGER, MAINTAIN),
--       anon nothing; functions -> postgres and service_role only; and drops
--       anon from the sequence default.
--   (b) Sweeps anon's write and MAINTAIN privileges off every ordinary public
--       relation, anon's SELECT/UPDATE/USAGE off every public sequence, and
--       the 207 authenticated write grants that only the chain has.
--
-- Deliberately not in scope
--   * SELECT, for anon or authenticated. 588's three anon SELECT revokes stay
--     held until build adoption; this file neither grants nor revokes SELECT.
--   * authenticated's write grants where prod keeps them: 97 tables, nearly
--     all policy-gated. A blanket revoke would break owner-write paths 448
--     documented by name (merchant_staff_settings is one), so the authenticated
--     side of the sweep is the 25-object list below and nothing else.
--   * geography_columns, geometry_columns and spatial_ref_sys: owned by
--     supabase_admin while the applier is postgres and not a superuser, so a
--     revoke there can only fail. 448/449 left them OPEN for the same reason.
--   * supabase_admin's public default rows, which still grant anon arwdDxtm.
--     They are inert: every public table is created by postgres (199 of 200;
--     spatial_ref_sys is the exception), and rewriting them would change prod.
--     Residual, named in the PR notes.
--   * The function surface (772 anon-executable functions, 18 SECURITY
--     DEFINER) and the 19 authenticated-write tables with no write policy are
--     separate candidate sweeps, logged for later, not folded in here.
--
-- Prod end state: unchanged, except the one approved deviation - anon loses
-- its sequence default and its sequence privileges, which nothing consumes.
-- Every statement below is a no-op on prod; the file's effect there is the
-- audit trail in _667_revoked_grants (empty) and _667_default_acl.
--
-- Re-runnable: the second apply sees _667_revoked_grants and returns.
-- Rollback: rollback/667_default_privileges_and_write_sweep_rollback.sql -
-- a true inverse. It replays the exact (table, grantee, privilege, grantor)
-- rows from _667_revoked_grants and the pre-image anon/authenticated default
-- rows from _667_default_acl, then drops both.
--
-- Migration number 667 assigned by the keeper through main.
-- No top-level BEGIN/COMMIT (migration_txn_lint); the applier wraps this file
-- in one transaction with the registry insert, so the apply stays abort-whole.

DO $apply$
DECLARE
  r record;
  v_n bigint;
  v_survivors text;
BEGIN
  IF to_regclass('public._667_revoked_grants') IS NOT NULL THEN
    RAISE NOTICE '667: already applied';
    RETURN;
  END IF;

  -- ─── snapshots, created before anything changes ───────────────────────
  CREATE TABLE public._667_revoked_grants (
    tbl          text    NOT NULL,
    grantee      text    NOT NULL,
    privilege    text    NOT NULL,
    grantor      text    NOT NULL,
    is_grantable boolean NOT NULL DEFAULT false,
    PRIMARY KEY (tbl, grantee, privilege, grantor)
  );
  -- Every table in public carries row level security, and these two are no
  -- exception: redteam_pgtap_negative_rls.sql asserts it for the whole schema.
  -- They hold no policy, so with RLS on nothing but the owner (this apply, and
  -- the rollback) can read them at all, which is what a snapshot table wants.
  ALTER TABLE public._667_revoked_grants ENABLE ROW LEVEL SECURITY;
  CREATE TABLE public._667_default_acl (
    objtype   text NOT NULL,   -- r, f, S
    grantee   text NOT NULL,
    privilege text NOT NULL,
    PRIMARY KEY (objtype, grantee, privilege)
  );
  ALTER TABLE public._667_default_acl ENABLE ROW LEVEL SECURITY;
  -- these two are created before (a), so they inherit the old default
  REVOKE ALL ON public._667_revoked_grants FROM PUBLIC, anon, authenticated;
  REVOKE ALL ON public._667_default_acl     FROM PUBLIC, anon, authenticated;

  INSERT INTO public._667_default_acl(objtype, grantee, privilege)
  SELECT d.defaclobjtype, g.rolname, x.privilege_type
    FROM pg_default_acl d
    CROSS JOIN LATERAL aclexplode(d.defaclacl) x
    JOIN pg_roles g ON g.oid = x.grantee
   WHERE d.defaclrole = 'postgres'::regrole
     AND d.defaclnamespace = 'public'::regnamespace
     AND d.defaclobjtype IN ('r','f','S')
     AND g.rolname IN ('anon','authenticated');

  -- ─── (a) the default ACL, to prod's rows ──────────────────────────────
  -- tables: prod has {postgres=arwdDxtm, authenticated=rxtm, service_role=arwdDxtm}
  EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public '
       || 'REVOKE ALL ON TABLES FROM anon';
  EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public '
       || 'REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLES FROM authenticated';
  -- functions: prod has {postgres=X, service_role=X}
  EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public '
       || 'REVOKE EXECUTE ON FUNCTIONS FROM anon, authenticated';
  -- sequences: an approved deviation from prod, decided by the main agent on
  -- 2026-12-03 - nothing consumes anon's rwU
  EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public '
       || 'REVOKE ALL ON SEQUENCES FROM anon';

  -- ─── (b) the sweep ────────────────────────────────────────────────────
  -- the authenticated side is a list, not a rule: prod keeps writes on 97
  -- tables and only these 25 are chain-only
  CREATE TEMP TABLE _667_auth_targets(tbl text, privs text[]) ON COMMIT DROP;
  INSERT INTO _667_auth_targets(tbl, privs) VALUES
      ('activity_logs_archive', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('app_public_config', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('appeals', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('approval_requests', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('campaign_cta_routes', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('campaign_reviews', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('campaigns', ARRAY['DELETE']),
      ('cashier_license_events', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('cashier_licenses', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('cashier_user_licenses', ARRAY['TRUNCATE']),
      ('commission_rate_missing_events', ARRAY['DELETE', 'INSERT', 'TRUNCATE', 'UPDATE']),
      ('commission_rate_watch', ARRAY['DELETE', 'INSERT', 'TRUNCATE', 'UPDATE']),
      ('driver_obligations', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('merchant_ledger', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('merchant_payout_requests', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('merchant_storefront', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('order_number_shares', ARRAY['TRUNCATE']),
      ('pos_customers', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('pos_debt_ledger', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('pos_price_history', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('pos_sale_payments', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('pos_shifts', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('pos_stock_moves', ARRAY['DELETE', 'INSERT', 'UPDATE']),
      ('product_lead_times', ARRAY['TRUNCATE']),
      ('service_reviews_public', ARRAY['DELETE', 'INSERT', 'TRUNCATE', 'UPDATE'])
  ;

  -- snapshot everything this file is about to revoke, exactly as it stands
  INSERT INTO public._667_revoked_grants(tbl, grantee, privilege, grantor, is_grantable)
  SELECT c.relname, g.rolname, x.privilege_type, go.rolname, x.is_grantable
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL aclexplode(
      COALESCE(c.relacl, acldefault(CASE WHEN c.relkind = 'S' THEN 'S'::"char" ELSE 'r'::"char" END, c.relowner))
    ) x
    JOIN pg_roles g  ON g.oid  = x.grantee
    JOIN pg_roles go ON go.oid = x.grantor
   WHERE n.nspname = 'public'
     AND c.relkind IN ('r','p','v','m','S')
     AND c.relname NOT IN ('geography_columns','geometry_columns','spatial_ref_sys')
     AND (
          (c.relkind = 'S'
           AND g.rolname = 'anon'
           AND x.privilege_type IN ('SELECT','UPDATE','USAGE'))
       OR (c.relkind IN ('r','p','v','m')
           AND g.rolname = 'anon'
           AND x.privilege_type IN ('INSERT','UPDATE','DELETE','TRUNCATE','MAINTAIN'))
       OR (c.relkind IN ('r','p','v','m')
           AND g.rolname = 'authenticated'
           AND x.privilege_type IN ('INSERT','UPDATE','DELETE','TRUNCATE')
           AND EXISTS (SELECT 1 FROM _667_auth_targets t
                        WHERE t.tbl = c.relname AND x.privilege_type = ANY(t.privs)))
     )
  ON CONFLICT DO NOTHING;

  -- anon: writes on every ordinary relation
  FOR r IN SELECT c.relname AS name
             FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE n.nspname = 'public' AND c.relkind IN ('r','p','v','m')
              AND c.relname NOT IN ('geography_columns','geometry_columns','spatial_ref_sys')
  LOOP
    EXECUTE format('REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.%I FROM anon', r.name);
  END LOOP;

  -- anon: MAINTAIN. PG17 only, so the block is guarded on server_version_num:
  -- a PG16 environment skips it instead of failing on an unknown privilege.
  -- Views do not take MAINTAIN, hence r/p/m. The catalogs are excluded: they
  -- are supabase_admin's, so a revoke there can only fail, and 448/449 left
  -- them OPEN.
  IF current_setting('server_version_num')::int >= 170000 THEN
    FOR r IN SELECT c.relname AS name
               FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
              WHERE n.nspname = 'public' AND c.relkind IN ('r','p','m')
                AND c.relname NOT IN ('geography_columns','geometry_columns','spatial_ref_sys')
    LOOP
      EXECUTE format('REVOKE MAINTAIN ON public.%I FROM anon', r.name);
    END LOOP;
  END IF;

  -- anon: sequence privileges
  FOR r IN SELECT c.relname AS name
             FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE n.nspname = 'public' AND c.relkind = 'S'
  LOOP
    EXECUTE format('REVOKE SELECT, UPDATE, USAGE ON SEQUENCE public.%I FROM anon', r.name);
  END LOOP;

  -- authenticated: the 25 chain-only objects
  FOR r IN SELECT tbl, privs FROM _667_auth_targets LOOP
    EXECUTE format('REVOKE %s ON public.%I FROM authenticated',
                   array_to_string(r.privs, ', '), r.tbl);
  END LOOP;

  -- ─── survivors, then reconciliation ───────────────────────────────────
  -- A snapshot row whose privilege is STILL in the ACL is a grant this file
  -- failed to revoke. Count those first and abort on any; only then drop them
  -- from the snapshot, so what stays behind is exactly what was revoked and
  -- the rollback restores exactly that, never a grant that was never removed.
  -- ─── second pass: anything the targeted statements did not remove ─────
  -- The snapshot is authoritative: every row in it is a grant this file means
  -- to remove. A row that survived the statements above is one whose grantor is
  -- not the applier (the baseline granted through supabase_admin while the
  -- applier is postgres), so retry each survivor as its original grantor
  -- before the check below gets to abort. A retry that fails warns with its
  -- SQLSTATE, and the check still aborts with the survivors named.
  FOR r IN
    SELECT s.* FROM public._667_revoked_grants s
     WHERE EXISTS (
       SELECT 1
         FROM pg_class c
         JOIN pg_namespace n ON n.oid = c.relnamespace
         CROSS JOIN LATERAL aclexplode(
           COALESCE(c.relacl, acldefault(CASE WHEN c.relkind = 'S' THEN 'S'::"char" ELSE 'r'::"char" END, c.relowner))
         ) x
         JOIN pg_roles ge ON ge.oid = x.grantee
        WHERE n.nspname = 'public' AND c.relname = s.tbl
          AND ge.rolname = s.grantee AND x.privilege_type = s.privilege)
  LOOP
    BEGIN
      IF r.grantor <> current_user THEN
        EXECUTE format('SET LOCAL ROLE %I', r.grantor);
      END IF;
      EXECUTE format('REVOKE %s ON public.%I FROM %I', r.privilege, r.tbl, r.grantee);
      RESET ROLE;
    EXCEPTION WHEN OTHERS THEN
      RESET ROLE;
      -- the original grantor may not be a role the applier can become; retry
      -- as the applier (the object owner) before giving up
      BEGIN
        EXECUTE format('REVOKE %s ON public.%I FROM %I', r.privilege, r.tbl, r.grantee);
      EXCEPTION WHEN OTHERS THEN
        RAISE WARNING '667: retry revoke failed for % on % to % (% / %)',
                      r.privilege, r.tbl, r.grantee, SQLSTATE, SQLERRM;
      END;
    END;
  END LOOP;

  SELECT count(*),
         string_agg(format('%s %s->%s', s.privilege, s.tbl, s.grantee), ', ')
    INTO v_n, v_survivors
    FROM public._667_revoked_grants s
     WHERE EXISTS (
       SELECT 1
         FROM pg_class c
         JOIN pg_namespace n ON n.oid = c.relnamespace
         CROSS JOIN LATERAL aclexplode(
           COALESCE(c.relacl, acldefault(CASE WHEN c.relkind = 'S' THEN 'S'::"char" ELSE 'r'::"char" END, c.relowner))
         ) x
         JOIN pg_roles ge ON ge.oid = x.grantee
        WHERE n.nspname = 'public' AND c.relname = s.tbl
          AND ge.rolname = s.grantee AND x.privilege_type = s.privilege);
  IF v_n > 0 THEN
    RAISE EXCEPTION '667: % target grant(s) survived the sweep: %', v_n, v_survivors;
  END IF;

  DELETE FROM public._667_revoked_grants s
   WHERE EXISTS (
     SELECT 1
       FROM pg_class c
       JOIN pg_namespace n ON n.oid = c.relnamespace
       CROSS JOIN LATERAL aclexplode(
         COALESCE(c.relacl, acldefault(CASE WHEN c.relkind = 'S' THEN 'S'::"char" ELSE 'r'::"char" END, c.relowner))
       ) x
       JOIN pg_roles ge ON ge.oid = x.grantee
       WHERE n.nspname = 'public' AND c.relname = s.tbl
         AND ge.rolname = s.grantee AND x.privilege_type = s.privilege
   );

  -- ─── 471 policy pins: re-pin, deliberately ────────────────────────────
  -- This file changes the access surface of the tables 471 pinned. Seven of
  -- the 25 chain-only objects are pinned (pos_customers, pos_debt_ledger,
  -- pos_price_history, pos_sale_payments, pos_shifts, pos_stock_moves,
  -- cashier_licenses), and anon loses writes on every ordinary relation in
  -- public, so all 13 pinned snapshots drift. _cashier_policy_set_md5 hashes
  -- the effective anon/authenticated table AND column privileges, so it sees
  -- both sides of this sweep.
  --
  -- Re-pinning is a deliberate, reviewed act, the 556/563/604/615 pattern: the
  -- pins are the record of the access surface those files agreed to, and this
  -- file is a reviewed change to it. Without this block the 471 pgTAP test
  -- fails at '471 r: policy pin drift at install' on a fresh chain, and the
  -- assertion below turns a missing or partial re-pin into a failed apply here
  -- instead of a red test 200 files later.
  INSERT INTO public.cashier_policy_pins(table_name, pin)
  SELECT t, public._cashier_policy_set_md5(t)
  FROM unnest(ARRAY['pos_sales','pos_sale_payments','pos_shifts','pos_customers','pos_debt_ledger',
                    'pos_stock_moves','pos_price_history','products','product_inventory',
                    'reservations','merchant_staff','cashier_devices','cashier_licenses']) AS t
  ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

  -- ─── postchecks (2-4 also prove nothing the sweep targeted remains) ───
  -- 1. no anon write left on an ordinary public relation
  IF EXISTS (
    SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public' AND c.relkind IN ('r','p','v','m')
       AND c.relname NOT IN ('geography_columns','geometry_columns','spatial_ref_sys')
       AND (has_table_privilege('anon', c.oid, 'INSERT')
            OR has_table_privilege('anon', c.oid, 'UPDATE')
            OR has_table_privilege('anon', c.oid, 'DELETE')
            OR has_table_privilege('anon', c.oid, 'TRUNCATE'))
  ) THEN
    RAISE EXCEPTION '667: anon still holds a write privilege on a public relation';
  END IF;
  -- 2. no anon MAINTAIN left (PG17 only)
  IF current_setting('server_version_num')::int >= 170000 THEN
    IF EXISTS (
      SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'public' AND c.relkind IN ('r','p','m')
         AND c.relname NOT IN ('geography_columns','geometry_columns','spatial_ref_sys')
         AND has_table_privilege('anon', c.oid, 'MAINTAIN')
    ) THEN
      RAISE EXCEPTION '667: anon still holds MAINTAIN on a public table';
    END IF;
  END IF;

  -- 3. no anon sequence privilege left in public
  IF EXISTS (
    SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public' AND c.relkind = 'S'
       AND (has_sequence_privilege('anon', c.oid, 'USAGE')
            OR has_sequence_privilege('anon', c.oid, 'SELECT')
            OR has_sequence_privilege('anon', c.oid, 'UPDATE'))
  ) THEN
    RAISE EXCEPTION '667: anon still holds a privilege on a public sequence';
  END IF;

  -- 4. the 25-object authenticated pairs are gone
  FOR r IN SELECT tbl, privs FROM _667_auth_targets LOOP
    IF EXISTS (
      SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'public' AND c.relname = r.tbl
         AND EXISTS (SELECT 1 FROM unnest(r.privs) p
                      WHERE has_table_privilege('authenticated', c.oid, p))
    ) THEN
      RAISE EXCEPTION '667: authenticated still holds a write privilege on %', r.tbl;
    END IF;
  END LOOP;

  -- 5. the default ACL rows are prod's
  IF EXISTS (
    SELECT 1 FROM pg_default_acl d CROSS JOIN LATERAL aclexplode(d.defaclacl) x
      JOIN pg_roles g ON g.oid = x.grantee
     WHERE d.defaclrole = 'postgres'::regrole AND d.defaclnamespace = 'public'::regnamespace
       AND d.defaclobjtype = 'r' AND g.rolname = 'anon'
  ) THEN
    RAISE EXCEPTION '667: anon is still in the table default ACL';
  END IF;
  IF (SELECT array_agg(x.privilege_type ORDER BY x.privilege_type)
        FROM pg_default_acl d CROSS JOIN LATERAL aclexplode(d.defaclacl) x
        JOIN pg_roles g ON g.oid = x.grantee
       WHERE d.defaclrole = 'postgres'::regrole AND d.defaclnamespace = 'public'::regnamespace
         AND d.defaclobjtype = 'r' AND g.rolname = 'authenticated')
     IS DISTINCT FROM (CASE WHEN current_setting('server_version_num')::int >= 170000
                            THEN ARRAY['MAINTAIN','REFERENCES','SELECT','TRIGGER']
                            ELSE ARRAY['REFERENCES','SELECT','TRIGGER'] END) THEN
    RAISE EXCEPTION '667: authenticated table default is not rxtm';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_default_acl d CROSS JOIN LATERAL aclexplode(d.defaclacl) x
      JOIN pg_roles g ON g.oid = x.grantee
     WHERE d.defaclrole = 'postgres'::regrole AND d.defaclnamespace = 'public'::regnamespace
       AND d.defaclobjtype = 'f' AND g.rolname IN ('anon','authenticated')
  ) THEN
    RAISE EXCEPTION '667: anon/authenticated still in the function default ACL';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_default_acl d CROSS JOIN LATERAL aclexplode(d.defaclacl) x
      JOIN pg_roles g ON g.oid = x.grantee
     WHERE d.defaclrole = 'postgres'::regrole AND d.defaclnamespace = 'public'::regnamespace
       AND d.defaclobjtype = 'S' AND g.rolname = 'anon'
  ) THEN
    RAISE EXCEPTION '667: anon is still in the sequence default ACL';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_class
     WHERE oid IN ('public._667_revoked_grants'::regclass,
                   'public._667_default_acl'::regclass)
       AND NOT relrowsecurity
  ) THEN
    RAISE EXCEPTION '667: a snapshot table is missing row level security';
  END IF;

  -- 6. every 471 policy pin matches the surface this file leaves behind
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '667: 471 policy pin drift after the sweep: %',
      (SELECT string_agg(t, ', ' ORDER BY t) FROM public.cashier_policy_pin_drift() t);
  END IF;

  RAISE NOTICE '667 applied';
END
$apply$;
