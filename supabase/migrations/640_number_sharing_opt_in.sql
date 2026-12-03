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
--   2. The support_phone fallback is gone. A support, complaint or general
--      room returns the member's number to staff only; a member never gets a
--      staff or platform number from here - the in-app room is the contact.
--
-- Keeper: next free number as of master (638 taken, 639 reserved for
-- permission_violation_mode, 641 reserved for provider favorites).

-- 1. The standing preference: hidden by default.
ALTER TABLE public.users
  ADD COLUMN IF NOT EXISTS share_phone_with_orders boolean NOT NULL DEFAULT false;

COMMENT ON COLUMN public.users.share_phone_with_orders IS
  'Member chose to show their phone to the other side of an active order. Default hidden (640).';

-- 2. One-order grants from the en-route prompt.
CREATE TABLE IF NOT EXISTS public.order_number_shares (
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  granted_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (order_id, user_id)
);

ALTER TABLE public.order_number_shares ENABLE ROW LEVEL SECURITY;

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

DROP POLICY IF EXISTS order_number_shares_owner_delete ON public.order_number_shares;
CREATE POLICY order_number_shares_owner_delete ON public.order_number_shares
  FOR DELETE TO authenticated USING (user_id = auth.uid());

REVOKE ALL ON public.order_number_shares FROM PUBLIC, anon;
GRANT SELECT, INSERT, DELETE ON public.order_number_shares TO authenticated;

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
      ) THEN
        v_phone := NULL;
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
