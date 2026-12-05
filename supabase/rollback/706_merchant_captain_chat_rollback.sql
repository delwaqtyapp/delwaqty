-- Rollback for 706: merchant <-> captain chat + delivery-price agreement.
--
-- Restores the six patched function bodies to their pinned live pre-images
-- (dispatch = baseline, accept = 217, start_trip = 614, rated/close/sync =
-- 521), drops the 706 RPCs, triggers and columns, and restores the chat kind
-- CHECK to ('merchant', 'delivery'). Also restores the two section-H bodies
-- (chat_rooms_fixup_update to the 681 body, _order_chat_close_now to the 521
-- body), so the close flag leaves with the feature.
--
-- Both directions are pinned: a body being reversed must be the 706 body,
-- and the restored body must hash back to the live pre-image. The
-- order_chat_close restore embeds the full 521 body (md5
-- 5a3b171920a5a53d6490d3236c576f8f, length 1651); the anchor reversals pin the
-- 706 markers instead of whole bodies. Run as the migration owner (postgres).
-- No top-level BEGIN/COMMIT.

DO $rollback706$
DECLARE
  v_def text;
  v_new text;
  v_hits int;
  v_src text;
  c_close_706_md5 constant text := '99bb05cb5a4fd1abbfacc5ed5cb46935';
  c_close_pre_md5 constant text := '5a3b171920a5a53d6490d3236c576f8f';
  c_fixup_706_md5 constant text := '240ded0dfb0ad562e0aae2c1e19757be';
  c_fixup_pre_md5 constant text := '66b2ad6742ce2a5df1ac65fec78905d1';
  c_closenow_706_md5 constant text := '260642c5081bfdfdb0665e40cde704c3';
  c_closenow_pre_md5 constant text := '37349364c1171628c30e74689e4dff4f';
  v_old_fixup text := $fn$CREATE OR REPLACE FUNCTION public.chat_rooms_fixup_update()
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
$function$;$fn$;
  v_old_closenow text := $fn$CREATE OR REPLACE FUNCTION public._order_chat_close_now(p_room_id uuid, p_reason text, p_by uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_n integer;
BEGIN
  UPDATE public.chat_rooms
     SET is_active = false, status = 'closed', closed_at = COALESCE(closed_at, now()),
         closed_by = p_by, closed_reason = p_reason, updated_at = now()
   WHERE id = p_room_id AND room_type = 'order' AND (is_active OR status <> 'closed');
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n > 0;
END;
$function$;$fn$;
  v_old_close text := $fn$CREATE OR REPLACE FUNCTION public.order_chat_close(p_room_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $body$
DECLARE
  v_uid uuid := auth.uid();
  rm public.chat_rooms%ROWTYPE;
  v_customer uuid;
  v_who text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO rm FROM public.chat_rooms WHERE id = p_room_id AND room_type = 'order';
  IF NOT FOUND THEN RAISE EXCEPTION 'Room not found'; END IF;
  SELECT o.user_id INTO v_customer FROM public.orders o WHERE o.id = rm.order_id;
  IF v_uid = v_customer
     OR NOT (COALESCE(v_uid = ANY (rm.participant_ids), false))
     OR v_uid IS DISTINCT FROM public._order_chat_counterpart(p_room_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  v_who := CASE WHEN rm.order_chat_kind = 'delivery' THEN 'driver' ELSE 'merchant' END;
  IF NOT public._order_chat_close_now(p_room_id, v_who, v_uid) THEN
    RAISE EXCEPTION 'ALREADY_CLOSED';
  END IF;
  PERFORM public.write_audit('ORDER_CHAT_CLOSED', 'chat_rooms', p_room_id::text,
                             jsonb_build_object('kind', rm.order_chat_kind, 'closed_by_role', v_who));
  IF v_customer IS NOT NULL THEN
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
$body$;$fn$;
  -- 706 markers (new) -> pre-706 text (old), per patched function.
  v_new_busy text := E'      -- 706: a captain may carry more than one order from the SAME merchant:\n      -- an active ride only excludes the driver when it belongs to another\n      -- merchant (or to no merchant at all, e.g. a courier ride).\n      AND NOT EXISTS (SELECT 1 FROM public.rides busy WHERE busy.driver_id=d.id AND busy.status IN (''matched'',''arrived'',''inTrip'') AND (v_ride.merchant_id IS NULL OR busy.merchant_id IS DISTINCT FROM v_ride.merchant_id))\n      -- 706: same-merchant rides are capped at three active at once.\n      AND (v_ride.merchant_id IS NULL OR (SELECT count(*) FROM public.rides same WHERE same.driver_id=d.id AND same.status IN (''matched'',''arrived'',''inTrip'') AND same.merchant_id = v_ride.merchant_id) < 3)';
  v_old_busy text := E'      AND NOT EXISTS (SELECT 1 FROM public.rides busy WHERE busy.driver_id=d.id AND busy.status IN (''matched'',''arrived'',''inTrip''))';
  v_new_decl text := E'  v_otp TEXT;\n  v_ride_merchant uuid;\n  drv drivers%ROWTYPE;';
  v_old_decl text := E'  v_otp TEXT;\n  drv drivers%ROWTYPE;';
  v_new_busy2 text := E'  -- 706: same-merchant multi-order (see _dispatch_delivery_internal): the\n  -- captain''s merchant for this ride decides; a courier ride (NULL merchant)\n  -- still blocks on any other active ride.\n  SELECT merchant_id INTO v_ride_merchant FROM public.rides WHERE id = p_ride_id;\n  IF EXISTS (SELECT 1 FROM rides WHERE driver_id = p_driver_id\n             AND status IN (''matched'',''arrived'',''inTrip'')\n             AND (v_ride_merchant IS NULL OR merchant_id IS DISTINCT FROM v_ride_merchant)) THEN\n    RETURN jsonb_build_object(''success'', false, ''reason'', ''driver_busy'');\n  END IF;\n  IF v_ride_merchant IS NOT NULL AND (SELECT count(*) FROM rides WHERE driver_id = p_driver_id\n             AND status IN (''matched'',''arrived'',''inTrip'') AND merchant_id = v_ride_merchant) >= 3 THEN\n    RETURN jsonb_build_object(''success'', false, ''reason'', ''driver_busy'');\n  END IF;';
  v_old_busy2 text := E'  IF EXISTS (SELECT 1 FROM rides WHERE driver_id = p_driver_id\n             AND status IN (''matched'',''arrived'',''inTrip'')) THEN\n    RETURN jsonb_build_object(''success'', false, ''reason'', ''driver_busy'');\n  END IF;';
  v_new_arrived text := E'  IF r.status <> ''arrived'' THEN\n    RETURN jsonb_build_object(''success'', false, ''reason'', ''invalid_transition'');\n  END IF;\n  -- 706: the captain cannot pick up while a price proposal is outstanding:\n  -- once the merchant has proposed, pickup waits for the captain to accept.\n  -- Orders with no proposal yet (pending) pick up exactly as before 706.\n  IF r.order_id IS NOT NULL AND EXISTS (\n       SELECT 1 FROM public.orders o\n        WHERE o.id = r.order_id AND o.delivery_price_status = ''proposed'') THEN\n    RETURN jsonb_build_object(''success'', false, ''reason'', ''PRICE_NOT_AGREED'');\n  END IF;';
  v_old_arrived text := E'  IF r.status <> ''arrived'' THEN\n    RETURN jsonb_build_object(''success'', false, ''reason'', ''invalid_transition'');\n  END IF;';
  v_new_rated text := E'  (CASE WHEN p_kind IN (''delivery'', ''merchant_driver'') THEN';
  v_old_rated text := E'  (CASE WHEN p_kind = ''delivery'' THEN';
  v_new_sync text := E'   WHERE c.room_type = ''order'' AND c.order_id = NEW.order_id AND c.order_chat_kind IN (''delivery'', ''merchant_driver'');';
  v_old_sync text := E'   WHERE c.room_type = ''order'' AND c.order_id = NEW.order_id AND c.order_chat_kind = ''delivery'';';
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid = 'public.orders'::regclass
                    AND attname = 'delivery_price_status'
                    AND NOT attisdropped) THEN
    RAISE NOTICE '706 rollback: already rolled back';
    RETURN;
  END IF;

  -- dispatch: reverse the multi-order relaxation
  v_def := pg_get_functiondef('public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure);
  v_hits := (length(v_def) - length(replace(v_def, v_new_busy, ''))) / length(v_new_busy);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '706 rollback: dispatch 706 marker appears % times (expected 1)', v_hits;
  END IF;
  v_new := replace(v_def, v_new_busy, v_old_busy);
  EXECUTE v_new;

  -- accept: reverse the multi-order relaxation
  v_def := pg_get_functiondef('public.accept_ride_request(uuid,uuid)'::regprocedure);
  v_hits := (length(v_def) - length(replace(v_def, v_new_decl, ''))) / length(v_new_decl);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '706 rollback: accept DECLARE 706 marker appears % times (expected 1)', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_new_busy2, ''))) / length(v_new_busy2);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '706 rollback: accept busy 706 marker appears % times (expected 1)', v_hits;
  END IF;
  v_new := replace(replace(v_def, v_new_decl, v_old_decl), v_new_busy2, v_old_busy2);
  EXECUTE v_new;

  -- start_trip: reverse the pickup guard
  v_def := pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure);
  v_hits := (length(v_def) - length(replace(v_def, v_new_arrived, ''))) / length(v_new_arrived);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '706 rollback: start_trip 706 marker appears % times (expected 1)', v_hits;
  END IF;
  v_new := replace(v_def, v_new_arrived, v_old_arrived);
  EXECUTE v_new;

  -- rated + sync: reverse the merchant_driver branches
  v_def := pg_get_functiondef('public._order_chat_rated(uuid,text)'::regprocedure);
  v_hits := (length(v_def) - length(replace(v_def, v_new_rated, ''))) / length(v_new_rated);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '706 rollback: rated 706 marker appears % times (expected 1)', v_hits;
  END IF;
  EXECUTE replace(v_def, v_new_rated, v_old_rated);

  v_def := pg_get_functiondef('public._order_chat_sync_driver()'::regprocedure);
  v_hits := (length(v_def) - length(replace(v_def, v_new_sync, ''))) / length(v_new_sync);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '706 rollback: sync 706 marker appears % times (expected 1)', v_hits;
  END IF;
  EXECUTE replace(v_def, v_new_sync, v_old_sync);

  -- order_chat_close: restore the pinned 521 body
  IF to_regprocedure('public.order_chat_close(uuid)') IS NULL THEN
    RAISE NOTICE '706 rollback: order_chat_close is missing; nothing to do';
    RETURN;
  END IF;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public.order_chat_close(uuid)'::regprocedure);
  IF md5(v_src) = c_close_pre_md5 THEN
    RAISE NOTICE '706 rollback: order_chat_close already restored';
  ELSE
    IF md5(v_src) <> c_close_706_md5 THEN
      RAISE EXCEPTION '706 rollback: order_chat_close body (md5 %) is not the 706 body (%); review by hand',
        md5(v_src), c_close_706_md5;
    END IF;
    EXECUTE v_old_close;
    v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public.order_chat_close(uuid)'::regprocedure);
    IF md5(v_src) <> c_close_pre_md5 OR length(v_src) <> 1651 THEN
      RAISE EXCEPTION '706 rollback: the restored order_chat_close (md5 %, length %) is not the pinned pre-image (% / 1651)',
        md5(v_src), length(v_src), c_close_pre_md5;
    END IF;
  END IF;

  -- section H: restore chat_rooms_fixup_update to the 681 body
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public.chat_rooms_fixup_update()'::regprocedure);
  IF md5(v_src) = c_fixup_pre_md5 THEN
    RAISE NOTICE '706 rollback: chat_rooms_fixup_update already restored';
  ELSE
    IF md5(v_src) <> c_fixup_706_md5 THEN
      RAISE EXCEPTION '706 rollback: chat_rooms_fixup_update body (md5 %) is not the 706 body (%); review by hand',
        md5(v_src), c_fixup_706_md5;
    END IF;
    EXECUTE v_old_fixup;
    v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public.chat_rooms_fixup_update()'::regprocedure);
    IF md5(v_src) <> c_fixup_pre_md5 OR length(v_src) <> 1747 THEN
      RAISE EXCEPTION '706 rollback: the restored chat_rooms_fixup_update (md5 %, length %) is not the pinned pre-image (% / 1747)',
        md5(v_src), length(v_src), c_fixup_pre_md5;
    END IF;
  END IF;

  -- section H: restore _order_chat_close_now to the 521 body
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public._order_chat_close_now(uuid,text,uuid)'::regprocedure);
  IF md5(v_src) = c_closenow_pre_md5 THEN
    RAISE NOTICE '706 rollback: _order_chat_close_now already restored';
  ELSE
    IF md5(v_src) <> c_closenow_706_md5 THEN
      RAISE EXCEPTION '706 rollback: _order_chat_close_now body (md5 %) is not the 706 body (%); review by hand',
        md5(v_src), c_closenow_706_md5;
    END IF;
    EXECUTE v_old_closenow;
    v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public._order_chat_close_now(uuid,text,uuid)'::regprocedure);
    IF md5(v_src) <> c_closenow_pre_md5 OR length(v_src) <> 361 THEN
      RAISE EXCEPTION '706 rollback: the restored _order_chat_close_now (md5 %, length %) is not the pinned pre-image (% / 361)',
        md5(v_src), length(v_src), c_closenow_pre_md5;
    END IF;
  END IF;

  -- drop the 706 objects
  DROP TRIGGER IF EXISTS trg_guard_delivery_pricing ON public.platform_settings;
  DROP FUNCTION IF EXISTS public.guard_delivery_pricing();
  DROP FUNCTION IF EXISTS public.admin_set_delivery_pricing(text, numeric);
  DROP FUNCTION IF EXISTS public.delivery_price_accept(uuid);
  DROP FUNCTION IF EXISTS public.delivery_price_propose(uuid, numeric);
  DROP FUNCTION IF EXISTS public.merchant_driver_chat_open(uuid);
  DROP TRIGGER IF EXISTS rides_reset_delivery_price_on_reassign ON public.rides;
  DROP FUNCTION IF EXISTS public._delivery_price_reset_on_reassign();
  DROP TRIGGER IF EXISTS orders_guard_delivery_price_cols ON public.orders;
  DROP FUNCTION IF EXISTS public._orders_guard_delivery_price_cols();

  -- drop the columns and restore the kind CHECK
  ALTER TABLE public.orders
    DROP COLUMN IF EXISTS delivery_price_status,
    DROP COLUMN IF EXISTS delivery_price_proposed,
    DROP COLUMN IF EXISTS delivery_price_proposed_at,
    DROP COLUMN IF EXISTS delivery_price_proposed_by,
    DROP COLUMN IF EXISTS delivery_price_agreed,
    DROP COLUMN IF EXISTS delivery_price_agreed_at,
    DROP COLUMN IF EXISTS delivery_price_agreed_by;
  ALTER TABLE public.orders DROP CONSTRAINT IF EXISTS orders_delivery_price_status_check;
  ALTER TABLE public.platform_settings
    DROP COLUMN IF EXISTS delivery_pricing_mode,
    DROP COLUMN IF EXISTS manual_delivery_price_egp;
  ALTER TABLE public.platform_settings DROP CONSTRAINT IF EXISTS platform_settings_delivery_pricing_mode_check;
  ALTER TABLE public.platform_settings DROP CONSTRAINT IF EXISTS platform_settings_manual_delivery_price_check;
  ALTER TABLE public.chat_rooms DROP CONSTRAINT IF EXISTS chat_rooms_order_chat_kind_check;
  ALTER TABLE public.chat_rooms ADD CONSTRAINT chat_rooms_order_chat_kind_check
    CHECK (order_chat_kind IS NULL OR order_chat_kind IN ('merchant', 'delivery'));

  -- postchecks
  IF EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'public.orders'::regclass AND attname = 'delivery_price_status' AND NOT attisdropped) THEN
    RAISE EXCEPTION '706 rollback: orders.delivery_price_status still exists';
  END IF;
  IF position('706: a captain may carry' in pg_get_functiondef('public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '706 rollback: dispatch still carries the multi-order change';
  END IF;
  IF position('PRICE_NOT_AGREED' in pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '706 rollback: start_trip still carries the price guard';
  END IF;
  IF position('merchant_driver' in pg_get_functiondef('public._order_chat_rated(uuid,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '706 rollback: rated still knows merchant_driver';
  END IF;
  IF position('chat.close_via_rpc' in pg_get_functiondef('public.chat_rooms_fixup_update()'::regprocedure)) > 0
     OR position('chat.close_via_rpc' in pg_get_functiondef('public._order_chat_close_now(uuid,text,uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '706 rollback: the close flag survived';
  END IF;
  IF position('681:' in pg_get_functiondef('public.chat_rooms_fixup_update()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '706 rollback: fixup_update is not the 681 body';
  END IF;
END
$rollback706$;
