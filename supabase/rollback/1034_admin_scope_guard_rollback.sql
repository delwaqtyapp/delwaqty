-- ---------- measured pins, 2026-12-07 (local PG 16.2, in the 1034 state) ----------
-- Every policy below renders to its pin after 1034, and re-applying 1034's five
-- ALTER POLICY expressions restores exactly these values, so a re-apply cannot drift one:
--   merchant_ledger.merchant_ledger_read_own                qual       a7864a43c33f163f8b44118e8c1460e7
--   merchant_payout_requests.merchant_payout_requests_read_own qual    a7864a43c33f163f8b44118e8c1460e7
--   driver_obligations.driver_obligations_read_own          qual       f1b34983c53d1c2977fff76fabd3ed8d
--   order_tracking.ot_insert_participants                   with_check a2068368ce58572cf5543c55c457c018
--   order_tracking.ot_view_participants                     qual       981f4f9985061676f79b0e99350fc248
-- Perturbed to USING (true) or WITH CHECK (true), all five render
-- b326b5062b2f0e69046810717534cb09, so no pin above is satisfiable by a loosened policy.

-- 1034_admin_scope_guard_rollback.sql
--
-- Restores the five policy expressions and drops the guard. "Verbatim" here means
-- the exact rendered expression: the migration's preflight pins md5(pg_get_expr(...)),
-- which is the stored parse tree re-rendered by Postgres, not the literal text in
-- pg_policy. The restored expressions render to the same md5s the preflight pinned,
-- which is what makes them the same expression and not a re-derivation from intent;
-- the round trip is proved by reading those md5s back after this file runs.
--
-- NOT RE-RUNNABLE, AND THE REFUSAL IS THE POINT. This file acts only on a database
-- that is exactly in 1034's state: five policies depending on the guard, each rendering
-- to the post-image pin. Run a second time after a successful rollback it refuses at the
-- count gate below (nothing depends on the guard any more) rather than reporting success
-- for having done nothing; run against a database 1034 never touched it refuses the same
-- way. A file that reports success without knowing what it changed is the failure this
-- repository keeps paying for, so this one says so instead. Nothing is altered on any
-- refusal path.
--
-- The ledger is not this file's to touch: if the 1034 row stays in
-- supabase_migrations.schema_migrations, a pending-only deployment will not re-apply
-- 1034. The notice at the bottom says so, in the same shape 892's rollback uses.

-- ---------- refuse to run over somebody else's change ----------
-- The migration's preflight pins what it replaces; this is the same idea pointing the other
-- way. Each of the five policies must currently render to the expression 1034 installed, or
-- this file is about to overwrite a later migration's change and say nothing about it. A
-- rollback that silently reverts somebody else's fix is worse than no rollback: the operator
-- believes they are going back to a known state and is in fact going sideways to a state
-- that never existed.
--
-- The post-image pins are the same five the migration carries, measured the same way: a
-- local PG 16.2 scratch database with 1007 applied and then 1034 at 409145fe, read from
-- pg_policy with md5(pg_get_expr(...)). Their lengths count the newlines in the rendered
-- expression, so a whitespace difference refuses by design.
--
-- The refusal path below is measured, not hoped for. On 2026-12-07, with each of the five
-- policies changed after 1034 in turn, this file's preflight fired once per policy and exited 3,
-- naming the policy and both hashes - the one it found and the one 1034 installs - with the
-- guard function still present and the other four policies untouched.
DO $pre_rollback$
DECLARE
  r record;
  v_q text; v_w text;
  v_guard oid;
  v_refs int;
BEGIN
  -- How many policies actually depend on the guard. The five names below are the ones
  -- 1034 rewrote; they are not necessarily every policy that calls it, and a later
  -- migration can add a sixth arm. Without this count the five restores succeed and the
  -- failure surfaces at DROP FUNCTION - after the restores have run. The applier's single
  -- transaction would undo that, but the safety would be the applier's rather than this
  -- file's, and a hand run in a client without an explicit transaction would leave five
  -- policies reverted and the guard still installed. Read from pg_depend rather than by
  -- matching text: pg_depend is the same fact that makes DROP FUNCTION fail.
  v_guard := to_regprocedure('public._admin_scope_guard(uuid)');
  IF v_guard IS NULL THEN
    v_refs := 0;
  ELSE
    SELECT count(*) INTO v_refs
      FROM pg_depend d
      JOIN pg_policy p ON p.oid = d.objid
     WHERE d.classid = 'pg_policy'::regclass
       AND d.refclassid = 'pg_proc'::regclass
       AND d.refobjid = v_guard;
  END IF;

  IF v_refs <> 5 THEN
    RAISE EXCEPTION '1034 rollback: % policies depend on public._admin_scope_guard(uuid) and 1034 rewrote five. Restoring the five by name and then dropping the function would either fail at the DROP after the restores had already run, or restore a state 1034 never produced. Nothing has been altered. List the dependents with: SELECT c.relname, p.polname FROM pg_depend d JOIN pg_policy p ON p.oid = d.objid JOIN pg_class c ON c.oid = p.polrelid WHERE d.classid = ''pg_policy''::regclass AND d.refclassid = ''pg_proc''::regclass AND d.refobjid = to_regprocedure(''public._admin_scope_guard(uuid)'');', v_refs
      USING ERRCODE='raise_exception';
  END IF;

  FOR r IN
    SELECT * FROM (VALUES
      ('merchant_ledger','merchant_ledger_read_own','a7864a43c33f163f8b44118e8c1460e7','d41d8cd98f00b204e9800998ecf8427e'),
      ('merchant_payout_requests','merchant_payout_requests_read_own','a7864a43c33f163f8b44118e8c1460e7','d41d8cd98f00b204e9800998ecf8427e'),
      ('driver_obligations','driver_obligations_read_own','f1b34983c53d1c2977fff76fabd3ed8d','d41d8cd98f00b204e9800998ecf8427e'),
      ('order_tracking','ot_insert_participants','d41d8cd98f00b204e9800998ecf8427e','a2068368ce58572cf5543c55c457c018'),
      ('order_tracking','ot_view_participants','981f4f9985061676f79b0e99350fc248','d41d8cd98f00b204e9800998ecf8427e')
    ) v(tbl, pol, post_qmd5, post_wmd5)
  LOOP
    SELECT COALESCE(pg_get_expr(p.polqual,p.polrelid),''), COALESCE(pg_get_expr(p.polwithcheck,p.polrelid),'')
      INTO v_q, v_w
      FROM pg_policy p JOIN pg_class c ON c.oid=p.polrelid JOIN pg_namespace ns ON ns.oid=c.relnamespace
     WHERE ns.nspname='public' AND c.relname=r.tbl AND p.polname=r.pol;

    IF NOT FOUND OR v_q IS NULL THEN
      RAISE EXCEPTION '1034 rollback: policy %.% does not exist, so there is nothing to restore and this is not the database this file was written for', r.tbl, r.pol
        USING ERRCODE='raise_exception';
    END IF;

    IF r.post_qmd5 = '00000000000000000000000000000000' OR r.post_wmd5 = '00000000000000000000000000000000' THEN
      RAISE EXCEPTION '1034 rollback: the post-image pins are unfilled, so this file cannot tell whether %.% still carries the expression 1034 installed. Fill post_qmd5 and post_wmd5 from the rehearsal run that measured them. Refusing to overwrite a policy on the strength of a function name.', r.tbl, r.pol
        USING ERRCODE='raise_exception';
    END IF;

    IF md5(v_q) <> r.post_qmd5 OR md5(v_w) <> r.post_wmd5 THEN
      RAISE EXCEPTION '1034 rollback: policy %.% is not the expression 1034 installed (qual md5 %, check md5 %; 1034 installed % / %). A later migration has changed it. Restoring the pre-1034 expression here would silently revert that change, so this file stops. Read the policy, decide which state you want, and restore by hand if you still want the old arm.', r.tbl, r.pol, md5(v_q), md5(v_w), r.post_qmd5, r.post_wmd5
        USING ERRCODE='raise_exception';
    END IF;
  END LOOP;
END
$pre_rollback$;

-- ---------- restore the five admin arms exactly ----------
ALTER POLICY "merchant_ledger_read_own" ON public.merchant_ledger
  USING ((_admin_write_scope(_ops_scope_region(_merchant_region_id(merchant_id))) OR _owns_merchant_row(merchant_id)));

ALTER POLICY "merchant_payout_requests_read_own" ON public.merchant_payout_requests
  USING ((_admin_write_scope(_ops_scope_region(_merchant_region_id(merchant_id))) OR _owns_merchant_row(merchant_id)));

ALTER POLICY "driver_obligations_read_own" ON public.driver_obligations
  USING ((_admin_write_scope(_ops_scope_region(_merchant_region_id(merchant_id))) OR (EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = driver_obligations.driver_id) AND (d.user_id = auth.uid())))) OR _owns_merchant_row(merchant_id)));

ALTER POLICY "ot_insert_participants" ON public.order_tracking
  WITH CHECK (((EXISTS ( SELECT 1
   FROM orders oa
  WHERE ((oa.id = order_tracking.order_id) AND _admin_write_scope(_ops_scope_region(_merchant_region_id(oa.merchant_id)))))) OR (EXISTS ( SELECT 1
   FROM orders o
  WHERE ((o.id = order_tracking.order_id) AND (_owns_merchant_row(o.merchant_id) OR (o.driver_id IN ( SELECT d.id
           FROM drivers d
          WHERE (d.user_id = auth.uid())))))))));

ALTER POLICY "ot_view_participants" ON public.order_tracking
  USING (((EXISTS ( SELECT 1
   FROM orders oa
  WHERE ((oa.id = order_tracking.order_id) AND _admin_write_scope(_ops_scope_region(_merchant_region_id(oa.merchant_id)))))) OR (EXISTS ( SELECT 1
   FROM orders o
  WHERE ((o.id = order_tracking.order_id) AND ((o.user_id = auth.uid()) OR _owns_merchant_row(o.merchant_id) OR (o.driver_id IN ( SELECT d.id
           FROM drivers d
          WHERE (d.user_id = auth.uid())))))))));

DROP FUNCTION IF EXISTS public._admin_scope_guard(uuid);

DO $pre1034notice$
BEGIN
  RAISE NOTICE 'ACTION REQUIRED, once this rollback has COMMITTED: it restored the five policy expressions and did NOT touch supabase_migrations.schema_migrations. The ledger row still says 1034 was applied, so a pending-only deployment will not re-apply it, and a merchant with no coordinates is unreadable again until the fix is back. KEEP THE ROW. Do not delete it: deleting it does not make this file applicable again (the applier refuses any version at or below its high-water mark, which rolling back never lowers), so the file would be neither recorded nor applicable, and the delete destroys the only record of what actually ran. A rolled-back fix comes back as a new migration number, reviewed with its own pre-image guard, not by re-selecting this file.';
END
$pre1034notice$;
