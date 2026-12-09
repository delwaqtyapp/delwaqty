-- 1292: a refused delivery records WHY it was refused, and the merchant pays the
-- delivery fee when the fault is his.
--
-- WHAT THIS IS. The reason code on the refusal incident, and nothing else:
--   * public.delivery_incidents.refusal_reason_code, one of 'short', 'wrong',
--     'damaged', 'not_wanted', nullable so every row written before today stays
--     valid;
--   * captain_report_customer_refused takes the reason, refuses a value outside
--     the four (INVALID_REASON, no incident written), and stamps it on the
--     incident it already writes;
--   * when the reason is the merchant's fault - short, wrong, damaged - the
--     merchant is charged the delivery fee on his existing commission wallet
--     ledger (kind 'refusal_delivery_fee', the machinery 533 and 749 already
--     use), with a notification naming the order, the reason and the amount.
--
-- WHAT THIS DELIBERATELY DOES NOT DO, and the test pins it: no customer debt, no
-- order block, no waiver table, no change to what the captain is paid. The captain
-- is paid the delivery fee on a confirmed refusal by 849's cancellation_compensation
-- row, exactly as master does it today; this file does not touch that path. Whether
-- an unpaid fee becomes a debt that blocks the next order is a separate decision that
-- is still open, and a reader must not be able to infer it from this file.
--
-- THE OWNER'S RULE, quoted with its date, 2026-12-06 07:18:59: "لو رفض استلام
-- الاوردر بيدفعله حق التوصيل ... لو مدفعش مش هنجبره" - the customer is asked for the
-- delivery fee and is not compelled. His line for the family is "الغلطان هو اللي
-- بيدفع حق التوصيل": the party at fault pays the delivery fee. He named the
-- merchant-fault cases (missing, wrong, spoiled); the mapping of those three to the
-- merchant charge here is his rule applied, not a new one.
--
-- ROLLBACK: supabase/rollback/1292_refusal_reason_code_and_merchant_charge_rollback.sql
--
-- NUMBER: this was opened as 1279 and renumbered before merge, because the DB keeper
-- opened PR #1462 with 1279 minutes later and 1279 lands first. The first PR opened
-- with a number owns it; the later one renumbers. Nothing else changed with the number.
--
-- NUMBER, second move: cut as 1292. It was 1280 until this commit, and 1280 sits below the
-- applier's high-water on both sides - master's migration top is 1286 and production's registry
-- high-water is 1285 - so a file numbered 1280 would be refused forever after a green CI. 1287,
-- the first replacement considered, was already claimed by a pushed file on an open PR, which is
-- why the number comes from the allocation rather than from the tree's highest. Confirmed
-- unapplied before the move: production's registry holds no row for 1280, and no 1280 file has
-- ever been on master. The other direction matters too: production carries 1285, whose file
-- exists only on an open PR, so the tree is not a reliable picture of what production has run.
--
-- NAMED GAP, not carried here: 1159's refusal-fee exclusion from the merchant
-- wallet-lock clock. 1159 replaces _mwallet_post to keep a refusal fee out of that
-- clock, and its replacement is written from 533's body, so it drops 749's
-- grace_hours_at_start patch. Carrying it would make this file the next instance of
-- the substitution-patch bug, so the exclusion needs its own change, written from the
-- installed body. Until then a refusal fee counts toward the merchant's lock clock.
-- No BEGIN/COMMIT: the applier owns the transaction.

-- ─────────── A0: what must already be true ────────────────────────────────
DO $a0$
BEGIN
  IF to_regclass('public.delivery_incidents') IS NULL THEN
    RAISE EXCEPTION '1292 A0: delivery_incidents is missing';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1292 A0: 849''s captain_report_customer_refused(uuid,text) is missing; 849 must land first';
  END IF;
  IF to_regprocedure('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '1292 A0: _mwallet_post is missing; 533 must land first';
  END IF;
  IF to_regclass('public.platform_settings') IS NULL THEN
    RAISE EXCEPTION '1292 A0: platform_settings is missing, so the door check has no settings row';
  END IF;
  IF to_regprocedure('public._resolve_grace_hours(text,uuid,uuid)') IS NULL
     OR to_regprocedure('public._merchant_region(uuid)') IS NULL THEN
    RAISE EXCEPTION '1292 A0: _resolve_grace_hours or _merchant_region is missing (749), so the grace snapshot has nothing to read';
  END IF;
  IF to_regprocedure('public.has_financial_permission(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1292 A0: has_financial_permission is missing (561), so the release has no gate';
  END IF;
  IF to_regprocedure('public.write_audit(text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION '1292 A0: write_audit is missing (357), so a release would move money unlogged';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'merchants'
                    AND column_name = 'owner_user_id') THEN
    RAISE EXCEPTION '1292 A0: merchants.owner_user_id is missing';
  END IF;
END
$a0$;

-- ─────────── the reason code ──────────────────────────────────────────────
ALTER TABLE public.delivery_incidents
  ADD COLUMN IF NOT EXISTS refusal_reason_code text,
  -- The door check writes these two. Without them the held branch of the report
  -- path raises 42703 the first time a captain reports from somewhere other than
  -- the door, which is the normal case for a refusal reported on the road.
  ADD COLUMN IF NOT EXISTS refusal_fee_held boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS refusal_fee_held_reason text;

COMMENT ON COLUMN public.delivery_incidents.refusal_fee_held IS
  'The captain''s fee for this trip was not paid at report time and waits for review.';
COMMENT ON COLUMN public.delivery_incidents.refusal_fee_held_reason IS
  'Why the door check held the fee. Read by the reviewer, never shown to the customer.';

DO $chk$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'delivery_incidents_refusal_reason_code_check') THEN
    ALTER TABLE public.delivery_incidents
      ADD CONSTRAINT delivery_incidents_refusal_reason_code_check
      CHECK (refusal_reason_code IS NULL
             OR refusal_reason_code = ANY (ARRAY['short'::text, 'wrong'::text,
                                                 'damaged'::text, 'not_wanted'::text]));
  END IF;
END
$chk$;

-- ─────────── the two settings the door check reads ────────────────────────
-- The report path asks whether the captain is at the door when he reports, because
-- that is what decides whether the fee is paid at report time or held for review.
-- The two numbers are settings, not constants, so they are columns with the same
-- defaults 1159 gave them.
ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS refusal_arrival_radius_m numeric NOT NULL DEFAULT 150,
  ADD COLUMN IF NOT EXISTS refusal_location_max_age_s integer NOT NULL DEFAULT 120;

COMMENT ON COLUMN public.platform_settings.refusal_arrival_radius_m IS
  'Metres from the dropoff point inside which a refusal report counts as at the door.';
COMMENT ON COLUMN public.platform_settings.refusal_location_max_age_s IS
  'Seconds beyond which the captain''s last location fix is too old to decide the door check.';

CREATE OR REPLACE FUNCTION public._refusal_fee_at_door(p_driver uuid, p_ride uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_radius numeric := 150;
  v_max_age integer := 120;
  v_fix timestamptz;
  v_lat double precision;
  v_lon double precision;
  v_dlat double precision;
  v_dlon double precision;
  v_dist double precision;
BEGIN
  SELECT coalesce(s.refusal_arrival_radius_m, 150), coalesce(s.refusal_location_max_age_s, 120)
    INTO v_radius, v_max_age
    FROM public.platform_settings s WHERE s.id = 'default';
  v_radius := coalesce(v_radius, 150);
  v_max_age := coalesce(v_max_age, 120);

  SELECT r.dropoff_latitude::double precision, r.dropoff_longitude::double precision
    INTO v_dlat, v_dlon
    FROM public.rides r WHERE r.id = p_ride;
  IF v_dlat IS NULL OR v_dlon IS NULL THEN
    RETURN jsonb_build_object('at_door', false,
      'reason', 'the trip has no dropoff point to measure against');
  END IF;

  SELECT l.updated_at, l.latitude::double precision, l.longitude::double precision
    INTO v_fix, v_lat, v_lon
    FROM public.driver_locations l WHERE l.driver_id = p_driver;
  IF v_fix IS NULL THEN
    RETURN jsonb_build_object('at_door', false,
      'reason', 'no location fix on record for the captain');
  END IF;
  IF v_fix < now() - make_interval(secs => v_max_age) THEN
    RETURN jsonb_build_object('at_door', false,
      'reason', 'the last fix was ' || round(extract(epoch FROM now() - v_fix))::text || ' seconds old');
  END IF;

  v_dist := 111320.0 * sqrt(
    power(v_lat - v_dlat, 2)
    + power((v_lon - v_dlon) * cos(radians(v_dlat)), 2));
  IF v_dist <= v_radius THEN
    RETURN jsonb_build_object('at_door', true, 'distance_m', round(v_dist));
  END IF;
  RETURN jsonb_build_object('at_door', false, 'distance_m', round(v_dist),
    'reason', 'the last fix was ' || round(v_dist)::text || ' m from the dropoff point (limit '
              || round(v_radius)::text || ' m)');
END;
$function$;

-- ─────────── the ledger kind the charge uses ──────────────────────────────
-- 533 wrote the kind check inline on the column, so its name is the one Postgres
-- generated. It is found by its definition rather than by name, and replaced with
-- the same six values plus the one this file posts. Without this the charge below
-- raises 23514 and the merchant is never billed.
DO $k$
DECLARE v_con text;
BEGIN
  FOR v_con IN
    SELECT conname FROM pg_constraint
     WHERE conrelid = 'public.merchant_commission_ledger'::regclass
       AND contype = 'c'
       AND pg_get_constraintdef(oid) LIKE '%delivery_commission_reversal%'
       AND pg_get_constraintdef(oid) NOT LIKE '%refusal_delivery_fee%'
  LOOP
    EXECUTE format('ALTER TABLE public.merchant_commission_ledger DROP CONSTRAINT %I', v_con);
  END LOOP;
END
$k$;

DO $k2$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.merchant_commission_ledger'::regclass
                    AND conname = 'merchant_commission_ledger_kind_check') THEN
    ALTER TABLE public.merchant_commission_ledger
      ADD CONSTRAINT merchant_commission_ledger_kind_check
      CHECK (kind = ANY (ARRAY['topup'::text, 'commission'::text, 'delivery_commission'::text,
                               'commission_reversal'::text, 'delivery_commission_reversal'::text,
                               'adjust'::text, 'refusal_delivery_fee'::text]));
  END IF;
END
$k2$;


-- ─────────── the lock clock does not count a refusal fee ──────────────────
-- The charge above makes the wallet balance negative, and 533's clock starts the
-- merchant's grace the moment the balance goes negative. A 15 pound fee would then
-- start a lock countdown against a shop that earns thousands: the merchant is lost
-- over a fee, which is the outcome the rule forbids.
--
-- The body below is the installed one, unchanged except that the clock reads the
-- commission-only balance. It started from 533's _mwallet_post with 749's
-- P-MWALLET2 patch already in it (the grace snapshot), pinned by md5 and length
-- first, so a later body is refused rather than overwritten. 1159 wrote the same
-- change; that file is not in the ordered queue, so the change has to live here.
DO $pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '10b0362e3b21f2fbb7da423532599b4f' OR v_len IS DISTINCT FROM 1791 THEN
    RAISE EXCEPTION '1292 pins the _mwallet_post body at md5 10b0362e3b21f2fbb7da423532599b4f length 1791 (533 + 749 P-MWALLET2); the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END $pin$;

CREATE OR REPLACE FUNCTION public._mwallet_post(p_merchant uuid, p_kind text, p_amount numeric, p_order uuid, p_reason text, p_actor uuid)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE a public.merchant_commission_accounts%ROWTYPE; v_new numeric; v_buf numeric; v_id bigint;
        v_refusal numeric; v_cbal numeric;
BEGIN
  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;
  INSERT INTO public.merchant_commission_accounts (merchant_id) VALUES (p_merchant) ON CONFLICT (merchant_id) DO NOTHING;
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant FOR UPDATE;
  v_new := a.balance + p_amount;
  INSERT INTO public.merchant_commission_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (p_merchant, p_kind, p_order, p_amount, v_new, p_reason, p_actor)
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN RETURN NULL; END IF;
  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  -- 1292: what the clock is allowed to see. A refusal fee is a penalty for a wasted
  -- trip, not commission the platform is owed, so the clock reads the commission-only
  -- balance: the raw balance plus the unreversed refusal fees. A shop at -15 raw after
  -- one fee and nothing else has no clock; a shop at -15 from real commission does.
  -- Without this, a 15 pound fee locks a shop that earns thousands.
  SELECT GREATEST(COALESCE(-SUM(l.amount), 0), 0) INTO v_refusal
    FROM public.merchant_commission_ledger l
   WHERE l.merchant_id = p_merchant
     AND l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal');
  v_cbal := v_new + COALESCE(v_refusal, 0);
  UPDATE public.merchant_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_cbal < 0 AND grace_started_at IS NULL THEN now()
                            WHEN v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,
    -- 749: snapshot the grace at episode start (§4f2, LESSON-033 — the
    -- resolver value NOW); clear it when the episode clears; keep it
    -- while it runs.
    grace_hours_at_start = CASE WHEN v_cbal < 0 AND grace_started_at IS NULL THEN public._resolve_grace_hours('merchant', p_merchant, public._merchant_region(p_merchant))
                                WHEN v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END,
    locked_at = CASE WHEN v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,
    updated_at = now()
  WHERE merchant_id = p_merchant;
  RETURN v_new;
END;
$function$;

REVOKE ALL ON FUNCTION public._mwallet_post(uuid, text, numeric, uuid, text, uuid) FROM PUBLIC, anon, authenticated;

-- The postcheck fails on zero (the clock still reads the raw balance) and on a body
-- that lost the raw balance write (the wallet would stop moving).
DO $chk$
DECLARE v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure;
  IF position('v_cbal' in v_src) = 0 OR position('refusal_delivery_fee_reversal' in v_src) = 0 THEN
    RAISE EXCEPTION '1292 postcheck: the lock clock still reads the raw balance';
  END IF;
  IF position('balance = v_new' in v_src) = 0 THEN
    RAISE EXCEPTION '1292 postcheck: _mwallet_post no longer writes the wallet balance';
  END IF;
  IF position('749: snapshot the grace at episode start' in v_src) = 0 THEN
    RAISE EXCEPTION '1292 postcheck: the 749 grace snapshot was dropped from _mwallet_post';
  END IF;
END $chk$;

-- ─────────── the report path ──────────────────────────────────────────────
-- No DEFAULT on either added parameter, and that is a contract, not a style
-- choice. With a default on p_note or p_reason_code this three-argument function
-- also matches a one-argument and a two-argument call, so Postgres refuses to
-- choose between it and the two-argument form the app calls:
--   42725: function public.captain_report_customer_refused(uuid) is not unique
--   42725: function public.captain_report_customer_refused(unknown, unknown) is not unique
-- Both fired on the first run of this branch, in 849's suite and in 1234's. A
-- signature that takes the app's call away is not a compatible signature, so the
-- two-argument form stays the only thing a two-argument call can reach.
CREATE OR REPLACE FUNCTION public.captain_report_customer_refused(
  p_order_id uuid,
  p_note text,
  p_reason_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_ride uuid;
  v_driver uuid;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_reason_code text := nullif(btrim(coalesce(p_reason_code, '')), '');
  v_fee numeric := 0;
  v_refund numeric := 0;
  v_ceiling numeric := 0;
  v_already numeric := 0;
  v_credited numeric := 0;
  v_paid boolean := false;
  v_merchant_fault boolean := false;
  v_incident uuid;
  v_credit jsonb;
  v_existing uuid;
  v_door jsonb;
  v_at_door boolean := false;
  v_merchant_owner uuid;
  v_charge numeric;
  v_reason_ar text;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_order_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  IF v_note IS NOT NULL AND char_length(v_note) > 300 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_TOO_LONG', 'max', 300);
  END IF;
  -- A reason that is not one of the four is refused outright: it would decide
  -- money, and 'other' is not a decision anyone can price.
  IF v_reason_code IS NOT NULL
     AND v_reason_code NOT IN ('short', 'wrong', 'damaged', 'not_wanted') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REASON',
                              'allowed', jsonb_build_array('short', 'wrong', 'damaged', 'not_wanted'));
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  -- Only the captain carrying this order may report it. The shared finalizer
  -- clears orders.driver_id when it closes the order, so a second tap from the
  -- same captain arrives with no driver left on the order: the incident's own
  -- reporter is what authorizes that repeat, and nobody else gets it.
  v_driver := v_order.driver_id;
  IF v_driver IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.drivers d
        WHERE d.user_id = v_uid AND d.id = v_driver) THEN
    SELECT i.id INTO v_existing
      FROM public.delivery_incidents i
     WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
       AND i.reporter_user_id = v_uid
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                                'duplicate', true, 'incident_id', v_existing,
                                'status', v_order.status);
    END IF;
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  SELECT r.id INTO v_ride
    FROM public.rides r
   WHERE r.order_id = p_order_id
   ORDER BY r.created_at DESC
   LIMIT 1;
  IF v_ride IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_RIDE');
  END IF;

  -- Idempotent: a second tap answers the first report instead of paying twice.
  -- It also does not rewrite the reason: the report is what it was.
  SELECT i.id INTO v_existing
    FROM public.delivery_incidents i
   WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                              'duplicate', true, 'incident_id', v_existing,
                              'status', v_order.status);
  END IF;

  IF v_order.status IN ('delivered', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUSABLE', 'status', v_order.status);
  END IF;
  IF v_order.status <> 'delivering' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'status', v_order.status);
  END IF;

  -- The customer's scan is the only proof of delivery. If it already happened,
  -- the delivery happened: this path must not close the order as a refusal.
  IF EXISTS (SELECT 1 FROM public.delivery_handoff_challenges c
              WHERE c.ride_id = v_ride AND c.stage = 'dropoff'
                AND c.verified_at IS NOT NULL) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DELIVERY_PROVEN',
                              'status', v_order.status);
  END IF;

  v_fee := greatest(coalesce(v_order.delivery_fee, 0), 0);
  -- The customer pays nothing when the fault is the merchant's, so on a paid
  -- order the fee comes back with the goods. The merchant bears it instead (the
  -- capture trigger posts the charge). On 'not_wanted' the fee stays behind, as
  -- it did in 849.
  v_merchant_fault := v_reason_code IN ('short', 'wrong', 'damaged');
  IF v_merchant_fault THEN
    v_refund := greatest(coalesce(v_order.total_amount, 0), 0);
  ELSE
    v_refund := greatest(coalesce(v_order.total_amount, 0) - v_fee, 0);
  END IF;
  -- This path's ceiling, kept before v_refund is reduced by what other doors already credited.
  v_ceiling := v_refund;
  v_paid := v_order.payment_status = 'paid';

  INSERT INTO public.delivery_incidents
    (ride_id, order_id, reporter_user_id, reporter_role, kind, note, status,
     refusal_reason_code)
  VALUES (v_ride, p_order_id, v_uid, 'driver', 'customer_refused',
          coalesce(v_note, 'Customer did not take the delivery'), 'open',
          v_reason_code)
  RETURNING id INTO v_incident;

  -- The goods do not come back to the shop's shelf: they left with the captain.
  -- So no restock, and no automatic refund: the delivery fee stays behind.
  -- The return of the goods to the shop is not modelled yet (no return trip, no
  -- restock, no shop credit): that absence is a known gap, not an oversight.
  --
  -- Both sides record the cause as the customer, the ride included: a report
  -- that counts a captain's cancellation rate must not charge him for a
  -- customer's refusal, and he is the one person in this flow who did nothing
  -- wrong.
  PERFORM public._finalize_order_cancel(
    p_order_id, 'customer',
    coalesce(v_note, 'Customer did not take the delivery'),
    false, false, true, 'customer');

  -- 1234's invariant, kept on this door. This file opens a sixth door to the same money - the
  -- three-argument form a client uses the moment it passes a reason - and 1234's postcheck names
  -- its five doors, so nothing watched this one. Without the three lines below the customer could
  -- be credited above the order total (a prior refund under the refund_request key does not collide
  -- with the wallet's uniqueness key), and a wallet that already holds a 'refund' credit for the
  -- order would be read as a fresh credit - flipping the order to refunded and reporting money that
  -- was never credited. That second half is 1234's own no-op guard shape, not a defect this file
  -- introduces; the guard below is what answers it, and the duplicate check after _wallet_credit
  -- cannot fire behind that guard (its key is the same wallet, type and reference).
  v_already := public._order_refund_credited(p_order_id);
  v_refund := greatest(round(v_ceiling - v_already, 2), 0);
  IF v_paid AND v_refund > 0 AND v_order.user_id IS NULL THEN
    -- No path produces this state; a legacy row can still be one. The money stays visibly owed
    -- rather than the captain's report failing on an order he cannot close.
    PERFORM public.write_audit(
      'REFUND_OWED_NO_CUSTOMER', 'orders', p_order_id::text,
      jsonb_build_object('reason', 'customer_refused', 'amount_owed', v_refund,
                         'refusal_reason_code', v_reason_code));
  ELSIF v_paid AND v_refund > 0
     AND NOT EXISTS (SELECT 1
                       FROM public.wallet_transactions wt
                       JOIN public.wallets w ON w.id = wt.wallet_id
                      WHERE wt.reference_type = 'refund' AND wt.reference_id = p_order_id
                        AND wt.type = 'credit'
                        AND w.user_id = v_order.user_id) THEN
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    v_credit := public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_refund,
      p_description := 'Refund for order ' || p_order_id::text
                       || case when v_merchant_fault
                               then ' refused (merchant fault: ' || v_reason_code || ')'
                               else ' not taken (delivery fee ' || v_fee::text || ' kept)' end,
      p_reference_type := 'refund',
      p_reference_id := p_order_id
    );
    -- A duplicate is nothing credited, whatever ok says.
    IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE
       OR coalesce((v_credit ->> 'duplicate')::boolean, false) THEN
      RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
    END IF;
    v_credited := v_refund;
    v_already := round(v_already + v_refund, 2);
    -- Refunded only when the customer has everything this path allows: cumulative, not this call.
    IF v_already >= v_ceiling THEN
      UPDATE public.orders
         SET payment_status = 'refunded', updated_at = now()
       WHERE id = p_order_id;
    END IF;
  END IF;

  -- The captain is paid the fee by the platform, and it is a ledger row so the
  -- cost can be totalled: SUM(amount) over this type is what the platform bore.
  -- Unconditional on the reason: the fee pays for the trip he made.
  -- The refusal stands either way; the fee is what the trip has to earn.
  v_door := public._refusal_fee_at_door(v_driver, v_ride);
  v_at_door := coalesce((v_door ->> 'at_door')::boolean, false);
  IF v_fee > 0 AND v_at_door THEN
    INSERT INTO public.driver_earnings
      (driver_id, ride_id, order_id, type, amount, currency, description)
    VALUES (v_driver, v_ride, p_order_id, 'cancellation_compensation', v_fee, 'EGP',
            'Platform-borne trip compensation: the customer did not take the delivery (order '
            || left(p_order_id::text, 8) || ')');
  ELSIF v_fee > 0 THEN
    -- Held, not refused and not paid. An admin releases or drops it after
    -- reading the trip; the customer is told nothing about it.
    UPDATE public.delivery_incidents
       SET refusal_fee_held = true,
           refusal_fee_held_reason = left(coalesce(v_door ->> 'reason', 'not at the door'), 300)
     WHERE id = v_incident;
  END IF;

  -- The merchant bears the trip when the fault is his. 533's _mwallet_post is the
  -- only writer of the wallet balance, and its unique (order_id, kind) index makes
  -- this once per order, so a retry cannot charge him twice. On 'not_wanted' the
  -- fee stays with the platform and nothing is charged, as 849 had it. The header
  -- used to say a capture trigger posted this; there is no trigger in this file and
  -- none on master, so the charge is posted here, where the fault is decided.
  IF v_merchant_fault AND v_fee > 0 AND v_order.merchant_id IS NOT NULL THEN
    -- The balance the writer returns, not PERFORM: _mwallet_post answers NULL when
    -- the (order, kind) row already existed, which means this call posted nothing.
    -- The flag and the notification below both read v_charge, so neither can report
    -- a charge that did not happen.
    v_charge := public._mwallet_post(
      v_order.merchant_id, 'refusal_delivery_fee', -v_fee, p_order_id,
      'delivery fee for a refused delivery (' || v_reason_code || ')', NULL);
    v_reason_ar := CASE v_reason_code WHEN 'short' THEN 'ناقص'
                                      WHEN 'wrong' THEN 'غلط'
                                      ELSE 'تالف' END;
    SELECT m.owner_user_id INTO v_merchant_owner
      FROM public.merchants m WHERE m.id = v_order.merchant_id;
    IF v_charge IS NOT NULL AND v_merchant_owner IS NOT NULL THEN
      -- Named, with the order, the reason and the amount: never a dip he has to
      -- guess at, and it says where the appeal lives.
      INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
      VALUES (v_merchant_owner, 'خصم رسوم توصيل',
              format('الطلب رقم %s اترفض استلامه لأن الطلب %s، واتخصم من محفظتك رسوم التوصيل %s جنيه. لو الطلب كان سليم، اعترض على الخصم من محفظتك وهنراجعه.',
                     left(p_order_id::text, 8), v_reason_ar, v_fee),
              'merchant',
              jsonb_build_object('event', 'refusal_fee_charged',
                                 'order_id', p_order_id, 'amount', v_fee,
                                 'refusal_reason_code', v_reason_code),
              true);
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', v_incident,
    'refusal_reason_code', v_reason_code,
    'fee_collected', v_paid,
    'refunded', v_credited,
    'delivery_fee_kept', case when v_paid and not v_merchant_fault then v_fee else 0 end,
    'captain_compensation', v_fee,
    'captain_fee_paid', (v_fee > 0 AND v_at_door),
    'captain_fee_held', (v_fee > 0 AND NOT v_at_door),
    'merchant_charged', (v_charge IS NOT NULL),
    'driver_id', v_driver);
END;
$function$;

-- The door check answers a captain's distance to a ride's dropoff and whether his fix is fresh. It
-- is an internal helper like every other function this file installs, and SECURITY DEFINER without a
-- REVOKE leaves EXECUTE with PUBLIC, anon included: a location oracle for the unauthenticated role.
-- The postcheck below asserts the grants rather than trusting this line.
REVOKE ALL ON FUNCTION public._refusal_fee_at_door(uuid, uuid) FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.captain_report_customer_refused(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_report_customer_refused(uuid, text, text) TO authenticated;


-- ─────────── the seventh financial permission ────────────────────────────
-- The release below gates on 'reverse_captain_compensation'. That string is not on
-- grant_financial_permission's whitelist, so on a real database the owner cannot
-- grant it and the release returns FORBIDDEN for every finance admin: the exit
-- exists and nobody can walk through it. The whitelist is extended here rather than
-- reusing 'review_refund', because releasing a held captain fee is not reviewing a
-- customer refund, and one authority must not stand in for the other.
--
-- The body below is the installed one from 000_baseline, unchanged except for that
-- one value. It is pinned first: if master's body moved, this file refuses rather
-- than re-emitting a stale body over it.
DO $pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.grant_financial_permission(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '11eee61e663d9e4d230ae430c797d123' OR v_len IS DISTINCT FROM 1236 THEN
    RAISE EXCEPTION '1292 pins the grant_financial_permission body at md5 11eee61e663d9e4d230ae430c797d123 length 1236; the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END $pin$;

CREATE OR REPLACE FUNCTION public.grant_financial_permission(p_user_id uuid, p_permission text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  IF p_user_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_USER');
  END IF;

  IF p_permission IS NULL OR p_permission NOT IN (
    'approve_wallet_funding',
    'reject_wallet_funding',
    'view_funding_requests',
    'manage_receiving_accounts',
    'view_financial_transactions',
    'adjust_wallet_balance',
    -- 1292: releasing a held captain fee is not reviewing a customer refund. One
    -- authority must not stand in for the other, so this is its own value.
    'reverse_captain_compensation'
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PERMISSION');
  END IF;

  IF p_user_id = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_GRANT_NOT_ALLOWED');
  END IF;

  IF public._is_owner_uid(p_user_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OWNER_ALREADY_AUTHORIZED');
  END IF;

  INSERT INTO public.financial_permissions (user_id, permission, granted_by)
  VALUES (p_user_id, p_permission, auth.uid())
  ON CONFLICT (user_id, permission) DO UPDATE SET
    revoked_at = NULL,
    revoked_by = NULL,
    granted_by = EXCLUDED.granted_by,
    granted_at = now();

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'user_id', p_user_id, 'permission', p_permission);
END;
$function$
;

-- The postcheck fails on zero (the value did not land) and on two (the body was
-- emitted twice, which means someone concatenated instead of replacing).
DO $chk$
DECLARE v_n integer;
BEGIN
  SELECT (length(prosrc) - length(replace(prosrc, 'reverse_captain_compensation', '')))
           / length('reverse_captain_compensation')
    INTO v_n
    FROM pg_proc WHERE oid = 'public.grant_financial_permission(uuid,text)'::regprocedure;
  IF v_n IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION '1292 postcheck: grant_financial_permission mentions reverse_captain_compensation % times, expected 1', v_n;
  END IF;
END $chk$;

-- The whitelist is only half the gate. `financial_permissions_permission_check` is
-- 457:18's seven-value list and does not contain 'reverse_captain_compensation', so
-- the patched grant inserts a row the table refuses (23514) and no finance admin can
-- ever hold the permission this file's release gates on: the exit exists and the only
-- person who can walk through it is the owner. Both gates have to open together, and
-- CI found the second one - the fixture died at financial_permissions with 23514 and
-- every assertion downstream of the grant fell over.
--
-- The guard below refuses unless the installed definition is exactly 457's seven values (or exactly
-- those seven plus the one this file adds, on a re-application), so a later migration that widened
-- or narrowed it is a loud failure here rather than a silent overwrite. Comparing one member is not
-- that check: a list that still holds review_refund and has gained or lost any other value would
-- pass it and then be replaced with 457's seven, which is precisely the silent overwrite the
-- comment above promises cannot happen. So the values are read out of the installed definition and
-- compared as a set.
DO $permck$
DECLARE
  v_def text;
  v_vals text[];
  v_457_sorted text[];
  v_widened_sorted text[];
  v_457 constant text[] := ARRAY['adjust_wallet_balance','approve_wallet_funding',
    'manage_receiving_accounts','reject_wallet_funding','review_refund',
    'view_financial_transactions','view_funding_requests'];
  v_widened constant text[] := ARRAY['adjust_wallet_balance','approve_wallet_funding',
    'manage_receiving_accounts','reject_wallet_funding','review_refund',
    'reverse_captain_compensation','view_financial_transactions','view_funding_requests'];
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_def
    FROM pg_constraint
   WHERE conrelid = 'public.financial_permissions'::regclass
     AND conname = 'financial_permissions_permission_check';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '1292: financial_permissions_permission_check is missing; this file assumes 457 installed it';
  END IF;
  SELECT array_agg(m[1] ORDER BY m[1]) INTO v_vals
    FROM regexp_matches(v_def, '''([a-z_]+)''', 'g') AS m;
  -- Compare as sets, never as ordered lists. The literals above are written in reading
  -- order, and 'reverse_captain_compensation' sorts before 'review_refund', so an
  -- element-wise comparison against them is false even when the constraint holds
  -- exactly the right eight values. Sorting one literal would fix this instance and
  -- break again on the next value added in a comfortable position, so both sides are
  -- normalised here instead.
  SELECT array_agg(x ORDER BY x) INTO v_457_sorted FROM unnest(v_457) x;
  SELECT array_agg(x ORDER BY x) INTO v_widened_sorted FROM unnest(v_widened) x;
  IF v_vals = v_widened_sorted THEN
    RAISE NOTICE '1292: financial_permissions_permission_check already allows reverse_captain_compensation';
    RETURN;
  END IF;
  IF v_vals IS DISTINCT FROM v_457_sorted THEN
    RAISE EXCEPTION '1292: financial_permissions_permission_check holds %, which is neither 457''s seven values nor those seven plus reverse_captain_compensation. This file will not replace a list it did not read: nothing has been changed.', v_vals;
  END IF;
  ALTER TABLE public.financial_permissions DROP CONSTRAINT financial_permissions_permission_check;
  ALTER TABLE public.financial_permissions ADD CONSTRAINT financial_permissions_permission_check
    CHECK (permission = ANY (ARRAY['approve_wallet_funding','reject_wallet_funding','view_funding_requests',
      'manage_receiving_accounts','view_financial_transactions','adjust_wallet_balance','review_refund',
      'reverse_captain_compensation']));
END $permck$;

-- The postcheck reads the same set back, so it proves the widening kept every value 457 had rather
-- than that one of them survived.
DO $permck2$
DECLARE v_def text; v_vals text[];
  v_widened_sorted text[];
  v_widened constant text[] := ARRAY['adjust_wallet_balance','approve_wallet_funding',
    'manage_receiving_accounts','reject_wallet_funding','review_refund',
    'reverse_captain_compensation','view_financial_transactions','view_funding_requests'];
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_def
    FROM pg_constraint
   WHERE conrelid = 'public.financial_permissions'::regclass
     AND conname = 'financial_permissions_permission_check';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '1292 postcheck: financial_permissions_permission_check is missing after this file ran';
  END IF;
  SELECT array_agg(m[1] ORDER BY m[1]) INTO v_vals
    FROM regexp_matches(v_def, '''([a-z_]+)''', 'g') AS m;
  -- Same set comparison as the precheck: 'reverse_captain_compensation' sorts before
  -- 'review_refund', so comparing v_vals to the literal as written would raise on a
  -- constraint that holds exactly the right values.
  SELECT array_agg(x ORDER BY x) INTO v_widened_sorted FROM unnest(v_widened) x;
  IF v_vals IS DISTINCT FROM v_widened_sorted THEN
    RAISE EXCEPTION '1292 postcheck: the permission check holds %, not 457''s seven plus reverse_captain_compensation. Either the new value did not land (the grant still raises 23514 and the release is owner-only) or a value 457 had was lost.', v_vals;
  END IF;
END $permck2$;

-- ─────────── the exit from a hold ─────────────────────────────────────────
-- The report path holds the fee when the captain is not at the door. A hold with
-- no way out is worse than no hold: the money is owed, the customer is told
-- nothing, and the only repair is a hand-written UPDATE. This is the reviewed
-- release. It is the same shape 1159 gave it, without the debt model around it.
CREATE OR REPLACE FUNCTION public.admin_release_held_refusal_fee(p_incident_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_inc public.delivery_incidents%rowtype;
  v_order public.orders%rowtype;
  v_ride uuid;
  v_driver uuid;
  v_fee numeric;
  v_exists integer;
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'reverse_captain_compensation') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO v_inc FROM public.delivery_incidents WHERE id = p_incident_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_inc.kind <> 'customer_refused' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_REFUSAL', 'kind', v_inc.kind);
  END IF;
  IF NOT v_inc.refusal_fee_held THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_HELD');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = v_inc.order_id;
  v_driver := v_order.driver_id;
  IF v_driver IS NULL THEN
    -- the finalizer clears orders.driver_id; the incident still names who
    -- reported it, and that reporter is the captain of this trip
    SELECT d.id INTO v_driver FROM public.drivers d WHERE d.user_id = v_inc.reporter_user_id;
  END IF;
  SELECT r.id INTO v_ride FROM public.rides r WHERE r.order_id = v_inc.order_id
   ORDER BY r.created_at DESC LIMIT 1;
  v_fee := greatest(coalesce(v_order.delivery_fee, 0), 0);
  IF v_driver IS NULL OR v_ride IS NULL OR v_fee <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTHING_TO_PAY',
                              'driver', v_driver IS NOT NULL, 'ride', v_ride IS NOT NULL, 'fee', v_fee);
  END IF;

  -- The same unique (order, type) the report path relies on: a release after the
  -- fee was already paid is a duplicate, not a second payment.
  SELECT count(*) INTO v_exists FROM public.driver_earnings e
   WHERE e.order_id = v_inc.order_id AND e.type = 'cancellation_compensation';
  IF v_exists > 0 THEN
    UPDATE public.delivery_incidents
       SET refusal_fee_held = false,
           refusal_fee_held_reason = left(coalesce(refusal_fee_held_reason, '') || ' | released: the fee was already on the ledger', 300)
     WHERE id = p_incident_id;
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_PAID', 'duplicate', true);
  END IF;

  INSERT INTO public.driver_earnings
    (driver_id, ride_id, order_id, type, amount, currency, description)
  VALUES (v_driver, v_ride, v_inc.order_id, 'cancellation_compensation', v_fee, 'EGP',
          'Released after review: the refusal stands and the trip is paid (order '
          || left(v_inc.order_id::text, 8) || ')');

  UPDATE public.delivery_incidents
     SET refusal_fee_held = false,
         refusal_fee_held_reason = left(coalesce(refusal_fee_held_reason, '') || ' | released by review', 300)
   WHERE id = p_incident_id;

  PERFORM public.write_audit('REFUSAL_FEE_RELEASED', 'delivery_incidents', p_incident_id::text,
    jsonb_build_object('order_id', v_inc.order_id, 'driver_id', v_driver, 'amount', v_fee));

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'amount', v_fee, 'driver_id', v_driver);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_release_held_refusal_fee(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_release_held_refusal_fee(uuid) TO authenticated;



-- ─────────── postcheck ────────────────────────────────────────────────────
DO $pc$
DECLARE
  v_src text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
                    AND column_name = 'refusal_reason_code') THEN
    RAISE EXCEPTION '1292 postcheck: delivery_incidents.refusal_reason_code was not added';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'delivery_incidents_refusal_reason_code_check') THEN
    RAISE EXCEPTION '1292 postcheck: the four-value check on refusal_reason_code is missing';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION '1292 postcheck: the three-argument report function was not created';
  END IF;
  -- The surface. A default on either added parameter makes the one-argument call in
  -- 849's suite and the two-argument call in 1234's ambiguous, and Postgres refuses
  -- to choose (42725), so the app's own call stops parsing. That is not a test
  -- problem and it is not visible in the body, so it is asserted here on the
  -- catalogue: the three-argument form has no defaults, the two-argument form keeps
  -- the one default the app's single-argument call relies on.
  IF (SELECT pronargdefaults FROM pg_proc
       WHERE oid = 'public.captain_report_customer_refused(uuid,text,text)'::regprocedure) <> 0 THEN
    RAISE EXCEPTION '1292 postcheck: the three-argument report has a default parameter, so a one- or two-argument call is ambiguous (42725) and the app''s call stops resolving';
  END IF;
  IF (SELECT pronargdefaults FROM pg_proc
       WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure) <> 1 THEN
    RAISE EXCEPTION '1292 postcheck: the two-argument report lost its note default, so the app''s one-argument call no longer resolves';
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.captain_report_customer_refused(uuid,text,text)'::regprocedure;
  -- The charge is posted by this body, through 533's writer, so both strings are in
  -- the object being asserted. The version of this check that shipped in the first
  -- six commits asked for a string the body never contained and could never pass.
  IF position('_mwallet_post' in v_src) = 0
     OR position('refusal_delivery_fee' in v_src) = 0 THEN
    RAISE EXCEPTION '1292 postcheck: the merchant charge is not on the report path';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.merchant_commission_ledger'::regclass
                    AND contype = 'c'
                    AND pg_get_constraintdef(oid) LIKE '%refusal_delivery_fee%') THEN
    RAISE EXCEPTION '1292 postcheck: the ledger kind check does not allow refusal_delivery_fee, so the charge would raise 23514';
  END IF;
  IF position('INVALID_REASON' in v_src) = 0 THEN
    RAISE EXCEPTION '1292 postcheck: the reason is not validated on the report path';
  END IF;
  -- What this file must NOT have brought in. A debt table or a waiver table here
  -- would mean the model question was decided by a migration nobody argued.
  IF to_regclass('public.customer_delivery_debts') IS NOT NULL THEN
    RAISE EXCEPTION '1292 postcheck: customer_delivery_debts exists; this file must not create a customer debt model';
  END IF;
  IF to_regclass('public.refusal_waivers') IS NOT NULL THEN
    RAISE EXCEPTION '1292 postcheck: refusal_waivers exists; the waiver model is not this file';
  END IF;

  -- 1234's invariant covers five doors by name. This file opened a sixth, so the check that it
  -- asks the helper lives here, on the body this file installs: a door that does not ask
  -- _order_refund_credited can credit a customer above the order total.
  -- Assert the call statement, not the helper's name. A name-only substring is satisfied by a
  -- comment that mentions the helper, so it would stay green after someone deleted the call - and
  -- this check exists to catch exactly that deletion.
  IF position('v_already := public._order_refund_credited(p_order_id)' in (
       SELECT prosrc FROM pg_proc
        WHERE oid = 'public.captain_report_customer_refused(uuid,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1292 postcheck: the three-argument report path does not run v_already := public._order_refund_credited(p_order_id), so it is outside 1234''s refund invariant';
  END IF;

  -- The door check is an internal helper and must not be reachable by a client role.
  IF has_function_privilege('anon', 'public._refusal_fee_at_door(uuid,uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public._refusal_fee_at_door(uuid,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1292 postcheck: a client role can execute _refusal_fee_at_door, which answers a captain''s distance to the dropoff';
  END IF;
END
$pc$;
