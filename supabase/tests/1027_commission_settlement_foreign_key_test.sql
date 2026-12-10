-- Run after 1027. Fixtures roll back.
--
-- What it proves: the foreign key exists, is validated, is ON DELETE RESTRICT, refuses a commission
-- row that names a settlement which does not exist, and refuses the deletion of a settlement that a
-- commission row names. The last one is the whole point: before 1027 the delete succeeded and left
-- the commission row pointing at nothing.
BEGIN;
DO $$
DECLARE
  v_admin uuid := gen_random_uuid();
  v_member uuid := gen_random_uuid();
  v_settlement uuid;
  v_commission uuid;
  v_validated boolean;
  v_del "char";
  v_refused boolean := false;
  v_delete_refused boolean := false;
BEGIN
  SELECT convalidated, confdeltype INTO v_validated, v_del
    FROM pg_constraint
   WHERE conname = 'platform_commissions_settlement_id_fkey'
     AND conrelid = 'public.platform_commissions'::regclass;
  IF v_validated IS NULL THEN
    RAISE EXCEPTION '1027 test: platform_commissions_settlement_id_fkey is missing';
  END IF;
  IF NOT v_validated THEN
    RAISE EXCEPTION '1027 test: the foreign key is not validated, so it constrains new rows only';
  END IF;
  IF v_del <> 'r' THEN
    RAISE EXCEPTION '1027 test: delete behaviour is %, expected r (RESTRICT)', v_del;
  END IF;

  -- The fixtures come first. A settlement names an admin and a member, and a commission row names a
  -- member, so the rows those keys point at exist before the rows that point at them. A test for a
  -- foreign key that inserts rows the foreign key would reject is testing nothing.
  INSERT INTO auth.users(id,email) VALUES
    (v_admin,  v_admin::text||'@example.invalid'),
    (v_member, v_member::text||'@example.invalid');
  -- Not inserted by hand. auth.users fires handle_new_user, which creates the public.users row for
  -- the same id; inserting it here as well collides on the primary key and the fixture fails before
  -- the guard under test is ever reached. The app never writes public.users directly, so neither does
  -- this test, and the assertion below is what proves the trigger fired rather than the fixture
  -- assuming it did.
  IF (SELECT count(*) FROM public.users WHERE id IN (v_admin, v_member)) <> 2 THEN
    RAISE EXCEPTION 'handle_new_user did not create both public.users rows, so this fixture is not the shape the app produces';
  END IF;

  INSERT INTO public.platform_settlements (admin_id, member_id, amount, currency, status)
  VALUES (v_admin, v_member, 10.00, 'EGP', 'pending')
  RETURNING id INTO v_settlement;

  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate, commission_amount, net_amount, currency, status, settlement_id)
  VALUES
    (v_member, 'order_driver', gen_random_uuid(), 100, 7, 7, 93, 'EGP', 'settled', v_settlement)
  RETURNING id INTO v_commission;

  -- a commission row naming a settlement that does not exist
  BEGIN
    INSERT INTO public.platform_commissions
      (member_id, reference_type, reference_id, gross_amount, commission_rate, commission_amount, net_amount, currency, status, settlement_id)
    VALUES
      (v_member, 'order_driver', gen_random_uuid(), 100, 7, 7, 93, 'EGP', 'settled', gen_random_uuid());
  EXCEPTION WHEN foreign_key_violation THEN
    v_refused := true;
  END;
  IF NOT v_refused THEN
    RAISE EXCEPTION '1027 test: a commission row naming a settlement that does not exist was accepted';
  END IF;

  -- deleting the settlement a commission row names
  BEGIN
    DELETE FROM public.platform_settlements WHERE id = v_settlement;
  EXCEPTION WHEN foreign_key_violation THEN
    v_delete_refused := true;
  END;
  IF NOT v_delete_refused THEN
    RAISE EXCEPTION '1027 test: a settlement that a commission row names was deleted, leaving the commission row pointing at nothing';
  END IF;
END
$$;
ROLLBACK;
