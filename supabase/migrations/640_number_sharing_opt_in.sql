-- 640: number sharing is opt-in, and the platform number never leaves here.
--
-- Two things changed since 521:
--   1. get_support_room_contact returned the counterparty's users.phone in an
--      order room to any direct caller, whatever that person wanted. The
--      client stopped asking when the chat phone button was removed, but the
--      capability stayed. It now returns a number only when that person opted
--      in: users.share_phone_with_orders, or a one-order grant in
--      order_number_shares written by the "show your number to the captain?"
--      prompt.
--   2. driver_order_contacts, merchant_order_contacts and staff_orders_feed
--      returned users.phone to the captain, the store and shop staff with no
--      opt-in check. Each one now nulls the number unless its owner shared it
--      for an order that is still in flight. There is deliberately NO admin
--      exemption in these three: nobody, admin included, sees a member's
--      number unless that member shared it. Support reaches a member through
--      the support-room path, under the same opt-in rule. Do not "fix" this
--      by exempting staff.
--   3. The support_phone fallback is gone. A support, complaint or general
--      room returns the member's number to staff only; a member never gets a
--      staff or platform number from here - the in-app room is the contact.
--
-- Keeper: next free number as of master (638 taken, 639 reserved for
-- permission_violation_mode, 641 reserved for provider favorites).
--
-- The one-order row carries a decision, so "Not now" persists: 'share' is a
-- grant, 'decline' keeps the prompt from coming back on every visit. The
-- counterparty never reads these rows - only the owner does.

-- 1. The standing preference: hidden by default.
ALTER TABLE public.users
  ADD COLUMN IF NOT EXISTS share_phone_with_orders boolean NOT NULL DEFAULT false;

COMMENT ON COLUMN public.users.share_phone_with_orders IS
  'Member chose to show their phone to the other side of an active order. Default hidden (640).';

-- 2. Per-order choices from the en-route prompt: 'share' or 'decline'.
CREATE TABLE IF NOT EXISTS public.order_number_shares (
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  decision text NOT NULL DEFAULT 'share' CHECK (decision IN ('share', 'decline')),
  decided_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (order_id, user_id)
);

ALTER TABLE public.order_number_shares ENABLE ROW LEVEL SECURITY;

-- Owner-only in every direction: a person writes and reads their own row and
-- nobody can tell who else shared for an order.
DROP POLICY IF EXISTS order_number_shares_owner_select ON public.order_number_shares;
CREATE POLICY order_number_shares_owner_select ON public.order_number_shares
  FOR SELECT TO authenticated USING (user_id = auth.uid());

DROP POLICY IF EXISTS order_number_shares_owner_insert ON public.order_number_shares;
CREATE POLICY order_number_shares_owner_insert ON public.order_number_shares
  FOR INSERT TO authenticated WITH CHECK (
    user_id = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.orders o
       WHERE o.id = order_number_shares.order_id AND o.user_id = auth.uid()
    )
  );

-- A member may change their mind: share after declining, or decline after
-- sharing. Same ownership and same order rule as the insert.
DROP POLICY IF EXISTS order_number_shares_owner_update ON public.order_number_shares;
CREATE POLICY order_number_shares_owner_update ON public.order_number_shares
  FOR UPDATE TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (
    user_id = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.orders o
       WHERE o.id = order_number_shares.order_id AND o.user_id = auth.uid()
    )
  );

DROP POLICY IF EXISTS order_number_shares_owner_delete ON public.order_number_shares;
CREATE POLICY order_number_shares_owner_delete ON public.order_number_shares
  FOR DELETE TO authenticated USING (user_id = auth.uid());

REVOKE ALL ON public.order_number_shares FROM PUBLIC, anon;
-- Default privileges hand these out too; a data table needs none of them.
REVOKE REFERENCES, TRIGGER ON public.order_number_shares FROM authenticated, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.order_number_shares TO authenticated;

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

  -- Order rooms: the counterparty's number is returned only while the chat is
  -- open AND that person opted in - either their standing preference or a
  -- one-order grant from the en-route prompt (640). Everyone else gets NULL.
  IF v_room.room_type = 'order' THEN
    v_hide := (NOT v_room.is_active) OR public._order_chat_close_reason(v_room.id) IS NOT NULL;
  ELSE
    -- Support, complaint and general rooms: staff may call the member; a
    -- member never gets a staff or platform number here (the in-app room is
    -- the contact).
    v_hide := NOT public.is_admin();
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

    IF v_room.room_type = 'order' AND NOT v_hide THEN
      IF NOT EXISTS (
        SELECT 1 FROM public.users u
         WHERE u.id = v_other_id AND u.share_phone_with_orders
      ) AND NOT EXISTS (
        SELECT 1 FROM public.order_number_shares s
         WHERE s.user_id = v_other_id
           AND s.order_id = v_room.order_id
           AND s.decision = 'share'
      ) THEN
        -- Withheld because they did not opt in: report it as hidden, not as
        -- "visible but empty".
        v_phone := NULL;
        v_hide := TRUE;
      END IF;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'reference_number', v_room.reference_number,
    'other_user_id', v_other_id,
    'other_name', v_name,
    -- No support_phone stand-in: the platform number never travels here.
    'other_phone', CASE WHEN v_hide THEN NULL ELSE NULLIF(btrim(v_phone), '') END,
    'phone_hidden', v_hide,
    'other_role', v_role
  );
END;
$function$;

-- 3. One predicate, used by every surface that can hand out a phone number.
CREATE OR REPLACE FUNCTION public._order_number_shared(p_order_id uuid, p_user_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (
           SELECT 1 FROM public.users u
            WHERE u.id = p_user_id AND u.share_phone_with_orders
         )
      OR EXISTS (
           SELECT 1 FROM public.order_number_shares s
            WHERE s.user_id = p_user_id
              AND s.order_id = p_order_id
              AND s.decision = 'share'
         );
$function$;

-- Callable by authenticated on purpose: 642's deliveries view is
-- security_invoker=true and evaluates this helper with the caller's
-- privileges, so revoking EXECUTE here would break the view for every captain
-- and customer. Known residual: a direct call tells the caller whether a given
-- person shared for a given order. It is boolean-only and never returns a
-- number, and the table itself stays owner-only.
REVOKE EXECUTE ON FUNCTION public._order_number_shared(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._order_number_shared(uuid, uuid) TO authenticated;

-- An order still in flight. Terminal states never justify a number.
CREATE OR REPLACE FUNCTION public._order_is_live(p_status text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$
  SELECT coalesce(p_status, '') NOT IN ('delivered', 'cancelled');
$function$;

REVOKE EXECUTE ON FUNCTION public._order_is_live(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._order_is_live(text) TO authenticated;

-- 4. Three more RPCs returned users.phone with no opt-in check. The capability
-- is the hole whether or not a client calls it today, so each one now nulls
-- the number unless its owner shared it for an order that is still in flight.

CREATE OR REPLACE FUNCTION public.driver_order_contacts()
 RETURNS TABLE(order_id uuid, full_name text, phone text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_driver uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  SELECT d.id INTO v_driver
    FROM public.drivers d
   WHERE d.user_id = v_uid;

  IF v_driver IS NULL AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  RETURN QUERY
  SELECT o.id, u.full_name,
         CASE WHEN public._order_is_live(o.status)
               AND public._order_number_shared(o.id, o.user_id)
              THEN u.phone END
  FROM public.orders o
  JOIN public.users u ON u.id = o.user_id
  WHERE o.driver_id = v_driver
     OR public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(o.merchant_id)));
END;
$function$;

CREATE OR REPLACE FUNCTION public.merchant_order_contacts(p_merchant_id uuid)
 RETURNS TABLE(order_id uuid, full_name text, phone text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  -- 617/12 rewrote this call to the scoped-admin helper; keep it that way.
  IF NOT (
    public._merchant_owner_or_scoped_admin(p_merchant_id)
  ) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  RETURN QUERY
  SELECT o.id, u.full_name,
         CASE WHEN public._order_is_live(o.status)
               AND public._order_number_shared(o.id, o.user_id)
              THEN u.phone END
  FROM public.orders o
  JOIN public.users u ON u.id = o.user_id
  WHERE o.merchant_id = p_merchant_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.staff_orders_feed(p_since timestamptz DEFAULT NULL)
 RETURNS TABLE(
   id uuid, status text, payment_method text, payment_status text,
   total_amount numeric, items jsonb, customer_name text, customer_phone text,
   source text, branch_id uuid, created_at timestamptz, updated_at timestamptz)
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_staff public.merchant_staff%ROWTYPE;
BEGIN
  v_staff := public._authorize_staff('cashier_mode_mobile', ARRAY['cashier','branch_manager']);
  RETURN QUERY
  SELECT o.id, o.status, o.payment_method, o.payment_status, o.total_amount,
         o.items, u.full_name,
         CASE WHEN public._order_is_live(o.status)
               AND public._order_number_shared(o.id, o.user_id)
              THEN u.phone END,
         o.source, o.branch_id, o.created_at, o.updated_at
    FROM public.orders o
    LEFT JOIN public.users u ON u.id = o.user_id
   WHERE o.merchant_id = v_staff.merchant_id
     AND public.staff_can_branch(v_staff.merchant_id, o.branch_id)
     AND o.updated_at >= coalesce(p_since, now() - interval '24 hours')
   ORDER BY o.updated_at DESC
   LIMIT 200;
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.driver_order_contacts() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.driver_order_contacts() TO authenticated;
REVOKE EXECUTE ON FUNCTION public.merchant_order_contacts(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_order_contacts(uuid) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.staff_orders_feed(timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_orders_feed(timestamptz) TO authenticated;
