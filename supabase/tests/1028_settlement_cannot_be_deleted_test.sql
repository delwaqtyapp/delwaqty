-- Run after 1028. Fixtures roll back.
--
-- What it proves: deleting a settlement raises by name, truncating the table raises by name, and
-- authenticated no longer holds DELETE or TRUNCATE. The named message is asserted, not just the fact
-- that something failed, because a refusal that does not say what to do next is the defect this
-- trigger exists to avoid.
BEGIN;
DO $$
DECLARE
  v_settlement uuid;
  v_delete_msg text;
  v_truncate_msg text;
  v_raised boolean := false;
BEGIN
  INSERT INTO public.platform_settlements (admin_id, member_id, amount, currency, status)
  VALUES (gen_random_uuid(), gen_random_uuid(), 1.00, 'EGP', 'pending')
  RETURNING id INTO v_settlement;

  BEGIN
    DELETE FROM public.platform_settlements WHERE id = v_settlement;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true;
    v_delete_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1028 test: a settlement was deleted';
  END IF;
  IF v_delete_msg NOT LIKE '%cannot be deleted%' OR v_delete_msg NOT LIKE '%DISABLE TRIGGER%' THEN
    RAISE EXCEPTION '1028 test: the refusal does not say what to do next: %', v_delete_msg;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.platform_settlements WHERE id = v_settlement) THEN
    RAISE EXCEPTION '1028 test: the settlement is gone despite the trigger';
  END IF;

  v_raised := false;
  BEGIN
    TRUNCATE public.platform_settlements;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true;
    v_truncate_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1028 test: platform_settlements was truncated';
  END IF;
  IF v_truncate_msg NOT LIKE '%cannot be truncated%' THEN
    RAISE EXCEPTION '1028 test: the truncate refusal does not say what it refused: %', v_truncate_msg;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    IF has_table_privilege('authenticated', 'public.platform_settlements', 'DELETE') THEN
      RAISE EXCEPTION '1028 test: authenticated still holds DELETE';
    END IF;
    IF has_table_privilege('authenticated', 'public.platform_settlements', 'TRUNCATE') THEN
      RAISE EXCEPTION '1028 test: authenticated still holds TRUNCATE';
    END IF;
  END IF;
  RAISE NOTICE '1028 test: passed';
END
$$;
ROLLBACK;
