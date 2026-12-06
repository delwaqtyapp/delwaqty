-- 902: the resolution level column and the reconciliation query. Fixtures roll back.
--
-- The column exists to say which rule answered for a settlement, so the test
-- settles real obligations through the real writer and checks that the level it
-- records is the level the money came from - not a second resolution made
-- afterwards. It also proves a settlement still posts when no rule is
-- configured, and that the reconciliation query names that settlement.
BEGIN;
DO $$
DECLARE
  c1 uuid := gen_random_uuid(); c2 uuid := gen_random_uuid();
  mo1 uuid := gen_random_uuid(); mo2 uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid();
  ob_old uuid := gen_random_uuid(); ob_a uuid := gen_random_uuid(); ob_b uuid := gen_random_uuid();
  n integer; lvl text; amt numeric; rr numeric; st text; v_src text;
BEGIN
  -- whatever the database already holds: our fixtures decide their own rules
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver');

  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c1,c2,mo1,mo2,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid','customer','Fixture '||left(x::text,4),
           '+2010011'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[c1,c2,mo1,mo2,du]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id,owner_user_id,name,type,delivery_fee,min_order,status,is_open)
    VALUES (m1,mo1,'902 Fixture A','grocery',15,20,'active',true),
           (m2,mo2,'902 Fixture B','grocery',15,20,'active',true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr,du,'902 Driver','approved',true,true,true,ARRAY['parcel']::text[],15,20);
  -- A's rule exists before A's order does: the delivery-time writer may price a
  -- merchant row for the order, and the settlement keeps the amounts it finds.
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active,description)
    VALUES ('account', mo1::text, 5, 'EGP', CURRENT_DATE - 30, true, '902 fixture account rule');

  -- real orders: the obligation's order_id is a foreign key, and a fixture that
  -- invents one never reaches the assertions it was written for
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount,cash_collected_at)
    VALUES (o1,c1,m1,'902 Fixture A',dr,'delivered','pending','cash',100,20,120, now()),
           (o2,c1,m2,'902 Fixture B',dr,'delivered','pending','cash',100,20,120, now()),
           (o3,c2,m1,'902 Fixture A',dr,'delivered','pending','cash',100,20,120, now());

  -- the column exists and is nullable: an old row carries no invented level
  ASSERT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='driver_obligations'
                    AND column_name='resolution_level' AND is_nullable='YES'),
    '902: driver_obligations.resolution_level is missing or not nullable';

  INSERT INTO public.driver_obligations(id, driver_id, ride_id, order_id, merchant_id, kind, amount, currency, owed_to, due_at, status, settled_at)
    VALUES (ob_old, dr, NULL, o3, m1, 'goods', 100, 'EGP', 'merchant', now(), 'settled', now());
  SELECT resolution_level INTO lvl FROM public.driver_obligations WHERE id = ob_old;
  ASSERT lvl IS NULL, '902: a row settled before this column must keep NULL, got ' || COALESCE(lvl,'null');

  -- a settled row with no recorded level is reported as exactly that, and never
  -- as a fallback: the level is unknown, not default. Both kinds of row land in
  -- this bucket - a settlement older than the column, and a settlement the
  -- delivery trigger charged for an order that had no obligation row yet.
  SELECT rule_state INTO st FROM public._settlements_without_a_configured_rule() q WHERE q.obligation_id = ob_old;
  ASSERT st = 'no_level_recorded', '902: a row with no level must be reported as no_level_recorded, got ' || COALESCE(st,'null');
  SELECT count(*) INTO n FROM public._settlements_without_a_configured_rule() q
   WHERE q.obligation_id = ob_old AND q.rule_state <> 'no_level_recorded';
  ASSERT n = 0, '902: the reconciliation query reported a row with no level as a fallback: ' || n;

  -- ── A: a rule recorded for this merchant settles at that level ──────────
  INSERT INTO public.driver_obligations(id, driver_id, ride_id, order_id, merchant_id, kind, amount, currency, owed_to, due_at, status)
    VALUES (ob_a, dr, NULL, o1, m1, 'goods', 100, 'EGP', 'merchant', now() + interval '2 hours', 'open');
  PERFORM public._749_settle_obligation(ob_a, 'handoff', 100, 100, 0, 0);
  SELECT resolution_level INTO lvl FROM public.driver_obligations WHERE id = ob_a;
  ASSERT lvl = 'account_rule', '902: a settlement under an account rule recorded level ' || COALESCE(lvl,'null');
  -- the level and the money are the same resolution: the posted row carries
  -- the rate the recorded level says answered
  SELECT commission_rate INTO rr FROM public.platform_commissions
   WHERE reference_type = 'order' AND reference_id = o1;
  ASSERT rr = 5, '902: level account_rule recorded but the posted merchant rate is ' || COALESCE(rr::text,'null');
  SELECT count(*) INTO n FROM public._settlements_without_a_configured_rule() q WHERE q.obligation_id = ob_a;
  ASSERT n = 0, '902: the reconciliation query reported a settlement that resolved at a recorded rule';

  -- ── B: no rule for this merchant settles at the platform answer ─────────
  INSERT INTO public.driver_obligations(id, driver_id, ride_id, order_id, merchant_id, kind, amount, currency, owed_to, due_at, status)
    VALUES (ob_b, dr, NULL, o2, m2, 'goods', 100, 'EGP', 'merchant', now() + interval '2 hours', 'open');
  PERFORM public._749_settle_obligation(ob_b, 'handoff', 100, 100, 0, 0);
  SELECT resolution_level INTO lvl FROM public.driver_obligations WHERE id = ob_b;
  ASSERT lvl IN ('platform_rate','platform_rule'),
    '902: a settlement with no merchant rule recorded level ' || COALESCE(lvl,'null');
  -- the level and the money are the same resolution: the posted commission is
  -- the resolved rate applied to the settled goods total
  SELECT public._resolve_commission_rate('merchant', m2, public._merchant_region(m2)) INTO rr;
  SELECT commission_rate INTO amt FROM public.platform_commissions
   WHERE reference_type = 'order' AND reference_id = o2;
  ASSERT amt = rr,
    '902: level ' || lvl || ' recorded but the posted merchant rate is ' || COALESCE(amt::text,'null') ||
    ' against the resolved ' || COALESCE(rr::text,'null');

  -- a configured row that went inactive while a settlement fell back IS reported
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active,description)
    VALUES ('account_type','merchant',3,'EGP', CURRENT_DATE - 10, false, '902 fixture inactive');
  SELECT count(*) INTO n FROM public._settlements_without_a_configured_rule() q WHERE q.obligation_id = ob_b;
  ASSERT n = 1, '902: the reconciliation query missed the fallback settlement behind an inactive rule';
  SELECT rule_state INTO st FROM public._settlements_without_a_configured_rule() q WHERE q.obligation_id = ob_b;
  ASSERT st = 'inactive', '902: the reconciliation query called the rule ' || COALESCE(st,'null');

  -- a rule that only starts after the settlement is not evidence against it:
  -- the query reads the row that was in force on the settlement's own date
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active,description)
    VALUES ('account_type','merchant',4,'EGP', CURRENT_DATE + 30, true, '902 fixture future');
  SELECT rule_state INTO st FROM public._settlements_without_a_configured_rule() q WHERE q.obligation_id = ob_b;
  ASSERT st = 'inactive', '902: a rule dated after the settlement changed the answer to ' || COALESCE(st,'null');

  -- the same row with the rule active is not reported
  UPDATE public.commission_rules SET is_active = true WHERE description = '902 fixture inactive';
  SELECT count(*) INTO n FROM public._settlements_without_a_configured_rule() q WHERE q.obligation_id = ob_b;
  ASSERT n = 0, '902: the reconciliation query reported a settlement whose rule is usable';

  -- ── The path that creates the debit records the level ───────────────────
  -- A direct order's merchant commission is charged by _direct_commission_post,
  -- not by the poster, so the settlement prices nothing and has no level of its
  -- own to record. If that path records none, the obligation is settled with no
  -- provenance and no other call can supply it (review on #760). Asserted on the
  -- bodies because the alternative - a direct-order fixture driven through the
  -- trigger - needs a payment row and a delivery transition to say the same
  -- thing; the migration's own postcheck asserts it again at apply time.
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public._direct_commission_post(uuid)'::regprocedure;
  ASSERT position('_commission_rate_resolution' in v_src) > 0,
    '902: the direct-payment post resolves no level';
  ASSERT position('resolution_level = v_mres->>''level''' in v_src) > 0,
    '902: the direct-payment post does not record the level it charged at';
  ASSERT position('IF public._mwallet_post(o.merchant_id, ''commission'', -v_m, p_order_id, ''order delivered'', NULL) IS NOT NULL THEN' in v_src) > 0,
    '902: the direct-payment post records a level even when the debit already existed';
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)'::regprocedure;
  ASSERT position('COALESCE(v_post->>''merchant_level'', resolution_level)' in v_src) > 0,
    '902: the settlement would overwrite a level the charge already recorded';
END $$;
ROLLBACK;
