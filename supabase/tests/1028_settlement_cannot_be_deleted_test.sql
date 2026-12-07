-- Run after 1028. Fixtures roll back.
--
-- What it proves: deleting a settlement raises by name, the message tells the operator which of the
-- two situations they are in, truncating the table raises by name, and authenticated no longer holds
-- DELETE or TRUNCATE. The messages are asserted, not just the fact that something failed, because a
-- refusal that sends an operator looking for references that do not exist is the defect this trigger
-- exists to avoid.
BEGIN;
DO $$
DECLARE
  v_free uuid;
  v_used uuid;
  v_msg text;
  v_raised boolean;
BEGIN
  -- case 1: nothing references it, so the refusal is a policy
  INSERT INTO public.platform_settlements (admin_id, member_id, amount, currency, status)
  VALUES (gen_random_uuid(), gen_random_uuid(), 1.00, 'EGP', 'pending')
  RETURNING id INTO v_free;

  v_raised := false;
  BEGIN
    DELETE FROM public.platform_settlements WHERE id = v_free;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true;
    v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1028 test: an unreferenced settlement was deleted';
  END IF;
  IF v_msg NOT LIKE '%Nothing references it%' OR v_msg NOT LIKE '%policy and not a constraint%' THEN
    RAISE EXCEPTION '1028 test: the unreferenced refusal does not say the refusal is a policy: %', v_msg;
  END IF;
  IF v_msg LIKE '%commission row(s)%name it%' THEN
    RAISE EXCEPTION '1028 test: the unreferenced refusal tells the operator to fix references that do not exist: %', v_msg;
  END IF;
  IF v_msg NOT LIKE '%DISABLE TRIGGER%' THEN
    RAISE EXCEPTION '1028 test: the refusal does not say how to proceed deliberately: %', v_msg;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.platform_settlements WHERE id = v_free) THEN
    RAISE EXCEPTION '1028 test: the settlement is gone despite the trigger';
  END IF;

  -- case 2: a commission row names it, so the remedy is an adjusting entry on that row
  INSERT INTO public.platform_settlements (admin_id, member_id, amount, currency, status)
  VALUES (gen_random_uuid(), gen_random_uuid(), 2.00, 'EGP', 'pending')
  RETURNING id INTO v_used;
  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate, commission_amount, net_amount, currency, status, settlement_id)
  VALUES
    (gen_random_uuid(), 'order_driver', gen_random_uuid(), 100, 7, 7, 93, 'EGP', 'settled', v_used);

  v_raised := false;
  BEGIN
    DELETE FROM public.platform_settlements WHERE id = v_used;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true;
    v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1028 test: a referenced settlement was deleted';
  END IF;
  IF v_msg NOT LIKE '%1 commission row(s)%' OR v_msg NOT LIKE '%adjusting entry%' THEN
    RAISE EXCEPTION '1028 test: the referenced refusal does not name what points at it: %', v_msg;
  END IF;
  IF v_msg LIKE '%Nothing references it%' THEN
    RAISE EXCEPTION '1028 test: the referenced refusal claims nothing references it: %', v_msg;
  END IF;

  -- truncate
  v_raised := false;
  BEGIN
    TRUNCATE public.platform_settlements;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true;
    v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1028 test: platform_settlements was truncated';
  END IF;
  IF v_msg NOT LIKE '%cannot be truncated%' THEN
    RAISE EXCEPTION '1028 test: the truncate refusal does not say what it refused: %', v_msg;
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
