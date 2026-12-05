-- 895: the resolution level column and the reconciliation query. Fixtures roll back.
BEGIN;
DO $$
DECLARE
  mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid(); ob1 uuid := gen_random_uuid();
  n integer; lvl text; st text;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[mo,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid','customer','Fixture '||left(x::text,4),'+2010010'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[mo,du]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id,owner_user_id,name,type) VALUES (m1,mo,'895 Fixture','grocery');
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr,du,'895 Driver','approved',true,true,true,ARRAY['parcel']::text[],15,20);

  -- the column exists and is nullable: an old row carries no invented level
  ASSERT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='driver_obligations'
                    AND column_name='resolution_level' AND is_nullable='YES'),
    '895: driver_obligations.resolution_level is missing or not nullable';

  INSERT INTO public.driver_obligations(id, driver_id, ride_id, order_id, merchant_id, kind, amount, currency, owed_to, due_at, status, settled_at)
    VALUES (ob1, dr, NULL, gen_random_uuid(), m1, 'goods', 100, 'EGP', 'merchant', now(), 'settled', now());
  SELECT resolution_level INTO lvl FROM public.driver_obligations WHERE id = ob1;
  ASSERT lvl IS NULL, '895: a row settled before this column must keep NULL, got ' || COALESCE(lvl,'null');

  -- a settled row with no recorded level is not reported as a fallback
  SELECT count(*) INTO n FROM public._settlements_without_a_configured_rule();
  ASSERT n = 0, '895: the reconciliation query reported a row with no level: ' || n;

  -- a configured row that went inactive while a settlement fell back IS reported
  UPDATE public.driver_obligations SET resolution_level = 'default' WHERE id = ob1;
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active,description)
    VALUES ('account_type','merchant',3,'EGP', CURRENT_DATE - 30, false, '895 fixture inactive');
  SELECT count(*) INTO n FROM public._settlements_without_a_configured_rule();
  ASSERT n >= 1, '895: the reconciliation query missed a default-level settlement behind an inactive rule';

  -- the same row with the rule active is not reported
  UPDATE public.commission_rules SET is_active = true WHERE description = '895 fixture inactive';
  SELECT count(*) INTO n FROM public._settlements_without_a_configured_rule() q
   WHERE q.obligation_id = ob1;
  ASSERT n = 0, '895: the reconciliation query reported a settlement whose rule is usable';
END $$;
ROLLBACK;
