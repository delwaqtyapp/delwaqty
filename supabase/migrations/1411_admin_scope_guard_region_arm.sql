-- 1411: the admin arm of five policies stops resolving a region for a non-admin.
--
-- WHAT THIS IS, AND WHAT IT IS NOT. It is not a fix for a merchant who cannot
-- read his own ledger: on this tree that merchant does not exist, because nothing
-- in the chain can raise. Every function the admin arm touches is total today -
-- _is_owner_uid, _is_active_admin_uid, _is_country_admin_uid, _admin_write_scope,
-- _admin_covers_region, _ops_scope_region, _merchant_region_id, _point_region_id,
-- geo_region_for_point and _owns_merchant_row carry no RAISE at all, and
-- geo_region_for_point returns at most one row (every SELECT INTO in it is
-- LIMIT 1), so _point_region_id cannot raise 21000 either.
--
-- What it removes is a call: every non-admin read of these five policies runs
-- _merchant_region_id -> _point_region_id -> geo_region_for_point, once per row,
-- through SECURITY DEFINER, to answer a question the owner arm then overrides.
-- And it closes the hazard that call represents - if any of those three ever gains
-- a raise or a second row, the failure would land on a merchant reading his own
-- ledger, not on an admin.
--
-- THE FIVE. Each wraps an admin arm in the region resolver as the FIRST arm of an
-- OR whose later arms are the merchant owner, the driver or the order participant,
-- as 449 left them:
--
--   driver_obligations_read_own      (449:462)
--   merchant_ledger_read_own         (449:468)
--   merchant_payout_requests_read_own(449:471)
--   ot_insert_participants           (449:484)
--   ot_view_participants             (449:493)
--
-- WHY THE HELPER TAKES A MERCHANT AND NOT A REGION. A function argument is
-- evaluated before the call, so a helper called as
-- _admin_scope_guard(_merchant_region_id(merchant_id)) would still run
-- _merchant_region_id for every non-admin - the very call this file exists to
-- take off that path. The policies therefore pass the merchant ID, which is a
-- plain column on the row, and the resolution happens inside the CASE.
--
-- WHAT IS CLAIMED AND HOW. That a non-admin never reaches the resolver follows
-- from two facts, and it is stated here as an argument rather than as a
-- measurement: CASE evaluates only the selected branch, and the policies pass a
-- column. No call count is asserted anywhere in this file or its test; a test that
-- claimed one would be claiming an observation nobody made.
--
-- COST: nil. _admin_write_scope already calls _is_active_admin_uid, so this moves
-- the same check one frame earlier rather than adding one, and it removes a
-- resolver call that today runs for every non-admin row.
--
-- THE NULL-REGION QUESTION IS NOT DECIDED HERE. _ops_scope_region keeps exactly
-- the answer it gives today (NULL resolves to the root); this file changes who is
-- asked, never what the answer means.
--
-- THE LATER ARMS ARE UNTOUCHED. The merchant owner, the driver and the order
-- participant keep the text 449 left, so no access decision changes - and the
-- test proves that by measuring every actor's row counts before and after rather
-- than by asserting that the rewrite looks equivalent.

-- ---------------------------------------------------------------------------
-- Preflight: the five are where this file thinks they are, and still carry the
-- admin arm this file is here to replace. A missing policy or a moved expression
-- refuses; nothing is rewritten on a guess.
-- ---------------------------------------------------------------------------
DO $preflight$
DECLARE
  v_missing text[] := ARRAY[]::text[];
  v_expr text;
  r record;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('merchant_ledger', 'merchant_ledger_read_own'),
      ('merchant_payout_requests', 'merchant_payout_requests_read_own'),
      ('driver_obligations', 'driver_obligations_read_own'),
      ('order_tracking', 'ot_insert_participants'),
      ('order_tracking', 'ot_view_participants')
    ) AS t(tbl, pol)
  LOOP
    SELECT COALESCE(pg_get_expr(p.polqual, p.polrelid),
                    pg_get_expr(p.polwithcheck, p.polrelid)) INTO v_expr
      FROM pg_policy p
      JOIN pg_class c ON c.oid = p.polrelid
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public' AND c.relname = r.tbl AND p.polname = r.pol;
    IF v_expr IS NULL THEN
      v_missing := v_missing || (r.tbl || '.' || r.pol || ' (absent)');
      CONTINUE;
    END IF;
    IF position('_ops_scope_region' in v_expr) = 0 THEN
      v_missing := v_missing || (r.tbl || '.' || r.pol || ' (no region arm)');
    END IF;
    IF position('_admin_scope_guard' in v_expr) > 0 THEN
      v_missing := v_missing || (r.tbl || '.' || r.pol || ' (already guarded)');
    END IF;
  END LOOP;
  IF array_length(v_missing, 1) > 0 THEN
    RAISE EXCEPTION '1411 preflight: the five policies are not the shape this file was cut against: %', v_missing;
  END IF;
END
$preflight$;

-- ---------------------------------------------------------------------------
-- The helper. STABLE SECURITY DEFINER with search_path pinned, like every other
-- resolver in this chain, and granted to authenticated because a policy expression
-- is evaluated as the querying role: without the grant the five policies below
-- would fail closed for everyone, including the owner.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._admin_scope_guard(p_merchant uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  -- NOT a region resolver, and it does not decide what a NULL region means.
  -- _ops_scope_region owns that decision (NULL resolves to the root) and
  -- _admin_write_scope owns the answer for an admin; this decides WHO GETS ASKED
  -- and then asks them. CASE evaluates the selected branch and nothing else, so a
  -- merchant owner, a driver and an order participant never run the resolver at
  -- all - the region is resolved here, inside the admin branch, and never on the
  -- path a non-admin takes.
  RETURN CASE
    WHEN public._is_owner_uid(auth.uid()) THEN true
    WHEN public._is_active_admin_uid(auth.uid())
      THEN public._admin_write_scope(
             public._ops_scope_region(
               public._merchant_region_id(p_merchant)))
    ELSE false
  END;
END
$fn$;

REVOKE ALL ON FUNCTION public._admin_scope_guard(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._admin_scope_guard(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- The five policies. Only the first arm changes; every later arm is the text 449
-- left, so the merchant owner, the driver and the order participant keep exactly
-- the access they have today.
-- ---------------------------------------------------------------------------
ALTER POLICY merchant_ledger_read_own ON public.merchant_ledger
  USING ((public._admin_scope_guard(merchant_id))
         OR public._owns_merchant_row(merchant_id));

ALTER POLICY merchant_payout_requests_read_own ON public.merchant_payout_requests
  USING ((public._admin_scope_guard(merchant_id))
         OR public._owns_merchant_row(merchant_id));

ALTER POLICY driver_obligations_read_own ON public.driver_obligations
  USING ((public._admin_scope_guard(merchant_id))
         OR (EXISTS (SELECT 1 FROM drivers d
                      WHERE d.id = driver_obligations.driver_id
                        AND d.user_id = auth.uid()))
         OR public._owns_merchant_row(merchant_id));

ALTER POLICY ot_insert_participants ON public.order_tracking
  WITH CHECK ((EXISTS (SELECT 1 FROM orders oa
                WHERE oa.id = order_tracking.order_id
                  AND public._admin_scope_guard(oa.merchant_id)))
              OR (EXISTS (SELECT 1 FROM orders o
                   WHERE o.id = order_tracking.order_id
                     AND (public._owns_merchant_row(o.merchant_id)
                          OR o.driver_id IN (SELECT d.id FROM drivers d
                                              WHERE d.user_id = auth.uid())))));

ALTER POLICY ot_view_participants ON public.order_tracking
  USING ((EXISTS (SELECT 1 FROM orders oa
           WHERE oa.id = order_tracking.order_id
             AND public._admin_scope_guard(oa.merchant_id)))
         OR (EXISTS (SELECT 1 FROM orders o
              WHERE o.id = order_tracking.order_id
                AND (o.user_id = auth.uid()
                     OR public._owns_merchant_row(o.merchant_id)
                     OR o.driver_id IN (SELECT d.id FROM drivers d
                                         WHERE d.user_id = auth.uid())))));

-- ---------------------------------------------------------------------------
-- Postcheck: the five carry the guard, none still carries the bare admin arm, and
-- the helper exists at the arity the policies call.
-- ---------------------------------------------------------------------------
DO $postcheck$
DECLARE
  v_expr text;
  v_norm text;
  v_bad text[] := ARRAY[]::text[];
  r record;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('merchant_ledger', 'merchant_ledger_read_own'),
      ('merchant_payout_requests', 'merchant_payout_requests_read_own'),
      ('driver_obligations', 'driver_obligations_read_own'),
      ('order_tracking', 'ot_insert_participants'),
      ('order_tracking', 'ot_view_participants')
    ) AS t(tbl, pol)
  LOOP
    SELECT COALESCE(pg_get_expr(p.polqual, p.polrelid),
                    pg_get_expr(p.polwithcheck, p.polrelid)) INTO v_expr
      FROM pg_policy p
      JOIN pg_class c ON c.oid = p.polrelid
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public' AND c.relname = r.tbl AND p.polname = r.pol;
    IF v_expr IS NULL OR position('_admin_scope_guard' in replace(v_expr, 'public.', '')) = 0 THEN
      v_bad := v_bad || (r.tbl || '.' || r.pol || ' (guard missing)');
    END IF;
    -- MATCHED AGAINST THE DEPARSED TEXT WITH THE SCHEMA PREFIX STRIPPED.
    -- pg_get_expr qualifies a function name according to the session search_path,
    -- so the same expression can come back as `_admin_write_scope(...)` or as
    -- `public._admin_write_scope(...)`. A check written against the unqualified
    -- form is dead whenever the qualifier appears, and a dead check and a passing
    -- check are the same green run - which matters here, because this is the
    -- assertion that would catch a half-applied rewrite. Stripping 'public.' is
    -- safe: it cannot appear in a policy expression for any other reason.
    v_norm := replace(v_expr, 'public.', '');
    IF v_expr IS NOT NULL AND position('_admin_write_scope(_ops_scope_region' in v_norm) > 0 THEN
      v_bad := v_bad || (r.tbl || '.' || r.pol || ' (bare admin arm still present)');
    END IF;
  END LOOP;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '1411 postcheck: %', v_bad;
  END IF;
  IF to_regprocedure('public._admin_scope_guard(uuid)') IS NULL THEN
    RAISE EXCEPTION '1411 postcheck: the helper is not installed';
  END IF;
END
$postcheck$;
