-- Rollback for 973: put back the 24 policies that could never fire.
--
-- READ THIS BEFORE RUNNING IT. This restores dead policies on purpose. After it
-- commits, public.delivery_batches, public.reservations, public.service_bookings,
-- public.service_providers, public.settlement_requests, the admin tables and the
-- cash/commission/tips tables carry policies that still cannot fire, because
-- the roles they name still hold no privilege for their commands. The pre-973 state is dead weight, not a hole:
-- these policies never granted anybody anything.
--
-- Every policy body below is verbatim from the catalog dump taken before 973
-- was written (pgTAP job 146082436111, run 47649021902): command, permissive
-- or restrictive, roles, USING and WITH CHECK exactly as pg_get_expr rendered
-- them. Where the dump showed no expression for a clause, the clause is
-- omitted rather than guessed.
--
--
-- WHAT THIS FILE DOES, AND WHAT IT DOES NOT. 24 DROP POLICY IF EXISTS followed
-- by 24 CREATE POLICY, then one block that puts 471's policy pin for
-- public.reservations back to the value 973 captured before it dropped two of
-- that table's insert policies, then a DROP of 973's marker table. It changes
-- no privilege: there is no GRANT and no REVOKE in it, and it must not grow one.
-- In particular it does not grant SELECT on public.suggestions, and it does not
-- take one back: 973 never granted or revoked anything on that table, and
-- table-level SELECT stays absent, which is what keeps admin_notes, reviewed_at,
-- reviewed_by and linked_url out of an owner's reach. If a later edit leaves a
-- grant at the end, that edit is wrong.
--
-- The pin is restored from 973's capture, not recomputed, and it is written only
-- after the state it pins is back: for each captured table this recomputes the
-- access surface and refuses unless it equals the captured pin, so a pin is never
-- written over a table whose policies are missing or different. A rollback that
-- writes the pin anyway would look successful and restore nothing.
--
-- Each recreate is preceded by DROP POLICY IF EXISTS so the file can be re-run
-- against a database where the policy is already back.

DROP POLICY IF EXISTS "admin_management owner delete" ON public.admin_management;
CREATE POLICY "admin_management owner delete" ON public.admin_management
  FOR DELETE TO public USING (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS "admin_management owner insert" ON public.admin_management;
CREATE POLICY "admin_management owner insert" ON public.admin_management
  FOR INSERT TO public WITH CHECK (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS "admin_management owner update" ON public.admin_management;
CREATE POLICY "admin_management owner update" ON public.admin_management
  FOR UPDATE TO public USING (_is_owner_uid(auth.uid())) WITH CHECK (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS "admin_permission_grants owner delete" ON public.admin_permission_grants;
CREATE POLICY "admin_permission_grants owner delete" ON public.admin_permission_grants
  FOR DELETE TO public USING (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS "admin_permission_grants owner insert" ON public.admin_permission_grants;
CREATE POLICY "admin_permission_grants owner insert" ON public.admin_permission_grants
  FOR INSERT TO public WITH CHECK (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS "admin_permission_grants owner update" ON public.admin_permission_grants;
CREATE POLICY "admin_permission_grants owner update" ON public.admin_permission_grants
  FOR UPDATE TO public USING (_is_owner_uid(auth.uid())) WITH CHECK (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS "admin_region_assignments owner delete" ON public.admin_region_assignments;
CREATE POLICY "admin_region_assignments owner delete" ON public.admin_region_assignments
  FOR DELETE TO public USING (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS "admin_region_assignments owner insert" ON public.admin_region_assignments;
CREATE POLICY "admin_region_assignments owner insert" ON public.admin_region_assignments
  FOR INSERT TO public WITH CHECK (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS "admin_region_assignments owner update" ON public.admin_region_assignments;
CREATE POLICY "admin_region_assignments owner update" ON public.admin_region_assignments
  FOR UPDATE TO public USING (_is_owner_uid(auth.uid())) WITH CHECK (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS delivery_batches_read_driver ON public.delivery_batches;
CREATE POLICY delivery_batches_read_driver ON public.delivery_batches
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = delivery_batches.driver_id) AND (d.user_id = auth.uid())))));

DROP POLICY IF EXISTS delivery_batches_read_merchant ON public.delivery_batches;
CREATE POLICY delivery_batches_read_merchant ON public.delivery_batches
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM merchants m
  WHERE ((m.id = delivery_batches.merchant_id) AND (m.owner_user_id = auth.uid())))));

DROP POLICY IF EXISTS driver_commission_read_own ON public.driver_commission_accounts;
CREATE POLICY driver_commission_read_own ON public.driver_commission_accounts
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = driver_commission_accounts.driver_id) AND (d.user_id = auth.uid())))));

DROP POLICY IF EXISTS driver_commission_ledger_read_own ON public.driver_commission_ledger;
CREATE POLICY driver_commission_ledger_read_own ON public.driver_commission_ledger
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = driver_commission_ledger.driver_id) AND (d.user_id = auth.uid())))));

DROP POLICY IF EXISTS driver_tips_read_own ON public.driver_tips_ledger;
CREATE POLICY driver_tips_read_own ON public.driver_tips_ledger
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = driver_tips_ledger.driver_id) AND (d.user_id = auth.uid())))));

DROP POLICY IF EXISTS merchant_cash_balances_read_own ON public.merchant_cash_balances;
CREATE POLICY merchant_cash_balances_read_own ON public.merchant_cash_balances
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM merchants m
  WHERE ((m.id = merchant_cash_balances.merchant_id) AND (m.owner_user_id = auth.uid())))));

DROP POLICY IF EXISTS merchant_cash_ledger_read_own ON public.merchant_cash_ledger;
CREATE POLICY merchant_cash_ledger_read_own ON public.merchant_cash_ledger
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM merchants m
  WHERE ((m.id = merchant_cash_ledger.merchant_id) AND (m.owner_user_id = auth.uid())))));

DROP POLICY IF EXISTS merchant_cash_payout_requests_read_own ON public.merchant_cash_payout_requests;
CREATE POLICY merchant_cash_payout_requests_read_own ON public.merchant_cash_payout_requests
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM merchants m
  WHERE ((m.id = merchant_cash_payout_requests.merchant_id) AND (m.owner_user_id = auth.uid())))));

DROP POLICY IF EXISTS res_user_create ON public.reservations;
CREATE POLICY res_user_create ON public.reservations
  FOR INSERT TO public WITH CHECK ((auth.uid() = user_id));

DROP POLICY IF EXISTS reservations_insert_own ON public.reservations;
CREATE POLICY reservations_insert_own ON public.reservations
  FOR INSERT TO public WITH CHECK ((auth.uid() = user_id));

DROP POLICY IF EXISTS "Users can create own bookings" ON public.service_bookings;
CREATE POLICY "Users can create own bookings" ON public.service_bookings
  FOR INSERT TO public WITH CHECK ((auth.uid() = user_id));

DROP POLICY IF EXISTS "Public can view available providers" ON public.service_providers;
CREATE POLICY "Public can view available providers" ON public.service_providers
  FOR SELECT TO public USING ((is_available = true));

DROP POLICY IF EXISTS service_providers_select_own ON public.service_providers;
CREATE POLICY service_providers_select_own ON public.service_providers
  FOR SELECT TO authenticated USING ((user_id = auth.uid()));

DROP POLICY IF EXISTS settlement_requests_read_own ON public.settlement_requests;
CREATE POLICY settlement_requests_read_own ON public.settlement_requests
  FOR SELECT TO public USING ((((requester_type = 'driver'::text) AND (EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = settlement_requests.requester_id) AND (d.user_id = auth.uid()))))) OR ((requester_type = 'merchant'::text) AND (EXISTS ( SELECT 1
   FROM merchants m
  WHERE ((m.id = settlement_requests.requester_id) AND (m.owner_user_id = auth.uid())))))));

DROP POLICY IF EXISTS "admins insert suggestions" ON public.suggestions;
CREATE POLICY "admins insert suggestions" ON public.suggestions
  FOR INSERT TO public WITH CHECK (is_admin());

-- ── put 471's pin for public.reservations back ──────────────────────────────
-- 973 moved that pin because it dropped res_user_create and
-- reservations_insert_own. They are back above, so the access surface is the
-- pre-973 one again and the pin has to be the pre-973 value. That value is read
-- from the capture 973 wrote, never typed here: a literal md5 would be a number
-- nobody can check, and if it were wrong the drift guard would go quiet while
-- describing a table nobody has.
DO $$
DECLARE
  v_before text[];
  v_tbl text;
  v_pin text;
  v_now text;
  v_drift text;
BEGIN
  IF to_regclass('public.migration_973_pin_before') IS NULL THEN
    RAISE NOTICE '973 rollback: no captured pin in this database; nothing to restore';
    RETURN;
  END IF;

  SELECT pins_before INTO v_before FROM public.migration_973_pin_before WHERE id;
  IF v_before IS NULL OR cardinality(v_before) = 0 THEN
    RAISE NOTICE '973 rollback: the capture holds no pins; nothing to restore';
    RETURN;
  END IF;

  IF to_regclass('public.cashier_policy_pins') IS NULL THEN
    RAISE EXCEPTION '973 rollback: the policies are back but 471''s pin table is gone, so the pin cannot be restored';
  END IF;

  IF to_regprocedure('public._cashier_policy_set_md5(text)') IS NULL THEN
    RAISE EXCEPTION '973 rollback: public._cashier_policy_set_md5 is gone, so the restored policy set cannot be checked against the pin it is restored to';
  END IF;

  FOR v_tbl, v_pin IN
    SELECT split_part(b, '|', 1), split_part(b, '|', 2) FROM unnest(v_before) b
  LOOP
    -- The pin goes back only once the table it pins is back. This is the check
    -- that stops the file from reporting a restore it did not make.
    v_now := public._cashier_policy_set_md5(v_tbl);
    IF v_now IS DISTINCT FROM v_pin THEN
      RAISE EXCEPTION
        '973 rollback: the policy set this pin describes is not back on public.% '
        '(captured %, this database computes %). The pin was not written.',
        v_tbl, v_pin, v_now;
    END IF;

    UPDATE public.cashier_policy_pins SET pin = v_pin, pinned_at = now() WHERE table_name = v_tbl;
    IF NOT FOUND THEN
      INSERT INTO public.cashier_policy_pins(table_name, pin) VALUES (v_tbl, v_pin);
    END IF;
    RAISE NOTICE '973 rollback: restored 471''s pin for public.%', v_tbl;
  END LOOP;

  SELECT string_agg(d, ', ' ORDER BY d) INTO v_drift
    FROM public.cashier_policy_pin_drift() d
   WHERE d IN (SELECT split_part(b, '|', 1) FROM unnest(v_before) b);
  IF v_drift IS NOT NULL THEN
    RAISE EXCEPTION '973 rollback: the pin still drifts after the restore: %', v_drift;
  END IF;
END $$;

DROP TABLE IF EXISTS public.migration_973_pin_before;
