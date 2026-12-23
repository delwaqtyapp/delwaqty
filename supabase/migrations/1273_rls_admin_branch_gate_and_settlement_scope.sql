-- 1273: stop the admin branch of three RLS policies from running for people who are not admins,
-- and stop settlements_admin_region from walking the region tree once per row.
--
-- RENUMBERED FROM 1261. 1261 is held by #1384's anon-grant file, a different migration. 1273
-- was free when this was written: master's newest is 1260, #1384 has 1261, #1387 has 1262, and
-- #1424 is closed with its 1271 folded into 1262. The renumber is the whole of that change;
-- this file, its rollback and its test all say 1273, because check_rollback_coverage and
-- check_chain_registry key on the number and a test named for another number is a test the
-- chain does not pair.
--
-- WHY (measured, PostgreSQL 17 + PostGIS, authenticated role, 6,000 orders / 25,000 order_payments /
-- 2,000 platform_settlements / 100 shops; numbers in the hand-off report):
--   * The admin branch of "Admins can view all orders", "Admins can update any order" and
--     order_payments_select calls _merchant_region_id(merchant_id) twice per row. That is a PostGIS
--     point-in-polygon lookup, about 0.9 ms each. Any non-admin query that reaches a row the user does
--     not own (an unfiltered count, a scan the planner cannot narrow) pays it for every row:
--     "select count(*) from order_payments" as a merchant took 4.2 s. With the gate below it takes 58 ms.
--   * settlements_admin_region calls is_admin_for_region(region_id) per row. That walks the region tree
--     with a recursive CTE per call: 1.1 ms per row for a regional admin (2.2 s for 2,000 rows).
--     Resolved once per query it costs a few milliseconds.
-- The merchant-facing policies (orders_select_merchant_owner, orders_update_merchant_owner, products_*)
-- are NOT touched: they are measured at well under 1 ms on the paths the app uses. See the report.
--
-- ZERO ACCESS CHANGE, argued, and checked by comparing visible row sets before and after for owner,
-- country admin, regional admin, village admin, merchant owner and customer:
--   1. Gate. Every admin predicate on these policies is false for anyone for whom
--      _is_active_admin_uid(auth.uid()) is false. has_permission, admin_has_row_permission and
--      _admin_write_scope each return true for the owner and otherwise require _is_active_admin_uid(),
--      and _is_active_admin_uid() is true for the owner. So (gate AND predicate) = predicate.
--      The gate is (SELECT _is_active_admin_uid((SELECT auth.uid()))): constant arguments, planned once.
--   2. Settlements. is_admin_for_region(r) = active admin AND _region_in_scope(uid, r). Since 358,
--      _region_in_scope is true for the owner, false for a NULL region, and otherwise exactly: an
--      assignment with scope 'self' and region = r, or scope 'descendants' and r in the subtree.
--      _admin_scope_region_ids() returns exactly that set for auth.uid(); the owner is already
--      covered by the _is_country_admin_uid branch, which is kept. Unassigned admins are in scope
--      of nothing in either state - 358 removed the branch that used to say otherwise - so they are
--      not an exception here either.
--
-- THE OWNER CASE IS LOAD-BEARING, and it is the reason the settlements rewrite keeps the
-- _is_country_admin_uid branch instead of relying on the scope set. _region_in_scope (358:19)
-- short-circuits true for users.role = 'owner'. _admin_scope_region_ids() has no owner arm at all:
-- it reads admin_region_assignments, and an owner has no row there, so it returns the empty set.
-- The owner's settlements visibility therefore survives on _is_country_admin_uid alone, which is
-- `_is_owner_uid(p_uid) OR (...)` (356:33) and covers the owner through its first branch. Delete
-- that branch and the owner sees no settlements at all. The owner rows in the equivalence test are
-- what make that a fact instead of a sentence.
--
-- THE PRE-STATE GUARD IS SEMANTIC, NOT A TEXT PIN. The first draft compared pg_policies.qual
-- against four hand-written strings. That is rejected, and the reason is mechanical: qual is
-- pg_get_expr(polqual, polrelid), which deparses under the session search_path and is free to
-- re-parenthesise, to spell a call with or without its schema, and to render IN (SELECT ...) as
-- = ANY (SELECT ...). The same file would pass on one connection and abort on another, and a
-- behaviour-identical rewrite of a predicate would stop the migration.
--
-- public._rls_admin_gate_ok() asks only about the names the rewrite depends on, and accepts
-- exactly two states:
--   pre-state   the gate is absent from the three policies that gain it, and
--               settlements_admin_region still calls is_admin_for_region per row;
--   post-state  the gate is present in all three, and settlements_admin_region reads the
--               once-per-query set _admin_scope_region_ids().
-- A policy that is missing, a predicate renamed or dropped, or a half-applied file (the gate on
-- one or two of the three, or a settlements branch that does not match the gate) is a move, and
-- the function returns false. Behaviour is deliberately not asserted here: the equivalence test
-- compares visible row sets before and after for nine identities, which is where behaviour belongs.
--
-- ACLs: _admin_scope_region_ids is executable by authenticated only (anon cannot read these
-- tables). _rls_admin_gate_ok is a diagnostic and is granted to service_role only; the migration
-- itself runs as the owner, which always holds EXECUTE.
-- Pre-state of every policy is asserted; drift aborts before any policy is altered.
-- REVERSIBLE: see supabase/rollback/1273_rls_admin_branch_gate_and_settlement_scope_rollback.sql.

CREATE OR REPLACE FUNCTION public._rls_admin_gate_ok()
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path TO 'public', 'pg_temp'
AS $function$
  WITH pol AS (
    SELECT p.tablename, p.policyname,
           coalesce(p.qual, '') || ' ' || coalesce(p.with_check, '') AS body
      FROM pg_policies p
     WHERE p.schemaname = 'public'
       AND (p.tablename, p.policyname) IN (
             ('orders',               'Admins can view all orders'),
             ('orders',               'Admins can update any order'),
             ('order_payments',       'order_payments_select'),
             ('platform_settlements', 'settlements_admin_region'))
  ), gated AS (
    SELECT count(*)::int AS n
      FROM pol
     WHERE pol.tablename <> 'platform_settlements'
       AND position('_is_active_admin_uid' in pol.body) > 0
  ), sett AS (
    SELECT pol.body FROM pol WHERE pol.tablename = 'platform_settlements'
  )
  SELECT
        (SELECT count(*) FROM pol) = 4
    AND NOT EXISTS (
          SELECT 1 FROM pol
           WHERE pol.tablename <> 'platform_settlements'
             AND (position('admin_has_row_permission' in pol.body) = 0
               OR position('_merchant_region_id' in pol.body) = 0
               OR position('_admin_write_scope' in pol.body) = 0))
    AND NOT EXISTS (
          SELECT 1 FROM pol
           WHERE pol.tablename = 'platform_settlements'
             AND (position('_is_country_admin_uid' in pol.body) = 0
               OR (position('is_admin_for_region' in pol.body) = 0
                   AND position('_admin_scope_region_ids' in pol.body) = 0)))
    AND gated.n IN (0, 3)
    AND coalesce(
          (gated.n = 0
           AND (SELECT position('_admin_scope_region_ids' in sett.body) FROM sett) = 0)
          OR (gated.n = 3
              AND (SELECT position('_admin_scope_region_ids' in sett.body) FROM sett) > 0),
          false)
  FROM gated;
$function$;
REVOKE ALL ON FUNCTION public._rls_admin_gate_ok() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._rls_admin_gate_ok() TO service_role;

DO $guard$
BEGIN
  IF public._rls_admin_gate_ok() IS NOT TRUE THEN
    RAISE EXCEPTION '1273 aborted: the admin-branch pre-state has moved (a policy is missing, a predicate is gone, or this file is already half applied). No policy has been altered.';
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public._admin_scope_region_ids()
RETURNS SETOF uuid
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  WITH RECURSIVE sub(id) AS (
    SELECT a.region_id FROM public.admin_region_assignments a
     WHERE a.admin_id = auth.uid() AND a.scope = 'descendants'
    UNION
    SELECT r.id FROM public.regions r JOIN sub s ON r.parent_region_id = s.id
  )
  SELECT a.region_id FROM public.admin_region_assignments a
   WHERE a.admin_id = auth.uid() AND a.scope = 'self'
  UNION
  SELECT id FROM sub;
$function$;
REVOKE ALL ON FUNCTION public._admin_scope_region_ids() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._admin_scope_region_ids() TO authenticated;

ALTER POLICY "Admins can view all orders" ON public.orders
  USING ((SELECT public._is_active_admin_uid((SELECT auth.uid())))
         AND admin_has_row_permission('ORDER_VIEW'::text, _merchant_region_id(merchant_id))
         AND _admin_write_scope(_merchant_region_id(merchant_id)));

ALTER POLICY "Admins can update any order" ON public.orders
  USING ((SELECT public._is_active_admin_uid((SELECT auth.uid())))
         AND admin_has_row_permission('ORDER_MANAGE'::text, _merchant_region_id(merchant_id))
         AND _admin_write_scope(_merchant_region_id(merchant_id)))
  WITH CHECK ((SELECT public._is_active_admin_uid((SELECT auth.uid())))
         AND admin_has_row_permission('ORDER_MANAGE'::text, _merchant_region_id(merchant_id))
         AND _admin_write_scope(_merchant_region_id(merchant_id)));

ALTER POLICY order_payments_select ON public.order_payments
  USING (EXISTS (
    SELECT 1 FROM public.orders o
     WHERE o.id = order_payments.order_id
       AND (o.user_id = (SELECT auth.uid())
            OR _is_merchant_owner_only(o.merchant_id)
            OR ((SELECT public._is_active_admin_uid((SELECT auth.uid())))
                AND admin_has_row_permission('ORDER_VIEW'::text, _merchant_region_id(o.merchant_id))
                AND _admin_write_scope(_merchant_region_id(o.merchant_id))))));

ALTER POLICY settlements_admin_region ON public.platform_settlements
  USING ((SELECT public._is_country_admin_uid((SELECT auth.uid())))
         OR ((SELECT public._is_active_admin_uid((SELECT auth.uid())))
             AND region_id IS NOT NULL
             AND region_id IN (SELECT public._admin_scope_region_ids())));

-- The guard accepts the pre-state and the post-state, so on its own it cannot prove that the
-- four ALTER POLICY statements above landed. This does: it asserts the post-state by name - the
-- gate and every predicate each ALTER carries beside it, so an ALTER that dropped one of them
-- cannot apply green and leave that policy broader for admins than it was - and
-- it raises rather than leave a half-gated file behind. A migration that cannot fail when its
-- own DDL did nothing is a migration that reports success for work it did not do.
DO $post$
DECLARE
  v_bad text;
BEGIN
  SELECT string_agg(x.what, ' ') INTO v_bad FROM (
    SELECT t.tbl || '.' || t.pol AS what
      FROM (VALUES
        ('orders',         'Admins can view all orders'),
        ('orders',         'Admins can update any order'),
        ('order_payments', 'order_payments_select')) AS t(tbl, pol)
     WHERE NOT EXISTS (
       SELECT 1 FROM pg_policies p
        WHERE p.schemaname = 'public' AND p.tablename = t.tbl AND p.policyname = t.pol
          AND position('_is_active_admin_uid'
                       in coalesce(p.qual, '') || ' ' || coalesce(p.with_check, '')) > 0
          AND position('admin_has_row_permission'
                       in coalesce(p.qual, '') || ' ' || coalesce(p.with_check, '')) > 0
          AND position('_merchant_region_id'
                       in coalesce(p.qual, '') || ' ' || coalesce(p.with_check, '')) > 0
          AND position('_admin_write_scope'
                       in coalesce(p.qual, '') || ' ' || coalesce(p.with_check, '')) > 0)
    UNION ALL
    SELECT 'platform_settlements.settlements_admin_region'
     WHERE NOT EXISTS (
       SELECT 1 FROM pg_policies p
        WHERE p.schemaname = 'public' AND p.tablename = 'platform_settlements'
          AND p.policyname = 'settlements_admin_region'
          AND position('_admin_scope_region_ids' in coalesce(p.qual, '')) > 0
          AND position('is_admin_for_region' in coalesce(p.qual, '')) = 0)
  ) x;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1273: the post-state is wrong after the ALTER POLICY statements: %', v_bad;
  END IF;
END
$post$;
