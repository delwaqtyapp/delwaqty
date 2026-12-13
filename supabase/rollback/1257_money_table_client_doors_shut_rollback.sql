-- Rollback for 1257: put back the two client doors the migration shut on the money tables.
--
-- 1257 did four things, and this file undoes exactly those four:
--   1. REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.platform_settlements FROM authenticated, anon
--   2. DROP POLICY settlements_admin_insert ON public.platform_settlements
--   3. REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.pos_sales FROM authenticated, anon
--   4. DROP POLICY pos_sales_admin ON public.pos_sales and create it again as SELECT-only
--
-- The anon half is restored for the same reason the authenticated half is: a rollback returns the
-- database to the state the tree carried before the migration, and `anon` held INSERT, UPDATE, DELETE
-- and TRUNCATE on both tables there (000_baseline.sql:22288-22316, 22318-22346). Restoring only the
-- client role would leave a rollback that does not roll back, and the next reader would have to guess
-- which of the two states this file meant to leave behind.
--
-- The state restored here is the one the tree carries, read out of a database built from it
-- (master cb620b35a, 472 migrations, then pg_policies and has_table_privilege) rather than
-- copied from a header:
--   * `authenticated` held SELECT, INSERT, UPDATE and DELETE on both tables.
--   * settlements_admin_insert is the baseline's policy. 000_baseline.sql:19853 created it as
--     FOR INSERT TO authenticated WITH CHECK ((admin_id = auth.uid()) AND is_admin()), and
--     367_admin_policy_sweep_stage2.sql:105 altered it, replacing the is_admin() half of that
--     WITH CHECK with public._is_country_admin_uid(auth.uid()) and changing nothing else. 359
--     never mentions this policy; an earlier draft of this header said it created it, which is
--     wrong. 367 altered only the WITH CHECK, so the command and the role are the ones the live
--     catalog carries: INSERT, `authenticated`.
--   * pos_sales_admin was FOR ALL TO authenticated, with the same
--     public._admin_write_scope(public._merchant_region_id(merchant_id)) expression in USING
--     and in WITH CHECK, as 359_close_admin_passthroughs.sql:115-120 defines it.
--
-- The FOR ALL half is the one that is easy to lose. 1257 revoked INSERT, UPDATE and DELETE on
-- pos_sales, and the INSERT and UPDATE the client role held there came from the policy's being FOR
-- ALL as well as from the table grant. A rollback that restored the DELETE grant alone would leave
-- an admin able to delete a sale and still unable to insert one.
--
-- Each policy is dropped before it is created, so the file leaves the same state whether or not
-- 1257 was applied: where it was not, the DROP takes the policy 1257 would have dropped and the
-- CREATE writes back the same definition. Nothing here touches data, drops a table or changes a
-- function.

GRANT INSERT, UPDATE, DELETE ON public.platform_settlements TO authenticated, anon;
GRANT TRUNCATE ON public.platform_settlements TO authenticated, anon;

DROP POLICY IF EXISTS settlements_admin_insert ON public.platform_settlements;
CREATE POLICY settlements_admin_insert ON public.platform_settlements
  FOR INSERT TO authenticated
  WITH CHECK ((admin_id = auth.uid()) AND public._is_country_admin_uid(auth.uid()));

GRANT INSERT, UPDATE, DELETE ON public.pos_sales TO authenticated, anon;
GRANT TRUNCATE ON public.pos_sales TO authenticated, anon;

DROP POLICY IF EXISTS pos_sales_admin ON public.pos_sales;
CREATE POLICY pos_sales_admin ON public.pos_sales
  FOR ALL TO authenticated
  USING (public._admin_write_scope(public._merchant_region_id(merchant_id)))
  WITH CHECK (public._admin_write_scope(public._merchant_region_id(merchant_id)));

-- The 471 pin in the other direction: restoring the DELETE grant and the FOR ALL policy moves
-- pos_sales's access surface back, so the pin has to be retaken here too, or the rollback leaves
-- cashier_policy_pin_drift() reporting pos_sales and every later migration fails on a drift this
-- file caused.
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('pos_sales', public._cashier_policy_set_md5('pos_sales'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

DO $r1257$
DECLARE
  v_missing text;
BEGIN
  -- Postcheck: each of the four doors, asserted by name, so a rollback that restored three of
  -- them fails here instead of reading like a success.
  SELECT string_agg(p, ', ') INTO v_missing
    FROM unnest(ARRAY[
      CASE WHEN NOT has_table_privilege('authenticated','public.platform_settlements','INSERT')
           THEN 'platform_settlements INSERT' END,
      CASE WHEN NOT has_table_privilege('authenticated','public.platform_settlements','UPDATE')
           THEN 'platform_settlements UPDATE' END,
      CASE WHEN NOT has_table_privilege('authenticated','public.platform_settlements','DELETE')
           THEN 'platform_settlements DELETE' END,
      CASE WHEN NOT has_table_privilege('authenticated','public.pos_sales','INSERT')
           THEN 'pos_sales INSERT' END,
      CASE WHEN NOT has_table_privilege('authenticated','public.pos_sales','UPDATE')
           THEN 'pos_sales UPDATE' END,
      CASE WHEN NOT has_table_privilege('authenticated','public.pos_sales','DELETE')
           THEN 'pos_sales DELETE' END,
      CASE WHEN NOT has_table_privilege('anon','public.platform_settlements','INSERT')
           THEN 'platform_settlements INSERT (anon)' END,
      CASE WHEN NOT has_table_privilege('anon','public.platform_settlements','UPDATE')
           THEN 'platform_settlements UPDATE (anon)' END,
      CASE WHEN NOT has_table_privilege('anon','public.platform_settlements','DELETE')
           THEN 'platform_settlements DELETE (anon)' END,
      CASE WHEN NOT has_table_privilege('anon','public.pos_sales','INSERT')
           THEN 'pos_sales INSERT (anon)' END,
      CASE WHEN NOT has_table_privilege('anon','public.pos_sales','UPDATE')
           THEN 'pos_sales UPDATE (anon)' END,
      CASE WHEN NOT has_table_privilege('anon','public.pos_sales','DELETE')
           THEN 'pos_sales DELETE (anon)' END,
      CASE WHEN NOT has_table_privilege('authenticated','public.platform_settlements','TRUNCATE')
           THEN 'platform_settlements TRUNCATE (authenticated)' END,
      CASE WHEN NOT has_table_privilege('anon','public.platform_settlements','TRUNCATE')
           THEN 'platform_settlements TRUNCATE (anon)' END,
      CASE WHEN NOT has_table_privilege('authenticated','public.pos_sales','TRUNCATE')
           THEN 'pos_sales TRUNCATE (authenticated)' END,
      CASE WHEN NOT has_table_privilege('anon','public.pos_sales','TRUNCATE')
           THEN 'pos_sales TRUNCATE (anon)' END
    ]) AS p
   WHERE p IS NOT NULL;

  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'r1257: a client write privilege is still missing after the grant: %', v_missing;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname = 'public' AND tablename = 'platform_settlements'
       AND policyname = 'settlements_admin_insert'
       AND cmd = 'INSERT' AND roles = ARRAY['authenticated']::name[]
       AND with_check LIKE '%admin_id = auth.uid()%'
       AND with_check LIKE '%_is_country_admin_uid%'
  ) THEN
    RAISE EXCEPTION 'r1257: settlements_admin_insert is not back as the INSERT policy for authenticated with the 367 WITH CHECK';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname = 'public' AND tablename = 'pos_sales'
       AND policyname = 'pos_sales_admin'
       AND cmd = 'ALL' AND roles = ARRAY['authenticated']::name[]
       AND qual LIKE '%_admin_write_scope%'
       AND with_check LIKE '%_admin_write_scope%'
  ) THEN
    RAISE EXCEPTION 'r1257: pos_sales_admin is not back as the FOR ALL policy for authenticated, so INSERT and UPDATE through the client role are still shut';
  END IF;

  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift() AS d(x) WHERE x = 'pos_sales') THEN
    RAISE EXCEPTION 'r1257: the pos_sales policy pin still drifts after the restore';
  END IF;

  RAISE NOTICE 'r1257: platform_settlements and pos_sales INSERT/UPDATE/DELETE/TRUNCATE are open to authenticated and anon again; settlements_admin_insert is back as 000_baseline.sql:19853 created it and 367:105 altered it, pos_sales_admin is back as 359:115-120 defines it, and the pos_sales pin is retaken';
END
$r1257$;
