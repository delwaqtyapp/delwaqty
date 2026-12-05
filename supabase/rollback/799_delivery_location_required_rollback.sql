-- Rollback for 799: create_order stops correcting the code for coordinates that
-- are present but unusable (0,0, out of range). Those orders are refused again
-- by 672's reach maths as DELIVERY_OUT_OF_ZONE - the wrong message for "we do
-- not know where you are", but not a hole: 415 still refuses a null address or
-- null coordinates with MISSING_DELIVERY_LOCATION either way.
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
  -- 799: coordinates that are present but unusable are not a location. 415
  -- already refuses a null address or null coordinates with
  -- MISSING_DELIVERY_LOCATION; this catches the values that pass that check and
  -- would otherwise come back from 672's distance maths as DELIVERY_OUT_OF_ZONE.
  if p_delivery_latitude is not null and p_delivery_longitude is not null
     and (p_delivery_latitude not between -90 and 90
          or p_delivery_longitude not between -180 and 180
          or (p_delivery_latitude = 0 and p_delivery_longitude = 0)) then
    raise exception 'MISSING_DELIVERY_LOCATION';
  end if;
$g$;

  v_def := pg_get_functiondef(v_oid);
  IF position('799: coordinates that are present but unusable' in v_def) = 0 THEN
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
  IF position('799: coordinates that are present but unusable' in v_def) > 0 THEN
    RAISE EXCEPTION '799 rollback: create_order kept the unusable-coordinate guard';
  END IF;
  -- 415's null guard and 788's recipient guard must both survive untouched
  IF position('MISSING_DELIVERY_LOCATION' in v_def) = 0 THEN
    RAISE EXCEPTION '799 rollback: create_order lost 415''s null-location guard';
  END IF;
  IF position('RECIPIENT_PHONE_REQUIRED' in v_def) = 0 THEN
    RAISE EXCEPTION '799 rollback: create_order lost 788''s recipient guard';
  END IF;
  IF position('DELIVERY_OUT_OF_ZONE' in v_def) = 0 THEN
    RAISE EXCEPTION '799 rollback: create_order lost the 672 reach gate';
  END IF;
END
$rollback$;

NOTIFY pgrst, 'reload schema';
