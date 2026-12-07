-- 1030_merchant_ledger_append_only.sql
--
-- WHAT THIS IS
--   public.merchant_ledger is where a merchant's balance lives: every credit and debit that decides
--   what he is owed and what he has been paid. Nothing in the schema refused a delete on it. This file
--   makes an accident a decision: a BEFORE DELETE row trigger and a BEFORE TRUNCATE statement trigger
--   raise by name, DELETE and TRUNCATE are revoked from the authenticated role, and the one place that
--   deletes from the table on purpose - 726's demo-shop purge - now disables the trigger for exactly
--   the one statement it needs and re-enables it immediately after.
--
-- WHY THIS TABLE AND NOT ANOTHER
--   The asymmetry was backwards. platform_settlements, a remittance ledger the merchant payout path
--   never touches, got two guards in 1027 and 1028. merchant_ledger is the ledger a merchant would
--   care about, and until this file nothing refused anything on it: a deleted debit row silently
--   restores a balance, and a deleted credit row silently removes money he was owed, with no record
--   that either happened.
--
-- THE ONE DECIDED EXCEPTION
--   726's admin_purge_demo_merchant removes a demo shop completely on the owner's decision, and it
--   deletes that shop's ledger rows as part of it. It is the only delete path in the tree. This file
--   re-emits its body with the guard disabled for the single ledger statement and re-enabled directly
--   after, so the window is one statement wide and any failure later in the purge rolls the disable
--   back with the rest of the transaction. The purge's own guards are untouched: owner only, demo
--   flag, exact confirm name, no live orders, no approved payout, no wallet movement.
--
--   The proof that the exception still works is 726's own test, case D, which purges a demo shop
--   holding a ledger row and asserts the row is gone. It runs in the same harness as this file, so if
--   this re-emission ever loses the disable, that test goes red rather than the purge failing in
--   production.
--
-- TWO SITUATIONS, TWO MESSAGES
--   A ledger row with an order_id records the money for a named order; a row without one is a payout
--   debit or a manual adjustment. The remedies differ, so the trigger reads the row it is refusing: an
--   order-linked entry says which order's record it changes, and a standalone entry says plainly that
--   nothing depends on it and that the refusal is a policy. Both give the deliberate statement, for
--   the reason 1028's header gives: disabling a trigger requires table ownership, an owner can
--   already drop it, and a guard that hides its own escape hatch only makes the honest path harder
--   than the dishonest one.
--
-- WHO OWNS admin_purge_demo_merchant FROM HERE ON
--   This file carries the authoritative body of public.admin_purge_demo_merchant. 726's copy is
--   historical: it is applied, its text is what it was, and it is left exactly as written - but anyone
--   reading it in six months is reading superseded text, because the function that runs is the one
--   below. The pin pair names the change: this file refuses to re-emit a body whose md5(prosrc) is not
--   37d0d6124089e4eb7805340521d4a167, and its postcheck asserts the body it installed is
--   b6d07089dd0e88ca741d1b9ed0f25cc1. The difference between those two hashes is the DISABLE TRIGGER /
--   ENABLE TRIGGER pair around the ledger delete, and nothing else.
--
-- NOT IN THIS FILE
--   The 2dp scale of merchant_ledger.amount and merchant_payout_requests.amount. Measured as a defect
--   on a local harness - merchant_request_payout accepts 10.0055 and stores it at scale 4, while the
--   wallet top-up path in 533:467 rounds before writing - and now carried by 1032, which records
--   production's counts and refuses a fractional row rather than rounding one.
--
-- GRANT STATE THIS FILE LEAVES, RECORDED RATHER THAN CLOSED
--   DELETE and TRUNCATE are revoked from authenticated only. service_role, postgres and supabase_admin
--   keep both, and the trigger covers them because BYPASSRLS does not bypass a trigger.

CREATE OR REPLACE FUNCTION public.merchant_ledger_refuse_delete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_desc text;
BEGIN
  IF TG_OP = 'TRUNCATE' THEN
    RAISE EXCEPTION 'merchant_ledger cannot be truncated: it is the record of what every merchant is owed and has been paid, and a truncate would remove all of it at once. If this is a deliberate reset of a database nobody depends on, disable the trigger first: ALTER TABLE public.merchant_ledger DISABLE TRIGGER merchant_ledger_no_truncate;'
      USING ERRCODE = 'restrict_violation';
  END IF;

  v_desc := format('entry %s (merchant %s, %s %s)', OLD.id, OLD.merchant_id, OLD.amount, COALESCE(OLD.currency, 'EGP'));

  IF OLD.order_id IS NOT NULL THEN
    RAISE EXCEPTION '% cannot be deleted: it records the money for order %, and deleting it changes what that order paid the merchant. Correct it with a reversing entry. If it genuinely must go, disable the trigger deliberately first: ALTER TABLE public.merchant_ledger DISABLE TRIGGER merchant_ledger_no_delete;',
      v_desc, OLD.order_id
      USING ERRCODE = 'restrict_violation';
  END IF;

  RAISE EXCEPTION '% cannot be deleted. Nothing else depends on it: this refusal is a policy and not a constraint. merchant_ledger is a merchant''s balance, and a delete is never the right instrument for correcting a money record, even one nothing points at; the right instrument is a reversing entry. If you have decided this row should never have existed, disable the trigger deliberately first: ALTER TABLE public.merchant_ledger DISABLE TRIGGER merchant_ledger_no_delete;',
    v_desc
    USING ERRCODE = 'restrict_violation';
END;
$function$;

REVOKE ALL ON FUNCTION public.merchant_ledger_refuse_delete() FROM PUBLIC;
DO $revoke_fn$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public.merchant_ledger_refuse_delete() FROM anon';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public.merchant_ledger_refuse_delete() FROM authenticated';
  END IF;
END
$revoke_fn$;

DO $triggers$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'merchant_ledger_no_delete'
                    AND tgrelid = 'public.merchant_ledger'::regclass) THEN
    CREATE TRIGGER merchant_ledger_no_delete
      BEFORE DELETE ON public.merchant_ledger
      FOR EACH ROW EXECUTE FUNCTION public.merchant_ledger_refuse_delete();
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'merchant_ledger_no_truncate'
                    AND tgrelid = 'public.merchant_ledger'::regclass) THEN
    CREATE TRIGGER merchant_ledger_no_truncate
      BEFORE TRUNCATE ON public.merchant_ledger
      FOR EACH STATEMENT EXECUTE FUNCTION public.merchant_ledger_refuse_delete();
  END IF;
END
$triggers$;

DO $revoke_table$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'REVOKE DELETE, TRUNCATE ON TABLE public.merchant_ledger FROM authenticated';
  END IF;
END
$revoke_table$;

-- The decided exception, re-emitted whole with its drift guard. If 726's body is anything other than
-- the pinned text, this file refuses rather than replacing a body it has not read.
DO $guard$
DECLARE
  v_md5 text;
BEGIN
  IF to_regprocedure('public.admin_purge_demo_merchant(uuid, text)') IS NULL THEN
    RAISE EXCEPTION '1030 aborted: public.admin_purge_demo_merchant(uuid, text) is missing, so this file cannot add the disable to the one delete path it knows about';
  END IF;
  SELECT md5(prosrc) INTO v_md5
    FROM pg_proc WHERE oid = 'public.admin_purge_demo_merchant(uuid, text)'::regprocedure;
  IF v_md5 <> '37d0d6124089e4eb7805340521d4a167' THEN
    RAISE EXCEPTION '1030: admin_purge_demo_merchant body is % - neither the pinned body nor this migration''s. Re-pin against the current body before replacing it.', v_md5;
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.admin_purge_demo_merchant(
  p_merchant_id uuid, p_confirm_name text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant public.merchants%rowtype;
  v_n integer;
  v_counts jsonb := '{}'::jsonb;
BEGIN
  IF v_uid IS NULL OR NOT public._is_owner_uid(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF v_merchant.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF NOT coalesce(v_merchant.is_demo, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DEMO');
  END IF;
  IF p_confirm_name IS NULL OR btrim(p_confirm_name) IS DISTINCT FROM v_merchant.name THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CONFIRM_MISMATCH');
  END IF;
  IF EXISTS (SELECT 1 FROM public.orders
              WHERE merchant_id = p_merchant_id
                AND status IN ('pending','confirmed','preparing','ready','delivering')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'LIVE_ORDERS');
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_payout_requests
              WHERE merchant_id = p_merchant_id AND status = 'approved') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'APPROVED_PAYOUT');
  END IF;
  IF EXISTS (SELECT 1 FROM public.wallet_transactions wt
              WHERE wt.reference_id IN
                    (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
                 OR wt.reference_id IN
                    (SELECT id FROM public.refund_requests
                      WHERE order_id IN
                        (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id))) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WALLET_MOVEMENT');
  END IF;

  -- Order-linked rows first (children before parents; no FKs exist, so this
  -- is logical order, not constraint order).
  DELETE FROM public.chat_messages
   WHERE room_id IN (SELECT id FROM public.chat_rooms
                      WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('chat_messages', v_n);
  DELETE FROM public.chat_rooms
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('chat_rooms', v_n);
  DELETE FROM public.delivery_handoff_challenges
   WHERE ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('handoff_challenges', v_n);
  DELETE FROM public.delivery_incidents
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('incidents', v_n);
  DELETE FROM public.driver_delay_events
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('delay_events', v_n);
  DELETE FROM public.driver_earnings
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('driver_earnings', v_n);
  DELETE FROM public.order_edit_events
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('edit_events', v_n);
  DELETE FROM public.refusal_events
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('refusal_events', v_n);
  DELETE FROM public.complaints
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('complaints', v_n);
  UPDATE public.drivers SET current_delivery_id = NULL
   WHERE current_delivery_id IN (SELECT id FROM public.rides
                                  WHERE merchant_id = p_merchant_id
                                     OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('drivers_cleared', v_n);
  DELETE FROM public.order_dispatch
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('dispatch', v_n);
  DELETE FROM public.order_tracking
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('tracking', v_n);
  DELETE FROM public.order_items
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('order_items', v_n);
  DELETE FROM public.refund_requests
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('refund_requests', v_n);
  DELETE FROM public.payment_transactions
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('payment_transactions', v_n);
  DELETE FROM public.platform_commissions
   WHERE (reference_type = 'order'
          AND reference_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id))
      OR (reference_type = 'ride'
          AND reference_id IN (SELECT id FROM public.rides
                                WHERE merchant_id = p_merchant_id
                                   OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('commissions', v_n);
  DELETE FROM public.driver_obligations
   WHERE merchant_id = p_merchant_id
      OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('obligations', v_n);
  DELETE FROM public.rides
   WHERE merchant_id = p_merchant_id
      OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('rides', v_n);
  -- 1030 makes merchant_ledger append-only. This purge is the one decided exception: it removes a
  -- demo shop completely, on the owner's decision, with the demo flag, the exact name, and the absence
  -- of live orders, approved payouts and wallet movements all checked above. The guard is disabled
  -- deliberately for exactly this statement and re-enabled immediately after it, so the window is one
  -- statement wide and a failure anywhere later in the purge rolls the disable back with the rest.
  ALTER TABLE public.merchant_ledger DISABLE TRIGGER merchant_ledger_no_delete;
  DELETE FROM public.merchant_ledger WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('ledger', v_n);
  ALTER TABLE public.merchant_ledger ENABLE TRIGGER merchant_ledger_no_delete;
  DELETE FROM public.merchant_payout_requests WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('payout_requests', v_n);
  DELETE FROM public.pos_sales WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('pos_sales', v_n);
  DELETE FROM public.favorites
   WHERE merchant_id = p_merchant_id
      OR product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('favorites', v_n);
  DELETE FROM public.reviews
   WHERE merchant_id = p_merchant_id
      OR product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('reviews', v_n);
  DELETE FROM public.product_modifier_options
   WHERE group_id IN (SELECT id FROM public.product_modifier_groups
                       WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('modifier_options', v_n);
  DELETE FROM public.product_modifier_groups
   WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('modifier_groups', v_n);
  DELETE FROM public.product_modifiers
   WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('modifiers', v_n);
  DELETE FROM public.product_inventory
   WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('inventory', v_n);
  DELETE FROM public.pos_stock_moves WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('stock_moves', v_n);
  DELETE FROM public.pos_price_history WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('price_history', v_n);
  DELETE FROM public.products WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('products', v_n);
  DELETE FROM public.coupons WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('coupons', v_n);
  DELETE FROM public.offers WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('offers', v_n);
  DELETE FROM public.branches WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('branches', v_n);
  DELETE FROM public.catalog_categories WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('categories', v_n);
  DELETE FROM public.delivery_zones WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('zones', v_n);
  DELETE FROM public.working_hours WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('hours', v_n);
  DELETE FROM public.restaurant_settings WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('restaurant_settings', v_n);
  DELETE FROM public.merchant_profiles WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('profiles', v_n);
  DELETE FROM public.provider_business_profiles WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('business_profiles', v_n);
  DELETE FROM public.reservations WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('reservations', v_n);
  DELETE FROM public.orders WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('orders', v_n);
  DELETE FROM public.merchants WHERE id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('merchants', v_n);

  PERFORM public.write_audit('ADMIN_DEMO_MERCHANT_PURGED', 'merchants', p_merchant_id::text,
    jsonb_build_object('name', v_merchant.name, 'deleted', v_counts));
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'deleted', v_counts);
END $function$
;

DO $postcheck$
DECLARE
  v_md5 text;
  v_enabled "char";
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'merchant_ledger_no_delete'
                    AND tgrelid = 'public.merchant_ledger'::regclass AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1030: the BEFORE DELETE trigger is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'merchant_ledger_no_truncate'
                    AND tgrelid = 'public.merchant_ledger'::regclass AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1030: the BEFORE TRUNCATE trigger is missing';
  END IF;
  SELECT tgenabled INTO v_enabled FROM pg_trigger WHERE tgname = 'merchant_ledger_no_delete'
                    AND tgrelid = 'public.merchant_ledger'::regclass;
  IF v_enabled <> 'O' THEN
    RAISE EXCEPTION '1030: the delete trigger is left in state %, expected O (enabled)', v_enabled;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    IF has_table_privilege('authenticated', 'public.merchant_ledger', 'DELETE') THEN
      RAISE EXCEPTION '1030: authenticated still holds DELETE on merchant_ledger';
    END IF;
    IF has_table_privilege('authenticated', 'public.merchant_ledger', 'TRUNCATE') THEN
      RAISE EXCEPTION '1030: authenticated still holds TRUNCATE on merchant_ledger';
    END IF;
  END IF;
  SELECT md5(prosrc) INTO v_md5
    FROM pg_proc WHERE oid = 'public.admin_purge_demo_merchant(uuid, text)'::regprocedure;
  IF v_md5 <> 'b6d07089dd0e88ca741d1b9ed0f25cc1' THEN
    RAISE EXCEPTION '1030: the purge body is %, so the re-emission did not land as written', v_md5;
  END IF;
  RAISE NOTICE '1030: merchant_ledger refuses delete and truncate; the demo purge disables the delete trigger for its own ledger statement and re-enables it; authenticated holds neither privilege; service_role, postgres and supabase_admin keep both and the trigger covers them';
END
$postcheck$;
