-- Run after 533 and 749. Fixtures roll back.
--
-- 1288 retires merchant_wallet_settings.delivery_commission_pct, the setting
-- that drove the 5% delivery-quote leg 749 removed (Q-5). This file asserts
-- four things: the old column is gone and cannot supply a number, the live
-- merchant rate is untouched, the retired key is refused BY NAME at the owner
-- RPC while ordinary settings still work (the counter-case), and the getter no
-- longer hands the retired value to the owner UI.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid();
  v jsonb; n numeric;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (ow, ow::text || '@example.invalid');
  INSERT INTO public.users(id, email, role, full_name, phone)
    VALUES (ow, ow::text || '@example.invalid', 'owner', 'Fixture Owner', '+2010003' || lpad((random()*99999)::int::text, 5, '0'))
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;

  -- 1. the retired name is gone; the column that remains is inert
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'merchant_wallet_settings'
                AND column_name = 'delivery_commission_pct') THEN
    RAISE EXCEPTION '1288: delivery_commission_pct still exists on merchant_wallet_settings';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'merchant_wallet_settings'
                    AND column_name = 'retired_delivery_commission_pct') THEN
    RAISE EXCEPTION '1288: retired_delivery_commission_pct is missing';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'merchant_wallet_settings'
                AND column_name = 'retired_delivery_commission_pct'
                AND (is_nullable <> 'YES' OR column_default IS NOT NULL)) THEN
    RAISE EXCEPTION '1288: the retired column can still supply a number (nullable=%, default=%)',
      (SELECT is_nullable FROM information_schema.columns WHERE table_schema='public' AND table_name='merchant_wallet_settings' AND column_name='retired_delivery_commission_pct'),
      (SELECT column_default FROM information_schema.columns WHERE table_schema='public' AND table_name='merchant_wallet_settings' AND column_name='retired_delivery_commission_pct');
  END IF;

  -- 2. the live merchant rate is untouched
  SELECT column_default::numeric INTO n FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'merchant_wallet_settings'
     AND column_name = 'merchant_commission_pct';
  IF n IS DISTINCT FROM 3 THEN
    RAISE EXCEPTION '1288: merchant_commission_pct default is %, expected 3', n;
  END IF;

  -- 3. the historical ledger kind is still accepted (pre-749 rows must read)
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.merchant_commission_ledger'::regclass
                    AND pg_get_constraintdef(oid) LIKE '%delivery_commission%') THEN
    RAISE EXCEPTION '1288: merchant_commission_ledger no longer accepts the historical delivery_commission kind';
  END IF;

  -- 4. the owner RPC: retired key refused by name, ordinary key still works
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  -- The rename keeps the historical value rather than discarding it: 533 created the column
  -- NOT NULL DEFAULT 5, so row 1 carries 5 after 1288 renames it. Read it as postgres first,
  -- then clear it - the assertion below is about what the refused RPC writes, not about what
  -- the row already held. Without the clear it can only ever fail, and it failed for that
  -- reason on 2026-12-09, not because a refused update wrote anything.
  PERFORM set_config('role', 'postgres', true);
  SELECT retired_delivery_commission_pct INTO n FROM public.merchant_wallet_settings WHERE id = 1;
  IF n IS NULL THEN
    RAISE EXCEPTION '1288: the rename discarded the historical value instead of keeping it';
  END IF;
  UPDATE public.merchant_wallet_settings SET retired_delivery_commission_pct = NULL WHERE id = 1;
  IF (SELECT retired_delivery_commission_pct FROM public.merchant_wallet_settings WHERE id = 1) IS NOT NULL THEN
    RAISE EXCEPTION '1288: the fixture could not clear the retired column, so the assertion below would prove nothing';
  END IF;
  PERFORM set_config('role', 'authenticated', true);

  v := public.owner_update_wallet_settings(jsonb_build_object('delivery_commission_pct', 9));
  IF (v->>'ok')::boolean IS NOT FALSE OR v->>'code' IS DISTINCT FROM 'RETIRED_DELIVERY_COMMISSION' THEN
    RAISE EXCEPTION '1288: the retired key was not refused by name, got %', v;
  END IF;
  -- Read the column as postgres: authenticated holds no SELECT on the settings
  -- table, and a direct read under that role dies with 'permission denied' before
  -- it can say anything about the column. The read is data, not authority.
  PERFORM set_config('role', 'postgres', true);
  IF (SELECT retired_delivery_commission_pct FROM public.merchant_wallet_settings WHERE id = 1) IS NOT NULL THEN
    RAISE EXCEPTION '1288: a refused update still wrote the retired column';
  END IF;
  PERFORM set_config('role', 'authenticated', true);

  -- counter-case: the same RPC still moves the live rate
  v := public.owner_update_wallet_settings(jsonb_build_object('merchant_commission_pct', 4));
  IF (v->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '1288: an ordinary settings update was refused, got %', v;
  END IF;
  PERFORM set_config('role', 'postgres', true);
  SELECT merchant_commission_pct INTO n FROM public.merchant_wallet_settings WHERE id = 1;
  PERFORM set_config('role', 'authenticated', true);
  IF n IS DISTINCT FROM 4 THEN
    RAISE EXCEPTION '1288: merchant_commission_pct did not move to 4, is %', n;
  END IF;

  -- counter-case: an unknown key is still refused as UNKNOWN_KEY, not as retired
  v := public.owner_update_wallet_settings(jsonb_build_object('nonsense', 1));
  IF v->>'code' IS DISTINCT FROM 'UNKNOWN_KEY' THEN
    RAISE EXCEPTION '1288: an unknown key no longer reports UNKNOWN_KEY, got %', v;
  END IF;

  -- 5. the getter withholds the retired setting
  v := public.owner_get_wallet_settings();
  IF (v->'settings') ? 'delivery_commission_pct' OR (v->'settings') ? 'retired_delivery_commission_pct' THEN
    RAISE EXCEPTION '1288: the owner settings payload still exposes the retired setting, got %', v->'settings';
  END IF;
  IF (v->'settings'->>'merchant_commission_pct')::numeric IS DISTINCT FROM 4 THEN
    RAISE EXCEPTION '1288: the owner settings payload does not carry the live rate, got %', v->'settings';
  END IF;

  -- 6. a non-owner is still forbidden, and the refusal is FORBIDDEN, not RETIRED
  PERFORM set_config('request.jwt.claim.sub', '', true);
  BEGIN
    v := public.owner_update_wallet_settings(jsonb_build_object('delivery_commission_pct', 9));
    RAISE EXCEPTION '1288: an anonymous caller was not refused';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF;
  END;
END $$;
ROLLBACK;
