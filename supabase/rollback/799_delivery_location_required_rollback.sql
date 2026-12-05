-- Rollback for 799: create_order stops requiring the customer's coordinates for
-- a delivery order. The 788 recipient guard and the order row itself are
-- untouched.
--
-- WARNING: after this rollback a delivery order can again be created with no
-- coordinates, or with 0,0, and the captain's multi-stop route cannot place it.
-- That is the hole 799 closed, restored deliberately.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback$
DECLARE
  v_oid oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)');
  v_def text;
  v_new text;
  v_hits int;
  v_guard text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '799 rollback: the 12-arg create_order is missing, nothing to restore';
    RETURN;
  END IF;

  v_guard := $g$
  -- 799: a delivery must carry the coordinates the captain's route is built from.
  -- A shipping store ships to governorates and has no door to route to.
  if v_merchant.fulfillment_type is distinct from 'shipping' then
    if p_delivery_latitude is null
       or p_delivery_longitude is null
       or p_delivery_latitude not between -90 and 90
       or p_delivery_longitude not between -180 and 180
       or (p_delivery_latitude = 0 and p_delivery_longitude = 0) then
      raise exception 'DELIVERY_LOCATION_REQUIRED';
    end if;
  end if;
$g$;

  v_def := pg_get_functiondef(v_oid);
  IF position('799: a delivery must carry the coordinates' in v_def) = 0 THEN
    RAISE NOTICE '799 rollback: create_order carries no 799 guard, left alone';
    RETURN;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_guard, ''))) / length(v_guard);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '799 rollback: the guard appears % times (expected 1) - body drifted', v_hits;
  END IF;

  v_new := replace(v_def, v_guard, '');
  EXECUTE v_new;

  v_def := pg_get_functiondef(v_oid);
  IF position('DELIVERY_LOCATION_REQUIRED' in v_def) > 0 THEN
    RAISE EXCEPTION '799 rollback: create_order kept the location guard';
  END IF;
  -- 788 must survive a 799 rollback untouched
  IF position('RECIPIENT_PHONE_REQUIRED' in v_def) = 0 THEN
    RAISE EXCEPTION '799 rollback: create_order lost 788''s recipient guard';
  END IF;
END
$rollback$;

NOTIFY pgrst, 'reload schema';
