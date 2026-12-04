-- 706: merchant <-> captain chat + delivery-price agreement.
--
-- Owner decision 2026-12-04 08:00 EET: the merchant and the captain agree on the
-- delivery price BEFORE the bill is shown to the customer. No merchant<->captain
-- chat exists today and the bill is currently shown at checkout, so this changes
-- the order flow (the client pieces land in the follow-up PRs; this file is the
-- server foundation only).
--
-- What this file does
--   A. orders gains the price-agreement state: delivery_price_status
--      pending -> proposed -> agreed, plus the proposed/agreed price, time and
--      actor. Orders already past the agreement point (a captain assigned, or
--      status ready/picked_up/in_transit/delivered) are backfilled agreed at
--      their stored delivery_fee, so in-flight orders are never blocked by the
--      pickup guard below. A guard trigger stops direct client writes of the
--      seven columns (521 pattern: definer RPCs run as postgres, so they pass).
--   B. platform_settings gains the delivery-price setting (672 pattern):
--      delivery_pricing_mode manual (default) / google_auto, and
--      manual_delivery_price_egp default 15. Setter RPC + guard trigger, both
--      requiring SETTINGS_EDIT at platform scope. Manual = the fixed platform
--      price; google_auto = the merchant app prices the merchant->customer road
--      distance with Google Directions + estimate_delivery_fee, and the server
--      validates the proposed price against its own haversine estimate.
--   C. the chat channel: order_chat_kind gains 'merchant_driver' (per-order room,
--      participants = merchant owner + assigned captain; the customer is NOT a
--      participant, so RLS and the 619 notify trigger already exclude them).
--      _order_chat_rated treats it like the delivery chat; the driver-sync
--      trigger swaps its participants on reassignment; order_chat_close lets
--      either side close it and notifies the other side, never the customer.
--      New RPC merchant_driver_chat_open mirrors order_chat_open_delivery.
--   D. delivery_price_propose (merchant owner; server-resolved price in manual
--      mode, band-validated Google price in auto mode) and delivery_price_accept
--      (assigned captain only). On accept the order's delivery_fee becomes the
--      agreed price plus the preserved server surcharge (multi-store +5, 673),
--      total_amount is recomputed, and the linked rides' fare follows.
--   E. multi-order (Round 4: a captain could NEVER carry two orders): the busy
--      exclusion in _dispatch_delivery_internal and the driver_busy check in
--      accept_ride_request now only block when the other active ride belongs to
--      a DIFFERENT merchant (or to no merchant, e.g. courier). Same-merchant
--      rides are capped at 3 active at once.
--   F. pickup guard: start_trip (614 body) returns PRICE_NOT_AGREED while a
--      price proposal is outstanding (status proposed), so no bill can be
--      collected unagreed. Orders with no proposal yet (pending) pick up
--      exactly as before 706, so the existing captain flow keeps working
--      until the agreement UI lands (UI review NO-GO on #516).
--   G. reassignment resets an agreed price to proposed (the new captain must
--      accept); the platform price itself stands.
--   H. the close path: _order_chat_close_now raises a transaction-local flag
--      (681's reopen-flag pattern) so chat_rooms_fixup_update lets a server
--      close through in the pgTAP harness, where psql connects as postgres =
--      the function owner and the trigger's session_user test collapses (the
--      captain's close returned success while status/closed_at stayed open).
--      Direct client writes are unaffected: the 681 reopen freeze and the
--      non-admin revert still apply to them.
--
-- create_order is NOT changed: before agreement the stored total is internal
-- only and the customer never sees a delivery-inclusive bill.
--
-- Pre-image pins (prosrc md5 / length, computed from the repo files at
-- a8c3941f; the A0 block re-checks them live and fails closed on drift):
--   _dispatch_delivery_internal  3ee9283454543444953d5de41ddd8275 / 4304 (baseline)
--   accept_ride_request          662f5d6254c95891a7c17deb0291fbb1 / 3631 (217)
--   start_trip                   79d3669c6da954ff425eb8616ec2cb03 / 1230 (614)
--   _order_chat_rated            e9778bd8e531698158c877482239d9ae / 983  (521)
--   order_chat_close             5a3b171920a5a53d6490d3236c576f8f / 1651 (521)
--   _order_chat_sync_driver      83cc9436cc766eccd9e67c2747da70ca / 768  (521)
--   chat_rooms_fixup_update      66b2ad6742ce2a5df1ac65fec78905d1 / 1747 (681)
--   _order_chat_close_now        37349364c1171628c30e74689e4dff4f / 361  (521)
--
-- Rollback: supabase/rollback/706_merchant_captain_chat_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $apply706$
DECLARE
  v_src text;
  v_def text;
  v_new text;
  v_hits int;
  c_dispatch_md5 constant text := '3ee9283454543444953d5de41ddd8275';
  c_accept_md5 constant text := '662f5d6254c95891a7c17deb0291fbb1';
  c_start_md5 constant text := '79d3669c6da954ff425eb8616ec2cb03';
  c_rated_md5 constant text := 'e9778bd8e531698158c877482239d9ae';
  c_close_md5 constant text := '5a3b171920a5a53d6490d3236c576f8f';
  c_sync_md5 constant text := '83cc9436cc766eccd9e67c2747da70ca';
  -- --- E. dispatch anchor: the busy-driver exclusion ----------------------
  v_old_busy text := E'      AND NOT EXISTS (SELECT 1 FROM public.rides busy WHERE busy.driver_id=d.id AND busy.status IN (''matched'',''arrived'',''inTrip''))';
  v_new_busy text := E'      -- 706: a captain may carry more than one order from the SAME merchant:\n      -- an active ride only excludes the driver when it belongs to another\n      -- merchant (or to no merchant at all, e.g. a courier ride).\n      AND NOT EXISTS (SELECT 1 FROM public.rides busy WHERE busy.driver_id=d.id AND busy.status IN (''matched'',''arrived'',''inTrip'') AND (v_ride.merchant_id IS NULL OR busy.merchant_id IS DISTINCT FROM v_ride.merchant_id))\n      -- 706: same-merchant rides are capped at three active at once.\n      AND (v_ride.merchant_id IS NULL OR (SELECT count(*) FROM public.rides same WHERE same.driver_id=d.id AND same.status IN (''matched'',''arrived'',''inTrip'') AND same.merchant_id = v_ride.merchant_id) < 3)';
  -- --- E. accept anchor: the DECLARE line + the driver_busy block -----------
  v_old_decl text := E'  v_otp TEXT;\n  drv drivers%ROWTYPE;';
  v_new_decl text := E'  v_otp TEXT;\n  v_ride_merchant uuid;\n  drv drivers%ROWTYPE;';
  v_old_busy2 text := E'  IF EXISTS (SELECT 1 FROM rides WHERE driver_id = p_driver_id\n             AND status IN (''matched'',''arrived'',''inTrip'')) THEN\n    RETURN jsonb_build_object(''success'', false, ''reason'', ''driver_busy'');\n  END IF;';
  v_new_busy2 text := E'  -- 706: same-merchant multi-order (see _dispatch_delivery_internal): the\n  -- captain''s merchant for this ride decides; a courier ride (NULL merchant)\n  -- still blocks on any other active ride.\n  SELECT merchant_id INTO v_ride_merchant FROM public.rides WHERE id = p_ride_id;\n  IF EXISTS (SELECT 1 FROM rides WHERE driver_id = p_driver_id\n             AND status IN (''matched'',''arrived'',''inTrip'')\n             AND (v_ride_merchant IS NULL OR merchant_id IS DISTINCT FROM v_ride_merchant)) THEN\n    RETURN jsonb_build_object(''success'', false, ''reason'', ''driver_busy'');\n  END IF;\n  IF v_ride_merchant IS NOT NULL AND (SELECT count(*) FROM rides WHERE driver_id = p_driver_id\n             AND status IN (''matched'',''arrived'',''inTrip'') AND merchant_id = v_ride_merchant) >= 3 THEN\n    RETURN jsonb_build_object(''success'', false, ''reason'', ''driver_busy'');\n  END IF;';
  -- --- F. start_trip anchor: the arrived check ------------------------------
  v_old_arrived text := E'  IF r.status <> ''arrived'' THEN\n    RETURN jsonb_build_object(''success'', false, ''reason'', ''invalid_transition'');\n  END IF;';
  v_new_arrived text := E'  IF r.status <> ''arrived'' THEN\n    RETURN jsonb_build_object(''success'', false, ''reason'', ''invalid_transition'');\n  END IF;\n  -- 706: the captain cannot pick up while a price proposal is outstanding:\n  -- once the merchant has proposed, pickup waits for the captain to accept.\n  -- Orders with no proposal yet (pending) pick up exactly as before 706.\n  IF r.order_id IS NOT NULL AND EXISTS (\n       SELECT 1 FROM public.orders o\n        WHERE o.id = r.order_id AND o.delivery_price_status = ''proposed'') THEN\n    RETURN jsonb_build_object(''success'', false, ''reason'', ''PRICE_NOT_AGREED'');\n  END IF;';
  -- --- C. rated anchor -------------------------------------------------------
  v_old_rated text := E'  (CASE WHEN p_kind = ''delivery'' THEN';
  v_new_rated text := E'  (CASE WHEN p_kind IN (''delivery'', ''merchant_driver'') THEN';
  -- --- C. driver-sync anchor -------------------------------------------------
  v_old_sync text := E'   WHERE c.room_type = ''order'' AND c.order_id = NEW.order_id AND c.order_chat_kind = ''delivery'';';
  v_new_sync text := E'   WHERE c.room_type = ''order'' AND c.order_id = NEW.order_id AND c.order_chat_kind IN (''delivery'', ''merchant_driver'');';
BEGIN
  -- Idempotency: the applier wraps the file in a transaction, so a re-run
  -- after a full apply is a no-op rather than a second mutation.
  IF EXISTS (SELECT 1 FROM pg_attribute
              WHERE attrelid = 'public.orders'::regclass
                AND attname = 'delivery_price_status'
                AND NOT attisdropped) THEN
    RAISE NOTICE '706: already applied';
    RETURN;
  END IF;

  -- ─── A0: pre-image pins ─────────────────────────────────────────────────
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._dispatch_delivery_internal(uuid,numeric,integer)'))) <> c_dispatch_md5
     OR length((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._dispatch_delivery_internal(uuid,numeric,integer)'))) <> 4304 THEN
    RAISE EXCEPTION '706 A0: _dispatch_delivery_internal is not the baseline body; review by hand';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.accept_ride_request(uuid,uuid)'))) <> c_accept_md5
     OR length((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.accept_ride_request(uuid,uuid)'))) <> 3631 THEN
    RAISE EXCEPTION '706 A0: accept_ride_request is not the 217 body; review by hand';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.start_trip(uuid,uuid,text)'))) <> c_start_md5
     OR length((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.start_trip(uuid,uuid,text)'))) <> 1230 THEN
    RAISE EXCEPTION '706 A0: start_trip is not the 614 body; review by hand';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._order_chat_rated(uuid,text)'))) <> c_rated_md5
     OR length((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._order_chat_rated(uuid,text)'))) <> 983 THEN
    RAISE EXCEPTION '706 A0: _order_chat_rated is not the 521 body; review by hand';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.order_chat_close(uuid)'))) <> c_close_md5
     OR length((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.order_chat_close(uuid)'))) <> 1651 THEN
    RAISE EXCEPTION '706 A0: order_chat_close is not the 521 body; review by hand';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._order_chat_sync_driver()'))) <> c_sync_md5
     OR length((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._order_chat_sync_driver()'))) <> 768 THEN
    RAISE EXCEPTION '706 A0: _order_chat_sync_driver is not the 521 body; review by hand';
  END IF;

  -- ─── A. price-agreement state on orders ─────────────────────────────────
  ALTER TABLE public.orders
    ADD COLUMN delivery_price_status text NOT NULL DEFAULT 'pending',
    ADD COLUMN delivery_price_proposed numeric(10,2),
    ADD COLUMN delivery_price_proposed_at timestamptz,
    ADD COLUMN delivery_price_proposed_by uuid,
    ADD COLUMN delivery_price_agreed numeric(10,2),
    ADD COLUMN delivery_price_agreed_at timestamptz,
    ADD COLUMN delivery_price_agreed_by uuid;
  ALTER TABLE public.orders DROP CONSTRAINT IF EXISTS orders_delivery_price_status_check;
  ALTER TABLE public.orders ADD CONSTRAINT orders_delivery_price_status_check
    CHECK (delivery_price_status IN ('pending', 'proposed', 'agreed'));
  -- Backfill: orders already past the agreement point keep their stored fee
  -- as the agreed price, so the pickup guard never blocks an in-flight order.
  UPDATE public.orders
     SET delivery_price_status = 'agreed',
         delivery_price_agreed = delivery_fee,
         delivery_price_agreed_at = COALESCE(updated_at, created_at)
   WHERE delivery_price_status = 'pending'
     AND (driver_id IS NOT NULL
          OR status IN ('ready', 'picked_up', 'in_transit', 'delivered'));

  -- ─── B. the platform delivery-price setting ─────────────────────────────
  ALTER TABLE public.platform_settings
    ADD COLUMN delivery_pricing_mode text NOT NULL DEFAULT 'manual',
    ADD COLUMN manual_delivery_price_egp numeric(10,2) NOT NULL DEFAULT 15;
  ALTER TABLE public.platform_settings DROP CONSTRAINT IF EXISTS platform_settings_delivery_pricing_mode_check;
  ALTER TABLE public.platform_settings ADD CONSTRAINT platform_settings_delivery_pricing_mode_check
    CHECK (delivery_pricing_mode IN ('manual', 'google_auto'));
  ALTER TABLE public.platform_settings DROP CONSTRAINT IF EXISTS platform_settings_manual_delivery_price_check;
  ALTER TABLE public.platform_settings ADD CONSTRAINT platform_settings_manual_delivery_price_check
    CHECK (manual_delivery_price_egp >= 0 AND manual_delivery_price_egp <= 500);

  -- ─── E. multi-order: dispatch filter ────────────────────────────────────
  v_def := pg_get_functiondef('public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure);
  IF position('706: a captain may carry' in v_def) > 0 THEN
    RAISE EXCEPTION '706: _dispatch_delivery_internal already carries the multi-order change';
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_old_busy, ''))) / length(v_old_busy);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '706: dispatch busy anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(v_def, v_old_busy, v_new_busy);
  IF v_new = v_def THEN RAISE EXCEPTION '706: _dispatch_delivery_internal body was not changed'; END IF;
  EXECUTE v_new;

  -- ─── E. multi-order: accept gate ────────────────────────────────────────
  v_def := pg_get_functiondef('public.accept_ride_request(uuid,uuid)'::regprocedure);
  IF position('706: same-merchant multi-order' in v_def) > 0 THEN
    RAISE EXCEPTION '706: accept_ride_request already carries the multi-order change';
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_old_decl, ''))) / length(v_old_decl);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '706: accept DECLARE anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_old_busy2, ''))) / length(v_old_busy2);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '706: accept busy anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(replace(v_def, v_old_decl, v_new_decl), v_old_busy2, v_new_busy2);
  IF v_new = v_def THEN RAISE EXCEPTION '706: accept_ride_request body was not changed'; END IF;
  EXECUTE v_new;

  -- ─── F. pickup guard: start_trip ────────────────────────────────────────
  v_def := pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure);
  IF position('706: the captain cannot pick up' in v_def) > 0 THEN
    RAISE EXCEPTION '706: start_trip already carries the price guard';
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_old_arrived, ''))) / length(v_old_arrived);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '706: start_trip arrived anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(v_def, v_old_arrived, v_new_arrived);
  IF v_new = v_def THEN RAISE EXCEPTION '706: start_trip body was not changed'; END IF;
  EXECUTE v_new;

  -- ─── C. rated: merchant_driver rates like delivery ──────────────────────
  v_def := pg_get_functiondef('public._order_chat_rated(uuid,text)'::regprocedure);
  IF position('merchant_driver' in v_def) > 0 THEN
    RAISE EXCEPTION '706: _order_chat_rated already knows merchant_driver';
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_old_rated, ''))) / length(v_old_rated);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '706: rated anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(v_def, v_old_rated, v_new_rated);
  IF v_new = v_def THEN RAISE EXCEPTION '706: _order_chat_rated body was not changed'; END IF;
  EXECUTE v_new;

  -- ─── C. driver-sync: the price chat follows reassignment too ────────────
  v_def := pg_get_functiondef('public._order_chat_sync_driver()'::regprocedure);
  IF position('merchant_driver' in v_def) > 0 THEN
    RAISE EXCEPTION '706: _order_chat_sync_driver already knows merchant_driver';
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_old_sync, ''))) / length(v_old_sync);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '706: sync anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(v_def, v_old_sync, v_new_sync);
  IF v_new = v_def THEN RAISE EXCEPTION '706: _order_chat_sync_driver body was not changed'; END IF;
  EXECUTE v_new;

  -- ─── postchecks (A/B/E/F/C anchors) ─────────────────────────────────────
  IF NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'public.orders'::regclass AND attname = 'delivery_price_status' AND attnotnull AND NOT attisdropped) THEN
    RAISE EXCEPTION '706: orders.delivery_price_status is missing or nullable';
  END IF;
  IF (SELECT delivery_pricing_mode FROM public.platform_settings WHERE id = 'default') <> 'manual'
     OR (SELECT manual_delivery_price_egp FROM public.platform_settings WHERE id = 'default') <> 15 THEN
    RAISE EXCEPTION '706: the delivery-price setting default is not manual / 15';
  END IF;
  IF position('706: a captain may carry' in pg_get_functiondef('public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '706: dispatch lost the multi-order change';
  END IF;
  IF position('706: same-merchant multi-order' in pg_get_functiondef('public.accept_ride_request(uuid,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '706: accept lost the multi-order change';
  END IF;
  IF position('706: the captain cannot pick up' in pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '706: start_trip lost the price guard';
  END IF;
  IF position('merchant_driver' in pg_get_functiondef('public._order_chat_rated(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '706: rated lost merchant_driver';
  END IF;
  IF position('merchant_driver' in pg_get_functiondef('public._order_chat_sync_driver()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '706: sync lost merchant_driver';
  END IF;
END
$apply706$;

-- ─── C. the channel type ──────────────────────────────────────────────────
ALTER TABLE public.chat_rooms DROP CONSTRAINT IF EXISTS chat_rooms_order_chat_kind_check;
ALTER TABLE public.chat_rooms ADD CONSTRAINT chat_rooms_order_chat_kind_check
  CHECK (order_chat_kind IS NULL OR order_chat_kind IN ('merchant', 'delivery', 'merchant_driver'));

-- order_chat_close (521 body + 706): either side of the price chat may close
-- it, and the other side is notified instead of the customer, who is not a
-- party to this room. The merchant/delivery branches are unchanged.
CREATE OR REPLACE FUNCTION public.order_chat_close(p_room_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  rm public.chat_rooms%ROWTYPE;
  v_customer uuid;
  v_owner uuid;
  v_other uuid;
  v_who text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO rm FROM public.chat_rooms WHERE id = p_room_id AND room_type = 'order';
  IF NOT FOUND THEN RAISE EXCEPTION 'Room not found'; END IF;
  SELECT o.user_id INTO v_customer FROM public.orders o WHERE o.id = rm.order_id;
  IF rm.order_chat_kind = 'merchant_driver' THEN
    -- 706: the price chat belongs to the merchant and the captain; either
    -- side may close it. The customer is not a participant at all.
    IF NOT (COALESCE(v_uid = ANY (rm.participant_ids), false)) THEN
      RAISE EXCEPTION 'Not authorized';
    END IF;
    SELECT m.owner_user_id INTO v_owner FROM public.orders o
      JOIN public.merchants m ON m.id = o.merchant_id WHERE o.id = rm.order_id;
    v_who := CASE WHEN v_uid = v_owner THEN 'merchant' ELSE 'driver' END;
  ELSE
    IF v_uid = v_customer
       OR NOT (COALESCE(v_uid = ANY (rm.participant_ids), false))
       OR v_uid IS DISTINCT FROM public._order_chat_counterpart(p_room_id) THEN
      RAISE EXCEPTION 'Not authorized';
    END IF;
    v_who := CASE WHEN rm.order_chat_kind = 'delivery' THEN 'driver' ELSE 'merchant' END;
  END IF;
  IF NOT public._order_chat_close_now(p_room_id, v_who, v_uid) THEN
    RAISE EXCEPTION 'ALREADY_CLOSED';
  END IF;
  PERFORM public.write_audit('ORDER_CHAT_CLOSED', 'chat_rooms', p_room_id::text,
                             jsonb_build_object('kind', rm.order_chat_kind, 'closed_by_role', v_who));
  IF rm.order_chat_kind = 'merchant_driver' THEN
    -- 706: no customer notification here: the customer is not a party to the
    -- price chat. Tell the other side instead.
    SELECT x INTO v_other FROM unnest(rm.participant_ids) x
     WHERE x IS NOT NULL AND x <> v_uid LIMIT 1;
    IF v_other IS NOT NULL THEN
      INSERT INTO public.notifications
        (user_id, title, body, type, data, deep_link, idempotency_key, sender_id, priority, send_push)
      VALUES
        (v_other, 'Chat Closed', 'The chat for your order has been closed.', 'chat_closed',
         jsonb_build_object('entity_type', 'chat_room', 'entity_id', p_room_id::text, 'action', 'closed'),
         '/support/room/' || p_room_id::text,
         'chat-closed-' || p_room_id::text || '-' || v_other::text,
         v_uid, 'normal', true)
      ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    END IF;
  ELSIF v_customer IS NOT NULL THEN
    INSERT INTO public.notifications
      (user_id, title, body, type, data, deep_link, idempotency_key, sender_id, priority, send_push)
    VALUES
      (v_customer, 'Chat Closed', 'The chat for your order has been closed.', 'chat_closed',
       jsonb_build_object('entity_type', 'chat_room', 'entity_id', p_room_id::text, 'action', 'closed'),
       '/support/room/' || p_room_id::text,
       'chat-closed-' || p_room_id::text || '-' || v_customer::text,
       v_uid, 'normal', true)
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
  END IF;
END;
$function$;

-- Merchant <-> assigned captain, per order. Opened by either side; the
-- customer is never a participant. Mirrors order_chat_open_delivery (521).
CREATE OR REPLACE FUNCTION public.merchant_driver_chat_open(p_order_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_owner uuid;
  v_driver_user uuid;
  v_room uuid;
  v_parts uuid[];
  v_reason text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = o.merchant_id;
  IF v_owner IS NULL THEN RAISE EXCEPTION 'MERCHANT_OWNER_MISSING'; END IF;
  SELECT d.user_id INTO v_driver_user
    FROM public.rides r JOIN public.drivers d ON d.id = r.driver_id
   WHERE r.order_id = p_order_id AND r.rider_id = o.user_id AND r.driver_id IS NOT NULL
     AND r.status IN ('matched', 'arrived', 'inTrip', 'completed')
   ORDER BY r.created_at DESC LIMIT 1;
  IF v_driver_user IS NULL THEN RAISE EXCEPTION 'DELIVERY_NOT_ASSIGNED'; END IF;
  IF NOT (v_uid = v_owner OR v_uid = v_driver_user) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;

  SELECT id, participant_ids INTO v_room, v_parts
    FROM public.chat_rooms
   WHERE room_type = 'order' AND order_id = p_order_id AND order_chat_kind = 'merchant_driver';
  IF FOUND THEN
    -- Driver reassignment: any earlier driver of this order leaves the room, the current one joins.
    IF NOT (COALESCE(v_driver_user = ANY (v_parts), false))
       OR EXISTS (SELECT 1 FROM unnest(v_parts) x JOIN public.drivers d2 ON d2.user_id = x
                   WHERE x <> v_driver_user AND x <> v_owner) THEN
      v_parts := ARRAY(
        SELECT DISTINCT x FROM unnest(v_parts || v_driver_user) AS x
         WHERE x IS NOT NULL
           AND (x = v_driver_user OR x = v_owner
                OR NOT EXISTS (SELECT 1 FROM public.drivers d3 WHERE d3.user_id = x)));
      UPDATE public.chat_rooms SET participant_ids = v_parts, updated_at = now() WHERE id = v_room;
    END IF;
    IF NOT (COALESCE(v_uid = ANY (v_parts), false)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
    v_reason := public._order_chat_close_reason(v_room);
    IF v_reason IS NOT NULL THEN
      PERFORM public._order_chat_close_now(v_room, v_reason, NULL);
      RETURN NULL;  -- closed
    END IF;
    RETURN v_room;
  END IF;

  IF o.status IN ('pending', 'cancelled')
     OR (o.status = 'delivered' AND public._order_chat_rated(p_order_id, 'merchant_driver')) THEN
    RAISE EXCEPTION 'ORDER_CHAT_CLOSED';
  END IF;

  BEGIN
    INSERT INTO public.chat_rooms (room_type, order_chat_kind, participant_ids, order_id, is_active, priority, status, region_id, reference_number)
    VALUES ('order', 'merchant_driver', ARRAY[v_owner, v_driver_user], p_order_id, true, 'low', 'open',
            public._merchant_region_id(o.merchant_id), 'MDR-' || nextval('public.chat_reference_seq')::text)
    RETURNING id INTO v_room;
  EXCEPTION WHEN unique_violation THEN
    SELECT id INTO v_room FROM public.chat_rooms
     WHERE room_type = 'order' AND order_id = p_order_id AND order_chat_kind = 'merchant_driver';
  END;
  RETURN v_room;
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_driver_chat_open(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_driver_chat_open(uuid) TO authenticated;

-- ─── H. the close path: let a server close through the fixup trigger ──────
-- 706: the captain could not close the price chat (pgTAP: 'the captain could
-- not close the price chat'). Root cause is NOT order_chat_close (706) or
-- _order_chat_close_now (521): both are correct, and the close returned
-- success. The culprit is the second chat_rooms BEFORE UPDATE trigger,
-- chat_rooms_fixup_update, whose "am I inside a SECURITY DEFINER function?"
-- test (current_user IS DISTINCT FROM session_user) collapses whenever the
-- session user IS the function owner: the pgTAP harness connects psql as
-- postgres, the function owner, so current_user = session_user = postgres
-- even inside the definer close, and the trigger treated the server close
-- as a direct client write and reverted status/closed_at (the UPDATE still
-- counted 1 row, so close_now returned true -- a silent non-persist; 521's
-- own test never asserted status after a close, so the defect was latent).
-- Production PostgREST is unaffected (session_user = authenticator), but the
-- trigger's definer detection is wrong whenever session_user = owner, so the
-- fix follows 681's own precedent instead of swapping the test: 681's
-- reopen RPC raises a transaction-local flag (chat.reopen_via_rpc) that the
-- trigger honours, because a blanket current_user test would ALSO let direct
-- updates from a psql-as-postgres session through and break 681's
-- reopen-freeze test. _order_chat_close_now (the single choke point for
-- every server close: order_chat_close, the open RPCs' auto-close, cron)
-- raises chat.close_via_rpc around its UPDATE, and the trigger honours it.
-- The 681 reopen freeze and flag are carried forward verbatim; direct client
-- writes are unaffected.
--
-- Pre-image pins (prosrc md5 / length, computed from the 681 / 521 file
-- text; the guard below re-checks them live and fails closed on drift):
--   chat_rooms_fixup_update  66b2ad6742ce2a5df1ac65fec78905d1 / 1747 (681)
--   _order_chat_close_now    37349364c1171628c30e74689e4dff4f / 361  (521)
-- Sequencing: #551 (683) also rewrites chat_rooms_fixup_update with the
-- 521-body pin; whichever of 683 / 706 merges first wins, and the other
-- must re-anchor its pin onto the first one's post-image (same rule as
-- ADR-168 vs #596).

DO $fixup706$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.chat_rooms_fixup_update()'::regprocedure)) <> '66b2ad6742ce2a5df1ac65fec78905d1'
     OR length((SELECT prosrc FROM pg_proc WHERE oid = 'public.chat_rooms_fixup_update()'::regprocedure)) <> 1747 THEN
    RAISE EXCEPTION '706 fixup: chat_rooms_fixup_update is not the 681 body; review by hand';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public._order_chat_close_now(uuid,text,uuid)'::regprocedure)) <> '37349364c1171628c30e74689e4dff4f'
     OR length((SELECT prosrc FROM pg_proc WHERE oid = 'public._order_chat_close_now(uuid,text,uuid)'::regprocedure)) <> 361 THEN
    RAISE EXCEPTION '706 fixup: _order_chat_close_now is not the 521 body; review by hand';
  END IF;
END
$fixup706$;

-- _order_chat_close_now (521 body + 706): raise the close flag around the
-- UPDATE so chat_rooms_fixup_update lets the server close through. The
-- flag is transaction-local and only this SECURITY DEFINER helper raises
-- it; a PostgREST client cannot set chat.* settings (same pattern as
-- 681's chat.reopen_via_rpc).
CREATE OR REPLACE FUNCTION public._order_chat_close_now(p_room_id uuid, p_reason text, p_by uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_n integer;
BEGIN
  -- 706: raise the close flag so chat_rooms_fixup_update lets this server
  -- close through (its session_user test collapses when the session user
  -- is the function owner, e.g. psql as postgres in the pgTAP harness).
  PERFORM set_config('chat.close_via_rpc', 'true', true);
  UPDATE public.chat_rooms
     SET is_active = false, status = 'closed', closed_at = COALESCE(closed_at, now()),
         closed_by = p_by, closed_reason = p_reason, updated_at = now()
   WHERE id = p_room_id AND room_type = 'order' AND (is_active OR status <> 'closed');
  GET DIAGNOSTICS v_n = ROW_COUNT;
  PERFORM set_config('chat.close_via_rpc', '', true);
  RETURN v_n > 0;
END;
$function$;

-- chat_rooms_fixup_update (681 body + 706): honour the close flag. The
-- session_user test, the auth.uid() pass-through, the 681 reopen flag and
-- the reopen freeze are unchanged.
CREATE OR REPLACE FUNCTION public.chat_rooms_fixup_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF current_user IS DISTINCT FROM session_user THEN
    RETURN NEW;
  END IF;
  -- Server-origin (cron / service role, no JWT user) is trusted, like complaints_fixup_insert.
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;
  -- 706: the sanctioned close path is _order_chat_close_now, whose UPDATE
  -- runs inside a SECURITY DEFINER function. Behind PostgREST the definer
  -- bypass above passes it through (current_user = owner != session_user),
  -- but when the RPC is called from a session whose session_user IS the owner
  -- (psql as postgres, pg_cron) the freeze below would neuter the server's
  -- own close: the close returned success while status/closed_at stayed
  -- open. The helper sets this transaction-local flag around its UPDATE
  -- (same pattern as 681's chat.reopen_via_rpc); a PostgREST client cannot
  -- set chat.* settings, so only the helper can raise it.
  IF current_setting('chat.close_via_rpc', true) = 'true' THEN
    RETURN NEW;
  END IF;
  -- 681 FIX: the sanctioned reopen path is reopen_support_chat, whose UPDATE
  -- runs inside a SECURITY DEFINER function. Behind PostgREST the definer
  -- bypass passes through (current_user = owner != session_user), but when
  -- the RPC is called from a session whose session_user IS the owner
  -- (psql as postgres, pg_cron) the freeze below would neuter the RPC's
  -- own UPDATE. The RPC sets this transaction-local flag around its UPDATE
  -- (same pattern as storage.allow_delete_query); a PostgREST client cannot
  -- set app.* settings, so only the RPC can raise it.
  IF current_setting('chat.reopen_via_rpc', true) = 'true' THEN
    RETURN NEW;
  END IF;
  -- 681: a closed room never reopens by direct update, for any caller.
  -- Reopening goes through reopen_support_chat (admin in scope, audited,
  -- participants notified). The freeze covers admins too: no shipped admin
  -- flow reopens by direct update, and an admin silent reopen is exactly
  -- the hole R4-03 found.
  IF NOT OLD.is_active AND NEW.is_active THEN
    NEW.is_active := OLD.is_active;
    NEW.status := OLD.status;
    NEW.closed_at := OLD.closed_at;
  END IF;
  IF NOT public.is_admin() THEN
    NEW.priority := OLD.priority;
    NEW.status := OLD.status;
    NEW.assigned_admin_id := OLD.assigned_admin_id;
    NEW.assigned_at := OLD.assigned_at;
    NEW.escalated_at := OLD.escalated_at;
    NEW.escalated_from_admin_id := OLD.escalated_from_admin_id;
    NEW.closed_at := OLD.closed_at;
  END IF;
  RETURN NEW;
END;
$function$;

-- Direct client writes cannot touch the price-agreement columns (521 pattern:
-- definer RPCs run as postgres, so they pass; a PostgREST UPDATE runs as
-- authenticated/anon and is reverted; admins pass through like 521's guard).
CREATE OR REPLACE FUNCTION public._orders_guard_delivery_price_cols()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR current_user NOT IN ('authenticated', 'anon') OR public.is_admin() THEN
    RETURN NEW;
  END IF;
  NEW.delivery_price_status := OLD.delivery_price_status;
  NEW.delivery_price_proposed := OLD.delivery_price_proposed;
  NEW.delivery_price_proposed_at := OLD.delivery_price_proposed_at;
  NEW.delivery_price_proposed_by := OLD.delivery_price_proposed_by;
  NEW.delivery_price_agreed := OLD.delivery_price_agreed;
  NEW.delivery_price_agreed_at := OLD.delivery_price_agreed_at;
  NEW.delivery_price_agreed_by := OLD.delivery_price_agreed_by;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._orders_guard_delivery_price_cols() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS orders_guard_delivery_price_cols ON public.orders;
CREATE TRIGGER orders_guard_delivery_price_cols BEFORE UPDATE ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public._orders_guard_delivery_price_cols();

-- Reassignment: an agreed price belongs to the merchant and THAT captain.
-- The platform price stands, but the new captain must accept it himself.
CREATE OR REPLACE FUNCTION public._delivery_price_reset_on_reassign()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.order_id IS NULL OR OLD.driver_id IS NOT DISTINCT FROM NEW.driver_id THEN RETURN NEW; END IF;
  UPDATE public.orders
     SET delivery_price_status = 'proposed',
         delivery_price_agreed = NULL,
         delivery_price_agreed_at = NULL,
         delivery_price_agreed_by = NULL,
         updated_at = now()
   WHERE id = NEW.order_id AND delivery_price_status = 'agreed';
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._delivery_price_reset_on_reassign() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS rides_reset_delivery_price_on_reassign ON public.rides;
CREATE TRIGGER rides_reset_delivery_price_on_reassign AFTER UPDATE OF driver_id ON public.rides
  FOR EACH ROW WHEN (OLD.driver_id IS DISTINCT FROM NEW.driver_id AND NEW.order_id IS NOT NULL)
  EXECUTE FUNCTION public._delivery_price_reset_on_reassign();

-- ─── D. the price agreement ───────────────────────────────────────────────
-- Propose: merchant owner only. Manual mode resolves the price server-side
-- from the platform setting (any client price is ignored); google_auto mode
-- takes the merchant app's Google road-distance price and validates it
-- against the server's own haversine estimate (road >= straight line, and
-- no more than 3x it, so a forged price cannot inflate the bill).
CREATE OR REPLACE FUNCTION public.delivery_price_propose(p_order_id uuid, p_price numeric DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_mode text;
  v_manual numeric;
  v_price numeric;
  v_km numeric;
  v_quote jsonb;
  v_est numeric;
  v_mlat numeric;
  v_mlng numeric;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_FOUND');
  END IF;
  IF NOT (public.is_merchant_owner(o.merchant_id) OR public._is_owner_uid(v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORBIDDEN');
  END IF;
  IF o.status IN ('pending', 'cancelled', 'delivered') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_STATE');
  END IF;
  IF o.delivery_price_status = 'agreed' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ALREADY_AGREED');
  END IF;
  IF o.status IN ('picked_up', 'in_transit') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PRICE_TOO_LATE');
  END IF;
  IF o.driver_id IS NULL AND NOT EXISTS (
       SELECT 1 FROM public.rides r
        WHERE r.order_id = p_order_id AND r.driver_id IS NOT NULL
          AND r.status IN ('matched', 'arrived')) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'DELIVERY_NOT_ASSIGNED');
  END IF;

  SELECT s.delivery_pricing_mode, s.manual_delivery_price_egp
    INTO v_mode, v_manual
    FROM public.platform_settings s WHERE s.id = 'default';
  IF v_mode = 'manual' THEN
    v_price := v_manual;
  ELSE
    IF p_price IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'PRICE_REQUIRED');
    END IF;
    SELECT m.latitude, m.longitude INTO v_mlat, v_mlng
      FROM public.merchants m WHERE m.id = o.merchant_id;
    IF v_mlat IS NULL OR v_mlng IS NULL
       OR o.delivery_latitude IS NULL OR o.delivery_longitude IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'PRICING_UNAVAILABLE');
    END IF;
    v_km := public.haversine_km(
      v_mlat::float8, v_mlng::float8,
      o.delivery_latitude::float8, o.delivery_longitude::float8)::numeric;
    v_quote := public.estimate_delivery_fee('food_delivery', v_km, 1.0, 'standard');
    IF NOT COALESCE((v_quote ->> 'success')::boolean, false) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'PRICING_UNAVAILABLE');
    END IF;
    v_est := (v_quote ->> 'fee')::numeric;
    IF p_price < v_est OR p_price > 3 * v_est OR p_price <= 0 OR p_price > 500 THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'PRICE_OUT_OF_RANGE');
    END IF;
    v_price := round(p_price, 2);
  END IF;

  UPDATE public.orders
     SET delivery_price_status = 'proposed',
         delivery_price_proposed = v_price,
         delivery_price_proposed_at = now(),
         delivery_price_proposed_by = v_uid,
         updated_at = now()
   WHERE id = p_order_id;
  PERFORM public.write_audit('DELIVERY_PRICE_PROPOSED', 'order', p_order_id::text,
                             jsonb_build_object('price', v_price, 'mode', v_mode));
  RETURN jsonb_build_object('ok', true, 'price', v_price, 'mode', v_mode, 'status', 'proposed');
END;
$function$;
REVOKE ALL ON FUNCTION public.delivery_price_propose(uuid, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_price_propose(uuid, numeric) TO authenticated;

-- Accept: the assigned captain only. The final delivery fee is the agreed
-- platform price plus the server surcharge the order already carries
-- (multi-store +5, 673), so the surcharge survives the agreement; the total
-- is recomputed the same way create_order computes it (subtotal + fee -
-- discount, tax 0). The linked rides' fare follows the new fee.
CREATE OR REPLACE FUNCTION public.delivery_price_accept(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_driver_id uuid;
  v_merchant_fee numeric;
  v_surcharge numeric;
  v_fee numeric;
  v_total numeric;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_FOUND');
  END IF;
  SELECT r.driver_id INTO v_driver_id
    FROM public.rides r
   WHERE r.order_id = p_order_id AND r.driver_id IS NOT NULL
     AND r.status IN ('matched', 'arrived', 'inTrip')
   ORDER BY r.created_at DESC LIMIT 1;
  IF v_driver_id IS NULL THEN
    v_driver_id := o.driver_id;
  END IF;
  IF v_driver_id IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.drivers d WHERE d.id = v_driver_id AND d.user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORBIDDEN');
  END IF;
  IF o.delivery_price_status = 'agreed' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ALREADY_AGREED');
  END IF;
  IF o.delivery_price_status <> 'proposed' OR o.delivery_price_proposed IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_PROPOSED');
  END IF;
  IF o.status IN ('cancelled', 'delivered') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_STATE');
  END IF;

  SELECT m.delivery_fee INTO v_merchant_fee FROM public.merchants m WHERE m.id = o.merchant_id;
  v_surcharge := GREATEST(COALESCE(o.delivery_fee, 0) - COALESCE(v_merchant_fee, 0), 0);
  v_fee := round(o.delivery_price_proposed + v_surcharge, 2);
  v_total := round(o.subtotal + v_fee - COALESCE(o.discount, 0), 2);
  UPDATE public.orders
     SET delivery_price_status = 'agreed',
         delivery_price_agreed = o.delivery_price_proposed,
         delivery_price_agreed_at = now(),
         delivery_price_agreed_by = v_uid,
         delivery_fee = v_fee,
         total_amount = v_total,
         updated_at = now()
   WHERE id = p_order_id;
  UPDATE public.rides SET fare = v_fee
   WHERE order_id = p_order_id AND status IN ('searching', 'matched', 'arrived');
  PERFORM public.write_audit('DELIVERY_PRICE_AGREED', 'order', p_order_id::text,
                             jsonb_build_object('price', o.delivery_price_proposed,
                                                'delivery_fee', v_fee,
                                                'total_amount', v_total));
  RETURN jsonb_build_object('ok', true, 'price', o.delivery_price_proposed,
                            'delivery_fee', v_fee, 'total_amount', v_total);
END;
$function$;
REVOKE ALL ON FUNCTION public.delivery_price_accept(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_price_accept(uuid) TO authenticated;

-- ─── B (continued). the admin setter + the guard trigger ──────────────────
CREATE OR REPLACE FUNCTION public.admin_set_delivery_pricing(p_mode text, p_price numeric DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_price numeric(10,2);
BEGIN
  -- SETTINGS_EDIT is not in the default admin matrix, so it reaches an admin
  -- only as a deliberate grant (or the owner, who holds every permission).
  IF NOT public.has_permission('SETTINGS_EDIT') THEN
    RAISE EXCEPTION 'insufficient_privilege: SETTINGS_EDIT required';
  END IF;
  -- Platform-wide value, not a regional one: owner or a country-level admin.
  IF NOT public._admin_write_scope(public._ops_scope_region(NULL)) THEN
    RAISE EXCEPTION 'insufficient_privilege: the delivery price is platform-wide (owner or country scope)';
  END IF;
  IF p_mode IS NULL OR p_mode NOT IN ('manual', 'google_auto') THEN
    RAISE EXCEPTION 'invalid_mode: must be manual or google_auto';
  END IF;
  IF p_mode = 'manual' THEN
    IF p_price IS NULL OR p_price < 0 OR p_price > 500 THEN
      RAISE EXCEPTION 'invalid_price: must be between 0 and 500 EGP';
    END IF;
    v_price := round(p_price, 2);
    UPDATE public.platform_settings
       SET delivery_pricing_mode = 'manual',
           manual_delivery_price_egp = v_price,
           updated_at = now()
     WHERE id = 'default';
  ELSE
    -- google_auto keeps the stored manual price as the fallback for orders
    -- proposed while the mode was manual; only the mode flips.
    UPDATE public.platform_settings
       SET delivery_pricing_mode = 'google_auto',
           updated_at = now()
     WHERE id = 'default';
    SELECT manual_delivery_price_egp INTO v_price
      FROM public.platform_settings WHERE id = 'default';
  END IF;

  PERFORM public.write_audit(
    'PLATFORM_DELIVERY_PRICING_CHANGED', 'platform_settings', 'default',
    jsonb_build_object('delivery_pricing_mode', p_mode,
                       'manual_delivery_price_egp', v_price,
                       'actor', auth.uid()::text));

  RETURN jsonb_build_object('delivery_pricing_mode', p_mode,
                            'manual_delivery_price_egp', v_price);
END
$fn$;
REVOKE ALL ON FUNCTION public.admin_set_delivery_pricing(text, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_delivery_pricing(text, numeric) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.guard_delivery_pricing()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  -- Server-side writes (auth.uid() IS NULL: migrations, jobs, service role)
  -- pass; a client write of these columns needs SETTINGS_EDIT at platform
  -- scope - the same pair as admin_set_delivery_pricing (672 pattern).
  IF auth.uid() IS NOT NULL
     AND (NEW.delivery_pricing_mode IS DISTINCT FROM OLD.delivery_pricing_mode
          OR NEW.manual_delivery_price_egp IS DISTINCT FROM OLD.manual_delivery_price_egp)
     AND NOT (public.has_permission('SETTINGS_EDIT')
              AND public._admin_write_scope(public._ops_scope_region(NULL))) THEN
    RAISE EXCEPTION 'insufficient_privilege: SETTINGS_EDIT at platform scope is required to change the delivery price';
  END IF;
  RETURN NEW;
END
$fn$;
REVOKE ALL ON FUNCTION public.guard_delivery_pricing() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_guard_delivery_pricing ON public.platform_settings;
CREATE TRIGGER trg_guard_delivery_pricing
  BEFORE UPDATE ON public.platform_settings
  FOR EACH ROW EXECUTE FUNCTION public.guard_delivery_pricing();

-- ─── final postchecks ─────────────────────────────────────────────────────
DO $post706$
BEGIN
  IF to_regprocedure('public.merchant_driver_chat_open(uuid)') IS NULL THEN
    RAISE EXCEPTION '706: merchant_driver_chat_open is missing';
  END IF;
  IF to_regprocedure('public.delivery_price_propose(uuid,numeric)') IS NULL
     OR to_regprocedure('public.delivery_price_accept(uuid)') IS NULL
     OR to_regprocedure('public.admin_set_delivery_pricing(text,numeric)') IS NULL THEN
    RAISE EXCEPTION '706: a price RPC is missing';
  END IF;
  IF has_function_privilege('anon', 'public.merchant_driver_chat_open(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.delivery_price_propose(uuid,numeric)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.delivery_price_accept(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_set_delivery_pricing(text,numeric)', 'EXECUTE') THEN
    RAISE EXCEPTION '706: a 706 RPC is executable by anon';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.merchant_driver_chat_open(uuid)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.delivery_price_propose(uuid,numeric)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.delivery_price_accept(uuid)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.admin_set_delivery_pricing(text,numeric)', 'EXECUTE') THEN
    RAISE EXCEPTION '706: authenticated lost EXECUTE on a 706 RPC';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.chat_rooms'::regclass
                    AND conname = 'chat_rooms_order_chat_kind_check') THEN
    RAISE EXCEPTION '706: the chat kind check is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.orders'::regclass
                    AND tgname = 'orders_guard_delivery_price_cols') THEN
    RAISE EXCEPTION '706: the orders price guard trigger is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.rides'::regclass
                    AND tgname = 'rides_reset_delivery_price_on_reassign') THEN
    RAISE EXCEPTION '706: the reassignment reset trigger is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.platform_settings'::regclass
                    AND tgname = 'trg_guard_delivery_pricing') THEN
    RAISE EXCEPTION '706: the delivery pricing guard trigger is missing';
  END IF;
  IF position('merchant_driver' in pg_get_functiondef('public.order_chat_close(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '706: order_chat_close lost the merchant_driver branch';
  END IF;
  IF position('chat.close_via_rpc' in pg_get_functiondef('public.chat_rooms_fixup_update()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '706: fixup_update lost the close flag';
  END IF;
  IF position('chat.close_via_rpc' in pg_get_functiondef('public._order_chat_close_now(uuid,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '706: close_now lost the close flag';
  END IF;
  IF position('chat.reopen_via_rpc' in pg_get_functiondef('public.chat_rooms_fixup_update()'::regprocedure)) = 0
     OR position('NOT OLD.is_active AND NEW.is_active' in pg_get_functiondef('public.chat_rooms_fixup_update()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '706: fixup_update lost the 681 reopen freeze';
  END IF;
END
$post706$;
