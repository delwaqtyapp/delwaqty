-- 1034_admin_scope_guard.sql
--
-- WHY THIS EXISTS. Five policies put an admin arm in _ops_scope_region as the first
-- arm of an OR whose later arms are the merchant owner, the driver or the order
-- participant:
--
--   merchant_ledger_read_own, merchant_payout_requests_read_own,
--   driver_obligations_read_own, order_tracking ot_insert_participants,
--   order_tracking ot_view_participants
--
-- A function argument is evaluated before the call, and Postgres does not guarantee
-- the evaluation order of OR, so the region call runs for readers it was never
-- written for. With one root region that is invisible: the call resolves to the root
-- and the later arm answers. With two roots it raises, and it raises for them.
--
-- MEASURED, on staging, one rolled-back transaction, 1007 applied, a second root
-- region inserted, a merchant with no coordinates, each read under SET LOCAL ROLE
-- authenticated with the JWT sub set per actor:
--
--   merchant owner reads merchant_ledger   => RAISED: ops_scope_region: 2 root regions exist
--   driver reads driver_obligations        => RAISED: ops_scope_region: 2 root regions exist
--   customer reads order_tracking          => RAISED: ops_scope_region: 2 root regions exist
--   owner reads merchant_ledger            => RAISED: ops_scope_region: 2 root regions exist
--
-- The fourth is the one that decides the shape of the fix: the owner raises too,
-- because the wrapper's argument is evaluated before _admin_write_scope can
-- short-circuit for him. So the repair cannot lean on that short-circuit; it has to
-- stop the argument being evaluated at all.
--
-- WHAT IT DOES. Adds public._admin_scope_guard(p_region uuid) and rewrites the admin
-- arm of those five policies to call it. The guard is a CASE, and CASE evaluates only
-- the branch it selects:
--
--   owner            -> true, without evaluating the region call;
--   active admin     -> _admin_write_scope(_ops_scope_region(p_region)), which is
--                       exactly today's answer for an admin, including the refusal
--                       when a NULL-region row meets more than one root;
--   everyone else    -> false, without evaluating the region call.
--
-- WHAT IT DOES NOT DO. It is not a region resolver and it does not decide what a
-- NULL region means. That is _ops_scope_region's question and the ADR's answer; this
-- only decides whether the region call runs. It also does not touch the later arms of
-- any policy: the merchant owner, the driver and the participant see exactly what
-- they saw before, and the test proves that by row count.
--
-- EXECUTE ON THIS HELPER STAYS PUBLIC-GRANTED, ON PURPOSE. Every other helper in
-- this repo is revoked from PUBLIC, anon and authenticated, and this one is not, and
-- that difference is load-bearing: an RLS policy calls the function as the querying
-- role, so revoking EXECUTE from authenticated would make all five policies error
-- for every real user - the merchant reading his own ledger included. Do not "fix"
-- this for consistency with 1007, 1013 or 356. A later reader will find it precisely
-- because it looks like an oversight, and the repair would break five policies.
--
-- ORDERING. 1034 is above every number on master and above 1007, and it changes no
-- function that 1007 defines, so the two can apply in either order. It does not call
-- _ops_scope_region from a SQL-language function body of its own: the call sits inside
-- a CASE inside this helper, which is the whole point.

-- ---------- preflight: the five expressions must be the ones this file was cut against ----------
-- Pinned by md5 of the stored expression, not by substring: a LIKE passes an
-- expression that keeps the shape and changes who it lets in. The pins were read from
-- pg_policy on staging on 2026-12-07, where production is identical.
DO $pre1034$
DECLARE
  r record;
  v_q text; v_w text;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('merchant_ledger','merchant_ledger_read_own','708b5fbb79c05a71196d9d550d367530','d41d8cd98f00b204e9800998ecf8427e'),
      ('merchant_payout_requests','merchant_payout_requests_read_own','708b5fbb79c05a71196d9d550d367530','d41d8cd98f00b204e9800998ecf8427e'),
      ('driver_obligations','driver_obligations_read_own','650e70b14b534a1690ccbde46724db19','d41d8cd98f00b204e9800998ecf8427e'),
      ('order_tracking','ot_insert_participants','d41d8cd98f00b204e9800998ecf8427e','b755f0b60fc34e86e9bd779afc3e9029'),
      ('order_tracking','ot_view_participants','7a931fefd1008e9d06824d357b75b264','d41d8cd98f00b204e9800998ecf8427e')
    ) v(tbl, pol, qmd5, wmd5)
  LOOP
    SELECT COALESCE(pg_get_expr(p.polqual,p.polrelid),''), COALESCE(pg_get_expr(p.polwithcheck,p.polrelid),'')
      INTO v_q, v_w
      FROM pg_policy p JOIN pg_class c ON c.oid=p.polrelid JOIN pg_namespace ns ON ns.oid=c.relnamespace
     WHERE ns.nspname='public' AND c.relname=r.tbl AND p.polname=r.pol;

    -- NOT FOUND is the case this branch exists for: a dropped or renamed policy
    -- returns no row, so both variables come back NULL and the pin below would
    -- otherwise report "not the expression this file was cut against" when the
    -- truth is "this policy is not here". v_q IS NULL is kept alongside it because
    -- the two are the same condition stated twice, and a reader should not have to
    -- know which one PL/pgSQL guarantees.
    IF NOT FOUND OR v_q IS NULL THEN
      RAISE EXCEPTION '1034 preflight: policy %.% does not exist. Refusing to guess what to replace.', r.tbl, r.pol
        USING ERRCODE='raise_exception';
    END IF;

    IF v_q LIKE '%_admin_scope_guard(%' OR v_w LIKE '%_admin_scope_guard(%' THEN
      RAISE NOTICE '1034: %.% already calls _admin_scope_guard - nothing to replace here', r.tbl, r.pol;
      CONTINUE;
    END IF;

    IF md5(v_q) <> r.qmd5 OR md5(v_w) <> r.wmd5 THEN
      RAISE EXCEPTION '1034 preflight: policy %.% is not the expression 1034 was cut against (qual md5 %, check md5 %). Refusing to replace it. Found qual: %', r.tbl, r.pol, md5(v_q), md5(v_w), left(v_q,300)
        USING ERRCODE='raise_exception';
    END IF;
  END LOOP;
END
$pre1034$;

-- ---------- the guard ----------
CREATE OR REPLACE FUNCTION public._admin_scope_guard(p_region uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- NOT a region resolver, and it does not decide what a NULL region means. That is
  -- _ops_scope_region's question, answered elsewhere. This decides whether the region
  -- call runs at all: CASE evaluates only the selected branch, so a non-admin reader
  -- never reaches _ops_scope_region, and the owner never reaches it either. The owner
  -- branch is first because _admin_write_scope's own short-circuit happens after its
  -- argument has already been evaluated.
  SELECT CASE
           WHEN public._is_owner_uid(auth.uid()) THEN true
           WHEN public._is_active_admin_uid(auth.uid())
             THEN public._admin_write_scope(public._ops_scope_region(p_region))
           ELSE false
         END;
$function$;

-- ---------- the five admin arms ----------
ALTER POLICY "merchant_ledger_read_own" ON public.merchant_ledger
  USING ((_admin_scope_guard(_merchant_region_id(merchant_id)) OR _owns_merchant_row(merchant_id)));

ALTER POLICY "merchant_payout_requests_read_own" ON public.merchant_payout_requests
  USING ((_admin_scope_guard(_merchant_region_id(merchant_id)) OR _owns_merchant_row(merchant_id)));

ALTER POLICY "driver_obligations_read_own" ON public.driver_obligations
  USING ((_admin_scope_guard(_merchant_region_id(merchant_id)) OR (EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = driver_obligations.driver_id) AND (d.user_id = auth.uid())))) OR _owns_merchant_row(merchant_id)));

ALTER POLICY "ot_insert_participants" ON public.order_tracking
  WITH CHECK (((EXISTS ( SELECT 1
   FROM orders oa
  WHERE ((oa.id = order_tracking.order_id) AND _admin_scope_guard(_merchant_region_id(oa.merchant_id))))) OR (EXISTS ( SELECT 1
   FROM orders o
  WHERE ((o.id = order_tracking.order_id) AND (_owns_merchant_row(o.merchant_id) OR (o.driver_id IN ( SELECT d.id
           FROM drivers d
          WHERE (d.user_id = auth.uid())))))))));

ALTER POLICY "ot_view_participants" ON public.order_tracking
  USING (((EXISTS ( SELECT 1
   FROM orders oa
  WHERE ((oa.id = order_tracking.order_id) AND _admin_scope_guard(_merchant_region_id(oa.merchant_id))))) OR (EXISTS ( SELECT 1
   FROM orders o
  WHERE ((o.id = order_tracking.order_id) AND ((o.user_id = auth.uid()) OR _owns_merchant_row(o.merchant_id) OR (o.driver_id IN ( SELECT d.id
           FROM drivers d
          WHERE (d.user_id = auth.uid())))))))));
