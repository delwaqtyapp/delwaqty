-- 521: order chats. Two kinds per order (merchant, delivery), close rules (delivered AND rated, else 1 day after open),
-- merchant/driver manual close (customer never closes), per-chat rating, per-chat complaint link,
-- phone visible only while the order chat is open. No BEGIN/COMMIT.

-- ---------------------------------------------------------------- columns
ALTER TABLE public.chat_rooms ADD COLUMN IF NOT EXISTS order_chat_kind text;
ALTER TABLE public.chat_rooms ADD COLUMN IF NOT EXISTS closed_by uuid;
ALTER TABLE public.chat_rooms ADD COLUMN IF NOT EXISTS closed_reason text;
ALTER TABLE public.chat_rooms DROP CONSTRAINT IF EXISTS chat_rooms_order_chat_kind_check;
ALTER TABLE public.chat_rooms ADD CONSTRAINT chat_rooms_order_chat_kind_check
  CHECK (order_chat_kind IS NULL OR order_chat_kind IN ('merchant', 'delivery'));
ALTER TABLE public.chat_rooms DROP CONSTRAINT IF EXISTS chat_rooms_closed_reason_check;
ALTER TABLE public.chat_rooms ADD CONSTRAINT chat_rooms_closed_reason_check
  CHECK (closed_reason IS NULL OR closed_reason IN
         ('merchant', 'driver', 'admin', 'delivered_and_rated', 'auto_no_rating', 'order_cancelled'));
UPDATE public.chat_rooms SET order_chat_kind = 'merchant'
 WHERE room_type = 'order' AND order_chat_kind IS NULL;
ALTER TABLE public.chat_rooms DROP CONSTRAINT IF EXISTS chat_rooms_order_no_null_participant;
ALTER TABLE public.chat_rooms ADD CONSTRAINT chat_rooms_order_no_null_participant
  CHECK (room_type <> 'order' OR array_position(participant_ids, NULL) IS NULL);
ALTER TABLE public.chat_rooms DROP CONSTRAINT IF EXISTS chat_rooms_order_kind_required;
ALTER TABLE public.chat_rooms ADD CONSTRAINT chat_rooms_order_kind_required
  CHECK (room_type <> 'order' OR order_chat_kind IS NOT NULL);
DROP INDEX IF EXISTS public.chat_rooms_one_order_room;
CREATE UNIQUE INDEX IF NOT EXISTS chat_rooms_one_order_room_per_kind
  ON public.chat_rooms (order_id, order_chat_kind) WHERE room_type = 'order';

-- ------------------------------------------------------- internal helpers
CREATE OR REPLACE FUNCTION public._order_chat_rated(p_order_id uuid, p_kind text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RETURN
  -- Rated = the existing order review / delivery rating, or this chat's own rating (order_chat_rate).
  (CASE WHEN p_kind = 'delivery' THEN
           EXISTS (SELECT 1 FROM public.rides r JOIN public.orders o ON o.id = r.order_id
                    WHERE r.order_id = p_order_id AND r.rider_id = o.user_id AND r.rating IS NOT NULL)
         ELSE
           EXISTS (SELECT 1 FROM public.reviews rv JOIN public.orders o ON o.id = rv.order_id
                    WHERE rv.order_id = p_order_id AND rv.user_id = o.user_id AND rv.rating IS NOT NULL)
         END)
         OR EXISTS (SELECT 1 FROM public.chat_ratings cr
                      JOIN public.chat_rooms cm ON cm.id = cr.room_id AND cm.room_type = 'order'
                      JOIN public.orders o ON o.id = cm.order_id
                     WHERE cm.order_id = p_order_id
                       AND COALESCE(cm.order_chat_kind, 'merchant') = p_kind
                       AND cr.rater_id = o.user_id);
END;
$function$;

-- NULL = the room is not due to close. Otherwise the reason it is (or was) closed.
CREATE OR REPLACE FUNCTION public._order_chat_close_reason(p_room_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  rm public.chat_rooms%ROWTYPE;
  v_status text;
BEGIN
  SELECT * INTO rm FROM public.chat_rooms WHERE id = p_room_id;
  IF NOT FOUND OR rm.room_type <> 'order' THEN RETURN NULL; END IF;
  IF NOT rm.is_active OR rm.status = 'closed' THEN
    RETURN COALESCE(rm.closed_reason, 'admin');
  END IF;
  SELECT o.status INTO v_status FROM public.orders o WHERE o.id = rm.order_id;
  IF v_status = 'cancelled' THEN RETURN 'order_cancelled'; END IF;
  IF v_status = 'delivered' AND public._order_chat_rated(rm.order_id, COALESCE(rm.order_chat_kind, 'merchant')) THEN
    RETURN 'delivered_and_rated';
  END IF;
  IF rm.created_at < now() - interval '1 day' THEN RETURN 'auto_no_rating'; END IF;
  RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION public._order_chat_close_now(p_room_id uuid, p_reason text, p_by uuid)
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
$function$;

-- The user on the other side of an order chat from the customer.
CREATE OR REPLACE FUNCTION public._order_chat_counterpart(p_room_id uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT CASE WHEN rm.order_chat_kind = 'delivery' THEN
           (SELECT d.user_id FROM public.rides r JOIN public.drivers d ON d.id = r.driver_id
             WHERE r.order_id = rm.order_id AND d.user_id = ANY (rm.participant_ids)
             ORDER BY r.created_at DESC LIMIT 1)
         ELSE
           (SELECT m.owner_user_id FROM public.orders o JOIN public.merchants m ON m.id = o.merchant_id
             WHERE o.id = rm.order_id)
         END
    FROM public.chat_rooms rm WHERE rm.id = p_room_id AND rm.room_type = 'order';
$function$;

-- Called by pg_cron only.
CREATE OR REPLACE FUNCTION public.order_chats_close_due()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r record;
  v_reason text;
  v_closed integer := 0;
BEGIN
  IF auth.uid() IS NOT NULL THEN
    RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  FOR r IN SELECT id FROM public.chat_rooms
            WHERE room_type = 'order' AND is_active AND status <> 'closed'
            ORDER BY created_at LIMIT 1000
  LOOP
    v_reason := public._order_chat_close_reason(r.id);
    IF v_reason IS NOT NULL AND public._order_chat_close_now(r.id, v_reason, NULL) THEN
      v_closed := v_closed + 1;
    END IF;
  END LOOP;
  RETURN v_closed;
END;
$function$;

-- Direct client updates cannot touch the close evidence or the kind (server calls, cron and admins can).
CREATE OR REPLACE FUNCTION public._chat_rooms_guard_order_cols()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR current_user NOT IN ('authenticated', 'anon') OR public.is_admin() THEN
    RETURN NEW;
  END IF;
  NEW.order_chat_kind := OLD.order_chat_kind;
  NEW.closed_by := OLD.closed_by;
  NEW.closed_reason := OLD.closed_reason;
  -- Order rooms: a client cannot close, reopen or re-staff the room by a direct UPDATE.
  IF OLD.room_type = 'order' THEN
    NEW.status := OLD.status;
    NEW.closed_at := OLD.closed_at;
    NEW.is_active := OLD.is_active;
    NEW.participant_ids := OLD.participant_ids;
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS chat_rooms_guard_order_cols ON public.chat_rooms;
CREATE TRIGGER chat_rooms_guard_order_cols BEFORE UPDATE ON public.chat_rooms
  FOR EACH ROW EXECUTE FUNCTION public._chat_rooms_guard_order_cols();

-- ------------------------------------------------ replaced trigger / RPC bodies
CREATE OR REPLACE FUNCTION public.chat_ensure_room_active()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_active boolean;
  v_type text;
BEGIN
  SELECT is_active, room_type INTO v_active, v_type
    FROM public.chat_rooms
   WHERE id = NEW.room_id;
  IF v_active IS FALSE THEN
    RAISE EXCEPTION 'chat room is closed';
  END IF;
  IF v_type = 'order' AND public._order_chat_close_reason(NEW.room_id) IS NOT NULL THEN
    RAISE EXCEPTION 'chat room is closed';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.order_chat_open(p_order_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_owner uuid;
  v_room uuid;
  v_parts uuid[];
  v_reason text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF o.user_id IS NULL THEN RAISE EXCEPTION 'ORDER_CUSTOMER_MISSING'; END IF;
  SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = o.merchant_id;
  IF v_owner IS NULL THEN RAISE EXCEPTION 'MERCHANT_OWNER_MISSING'; END IF;
  IF NOT (v_uid = o.user_id OR v_uid = v_owner) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;

  SELECT id, participant_ids INTO v_room, v_parts
    FROM public.chat_rooms
   WHERE room_type = 'order' AND order_id = p_order_id AND order_chat_kind = 'merchant';
  IF FOUND THEN
    IF NOT (COALESCE(v_uid = ANY (v_parts), false)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
    v_reason := public._order_chat_close_reason(v_room);
    IF v_reason IS NOT NULL THEN
      PERFORM public._order_chat_close_now(v_room, v_reason, NULL);
      RETURN NULL;  -- closed
    END IF;
    RETURN v_room;
  END IF;

  IF o.status = 'pending' THEN RAISE EXCEPTION 'ORDER_NOT_ACTIVE'; END IF;
  IF o.status = 'cancelled'
     OR (o.status = 'delivered' AND public._order_chat_rated(p_order_id, 'merchant')) THEN
    RAISE EXCEPTION 'ORDER_CHAT_CLOSED';
  END IF;

  BEGIN
    INSERT INTO public.chat_rooms (room_type, order_chat_kind, participant_ids, order_id, is_active, priority, status, region_id, reference_number)
    VALUES ('order', 'merchant', ARRAY[o.user_id, v_owner], p_order_id, true, 'low', 'open',
            public._merchant_region_id(o.merchant_id), 'ORD-' || nextval('public.chat_reference_seq')::text)
    RETURNING id INTO v_room;
  EXCEPTION WHEN unique_violation THEN
    SELECT id INTO v_room FROM public.chat_rooms
     WHERE room_type = 'order' AND order_id = p_order_id AND order_chat_kind = 'merchant';
  END;
  RETURN v_room;
END;
$function$;

-- Customer <-> assigned delivery driver. Opened by the customer or that driver.
CREATE OR REPLACE FUNCTION public.order_chat_open_delivery(p_order_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_driver_user uuid;
  v_room uuid;
  v_parts uuid[];
  v_reason text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF o.user_id IS NULL THEN RAISE EXCEPTION 'ORDER_CUSTOMER_MISSING'; END IF;
  SELECT d.user_id INTO v_driver_user
    FROM public.rides r JOIN public.drivers d ON d.id = r.driver_id
   WHERE r.order_id = p_order_id AND r.rider_id = o.user_id AND r.driver_id IS NOT NULL
     AND r.status IN ('matched', 'arrived', 'inTrip', 'completed')
   ORDER BY r.created_at DESC LIMIT 1;
  IF v_driver_user IS NULL THEN RAISE EXCEPTION 'DELIVERY_NOT_ASSIGNED'; END IF;
  IF NOT (v_uid = o.user_id OR v_uid = v_driver_user) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;

  SELECT id, participant_ids INTO v_room, v_parts
    FROM public.chat_rooms
   WHERE room_type = 'order' AND order_id = p_order_id AND order_chat_kind = 'delivery';
  IF FOUND THEN
    -- Driver reassignment: any earlier driver of this order leaves the room, the current one joins.
    IF NOT (COALESCE(v_driver_user = ANY (v_parts), false))
       OR EXISTS (SELECT 1 FROM unnest(v_parts) x JOIN public.drivers d2 ON d2.user_id = x
                   WHERE x <> v_driver_user AND x <> o.user_id) THEN
      v_parts := ARRAY(
        SELECT DISTINCT x FROM unnest(v_parts || v_driver_user) AS x
         WHERE x IS NOT NULL
           AND (x = v_driver_user OR x = o.user_id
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
     OR (o.status = 'delivered' AND public._order_chat_rated(p_order_id, 'delivery')) THEN
    RAISE EXCEPTION 'ORDER_CHAT_CLOSED';
  END IF;

  BEGIN
    INSERT INTO public.chat_rooms (room_type, order_chat_kind, participant_ids, order_id, is_active, priority, status, region_id, reference_number)
    VALUES ('order', 'delivery', ARRAY[o.user_id, v_driver_user], p_order_id, true, 'low', 'open',
            public._merchant_region_id(o.merchant_id), 'DLV-' || nextval('public.chat_reference_seq')::text)
    RETURNING id INTO v_room;
  EXCEPTION WHEN unique_violation THEN
    SELECT id INTO v_room FROM public.chat_rooms
     WHERE room_type = 'order' AND order_id = p_order_id AND order_chat_kind = 'delivery';
  END;
  RETURN v_room;
END;
$function$;

CREATE OR REPLACE FUNCTION public.order_chat_join_admin(p_order_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_room uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF NOT (public.admin_has_permission('ORDER_MANAGE')
          AND public._admin_write_scope(public._merchant_region_id(o.merchant_id))) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF NOT (EXISTS (SELECT 1 FROM public.complaints c
                   WHERE c.order_id = p_order_id AND c.status IN ('pending', 'investigating', 'escalated', 'open'))
          OR EXISTS (SELECT 1 FROM public.refund_requests f
                      WHERE f.order_id = p_order_id AND f.status = 'pending')) THEN
    RAISE EXCEPTION 'NO_OPEN_DISPUTE';
  END IF;
  SELECT id INTO v_room FROM public.chat_rooms
   WHERE room_type = 'order' AND order_id = p_order_id AND order_chat_kind = 'merchant';
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_CHAT_NOT_FOUND'; END IF;
  IF public._order_chat_close_reason(v_room) IS NOT NULL THEN RAISE EXCEPTION 'ORDER_CHAT_CLOSED'; END IF;
  -- The admin joins every still-open chat of the order (merchant and delivery).
  UPDATE public.chat_rooms
     SET participant_ids = array_append(participant_ids, v_uid), updated_at = now()
   WHERE room_type = 'order' AND order_id = p_order_id AND is_active
     AND NOT (COALESCE(v_uid = ANY (participant_ids), false));
  PERFORM public.write_audit('ORDER_CHAT_ADMIN_JOIN', 'order_chat', p_order_id::text,
                             jsonb_build_object('room_id', v_room));
  RETURN v_room;
END;
$function$;

-- Merchant closes merchant chats, the delivery driver closes delivery chats. Never the customer.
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
$function$;

-- ---------------------------------------------------------- per-chat rating
CREATE TABLE IF NOT EXISTS public.chat_ratings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  room_id uuid NOT NULL REFERENCES public.chat_rooms(id) ON DELETE CASCADE,
  rater_id uuid NOT NULL REFERENCES public.users(id),
  ratee_id uuid REFERENCES public.users(id),
  stars integer NOT NULL CHECK (stars BETWEEN 1 AND 5),
  comment text CHECK (comment IS NULL OR char_length(comment) <= 1000),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (room_id, rater_id)
);
ALTER TABLE public.chat_ratings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.chat_ratings FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.chat_ratings TO authenticated;
DROP POLICY IF EXISTS chat_ratings_select_own ON public.chat_ratings;
CREATE POLICY chat_ratings_select_own ON public.chat_ratings FOR SELECT TO authenticated
  USING (rater_id = (SELECT auth.uid()));
DROP POLICY IF EXISTS chat_ratings_select_admin ON public.chat_ratings;
CREATE POLICY chat_ratings_select_admin ON public.chat_ratings FOR SELECT TO authenticated
  USING (public._admin_write_scope(public._ops_scope_region(
           (SELECT r.region_id FROM public.chat_rooms r WHERE r.id = chat_ratings.room_id))));

CREATE OR REPLACE FUNCTION public.order_chat_rate(p_room_id uuid, p_stars integer, p_comment text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  rm public.chat_rooms%ROWTYPE;
  o public.orders%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  IF p_stars IS NULL OR p_stars < 1 OR p_stars > 5 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_RATING');
  END IF;
  SELECT * INTO rm FROM public.chat_rooms WHERE id = p_room_id AND room_type = 'order';
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'reason', 'NOT_FOUND'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = rm.order_id;
  IF NOT FOUND OR o.user_id IS DISTINCT FROM v_uid OR NOT (COALESCE(v_uid = ANY (rm.participant_ids), false)) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORBIDDEN');
  END IF;
  IF NOT (o.status = 'delivered' OR NOT rm.is_active OR public._order_chat_close_reason(p_room_id) IS NOT NULL) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_RATEABLE_YET');
  END IF;
  INSERT INTO public.chat_ratings (room_id, rater_id, ratee_id, stars, comment)
    VALUES (p_room_id, v_uid, public._order_chat_counterpart(p_room_id), p_stars,
            NULLIF(btrim(left(COALESCE(p_comment, ''), 1000)), ''))
  ON CONFLICT (room_id, rater_id) DO UPDATE SET stars = EXCLUDED.stars, comment = EXCLUDED.comment;
  -- Owner rule: rate each chat, then it closes.
  IF o.status = 'delivered' AND rm.is_active AND rm.status <> 'closed' THEN
    PERFORM public._order_chat_close_now(p_room_id, 'delivered_and_rated', NULL);
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- -------------------------------------------------------- per-chat complaint
CREATE TABLE IF NOT EXISTS public.chat_complaint_links (
  room_id uuid PRIMARY KEY REFERENCES public.chat_rooms(id) ON DELETE CASCADE,
  complaint_id uuid NOT NULL REFERENCES public.complaints(id) ON DELETE CASCADE,
  complainant_id uuid NOT NULL REFERENCES public.users(id),
  category text NOT NULL CHECK (category IN ('chat_conduct', 'not_as_expected')),
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.chat_complaint_links ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.chat_complaint_links FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.chat_complaint_links TO authenticated;
DROP POLICY IF EXISTS chat_complaint_links_select_own ON public.chat_complaint_links;
CREATE POLICY chat_complaint_links_select_own ON public.chat_complaint_links FOR SELECT TO authenticated
  USING (complainant_id = (SELECT auth.uid()));
DROP POLICY IF EXISTS chat_complaint_links_select_admin ON public.chat_complaint_links;
CREATE POLICY chat_complaint_links_select_admin ON public.chat_complaint_links FOR SELECT TO authenticated
  USING (public._admin_write_scope(public._ops_scope_region(
           (SELECT r.region_id FROM public.chat_rooms r WHERE r.id = chat_complaint_links.room_id))));

CREATE OR REPLACE FUNCTION public.order_chat_complain(p_room_id uuid, p_category text, p_description text DEFAULT NULL)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  rm public.chat_rooms%ROWTYPE;
  o public.orders%ROWTYPE;
  v_other uuid;
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  IF p_category IS NULL OR p_category NOT IN ('chat_conduct', 'not_as_expected') THEN
    RAISE EXCEPTION 'INVALID_CATEGORY';
  END IF;
  SELECT * INTO rm FROM public.chat_rooms WHERE id = p_room_id AND room_type = 'order';
  IF NOT FOUND THEN RAISE EXCEPTION 'Room not found'; END IF;
  SELECT * INTO o FROM public.orders WHERE id = rm.order_id;
  IF NOT FOUND OR o.user_id IS DISTINCT FROM v_uid OR NOT (COALESCE(v_uid = ANY (rm.participant_ids), false)) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF EXISTS (SELECT 1 FROM public.chat_complaint_links l WHERE l.room_id = p_room_id) THEN
    RAISE EXCEPTION 'ALREADY_COMPLAINED';
  END IF;
  v_other := public._order_chat_counterpart(p_room_id);
  INSERT INTO public.complaints
    (order_id, complainant_id, reporter_id, respondent_id, complaint_type, category, subject, description)
  VALUES
    (rm.order_id, v_uid, v_uid, v_other,
     CASE WHEN rm.order_chat_kind = 'delivery' THEN 'driver' ELSE 'merchant' END,
     p_category, 'Chat complaint',
     COALESCE(NULLIF(btrim(left(COALESCE(p_description, ''), 2000)), ''), 'Chat complaint (' || p_category || ')'))
  RETURNING id INTO v_id;
  INSERT INTO public.chat_complaint_links (room_id, complaint_id, complainant_id, category)
    VALUES (p_room_id, v_id, v_uid, p_category);
  RETURN v_id;
END;
$function$;

-- -------------------------------------------------- driver reassignment
-- When the ride behind an order gets another driver (or none), the delivery room swaps
-- the old driver for the new one: the old driver loses the room and the customer phone,
-- the new driver gets it, the history stays.
CREATE OR REPLACE FUNCTION public._order_chat_sync_driver()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_old uuid;
  v_new uuid;
BEGIN
  IF NEW.order_id IS NULL OR OLD.driver_id IS NOT DISTINCT FROM NEW.driver_id THEN RETURN NEW; END IF;
  SELECT d.user_id INTO v_old FROM public.drivers d WHERE d.id = OLD.driver_id;
  SELECT d.user_id INTO v_new FROM public.drivers d WHERE d.id = NEW.driver_id;
  UPDATE public.chat_rooms c
     SET participant_ids = (
           SELECT COALESCE(array_agg(DISTINCT x), '{}'::uuid[])
             FROM unnest(array_remove(c.participant_ids, v_old)
                         || CASE WHEN v_new IS NULL THEN '{}'::uuid[] ELSE ARRAY[v_new] END) AS x
            WHERE x IS NOT NULL),
         updated_at = now()
   WHERE c.room_type = 'order' AND c.order_id = NEW.order_id AND c.order_chat_kind = 'delivery';
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._order_chat_sync_driver() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS rides_sync_order_chat_driver ON public.rides;
CREATE TRIGGER rides_sync_order_chat_driver AFTER UPDATE OF driver_id ON public.rides
  FOR EACH ROW WHEN (OLD.driver_id IS DISTINCT FROM NEW.driver_id AND NEW.order_id IS NOT NULL)
  EXECUTE FUNCTION public._order_chat_sync_driver();

-- The 30-day expiry helper is superseded by the close rules above; no client may call it.
REVOKE ALL ON FUNCTION public._order_chat_expired(uuid) FROM PUBLIC, anon, authenticated;

-- Existing bodies changed (live pre-images are in the rollback file).
CREATE OR REPLACE FUNCTION public.close_support_chat(p_room_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_admin    uuid := auth.uid();
  v_customer uuid;
  v_room     public.chat_rooms%ROWTYPE;
BEGIN
  SELECT * INTO v_room FROM public.chat_rooms WHERE id = p_room_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Room not found';
  END IF;

  IF v_room.room_type = 'order' THEN
    -- Order chats are closed by the merchant / the driver (order_chat_close) or by an admin in scope.
    IF NOT public._admin_write_scope(public._ops_scope_region(v_room.region_id)) THEN
      RAISE EXCEPTION 'Not authorized';
    END IF;
  ELSIF NOT (public._admin_write_scope(public._ops_scope_region(v_room.region_id))
          OR COALESCE(v_admin = ANY (v_room.participant_ids), false)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  SELECT u.id INTO v_customer
    FROM unnest(v_room.participant_ids) AS pid
    JOIN public.users u ON u.id = pid
   WHERE pid <> v_admin
     AND u.role = 'customer'
   LIMIT 1;

  UPDATE public.chat_rooms
     SET status = 'closed', closed_at = now(), is_active = false,
         closed_by = CASE WHEN v_room.room_type = 'order' THEN v_admin ELSE closed_by END,
         closed_reason = CASE WHEN v_room.room_type = 'order' THEN 'admin' ELSE closed_reason END
   WHERE id = p_room_id;

  PERFORM public.write_audit(
    'SUPPORT_CLOSED', 'chat_rooms', p_room_id::text,
    jsonb_build_object('priority', v_room.priority, 'assigned_admin_id', v_room.assigned_admin_id)
  );

  IF v_customer IS NOT NULL THEN
    INSERT INTO public.notifications
      (user_id, title, body, type, data, deep_link, idempotency_key,
       sender_id, priority, send_push)
    VALUES
      (v_customer,
       'Chat Closed',
       'Your support chat has been closed. If you need further help, open a new chat.',
       'chat_closed',
       jsonb_build_object('entity_type', 'chat_room', 'entity_id', p_room_id::text, 'action', 'closed'),
       '/support/room/' || p_room_id::text,
       'chat-closed-' || p_room_id::text || '-' || v_customer::text,
       v_admin, 'normal', true)
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;

    INSERT INTO public.member_events (user_id, event_type, payload)
    VALUES (v_customer, 'support_resolved',
            jsonb_build_object('room_id', p_room_id::text, 'closed_by', 'admin'))
    ON CONFLICT DO NOTHING;
  END IF;

  INSERT INTO public.member_events (user_id, event_type, payload)
  VALUES (v_admin, 'support_resolved',
          jsonb_build_object('room_id', p_room_id::text, 'customer_id', v_customer::text))
  ON CONFLICT DO NOTHING;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_support_room_contact(p_room_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_room public.chat_rooms%ROWTYPE;
  v_other_id uuid;
  v_name text;
  v_phone text;
  v_role text;
  v_support_phone text;
  v_hide boolean := false;
BEGIN
  IF v_uid IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT * INTO v_room FROM public.chat_rooms WHERE id = p_room_id;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  -- Order rooms: only participants (an admin becomes one through order_chat_join_admin).
  IF v_room.room_type = 'order' THEN
    IF NOT (COALESCE(v_uid = ANY (v_room.participant_ids), false)) THEN
      RETURN NULL;
    END IF;
  ELSIF NOT (COALESCE(v_uid = ANY (v_room.participant_ids), false)
      OR public._admin_write_scope(public._ops_scope_region(v_room.region_id))) THEN
    RETURN NULL;
  END IF;

  -- Phones are visible only while the order chat is open.
  IF v_room.room_type = 'order' THEN
    v_hide := (NOT v_room.is_active) OR public._order_chat_close_reason(v_room.id) IS NOT NULL;
  END IF;

  -- Pick counterparty (non-self participant, or assigned admin if user is caller)
  SELECT pid INTO v_other_id
    FROM unnest(v_room.participant_ids) AS pid
   WHERE pid <> v_uid
   LIMIT 1;

  IF v_other_id IS NULL AND v_room.assigned_admin_id IS NOT NULL AND v_room.assigned_admin_id <> v_uid THEN
    v_other_id := v_room.assigned_admin_id;
  END IF;

  IF v_other_id IS NOT NULL THEN
    SELECT full_name, phone, role INTO v_name, v_phone, v_role
      FROM public.users
     WHERE id = v_other_id;
  END IF;

  SELECT support_phone INTO v_support_phone
    FROM public.platform_settings
   WHERE id = 'default';

  RETURN jsonb_build_object(
    'reference_number', v_room.reference_number,
    'other_user_id', v_other_id,
    'other_name', v_name,
    'other_phone', CASE WHEN v_hide THEN NULL ELSE COALESCE(NULLIF(btrim(v_phone), ''), v_support_phone) END,
    'phone_hidden', v_hide,
    'other_role', v_role,
    'support_phone', v_support_phone
  );
END;
$function$;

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

-- ------------------------------------------------------------------ grants
REVOKE ALL ON FUNCTION public._order_chat_rated(uuid, text), public._order_chat_close_reason(uuid),
  public._order_chat_close_now(uuid, text, uuid), public._order_chat_counterpart(uuid),
  public.order_chats_close_due(), public._chat_rooms_guard_order_cols() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.order_chat_open(uuid), public.order_chat_open_delivery(uuid),
  public.order_chat_close(uuid), public.order_chat_rate(uuid, integer, text),
  public.order_chat_complain(uuid, text, text), public.order_chat_join_admin(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.order_chat_open(uuid), public.order_chat_open_delivery(uuid),
  public.order_chat_close(uuid), public.order_chat_rate(uuid, integer, text),
  public.order_chat_complain(uuid, text, text), public.order_chat_join_admin(uuid) TO authenticated;

-- -------------------------------------------------------------------- cron
DO $cron$
BEGIN
  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'order-chats-close-due';
  PERFORM cron.schedule('order-chats-close-due', '*/15 * * * *', $cmd$SELECT public.order_chats_close_due()$cmd$);
END
$cron$;
