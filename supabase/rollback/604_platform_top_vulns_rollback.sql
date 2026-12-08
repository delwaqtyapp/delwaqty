-- Rollback 604: what it reverses, what it leaves, and why.
--
-- SCOPE. This reverses 604_platform_top_vulns.sql in the TREE. It is not a
-- production undo: production has never run 604, and the one statement whose
-- production pre-image differs from the tree's is marked at the statement.
--
--   6b   restores the 11-parameter create_service_booking that 604 dropped,
--        verbatim from 000_baseline.sql:7222-7254. The DROP in 604 cannot be
--        reverted without this: dropping the function also dropped its grants,
--        so the baseline grants are re-applied below.
--   6    drops the 10-parameter create_service_booking RPC that 604 created.
--   6    drops create_reservation(uuid, timestamptz, integer, text, uuid, text).
--        604 is the only file at or below 604 that defines that name; the
--        baseline does not contain it, so there is no body to restore and the
--        drop is the whole reversal.
--   2    restores _direct_commission_post(uuid) to the body the tree holds at
--        master (616's), pinned below. Read the note at that statement: it does
--        not undo 604's change to the function, and it is not production's body.
--   1    does NOT restore deliveries_view_update() to 216's body.
--   3    does NOT restore verify_whatsapp_otp(text, text) to 472's body.
--   7    restores the reservations slot index to 604's original single-key
--        definition.
--
-- NOT reversed by this file: the two REVOKE INSERT statements (service_bookings,
-- reservations), the two service_bookings slot/idempotency unique indexes, and
-- the reservations idempotency index. Nothing is left needing them: the two RPCs
-- that wrote those tables are dropped above.
--
-- After this file runs, public.create_service_booking has ONE overload, the
-- 11-parameter baseline one, which is the state before 604. An earlier version of
-- this header said both overloads exist again "exactly as before 604". That was
-- false twice: the baseline defines one overload, not two, and the 10-parameter
-- one exists only after 604.
--
-- WHY 216's AND 472's BODIES STAY. This is a limit of the statement, not a
-- judgement about whether 604 should be undone. CREATE OR REPLACE FUNCTION writes
-- proconfig from the SET clause of the statement it is given, so a restored body
-- carries the settings baked into that body and nothing else. 216's body says
-- SET search_path TO 'public'; 472's says the same. 840 then ran ALTER FUNCTION
-- ... SET search_path TO 'public', 'pg_temp' on both of them, and on two more, to
-- remove the temp-first lookup. Restoring either body would reset proconfig to
-- 'public' and silently undo 840 on that function. So the bodies 604 installed
-- stay in place, and 604's change to those two functions is not reversed here.
--
-- Re-applying 604 after this file passes 604's own A0 guard for all three
-- functions it pins, because every body present carries the marker string
-- 604_PLATFORM_TOP_VULNS that the guard accepts in place of a matching md5.
--
-- WARNING: the restored 11-parameter body is the vulnerable baseline body on
-- purpose (client-supplied price, no past-date / availability / duplicate
-- check). Restoring it reopens the 6b bypass - that is what a rollback means
-- here. Re-apply 604 to close it again.

CREATE OR REPLACE FUNCTION public.create_service_booking(p_provider_id uuid, p_provider_name text, p_category_type text, p_scheduled_date date, p_scheduled_time text, p_address text, p_address_latitude double precision, p_address_longitude double precision, p_estimated_price numeric, p_description text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_id uuid;
  v_price numeric;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'UNAUTHENTICATED');
  END IF;
  IF p_category_type IS NULL OR p_scheduled_date IS NULL OR p_provider_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_INPUT');
  END IF;
  v_price := GREATEST(COALESCE(p_estimated_price, 0), 0);

  INSERT INTO public.service_bookings (
    user_id, provider_id, provider_name, category_type, status,
    description, scheduled_date, scheduled_time, address,
    address_latitude, address_longitude, estimated_price, notes
  ) VALUES (
    v_uid, p_provider_id, p_provider_name, p_category_type, 'pending',
    p_description, p_scheduled_date, p_scheduled_time, p_address,
    p_address_latitude, p_address_longitude, v_price, p_notes
  ) RETURNING id INTO v_id;

  RETURN jsonb_build_object('ok', true, 'booking_id', v_id);
END;
$function$
;

GRANT EXECUTE ON FUNCTION public.create_service_booking(p_provider_id uuid, p_provider_name text, p_category_type text, p_scheduled_date date, p_scheduled_time text, p_address text, p_address_latitude double precision, p_address_longitude double precision, p_estimated_price numeric, p_description text, p_notes text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_service_booking(p_provider_id uuid, p_provider_name text, p_category_type text, p_scheduled_date date, p_scheduled_time text, p_address text, p_address_latitude double precision, p_address_longitude double precision, p_estimated_price numeric, p_description text, p_notes text) TO postgres;
GRANT EXECUTE ON FUNCTION public.create_service_booking(p_provider_id uuid, p_provider_name text, p_category_type text, p_scheduled_date date, p_scheduled_time text, p_address text, p_address_latitude double precision, p_address_longitude double precision, p_estimated_price numeric, p_description text, p_notes text) TO service_role;
REVOKE ALL ON FUNCTION public.create_service_booking(p_provider_id uuid, p_provider_name text, p_category_type text, p_scheduled_date date, p_scheduled_time text, p_address text, p_address_latitude double precision, p_address_longitude double precision, p_estimated_price numeric, p_description text, p_notes text) FROM PUBLIC;

-- Section 6: drop the two RPCs 604 created.
-- IF EXISTS because production never ran 604 and holds neither of them; on a
-- database where 604 did run, both exist and are dropped here. Neither has a
-- body to restore: create_service_booking's 11-parameter overload is restored
-- above, and create_reservation exists in no file at or below 604.
DROP FUNCTION IF EXISTS public.create_service_booking(uuid, date, text, text, text, double precision, double precision, text, text, text);
DROP FUNCTION IF EXISTS public.create_reservation(uuid, timestamptz, integer, text, uuid, text);

-- Section 2: _direct_commission_post, the body the tree holds.
--
-- 533 defines this function; the md5 of the body 604 replaced is
-- cf860601b53c182a6d27136c2f35ccf7, which is the value 604's own A0 guard pins
-- for that pre-image. 604 replaced it, and 616 then re-emitted the function
-- above 604 with 604's change carried inside it, so the body the tree holds at
-- master is 616's. That is what this statement installs.
--
-- The pin below was measured from an install, not from file text: 616's text was
-- installed into a scratch database and md5(prosrc) read back. The same run
-- reproduced 533's pinned pre-image cf860601b53c182a6d27136c2f35ccf7 from 533's
-- text, which is what makes the measurement trustworthy.
--
-- What it does NOT do, said plainly: it does not undo 604's change to this
-- function. 616's body keeps 604's confirmed-only gate and adds its own. The tree
-- cannot undo 604 here without editing 616, which is an applied migration and is
-- never edited.
--
-- On production the pre-image is neither 533's body nor 616's. Production has
-- never run 604, and the body it holds is one of the 85 captured in the schema
-- copy for the migration work. A rollback on production needs that capture,
-- because the tree has never held production's body.

CREATE OR REPLACE FUNCTION public._direct_commission_post(p_order_id uuid)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  o public.orders%ROWTYPE; d public.order_direct_payments%ROWTYPE;
  v_m numeric; v_d numeric; v_base numeric;
  v_m_rate numeric; v_d_rate numeric;
  v_merchant_owner uuid; v_driver_uid uuid;
BEGIN
  -- 616_COMMISSIONS_N1_N4 (body from 604_PLATFORM_TOP_VULNS)
  -- Lock order everywhere: orders row first, then the account row (inside _mwallet_post).
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.status <> 'delivered' OR o.merchant_id IS NULL THEN RETURN; END IF;
  SELECT * INTO d FROM public.order_direct_payments WHERE order_id = p_order_id;
  -- 604: debit only on the settled state. 'confirmed' is the only state in
  -- which the merchant was actually paid; awaiting_quote, awaiting_payment,
  -- paid_marked and disputed have not settled, so they post nothing.
  IF NOT FOUND OR d.state IS DISTINCT FROM 'confirmed' THEN RETURN; END IF;

  -- 604: rate from the commission single source (590), not the global
  -- merchant_wallet_settings percentages. A missing rate fails loud (595
  -- pattern) instead of silently recording 0%.
  SELECT owner_user_id INTO v_merchant_owner FROM public.merchants WHERE id = o.merchant_id;
  v_m_rate := public.get_commission_rate('merchant', 'direct_payment', v_merchant_owner);
  IF v_m_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING merchant/direct_payment/% USING ERRCODE = ''P0001''', v_merchant_owner;
  END IF;
  v_m := round(COALESCE(o.subtotal, 0) * v_m_rate / 100, 2);
  PERFORM public._mwallet_post(o.merchant_id, 'commission', -v_m, p_order_id, 'order delivered', NULL);
  -- 616 N4: rows are written as 'settled' (fulfilled_at = now()), never
  -- 'computed': the commission was debited from the merchant wallet just
  -- above, and the merchant already paid the driver directly, so
  -- finalize_driver_earnings (which pays out every 'computed', unlinked row
  -- by member_id) must not see these rows or the driver is paid twice.
  -- 616 N4: direct orders must also appear in platform_commissions /
  -- my_order_commission, like settlement-written orders. _record_order_settlement
  -- returns early for direct orders, so this is the only place the row lands.
  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status, fulfilled_at)
  VALUES (v_merchant_owner, 'order', p_order_id, COALESCE(o.subtotal, 0), v_m_rate,
          v_m, COALESCE(o.subtotal, 0) - v_m, 'EGP', 'settled', now())
  ON CONFLICT (reference_type, reference_id) DO NOTHING;
  IF o.driver_id IS NOT NULL THEN
    SELECT q.fee INTO v_base FROM public.order_delivery_quotes q WHERE q.order_id = p_order_id AND q.status = 'accepted';
    v_base := COALESCE(v_base, o.delivery_fee, 0);
    SELECT user_id INTO v_driver_uid FROM public.drivers WHERE id = o.driver_id;
    v_d_rate := public.get_commission_rate('driver', NULL, v_driver_uid);
    IF v_d_rate IS NULL THEN
      RAISE EXCEPTION 'COMMISSION_RATE_MISSING driver/% USING ERRCODE = ''P0001''', v_driver_uid;
    END IF;
    v_d := round(v_base * v_d_rate / 100, 2);
    PERFORM public._mwallet_post(o.merchant_id, 'delivery_commission', -v_d, p_order_id, 'order delivered', NULL);
    -- 616 N4: driver leg of the direct order, mirroring settlement's
    -- 'order_driver' row (gross = delivery fee / accepted quote).
    INSERT INTO public.platform_commissions
      (member_id, reference_type, reference_id, gross_amount, commission_rate,
       commission_amount, net_amount, currency, status, fulfilled_at)
    VALUES (v_driver_uid, 'order_driver', p_order_id, v_base, v_d_rate,
            v_d, v_base - v_d, 'EGP', 'settled', now())
    ON CONFLICT (reference_type, reference_id) DO NOTHING;
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public._direct_commission_post(uuid) FROM PUBLIC, anon, authenticated;

-- §7 (reviewer note 1187): restore the reservations slot index to
-- 604's original single-key definition. The index itself was
-- introduced by 604 — no pre-604 index of this name exists anywhere
-- in the migrations — so "restore" means recreate the definition 604
-- first shipped: (merchant_id, reservation_time) WHERE status NOT IN
-- ('cancelled','no_show'). Plain CREATE (no IF NOT EXISTS) so a
-- conflicting row fails loudly instead of silently keeping the
-- re-keyed indexes: if branch-differentiated same-time rows were
-- created while 604 was live, resolve them first, then re-run.
DROP INDEX IF EXISTS public.ux_reservations_merchant_time_active_null_branch;
DROP INDEX IF EXISTS public.ux_reservations_merchant_time_active;
CREATE UNIQUE INDEX ux_reservations_merchant_time_active
  ON public.reservations (merchant_id, reservation_time)
  WHERE status NOT IN ('cancelled', 'no_show');

-- Postcheck: the state this file claims to leave. It refuses rather than
-- reporting success, so a rollback that half-ran is visible at the end.
DO $post$
DECLARE
  v_overloads int;
  v_body text;
BEGIN
  SELECT count(*) INTO v_overloads
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'create_service_booking';
  IF v_overloads <> 1 THEN
    RAISE EXCEPTION '604 rollback: expected one create_service_booking overload, found %', v_overloads;
  END IF;
  IF to_regprocedure('public.create_service_booking(uuid, text, text, date, text, text, double precision, double precision, numeric, text, text)') IS NULL THEN
    RAISE EXCEPTION '604 rollback: the 11-parameter baseline overload is missing';
  END IF;
  IF to_regprocedure('public.create_reservation(uuid, timestamptz, integer, text, uuid, text)') IS NOT NULL THEN
    RAISE EXCEPTION '604 rollback: create_reservation still exists';
  END IF;
  SELECT prosrc INTO v_body FROM pg_proc
   WHERE oid = 'public._direct_commission_post(uuid)'::regprocedure;
  IF md5(v_body) <> 'e4323f6f4770173189d54a8ca535ee46' THEN
    RAISE EXCEPTION '604 rollback: _direct_commission_post is not the pinned tree body (md5 %)', md5(v_body);
  END IF;
END $post$;
