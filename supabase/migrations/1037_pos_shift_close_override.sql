-- 1037: the close override record.
--
-- A shift can be closed while operations belonging to it are refused on the till.
-- The close then prints the till's own total, the server sums only what it received,
-- and nothing writes down that the two disagreed or that the cashier chose to close
-- anyway. This migration gives the close record a place for that decision:
-- pos_shifts.close_override, written before the close by
-- cashier_record_close_override(...) and read back by whoever reconciles the shift.
--
-- Nothing here decides anything. The till refuses to close while refused ops belong
-- to the shift, and only an explicit override reaches this function. What it enforces
-- is that the record is shaped so a report can print it - a count, the op ids and
-- both totals - that it can only be written while the shift is still open, and that a
-- recorded override cannot be overwritten by a later retry.

ALTER TABLE public.pos_shifts
  ADD COLUMN IF NOT EXISTS close_override jsonb;

CREATE OR REPLACE FUNCTION public.cashier_record_close_override(
  p_merchant_id uuid, p_shift_id uuid, p_override jsonb,
  p_device_id uuid DEFAULT NULL::uuid, p_device_secret text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_existing jsonb;
  v_closed timestamptz;
  v_count numeric;
  v_local numeric;
  v_server numeric;
  v_rec jsonb;
  a public.cashier_actor_t;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  -- The same authorization the close itself uses: an owner passes the licence gate,
  -- a staff actor needs can_close_shift, a live staff row, an entitled shop and a
  -- verified device. An override is at least as consequential as the close it permits,
  -- so it is never easier to write than the close.
  IF public._is_merchant_owner_only(p_merchant_id) THEN
    PERFORM public.cashier_license_gate(p_merchant_id);
  ELSE
    a := public._cashier_actor(p_merchant_id, 'can_close_shift', p_device_id, p_device_secret,
                               p_device_id IS NOT NULL);
    IF a.device_id IS NULL THEN
      RAISE EXCEPTION 'DEVICE_REQUIRED';
    END IF;
  END IF;

  -- The record is printed to the owner, so its shape is checked here rather than
  -- trusted: a count that is not a whole number, op ids that are not an array, or a
  -- total that is not a finite number would be printed as fact.
  IF p_override IS NULL OR jsonb_typeof(p_override) <> 'object' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'OVERRIDE_MALFORMED');
  END IF;
  IF jsonb_typeof(p_override->'refused_count') IS DISTINCT FROM 'number'
     OR jsonb_typeof(p_override->'refused_op_ids') IS DISTINCT FROM 'array'
     OR jsonb_typeof(p_override->'local_total') IS DISTINCT FROM 'number'
     OR jsonb_typeof(p_override->'server_total') IS DISTINCT FROM 'number' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'OVERRIDE_MALFORMED');
  END IF;
  v_count := (p_override->>'refused_count')::numeric;
  v_local := (p_override->>'local_total')::numeric;
  v_server := (p_override->>'server_total')::numeric;
  IF v_count < 0 OR v_count <> trunc(v_count) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'OVERRIDE_MALFORMED');
  END IF;
  -- A non-finite total would be printed as a number and poison any sum it enters,
  -- the same way a non-finite sale total would.
  IF v_local IN ('NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric)
     OR v_server IN ('NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'OVERRIDE_MALFORMED');
  END IF;

  SELECT s.close_override, s.closed_at INTO v_existing, v_closed
    FROM public.pos_shifts s
   WHERE s.id = p_shift_id AND s.merchant_id = p_merchant_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'SHIFT_NOT_FOUND');
  END IF;
  -- A recorded decision is not overwritten by a retry. The till retries a close; it
  -- must not be able to replace what the cashier decided with a different figure.
  IF v_existing IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already_recorded', true, 'override', v_existing);
  END IF;
  -- The override precedes the close it permits. A closed shift cannot gain one: the
  -- figures it would name are already the record.
  IF v_closed IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'SHIFT_ALREADY_CLOSED');
  END IF;

  v_rec := p_override || jsonb_build_object('recorded_by', v_uid, 'recorded_at', now());
  UPDATE public.pos_shifts
     SET close_override = v_rec
   WHERE id = p_shift_id AND merchant_id = p_merchant_id;
  RETURN jsonb_build_object('ok', true, 'override', v_rec);
END;
$function$;

REVOKE ALL ON FUNCTION public.cashier_record_close_override(uuid, uuid, jsonb, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_record_close_override(uuid, uuid, jsonb, uuid, text) TO authenticated;
