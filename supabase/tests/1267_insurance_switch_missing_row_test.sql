-- 1267: both insurance switches answer false when the settings row is missing, and both guards
-- refuse rather than proceed.
--
-- The control at the top is the point of this file. The pre-fix expression is built in pg_temp and
-- evaluated over the missing row: if it does not return NULL, this file is not measuring the defect
-- it claims to measure, and it says so instead of passing. That control is what makes the two guard
-- assertions below evidence rather than a memory of what the old bodies did.
--
-- Neither guard can pass for the wrong reason. A top-up that is ACCEPTED fails the test outright,
-- and a refusal must carry INSURANCE_DISABLED - an unrelated NOT NULL or FK error is not a refusal.
-- The row is put back and both guards are required to open again, because a fix that answers false
-- forever is as wrong as one that answers NULL: it would leave the feature dead and every test that
-- only checked the closed direction green.
--
-- Everything here is inside one transaction and rolled back; the settings row is not really gone.
BEGIN;

DO $$
DECLARE
  v_refused boolean;
  v_msg     text;
BEGIN
  -- The shape 1267 replaced, installed here as a control. It is the expression 749 and 1227
  -- carried, character for character, evaluated against the real table.
  CREATE FUNCTION pg_temp.old_shape_captain() RETURNS boolean LANGUAGE sql STABLE AS
  $q$ SELECT COALESCE(insurance_enabled, false) FROM public.insurance_settings WHERE id = 1; $q$;
  CREATE FUNCTION pg_temp.old_shape_merchant() RETURNS boolean LANGUAGE sql STABLE AS
  $q$ SELECT COALESCE(merchant_insurance_enabled, false) FROM public.insurance_settings WHERE id = 1; $q$;

  -- With the row present the old shape answers false, so the control is reading the same table the
  -- switches read. If it did not, the NULL below could be about the fixture rather than the shape.
  IF pg_temp.old_shape_captain() IS NOT FALSE THEN
    RAISE EXCEPTION '1267 control: with the settings row present the pre-fix shape must answer false, got %', pg_temp.old_shape_captain();
  END IF;

  DELETE FROM public.insurance_settings WHERE id = 1;
  IF EXISTS (SELECT 1 FROM public.insurance_settings WHERE id = 1) THEN
    RAISE EXCEPTION '1267 fixture: the settings row is still there, so nothing below is testing a missing row';
  END IF;

  -- The defect, executed: COALESCE around the column, over zero rows, yields no value at all.
  IF pg_temp.old_shape_captain() IS NOT NULL THEN
    RAISE EXCEPTION '1267 control: the pre-fix captain shape must return NULL over a missing row, got %', pg_temp.old_shape_captain();
  END IF;
  IF pg_temp.old_shape_merchant() IS NOT NULL THEN
    RAISE EXCEPTION '1267 control: the pre-fix merchant shape must return NULL over a missing row, got %', pg_temp.old_shape_merchant();
  END IF;

  -- The fix: false, not NULL, from both switches.
  IF public._insurance_enabled() IS NULL THEN
    RAISE EXCEPTION '1267: _insurance_enabled still returns NULL over a missing settings row';
  END IF;
  IF public._insurance_enabled() THEN
    RAISE EXCEPTION '1267: _insurance_enabled must answer false over a missing settings row';
  END IF;
  IF public._merchant_insurance_enabled() IS NULL THEN
    RAISE EXCEPTION '1267: _merchant_insurance_enabled still returns NULL over a missing settings row';
  END IF;
  IF public._merchant_insurance_enabled() THEN
    RAISE EXCEPTION '1267: _merchant_insurance_enabled must answer false over a missing settings row';
  END IF;

  -- The guards that read them. Before 1267 each of these proceeded, because IF NOT NULL is NULL.
  v_refused := false;
  v_msg := NULL;
  BEGIN
    INSERT INTO public.driver_insurance_topups (driver_id, amount, requested_by)
    VALUES (gen_random_uuid(), 100, gen_random_uuid());
  EXCEPTION WHEN OTHERS THEN v_refused := true; v_msg := SQLERRM;
  END;
  IF NOT v_refused THEN
    RAISE EXCEPTION '1267: a captain top-up was accepted with no settings row - the guard proceeded, which is the defect';
  END IF;
  IF v_msg <> 'INSURANCE_DISABLED' THEN
    RAISE EXCEPTION '1267: the captain top-up was refused for a reason other than the switch: %', v_msg;
  END IF;

  v_refused := false;
  v_msg := NULL;
  BEGIN
    INSERT INTO public.merchant_insurance_topups (merchant_id, amount, requested_by)
    VALUES (gen_random_uuid(), 100, gen_random_uuid());
  EXCEPTION WHEN OTHERS THEN v_refused := true; v_msg := SQLERRM;
  END;
  IF NOT v_refused THEN
    RAISE EXCEPTION '1267: a merchant top-up was accepted with no settings row - the guard proceeded, which is the defect';
  END IF;
  IF v_msg <> 'INSURANCE_DISABLED' THEN
    RAISE EXCEPTION '1267: the merchant top-up was refused for a reason other than the switch: %', v_msg;
  END IF;

  -- Put the row back: a fix that answers false forever would pass everything above and leave the
  -- feature dead, so the guards must open again.
  INSERT INTO public.insurance_settings (id, insurance_enabled, merchant_insurance_enabled)
  VALUES (1, true, true);
  IF public._insurance_enabled() IS NOT TRUE OR public._merchant_insurance_enabled() IS NOT TRUE THEN
    RAISE EXCEPTION '1267: with the row back and both switches on, both must answer true (captain %, merchant %)',
      public._insurance_enabled(), public._merchant_insurance_enabled();
  END IF;
  INSERT INTO public.driver_insurance_topups (driver_id, amount, requested_by)
  VALUES (gen_random_uuid(), 100, gen_random_uuid());
  INSERT INTO public.merchant_insurance_topups (merchant_id, amount, requested_by)
  VALUES (gen_random_uuid(), 100, gen_random_uuid());

  RAISE NOTICE '1267: both switches answered NULL before the fix and false after it; both guards refused and both opened again';
END $$;

ROLLBACK;
