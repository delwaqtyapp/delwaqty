-- 1296: revoke authenticated's sequence privileges on 36 sequences, so a client can no longer
-- setval a sequence or read its current value.
--
-- WHY THIS FILE EXISTS. The production merged census of 2026-12-10
-- (/downloads/census_production_merged_2026_12_10-56f22f14.json, sha256
-- d8a902511d9620a8bdbbcfb1d9e5f528019fc2a252aab7e1187043f67199cf4a, 656 applied rows,
-- production registry high-water 1285) found 36 sequences whose ACL grants role authenticated
-- privileges exactly {SELECT, UPDATE, USAGE} with grantor postgres. That is the whole of this
-- list, and the predicate is the scope: a sequence whose ACL grants authenticated exactly those
-- three privileges from postgres.
--
-- THE HOLE IS setval. UPDATE on a sequence lets any authenticated client reset it, so the next
-- insert reuses an id - a duplicate key at best, a row overwritten at worst. SELECT lets a client
-- read the current value. USAGE is what carries inserts (nextval), so it stays where a client
-- inserts directly and comes off where no client can insert.
--
-- PROVEN, NOT ASSUMED (PostgreSQL 17, on a scratch database, as the roles themselves):
--   USAGE kept, UPDATE revoked  -> setval() fails 'permission denied for sequence', INSERT succeeds.
--   USAGE revoked as well       -> INSERT fails 'permission denied for sequence', rows unchanged.
--   So: UPDATE gates setval(); USAGE is what an insert needs. USAGE is not a read privilege.
-- The migration header cites these two results from the scope file rather than re-deriving them.
--
-- USAGE looks like a read permission and is not - it lets the caller advance the sequence and here
-- carries inserts. A future reader who cleans USAGE from clients as they clean SELECT will drop
-- money writes.
--
-- The long solution is a definer function, not a revoke - _cashier_key_fail() and _direct_log()
-- are SECURITY DEFINER, so their callers need no sequence permission. That is the pattern this
-- schema already uses, and it is why the 11 former WAIT rows are RESIDUE (their writers are
-- definers or service_role, with the evidence on each line of the scope file).
--
-- THE CLASSES (10 KEEP_USAGE, 25 RESIDUE, 1 NO_TABLE = 36):
--   KEEP_USAGE (10): USAGE is kept on all ten as the safe direction, but the reason is not the
--     same for all ten. Only 3 of the 10 have a permissive INSERT policy for authenticated, so
--     a client inserts directly and nextval runs as that client: geo_admin_boundaries,
--     geo_aliases, pos_insurance_sales. For the other 7 the USAGE is residue too, and it is kept
--     anyway because keeping it costs nothing: pos_alert_dismissals, pos_stock_batches,
--     pos_stock_receipts had INSERT removed in 1239 and nobody restored it; pos_debt_ledger,
--     pos_price_history, pos_sale_payments, pos_stock_moves have a FOR ALL policy but NO table
--     privilege at all, and a policy without the privilege allows nothing. Revoke UPDATE and
--     SELECT only.
--       geo_admin_boundaries, geo_aliases, pos_alert_dismissals, pos_debt_ledger,
--       pos_insurance_sales, pos_price_history, pos_sale_payments, pos_stock_batches,
--       pos_stock_moves, pos_stock_receipts.
--   RESIDUE (25): no client can insert into the owning table - no INSERT grant to authenticated or
--     anon, RLS on with no INSERT policy - and every writer runs as a definer or as service_role.
--     The sequence grant is residue. Revoke USAGE as well.
--       auth_login_attempts, cashier_audit_log, cashier_license_events, cashier_username_changes,
--       commission_rates, delivery_proof_access_log, driver_commission_ledger,
--       driver_insurance_ledger, driver_insurance_shortfall_events, driver_tips_ledger,
--       driver_wallet_limits, grace_periods, insurance_adjustments, merchant_cash_ledger,
--       merchant_commission_ledger, merchant_insurance_ledger, merchant_staff_events,
--       merchant_wallet_changes, merchant_wallet_limits, platform_feature_log, pos_return_lines,
--       pos_stock_flags, pos_stock_ops, pos_stock_reconcile, staff_admin_refusals.
--   NO_TABLE (1): public.chat_reference_seq has no owning table in this database. Nothing in the
--     schema says whether a client calls nextval on it, so USAGE stays and UPDATE and SELECT come off.
--
-- WHAT IT DOES NOT DO. It does not touch net.http_request_queue_id_seq, which holds PUBLIC SELECT,
-- UPDATE and USAGE - the same setval hole, held by PUBLIC rather than a role. It needs its own
-- decision and its own migration; widening this file to cover it would be a revoke on a money path
-- nobody has looked at. It does not touch realtime.subscription_id_seq (anon holds USAGE only),
-- cron.jobid_seq / cron.runid_seq (PUBLIC holds SELECT only), auth.refresh_tokens_id_seq (no client
-- role), or public._cashier_key_failures_id_seq / public.direct_payment_events_id_seq (no client
-- role, and correctly so - both are written only from SECURITY DEFINER functions). It moves no
-- balance. It does not touch the ledger, which is still missing from master - a separate defect.
-- It does not revoke any sequence DEFAULT: this file revokes the materialised grants on 36
-- sequences, not the defaults. The sequence-defaults revoke named in 1295's header (GAP, NAMED)
-- is still owed, by another migration.
--
-- NAMED EXCEPTIONS (3). The returns-gap-chain job builds a startup database that legitimately
-- lacks three census sequences, because their tables are created only by migrations that job holds
-- out of (or hides from) its startup set. This list names them, with the reason for each. It is
-- not a blanket NOTICE: an absent sequence that is NOT on this list still fails this migration
-- loudly, and a present sequence that does not match the predicate still fails loudly. The RAISE
-- stays. A migration that NOTICEs a missing object and returns a counter is a migration that says
-- success while doing nothing; that is not what this does - the list is named, each entry carries
-- its reason, the skipped count is printed and returned, and anything outside the list still
-- refuses.
--   public.pos_return_lines_id_seq: table pos_return_lines is created by 984 (held out of the
--     gap startup set) and 856 (hidden by the gap skip list). The gap database has no
--     pos_return_lines until the returns chain is applied.
--   public.pos_stock_flags_id_seq: table pos_stock_flags is created only by 1243 (held out of
--     the gap startup set). The gap database has no pos_stock_flags until the held-out pos_stock
--     migrations are applied.
--   public.pos_stock_reconcile_id_seq: table pos_stock_reconcile is created only by 1242 (held
--     out of the gap startup set). The gap database has no pos_stock_reconcile until the held-out
--     pos_stock migrations are applied.
-- The three are all RESIDUE. On a database where all 36 exist (production), the list is a no-op:
-- nothing is skipped and the revoke count is 97. On the gap database, the three are skipped and
-- the revoke count is 88. Both counts assume anon holds nothing on the 36; any anon grant the
-- revoke removes is counted on top. The pre-cut predicate re-run on production (below) is still the gate
-- for a stale census - the exception list does not replace it.
--
-- VERIFY BEFORE USE, owed by the office / DB keeper before applying: re-run the predicate against
-- production before cutting. This file is cut from the 2026-12-10 census as delivered; if a
-- sequence has appeared or vanished since, the list changed and this file is wrong. A named
-- sequence that does not exist in the target fails this migration loudly rather than being skipped,
-- unless it is a named exception above.
--
-- SAFE TO RE-RUN AT ITS OWN ENTRY, without relying on the runner. The pre-image table is created at
-- the top and is the only record of what was taken away, so it is dropped at entry ONLY when it holds
-- nothing. Dropping it unconditionally would be the obvious way to make a failed run leave no trace,
-- and it loses grants: the same measurement as 1295's header - a non-transactional run that recorded
-- rows and then revoked some before failing would re-record only what was left, and the rollback
-- would restore only that. With the conditional drop the original record stays, the re-run revokes
-- what is left, and the rollback restores all of it. A sequence already recorded in the pre-image
-- whose current grants are a proper subset of {SELECT, UPDATE, USAGE} is treated as already removed
-- by a previous partial run and skipped, not raised on; only a sequence NOT in the pre-image, or
-- one whose grants are not a subset of the three, still raises.
--
-- HOW THE ROLLBACK IS PROVED, because a rollback that restores a grant wrongly reopens the hole in
-- the direction nobody looks: it is applied and the ACLs are re-read, not inspected. The pre-image
-- this file records is replayed by `restore_client_sequence_privileges`, and the test applies the
-- revoke and the restore in turn and compares the privilege set before and after, privilege by
-- privilege. The before and after figures are measured on a database built to the census's shape -
-- 36 sequences granting authenticated exactly {SELECT, UPDATE, USAGE} - and the measurement is in
-- the report that carried this patch, not in this comment.
--
-- The pre-image records grantee, privilege and grant option, but not the grantor, so the restore
-- always re-grants as postgres - correct today, because the census grants are all from postgres,
-- and not correct in general.
--
-- WHY THE NUMBER IS 1296, by the rule: tree top 1290, production's applied high-water 1285, floor
-- 1291, and 1291-1295 each reserved by a pushed branch as of 2026-12-10 (1291 compensations bucket,
-- 1292 refusal reason code, 1293 cashier plan prices, 1294 table-default guard, 1295 applier table
-- default). 1296 is free on any ref. Assigned by the DB keeper.
--
-- Predecessor: none. This file revokes materialised sequence grants; it calls no function from 1294
-- or 1295 and patches no object either creates, so it declares no dependency in DEPENDENCIES.txt.

-- A failed run can leave this table behind. An empty leftover is junk and is dropped here; a
-- populated one is the rollback's only record of what was taken away and is kept. See the header for
-- the measurement that makes the unconditional version wrong.
DO $entry$
BEGIN
  -- Nested rather than one AND: on a database where the table does not exist yet, the subquery in a
  -- single expression is planned anyway and fails with "relation does not exist". Each statement in
  -- plpgsql is planned when it is first reached, so nesting keeps the read off the plan.
  IF to_regclass('public._1296_sequence_before') IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public._1296_sequence_before) THEN
      DROP TABLE public._1296_sequence_before;
    END IF;
  END IF;
END
$entry$;

CREATE TABLE IF NOT EXISTS public._1296_sequence_before (
  sequence_name  text    NOT NULL,
  grantee        text    NOT NULL,
  privilege_type text    NOT NULL,
  is_grantable   boolean NOT NULL,
  recorded_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (sequence_name, grantee, privilege_type)
);

-- A record of what was taken away is not client data and must not be client-readable.
REVOKE ALL ON TABLE public._1296_sequence_before FROM PUBLIC, anon, authenticated, service_role;
ALTER TABLE public._1296_sequence_before ENABLE ROW LEVEL SECURITY;

-- The return type changed (it now returns the skipped-exception count as well), so a plain
-- CREATE OR REPLACE cannot replace the integer-returning function from the earlier version of
-- this file. Drop it first; on a fresh database this is a no-op.
DROP FUNCTION IF EXISTS public.revoke_client_sequence_privileges(text);

CREATE OR REPLACE FUNCTION public.revoke_client_sequence_privileges(p_schema text)
RETURNS TABLE(privileges_revoked integer, exceptions_skipped integer)
LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  -- Basenames only; the schema comes from p_schema, so the same function proves the revoke on
  -- the migration's public sequences and on the test's scratch schema. 1295 does the same with
  -- its p_owner parameter, for the same reason.
  v_all     text[] := ARRAY[
    'geo_admin_boundaries_id_seq',
    'geo_aliases_id_seq',
    'pos_alert_dismissals_id_seq',
    'pos_debt_ledger_id_seq',
    'pos_insurance_sales_id_seq',
    'pos_price_history_id_seq',
    'pos_sale_payments_id_seq',
    'pos_stock_batches_id_seq',
    'pos_stock_moves_id_seq',
    'pos_stock_receipts_id_seq',
    'auth_login_attempts_id_seq',
    'cashier_audit_log_id_seq',
    'cashier_license_events_id_seq',
    'cashier_username_changes_id_seq',
    'commission_rates_id_seq',
    'delivery_proof_access_log_id_seq',
    'driver_commission_ledger_id_seq',
    'driver_insurance_ledger_id_seq',
    'driver_insurance_shortfall_events_id_seq',
    'driver_tips_ledger_id_seq',
    'driver_wallet_limits_id_seq',
    'grace_periods_id_seq',
    'insurance_adjustments_id_seq',
    'merchant_cash_ledger_id_seq',
    'merchant_commission_ledger_id_seq',
    'merchant_insurance_ledger_id_seq',
    'merchant_staff_events_id_seq',
    'merchant_wallet_changes_id_seq',
    'merchant_wallet_limits_id_seq',
    'platform_feature_log_id_seq',
    'pos_return_lines_id_seq',
    'pos_stock_flags_id_seq',
    'pos_stock_ops_id_seq',
    'pos_stock_reconcile_id_seq',
    'staff_admin_refusals_id_seq',
    'chat_reference_seq'
  ];
  v_residue text[] := ARRAY[
    'auth_login_attempts_id_seq',
    'cashier_audit_log_id_seq',
    'cashier_license_events_id_seq',
    'cashier_username_changes_id_seq',
    'commission_rates_id_seq',
    'delivery_proof_access_log_id_seq',
    'driver_commission_ledger_id_seq',
    'driver_insurance_ledger_id_seq',
    'driver_insurance_shortfall_events_id_seq',
    'driver_tips_ledger_id_seq',
    'driver_wallet_limits_id_seq',
    'grace_periods_id_seq',
    'insurance_adjustments_id_seq',
    'merchant_cash_ledger_id_seq',
    'merchant_commission_ledger_id_seq',
    'merchant_insurance_ledger_id_seq',
    'merchant_staff_events_id_seq',
    'merchant_wallet_changes_id_seq',
    'merchant_wallet_limits_id_seq',
    'platform_feature_log_id_seq',
    'pos_return_lines_id_seq',
    'pos_stock_flags_id_seq',
    'pos_stock_ops_id_seq',
    'pos_stock_reconcile_id_seq',
    'staff_admin_refusals_id_seq'
  ];
  -- Named exceptions (see the header): basenames, and the reason each may legitimately be absent
  -- in a non-production gap database. The two arrays are parallel: v_exception_reasons[i] is the
  -- reason for v_exception_names[i]. Only these three may be skipped; anything else absent raises.
  v_exception_names text[] := ARRAY[
    'pos_return_lines_id_seq',
    'pos_stock_flags_id_seq',
    'pos_stock_reconcile_id_seq'
  ];
  v_exception_reasons text[] := ARRAY[
    'table pos_return_lines is created by 984 (held out of the gap startup set) and 856 (hidden by the gap skip list); the gap database has no pos_return_lines until the returns chain is applied',
    'table pos_stock_flags is created only by 1243 (held out of the gap startup set); the gap database has no pos_stock_flags until the held-out pos_stock migrations are applied',
    'table pos_stock_reconcile is created only by 1242 (held out of the gap startup set); the gap database has no pos_stock_reconcile until the held-out pos_stock migrations are applied'
  ];
  v_qualified text[];
  v_present   text[] := ARRAY[]::text[];
  v_residue_present text[];
  v_seq     text;
  v_base    text;
  v_table   text;
  v_idx     integer;
  v_privs   text[];
  v_revoked integer := 0;
  v_skipped integer := 0;
  v_skipped_names text[] := ARRAY[]::text[];
  v_skipped_reasons text[] := ARRAY[]::text[];
BEGIN
  IF p_schema IS NULL THEN
    RAISE EXCEPTION '1296: the schema is required; there is no default, because a revoke about the wrong schema is worse than none'
      USING ERRCODE = '22023';
  END IF;

  SELECT array_agg(p_schema || '.' || x ORDER BY x) INTO v_qualified FROM unnest(v_all) x;

  -- A named sequence that does not exist means the census is stale: fail loudly and name it
  -- rather than revoking a shorter list and reporting success. The only way out is the named
  -- exception list above: a sequence on it is skipped, recorded with its reason, and counted.
  -- A present sequence must also match the predicate - authenticated holding exactly
  -- {SELECT, UPDATE, USAGE} from postgres - or the census is stale in the other direction,
  -- with one exception: a sequence already recorded in the pre-image whose grants are now a
  -- proper subset of the three was already removed by a previous partial run, and is skipped
  -- below instead of raising.
  FOREACH v_seq IN ARRAY v_qualified LOOP
    IF to_regclass(v_seq) IS NULL THEN
      v_base := split_part(v_seq, '.', 2);
      v_idx := array_position(v_exception_names, v_base);
      IF v_idx IS NULL THEN
        RAISE EXCEPTION '1296: sequence % from the 2026-12-10 census does not exist in this database - re-run the predicate, the list is stale', v_seq
          USING ERRCODE = '3F000';
      END IF;
      v_skipped := v_skipped + 1;
      v_skipped_names := v_skipped_names || v_seq;
      v_skipped_reasons := v_skipped_reasons || v_exception_reasons[v_idx];
    ELSE
      SELECT array_agg(a.privilege_type::text ORDER BY a.privilege_type) INTO v_privs
        FROM pg_catalog.pg_class c
        JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
        CROSS JOIN LATERAL pg_catalog.aclexplode(c.relacl) a
       WHERE (n.nspname || '.' || c.relname) = v_seq
         AND pg_catalog.pg_get_userbyid(a.grantee) = 'authenticated'
         AND pg_catalog.pg_get_userbyid(a.grantor) = 'postgres';
      IF v_privs IS NOT DISTINCT FROM ARRAY['SELECT', 'UPDATE', 'USAGE'] THEN
        -- The normal path: the census grants are still there, so revoke them.
        v_present := v_present || v_seq;
      ELSIF EXISTS (SELECT 1 FROM public._1296_sequence_before b WHERE b.sequence_name = v_seq)
            AND (v_privs IS NULL OR v_privs <@ ARRAY['SELECT', 'UPDATE', 'USAGE']) THEN
        -- Already removed by a previous partial run: this file recorded the sequence in the
        -- pre-image and then removed some or all of its privileges before failing, so what is
        -- left is a proper subset - a KEEP sequence keeps only USAGE, a RESIDUE sequence keeps
        -- nothing, and array_agg over zero rows is NULL. Skip it: do not add it to v_present,
        -- do not re-record it, do not revoke it again, do not count it. The pre-image
        -- membership is what distinguishes this from a stale census: a sequence NOT in the
        -- pre-image whose grants are a subset still raises below, and so does one whose grants
        -- are not a subset of the three.
        NULL;
      ELSE
        RAISE EXCEPTION '1296: sequence % is present but does not grant authenticated exactly {SELECT, UPDATE, USAGE} from postgres - re-run the predicate, the list is stale', v_seq
          USING ERRCODE = '3F000';
      END IF;
    END IF;
  END LOOP;

  -- Table-side INSERT check, before anything is recorded or revoked, so it fails closed: the
  -- sequence predicate above is re-checked at apply time, but the RESIDUE classification rests
  -- on the tree, not on this database. If production grants a client INSERT on a RESIDUE table
  -- that the tree does not know about - exactly how the sequence grants themselves got there -
  -- removing USAGE would stop writes to that table and nothing would notice. Any RESIDUE table
  -- that grants INSERT to authenticated or anon raises. The owning table is the basename minus
  -- '_id_seq' (all 25 RESIDUE sequences are table-owned). The to_regclass check is an IF first,
  -- not an AND: has_table_privilege raises on a missing table, and a table that does not exist
  -- here has no INSERT grant to check.
  FOREACH v_base IN ARRAY v_residue LOOP
    v_table := p_schema || '.' || regexp_replace(v_base, '_id_seq$', '');
    IF to_regclass(v_table) IS NOT NULL THEN
      IF pg_catalog.has_table_privilege('authenticated', v_table, 'INSERT')
         OR pg_catalog.has_table_privilege('anon', v_table, 'INSERT') THEN
        RAISE EXCEPTION '1296: table % grants INSERT to a client role, so its sequence % is not RESIDUE on this database - re-run the predicate, the list is stale', v_table, p_schema || '.' || v_base
          USING ERRCODE = '42501';
      END IF;
    END IF;
  END LOOP;

  -- The RESIDUE sequences that exist. A skipped exception is not in v_present, so it is not
  -- revoked and not recorded - there is nothing to revoke or restore for a sequence that is
  -- not in this database.
  SELECT array_agg(x ORDER BY x) INTO v_residue_present
    FROM unnest(v_residue) x
   WHERE (p_schema || '.' || x) = ANY(v_present);
  v_residue_present := COALESCE(v_residue_present, ARRAY[]::text[]);

  -- Record what authenticated and anon hold on each present sequence, before anything is taken
  -- away. Both roles' grants are recorded: both roles' grants are revoked, so both are restored.
  -- A skipped exception is not recorded - there is nothing to restore for a sequence that is
  -- not in this database. A sequence skipped as already removed by a previous partial run is
  -- not re-recorded either: its rows are already in the pre-image, and ON CONFLICT DO NOTHING
  -- keeps the original record.
  INSERT INTO public._1296_sequence_before (sequence_name, grantee, privilege_type, is_grantable)
  SELECT n.nspname || '.' || c.relname,
         pg_catalog.pg_get_userbyid(a.grantee),
         a.privilege_type::text,
         a.is_grantable
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL pg_catalog.aclexplode(c.relacl) a
   WHERE c.relkind = 'S'
     AND (n.nspname || '.' || c.relname) = ANY(v_present)
     AND pg_catalog.pg_get_userbyid(a.grantee) IN ('authenticated', 'anon')
  ON CONFLICT DO NOTHING;

  -- UPDATE and SELECT come off every present sequence, for authenticated AND anon: UPDATE is
  -- what gates setval(), and no client needs to read a sequence's current value. An anon grant
  -- would leave setval available via the anon key, and no authenticated-only check would see it.
  FOREACH v_seq IN ARRAY v_present LOOP
    EXECUTE pg_catalog.format('REVOKE UPDATE, SELECT ON SEQUENCE %s FROM authenticated', v_seq);
    EXECUTE pg_catalog.format('REVOKE UPDATE, SELECT ON SEQUENCE %s FROM anon', v_seq);
  END LOOP;

  -- USAGE comes off the present RESIDUE only, for both roles. The 10 KEEP_USAGE and
  -- chat_reference_seq keep it: USAGE is what an insert needs, and those are the sequences a
  -- client inserts through.
  FOREACH v_seq IN ARRAY v_residue_present LOOP
    EXECUTE pg_catalog.format('REVOKE USAGE ON SEQUENCE %s FROM authenticated', p_schema || '.' || v_seq);
    EXECUTE pg_catalog.format('REVOKE USAGE ON SEQUENCE %s FROM anon', p_schema || '.' || v_seq);
  END LOOP;

  -- privileges_revoked counts the privilege grants this call actually removed: the pre-image
  -- rows for the sequences this call revoked, where the privilege is UPDATE or SELECT, or USAGE
  -- on a RESIDUE sequence. A grant the pre-image records but this call keeps - USAGE on a KEEP
  -- sequence - is not counted, and a grant neither role holds is not counted either, so on a
  -- fixture where anon holds nothing the count is the old one: 97 on a complete database (36 x 2
  -- UPDATE/SELECT + 25 USAGE), 88 on the gap database. On a re-run, sequences already removed
  -- are skipped and not in v_present, so they are not counted again.
  SELECT count(*)::integer INTO v_revoked
    FROM public._1296_sequence_before b
   WHERE b.sequence_name = ANY(v_present)
     AND (b.privilege_type IN ('UPDATE', 'SELECT')
          OR (b.privilege_type = 'USAGE'
              AND EXISTS (SELECT 1 FROM unnest(v_residue_present) r
                           WHERE b.sequence_name = p_schema || '.' || r)));

  -- The skipped exceptions are named here, with their reasons, so the output says what was not
  -- revoked and why - not a bare count. The count is also returned, so the caller can assert on it.
  IF v_skipped > 0 THEN
    RAISE NOTICE '1296: skipped % census sequence(s) absent from this database (named exceptions): %', v_skipped,
      (SELECT string_agg(v_skipped_names[i] || ' (' || v_skipped_reasons[i] || ')', '; ' ORDER BY i)
         FROM generate_subscripts(v_skipped_names, 1) i);
  END IF;

  RETURN QUERY SELECT v_revoked, v_skipped;
END
$fn$;

CREATE OR REPLACE FUNCTION public.restore_client_sequence_privileges()
RETURNS integer
LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  r       record;
  v_count integer := 0;
BEGIN
  FOR r IN SELECT * FROM public._1296_sequence_before ORDER BY 1, 2, 3
  LOOP
    EXECUTE pg_catalog.format(
      'GRANT %s ON SEQUENCE %s TO %s%s',
      r.privilege_type,
      r.sequence_name,
      pg_catalog.quote_ident(r.grantee),
      CASE WHEN r.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
    v_count := v_count + 1;
  END LOOP;

  RETURN v_count;
END
$fn$;

-- Neither function is client surface. PUBLIC is revoked explicitly rather than relied on, because a
-- default ACL in this very database grants new functions EXECUTE to client roles.
REVOKE ALL ON FUNCTION public.revoke_client_sequence_privileges(text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.restore_client_sequence_privileges() FROM PUBLIC, anon, authenticated, service_role;

DO $mig$
DECLARE
  v_revoked      integer;
  v_skipped      integer;
  v_recorded     integer;
  v_recorded_seq integer;
  v_bad          text;
BEGIN
  SELECT privileges_revoked, exceptions_skipped
    INTO v_revoked, v_skipped
    FROM public.revoke_client_sequence_privileges('public');

  SELECT count(*), count(DISTINCT sequence_name)
    INTO v_recorded, v_recorded_seq
    FROM public._1296_sequence_before;
  -- The pre-image must hold only the claimed sequences. The census says all 36 grant authenticated
  -- exactly {SELECT, UPDATE, USAGE}, which is 108 rows for authenticated alone; any anon rows
  -- recorded are additional. Fewer rows means either the census was
  -- stale at apply time, or a named exception was skipped because its sequence is absent from
  -- this database - the skipped count above tells which, and the count is reported so it is
  -- visible rather than silently accepted.
  IF EXISTS (SELECT 1 FROM public._1296_sequence_before b
              WHERE b.sequence_name NOT IN (
                'public.geo_admin_boundaries_id_seq', 'public.geo_aliases_id_seq',
                'public.pos_alert_dismissals_id_seq', 'public.pos_debt_ledger_id_seq',
                'public.pos_insurance_sales_id_seq', 'public.pos_price_history_id_seq',
                'public.pos_sale_payments_id_seq', 'public.pos_stock_batches_id_seq',
                'public.pos_stock_moves_id_seq', 'public.pos_stock_receipts_id_seq',
                'public.auth_login_attempts_id_seq', 'public.cashier_audit_log_id_seq',
                'public.cashier_license_events_id_seq', 'public.cashier_username_changes_id_seq',
                'public.commission_rates_id_seq', 'public.delivery_proof_access_log_id_seq',
                'public.driver_commission_ledger_id_seq', 'public.driver_insurance_ledger_id_seq',
                'public.driver_insurance_shortfall_events_id_seq', 'public.driver_tips_ledger_id_seq',
                'public.driver_wallet_limits_id_seq', 'public.grace_periods_id_seq',
                'public.insurance_adjustments_id_seq', 'public.merchant_cash_ledger_id_seq',
                'public.merchant_commission_ledger_id_seq', 'public.merchant_insurance_ledger_id_seq',
                'public.merchant_staff_events_id_seq', 'public.merchant_wallet_changes_id_seq',
                'public.merchant_wallet_limits_id_seq', 'public.platform_feature_log_id_seq',
                'public.pos_return_lines_id_seq', 'public.pos_stock_flags_id_seq',
                'public.pos_stock_ops_id_seq', 'public.pos_stock_reconcile_id_seq',
                'public.staff_admin_refusals_id_seq', 'public.chat_reference_seq')) THEN
    RAISE EXCEPTION '1296: the pre-image recorded a sequence outside the claimed 36, so the revoke touched something it should not have';
  END IF;

  -- No UPDATE or SELECT left for authenticated or anon on any of the 36.
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_bad FROM (
    SELECT unnest(ARRAY[
      'public.geo_admin_boundaries_id_seq', 'public.geo_aliases_id_seq',
      'public.pos_alert_dismissals_id_seq', 'public.pos_debt_ledger_id_seq',
      'public.pos_insurance_sales_id_seq', 'public.pos_price_history_id_seq',
      'public.pos_sale_payments_id_seq', 'public.pos_stock_batches_id_seq',
      'public.pos_stock_moves_id_seq', 'public.pos_stock_receipts_id_seq',
      'public.auth_login_attempts_id_seq', 'public.cashier_audit_log_id_seq',
      'public.cashier_license_events_id_seq', 'public.cashier_username_changes_id_seq',
      'public.commission_rates_id_seq', 'public.delivery_proof_access_log_id_seq',
      'public.driver_commission_ledger_id_seq', 'public.driver_insurance_ledger_id_seq',
      'public.driver_insurance_shortfall_events_id_seq', 'public.driver_tips_ledger_id_seq',
      'public.driver_wallet_limits_id_seq', 'public.grace_periods_id_seq',
      'public.insurance_adjustments_id_seq', 'public.merchant_cash_ledger_id_seq',
      'public.merchant_commission_ledger_id_seq', 'public.merchant_insurance_ledger_id_seq',
      'public.merchant_staff_events_id_seq', 'public.merchant_wallet_changes_id_seq',
      'public.merchant_wallet_limits_id_seq', 'public.platform_feature_log_id_seq',
      'public.pos_return_lines_id_seq', 'public.pos_stock_flags_id_seq',
      'public.pos_stock_ops_id_seq', 'public.pos_stock_reconcile_id_seq',
      'public.staff_admin_refusals_id_seq', 'public.chat_reference_seq']) s
  ) x
  -- A sequence that is not in this database (a skipped named exception) has no privileges to
  -- verify, so it is excluded here; has_sequence_privilege raises on a missing sequence, so
  -- the exclusion must come first. Only named exceptions may be absent - the function above
  -- already raised on anything else. CASE WHEN, not AND: SQL does not guarantee AND evaluation
  -- order, so the existence check must be a guarantee, not a coincidence. The check covers
  -- anon as well as authenticated: an anon UPDATE would leave setval available via the anon key.
  WHERE CASE WHEN to_regclass(s) IS NOT NULL THEN
    (pg_catalog.has_sequence_privilege('authenticated', s, 'UPDATE')
      OR pg_catalog.has_sequence_privilege('authenticated', s, 'SELECT')
      OR pg_catalog.has_sequence_privilege('anon', s, 'UPDATE')
      OR pg_catalog.has_sequence_privilege('anon', s, 'SELECT'))
  END;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1296: authenticated or anon still holds UPDATE or SELECT on %', v_bad;
  END IF;

  -- No USAGE left for authenticated or anon on the 25 RESIDUE.
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_bad FROM (
    SELECT unnest(ARRAY[
      'public.auth_login_attempts_id_seq', 'public.cashier_audit_log_id_seq',
      'public.cashier_license_events_id_seq', 'public.cashier_username_changes_id_seq',
      'public.commission_rates_id_seq', 'public.delivery_proof_access_log_id_seq',
      'public.driver_commission_ledger_id_seq', 'public.driver_insurance_ledger_id_seq',
      'public.driver_insurance_shortfall_events_id_seq', 'public.driver_tips_ledger_id_seq',
      'public.driver_wallet_limits_id_seq', 'public.grace_periods_id_seq',
      'public.insurance_adjustments_id_seq', 'public.merchant_cash_ledger_id_seq',
      'public.merchant_commission_ledger_id_seq', 'public.merchant_insurance_ledger_id_seq',
      'public.merchant_staff_events_id_seq', 'public.merchant_wallet_changes_id_seq',
      'public.merchant_wallet_limits_id_seq', 'public.platform_feature_log_id_seq',
      'public.pos_return_lines_id_seq', 'public.pos_stock_flags_id_seq',
      'public.pos_stock_ops_id_seq', 'public.pos_stock_reconcile_id_seq',
      'public.staff_admin_refusals_id_seq']) s
  ) x
  WHERE CASE WHEN to_regclass(s) IS NOT NULL THEN
    (pg_catalog.has_sequence_privilege('authenticated', s, 'USAGE')
      OR pg_catalog.has_sequence_privilege('anon', s, 'USAGE'))
  END;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1296: authenticated or anon still holds USAGE on a RESIDUE sequence: %', v_bad;
  END IF;

  -- USAGE retained on the 10 KEEP_USAGE and on chat_reference_seq: those are the sequences a
  -- client inserts through, and revoking USAGE there would stop the insert itself.
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_bad FROM (
    SELECT unnest(ARRAY[
      'public.geo_admin_boundaries_id_seq', 'public.geo_aliases_id_seq',
      'public.pos_alert_dismissals_id_seq', 'public.pos_debt_ledger_id_seq',
      'public.pos_insurance_sales_id_seq', 'public.pos_price_history_id_seq',
      'public.pos_sale_payments_id_seq', 'public.pos_stock_batches_id_seq',
      'public.pos_stock_moves_id_seq', 'public.pos_stock_receipts_id_seq',
      'public.chat_reference_seq']) s
  ) x
  WHERE CASE WHEN to_regclass(s) IS NOT NULL THEN
    NOT pg_catalog.has_sequence_privilege('authenticated', s, 'USAGE')
  END;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1296: authenticated lost USAGE on a sequence that must keep it: %', v_bad;
  END IF;

  -- Schema-level check: the three checks above loop over the same 36 names, so a sequence NOT
  -- in the list would pass silently. No sequence in public may grant UPDATE or SELECT to
  -- authenticated or anon, with no exceptions. The exception list is empty because a scan of a
  -- scratch database built to the scope file's shape - the 36, plus the sequences the scope file
  -- deliberately lists as out of scope that live in public
  -- (public._cashier_key_failures_id_seq, public.direct_payment_events_id_seq, neither carrying
  -- a client role; net.http_request_queue_id_seq, cron.jobid_seq, cron.runid_seq and
  -- realtime.subscription_id_seq live in their own schemas, not in public, and
  -- auth.refresh_tokens_id_seq lives in auth) - found no other sequence in public granting
  -- UPDATE or SELECT to authenticated or anon, before or after the revoke. So this check is
  -- strict: if a sequence is added later that grants a client role UPDATE or SELECT, this
  -- fails loudly and the exception must be named here deliberately, not silently passed.
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_bad FROM (
    SELECT n.nspname || '.' || c.relname AS s
      FROM pg_catalog.pg_class c
      JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public'
       AND c.relkind = 'S'
       AND (pg_catalog.has_sequence_privilege('authenticated', n.nspname || '.' || c.relname, 'UPDATE')
         OR pg_catalog.has_sequence_privilege('authenticated', n.nspname || '.' || c.relname, 'SELECT')
         OR pg_catalog.has_sequence_privilege('anon', n.nspname || '.' || c.relname, 'UPDATE')
         OR pg_catalog.has_sequence_privilege('anon', n.nspname || '.' || c.relname, 'SELECT'))
  ) x;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1296: a sequence outside the claimed 36 still grants UPDATE or SELECT to authenticated or anon: %', v_bad;
  END IF;

  RAISE NOTICE '1296: revoked % privilege(s) for authenticated and anon on the present census sequences (UPDATE and SELECT on each present sequence, USAGE on each present RESIDUE); skipped % named exception(s) absent from this database; pre-image holds % grant row(s) on % sequence(s); USAGE retained on the 10 KEEP_USAGE and chat_reference_seq', v_revoked, v_skipped, v_recorded, v_recorded_seq;
END
$mig$;
