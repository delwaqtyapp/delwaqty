-- Rollback 604 (§6b only): recreates the old 11-parameter
-- create_service_booking overload dropped by 604, verbatim from
-- 000_baseline.sql:7222-7254. The DROP in 604 cannot be reverted
-- without this: dropping the function also dropped its grants, so
-- the baseline grants are re-applied below.
--
-- SCOPE: this reverses the §6b DROP and the §7 reservations-index
-- re-keying. It does NOT roll back the rest of 604 (the §6
-- 10-parameter RPC, the slot/idempotency unique indexes, the INSERT
-- revoke, or §§1-5, 7+ apart from the index). After running it, BOTH
-- overloads exist again, exactly as before 604, and the reservations
-- slot index is back to 604's original single-key definition.
--
-- WARNING: the restored body is the vulnerable baseline body on
-- purpose (client-supplied price, no past-date / availability /
-- duplicate check). Restoring it reopens the §6b bypass — that is
-- what a rollback means here. Re-apply 604 to close it again.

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
