-- Run after 1026. Fixtures roll back.
--
-- The filename carries the migration's own number because this is that migration's canonical
-- test. What it proves: the column exists, is a nullable uuid with no default, refuses a
-- settlement that does not exist, accepts one that does, leaves the settlement it names exactly
-- as it was, stays NULL on an ordinary row, and cannot be written by a client.
BEGIN;
DO $$
DECLARE
  v_type text;
  v_notnull boolean;
  v_default text;
  v_admin uuid := gen_random_uuid();
  v_member uuid := gen_random_uuid();
  v_settlement uuid;
  v_amount_before numeric;
  v_status_before text;
  v_after record;
  v_links bigint;
  v_denied boolean;
BEGIN
  -- 1. the column is there, it is a uuid, nullable, with no default
  SELECT format_type(a.atttypid, a.atttypmod), a.attnotnull,
         COALESCE(pg_get_expr(d.adbin, d.adrelid), '')
    INTO v_type, v_notnull, v_default
    FROM pg_attribute a
    LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
   WHERE a.attrelid = 'public.platform_commissions'::regclass
     AND a.attname = 'adjusts_settlement_id'
     AND a.attnum > 0 AND NOT a.attisdropped;
  IF v_type IS NULL THEN
    RAISE EXCEPTION '1026: platform_commissions.adjusts_settlement_id is missing';
  END IF;
  IF v_type <> 'uuid' THEN
    RAISE EXCEPTION '1026: the column is %, expected uuid', v_type;
  END IF;
  IF v_notnull THEN
    RAISE EXCEPTION '1026: the column is NOT NULL, so an ordinary commission row could not exist';
  END IF;
  IF v_default <> '' THEN
    RAISE EXCEPTION '1026: the column has a default (%), which would name a settlement nobody chose', v_default;
  END IF;

  -- 2. the index it exists for is there
  IF NOT EXISTS (SELECT 1 FROM pg_indexes
                  WHERE schemaname = 'public'
                    AND indexname = 'platform_commissions_adjusts_settlement_idx') THEN
    RAISE EXCEPTION '1026: the partial index on the link is missing';
  END IF;

  -- 3. fixtures: a member, an admin and one settled cycle
  INSERT INTO public.users (id, email) VALUES
    (v_member, v_member::text || '@example.invalid'),
    (v_admin,  v_admin::text  || '@example.invalid')
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.platform_settlements
    (admin_id, member_id, payout_type, amount, currency, status)
  VALUES
    (v_admin, v_member, 'driver', 110.00, 'EGP', 'approved')
  RETURNING id INTO v_settlement;
  SELECT amount, status INTO v_amount_before, v_status_before
    FROM public.platform_settlements WHERE id = v_settlement;

  -- 4. an ordinary row keeps NULL, which is the truth about every row that existed before 1026
  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status)
  VALUES
    (v_member, 'pos_sale', gen_random_uuid(), 100.00, 10.00, 10.00, 90.00, 'EGP', 'settled');
  IF EXISTS (SELECT 1 FROM public.platform_commissions
              WHERE member_id = v_member AND reference_type = 'pos_sale'
                AND adjusts_settlement_id IS NOT NULL) THEN
    RAISE EXCEPTION '1026: an ordinary commission row came out carrying a settlement link';
  END IF;

  -- 5. a correcting row may name the settlement it changes
  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status, adjusts_settlement_id)
  VALUES
    (v_member, 'order', gen_random_uuid(), 10.00, 10.00, 1.00, 9.00, 'EGP', 'computed', v_settlement);
  SELECT count(*) INTO v_links
    FROM public.platform_commissions WHERE adjusts_settlement_id = v_settlement;
  IF v_links <> 1 THEN
    RAISE EXCEPTION '1026: the correcting row did not keep its link to the settlement, count is %', v_links;
  END IF;

  -- 6. naming a settlement that does not exist is refused, so a link cannot point at nothing
  v_denied := false;
  BEGIN
    INSERT INTO public.platform_commissions
      (member_id, reference_type, reference_id, gross_amount, commission_rate,
       commission_amount, net_amount, currency, status, adjusts_settlement_id)
    VALUES
      (v_member, 'pos_sale', gen_random_uuid(), 10.00, 10.00, 1.00, 9.00, 'EGP', 'computed', gen_random_uuid());
  EXCEPTION WHEN foreign_key_violation THEN
    v_denied := true;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION '1026: a correcting row could name a settlement that does not exist';
  END IF;

  -- 7. linking to a settlement changes nothing about that settlement
  SELECT amount, status INTO v_after
    FROM public.platform_settlements WHERE id = v_settlement;
  IF v_after.amount IS DISTINCT FROM v_amount_before OR v_after.status IS DISTINCT FROM v_status_before THEN
    RAISE EXCEPTION '1026: naming a settlement from an adjustment changed it, amount % to % and status % to %',
      v_amount_before, v_after.amount, v_status_before, v_after.status;
  END IF;

  -- 8. a client cannot write the link, or anything else on this table
  IF has_table_privilege('authenticated', 'public.platform_commissions', 'INSERT')
     OR has_table_privilege('authenticated', 'public.platform_commissions', 'UPDATE') THEN
    RAISE EXCEPTION '1026: authenticated can write platform_commissions, so it could forge a settlement link';
  END IF;
  IF has_table_privilege('anon', 'public.platform_commissions', 'INSERT')
     OR has_table_privilege('anon', 'public.platform_commissions', 'UPDATE') THEN
    RAISE EXCEPTION '1026: anon can write platform_commissions, so it could forge a settlement link';
  END IF;
END
$$;
ROLLBACK;
