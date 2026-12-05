-- 820: the rate comes from commission_rates, an individual override is honoured end to end through
-- get_commission_rate (which takes a users.id and must translate to drivers.id), no write can
-- leave the resolver without its platform fallback, and the port from commission_rules left
-- nothing behind. Sections M-O cover the port and the precedence ruling. Fixtures roll back.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  du2 uuid := gen_random_uuid();
  d2 uuid := gen_random_uuid();
  mu uuid := gen_random_uuid();
  su uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  sp1 uuid := gen_random_uuid();
  n int; v numeric; vj jsonb; caught boolean; v_cat numeric;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (o, o::text||'@example.invalid'), (du, du::text||'@example.invalid'),
    (du2, du2::text||'@example.invalid');
  INSERT INTO public.users(id,email,role,full_name) VALUES
    (o, o::text||'@example.invalid','owner','820 owner'),
    (du, du::text||'@example.invalid','driver','820 captain'),
    (du2, du2::text||'@example.invalid','driver','820 captain two');
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active)
    VALUES (d1, du, '820 captain', 'approved', true, true),
           (d2, du2, '820 captain two', 'approved', true, true);
  INSERT INTO auth.users(id,email) VALUES (mu, mu::text||'@example.invalid'), (su, su::text||'@example.invalid');
  INSERT INTO public.users(id,email,role,full_name) VALUES
    (mu, mu::text||'@example.invalid','merchant','820 store owner'),
    (su, su::text||'@example.invalid','provider','820 provider');
  INSERT INTO public.merchants(id,owner_user_id,name) VALUES (m1, mu, '820 store');
  INSERT INTO public.service_providers(id,user_id,name,category_type) VALUES (sp1, su, '820 provider','plumbing');

  -- A. the driver rate comes from commission_rates
  v := public.get_commission_rate('driver', NULL, du);
  ASSERT v = (SELECT rate_pct FROM public.commission_rates
               WHERE scope='platform' AND entity_type='driver' AND entity_id IS NULL),
    '820 A: the driver rate must come from commission_rates, got '||COALESCE(v::text,'null');

  -- B. the trap: an individual override is honoured end to end through get_commission_rate,
  --    which is handed a users.id and must translate it to drivers.id. A broken translation does
  --    not fail, it returns the platform rate, so this is the assertion that catches it.
  INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, reason)
  VALUES ('individual','driver', d1, 12.5, o, '[820] captain override');
  v := public.get_commission_rate('driver', NULL, du);
  ASSERT v = 12.5, '820 B: the captain override must win through get_commission_rate, got '||COALESCE(v::text,'null');

  -- C. a type with no rate keeps the historical NULL contract
  v := public.get_commission_rate('customer', NULL, du);
  ASSERT v IS NULL, '820 C: customer must still return NULL, got '||COALESCE(v::text,'null');

  -- D. the platform fallback cannot be deleted
  caught := false;
  BEGIN
    EXECUTE 'SET CONSTRAINTS ALL IMMEDIATE';
    DELETE FROM public.commission_rates WHERE scope='platform' AND entity_type='driver' AND entity_id IS NULL;
    EXECUTE 'SET CONSTRAINTS ALL DEFERRED';
  EXCEPTION WHEN check_violation THEN
    caught := true;
    EXECUTE 'SET CONSTRAINTS ALL DEFERRED';
  END;
  ASSERT caught, '820 D: deleting the platform driver rate must be refused';

  -- E. the table cannot be emptied once it has rows
  caught := false;
  BEGIN
    EXECUTE 'SET CONSTRAINTS ALL IMMEDIATE';
    DELETE FROM public.commission_rates;
    EXECUTE 'SET CONSTRAINTS ALL DEFERRED';
  EXCEPTION WHEN check_violation THEN
    caught := true;
    EXECUTE 'SET CONSTRAINTS ALL DEFERRED';
  END;
  ASSERT caught, '820 E: emptying commission_rates must be refused';

  -- F. an entity type with no rows at all is not required
  vj := public._commission_rate_guarantee_sweep();
  ASSERT NOT (vj->'missing' ? 'shop'), '820 F: shop has no rows and must not be reported, got '||vj::text;
  ASSERT NOT (vj->'missing' ? 'service'), '820 F: service has no rows and must not be reported, got '||vj::text;

  -- G. the sweep finds a fallback that disappeared without a write the trigger saw, and dedupes
  ALTER TABLE public.commission_rates DISABLE TRIGGER commission_rates_guarantee;
  DELETE FROM public.commission_rates WHERE scope='platform' AND entity_type='driver' AND entity_id IS NULL;
  ALTER TABLE public.commission_rates ENABLE TRIGGER commission_rates_guarantee;

  vj := public._commission_rate_guarantee_sweep();
  ASSERT vj->'missing' ? 'driver', '820 G: the sweep must name driver, got '||vj::text;
  ASSERT (vj->>'notified')::int >= 1, '820 G: the sweep must notify the owner, got '||(vj->>'notified');
  vj := public._commission_rate_guarantee_sweep();
  ASSERT (vj->>'notified')::int = 0, '820 G: a second sweep inside the hour must not notify again';
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = o AND type = 'commission_rate_missing' AND data->>'entity_key' = 'driver';
  ASSERT n = 1, '820 G: one notification per key per hour, got '||n;

  -- H. the admin edit path writes the same store the read reads: a rate set through
  --    set_commission_rate is read back through get_commission_rate for a captain with no override
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated', true);
  PERFORM public.set_commission_rate('account_type','driver', 9, NULL, '[820] platform driver via setter');
  PERFORM set_config('role','none', true);
  v := public.get_commission_rate('driver', NULL, du2);
  ASSERT v = 9, '820 H: a platform rate written through set_commission_rate must be read back, got '||COALESCE(v::text,'null');

  -- I. and an individual override written through the setter wins through the read, which proves
  --    both halves of the write path translate users.id to the entity the table keys on
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated', true);
  PERFORM public.set_commission_rate('account', du2::text, 11, NULL, '[820] individual via setter');
  PERFORM set_config('role','none', true);
  v := public.get_commission_rate('driver', NULL, du2);
  ASSERT v = 11, '820 I: an override written through set_commission_rate must win, got '||COALESCE(v::text,'null');
  v := public.get_commission_rate('driver', NULL, du);
  ASSERT v = 12.5, '820 I: the captain with his own override must be unaffected, got '||COALESCE(v::text,'null');


  -- J. a scheduled change does not take effect before its date
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated', true);
  PERFORM public.set_commission_rate('account_type','merchant', 5, CURRENT_DATE + 7, '[820] scheduled merchant');
  PERFORM set_config('role','none', true);
  v := public.get_commission_rate('merchant', NULL, NULL);
  ASSERT v = (SELECT rate_pct FROM public.commission_rates
               WHERE scope='platform' AND entity_type='merchant' AND entity_id IS NULL
                 AND effective_from <= CURRENT_DATE),
    '820 J: a scheduled rate must not take effect before its date, got '||COALESCE(v::text,'null');

  -- K. the list speaks the same vocabulary the write accepts, or the screen edits nothing
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated', true);
  vj := public.list_commission_rules(NULL, false);
  PERFORM set_config('role','none', true);
  ASSERT vj ? 'rules', '820 K: the list must return rules';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(vj->'rules') e
                  WHERE e->>'entity_type' = 'account_type' AND e->>'entity_key' = 'driver'),
    '820 K: a platform driver row must appear as account_type/driver';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(vj->'rules') e
                  WHERE e->>'entity_type' = 'account' AND e->>'entity_key' = du2::text),
    '820 K: an individual override must appear as account/<users.id>';
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(vj->'rules') e
                  WHERE e->>'entity_type' = 'governorate'),
    '820 K: governorate rows stay out of the list';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(vj->'rules') e
                  WHERE e->>'entity_type' = 'account_type' AND e->>'entity_key' = 'merchant'
                    AND (e->>'effective_from')::date > CURRENT_DATE),
    '820 K: a scheduled row must appear in the list with its date';

  -- L. a platform row that has not started yet is not a fallback
  caught := false;
  BEGIN
    EXECUTE 'SET CONSTRAINTS ALL IMMEDIATE';
    UPDATE public.commission_rates SET effective_from = CURRENT_DATE + 30
     WHERE scope='platform' AND entity_type='driver' AND entity_id IS NULL AND effective_from <= CURRENT_DATE;
    EXECUTE 'SET CONSTRAINTS ALL DEFERRED';
  EXCEPTION WHEN check_violation THEN
    caught := true;
    EXECUTE 'SET CONSTRAINTS ALL DEFERRED';
  END;
  ASSERT caught, '820 L: a platform row that has not started yet must not count as the fallback';

  -- M. the port left nothing behind: no in-force per-account override may still sit in
  --    commission_rules, because nothing reads it any more and the captain would silently lose it
  SELECT count(*) INTO n FROM public.commission_rules c
   WHERE c.entity_type = 'account' AND c.is_active
     AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE);
  ASSERT n = 0, '820 M: '||n||' in-force account override(s) remain in commission_rules and would stop applying';

  -- N. the merchant money callers pass the merchant type as the service category; the override must
  --    still win in that shape, which is the one the order and POS paths actually use
  INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, reason)
  VALUES ('individual','merchant', m1, 2.00, o, '[820] merchant override');
  v := public.get_commission_rate('merchant', 'food', mu);
  ASSERT v = 2.00, '820 N: the merchant override must win when the merchant type is passed as the category, got '||COALESCE(v::text,'null');

  -- O. precedence: a negotiated rate is a promise to one person, a category rate is a group default,
  --    so the individual override wins. Asserted against the category value itself, not just the number.
  v_cat := public.get_commission_rate('provider', 'plumbing', su);
  INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, reason)
  VALUES ('individual','service', sp1, 4.50, o, '[820] provider override');
  v := public.get_commission_rate('provider', 'plumbing', su);
  ASSERT v = 4.50, '820 O: the provider individual override must win, got '||COALESCE(v::text,'null');
  ASSERT v_cat IS DISTINCT FROM v, '820 O: the override equals the category rate ('||COALESCE(v_cat::text,'null')||'), so precedence is unproven';

END $$;
ROLLBACK;
