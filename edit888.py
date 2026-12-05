import io

p = 'supabase/migrations/888_one_commission_resolver.sql'
s = open(p).read()

# 1. ambiguity guard in the merchant user-id branch
old = """    ELSIF v_user IS NOT NULL THEN
      SELECT m.id INTO v_row FROM public.merchants m
       WHERE m.owner_user_id = v_user ORDER BY m.created_at LIMIT 1;
    END IF;"""
new = """    ELSIF v_user IS NOT NULL THEN
      -- 888: an owner with exactly one shop resolves from the user id. With two
      -- or more, picking one would charge a sale at one shop the other shop's
      -- rate (review on #754), so no shop row is derived: the shop-scoped
      -- levels are skipped, the account, platform or default level answers,
      -- and the level says which. Callers that hold the row - the POS paths
      -- patched below, and settlement through 881 - pass it and keep the
      -- shop's own rate.
      SELECT count(*) INTO v_shops FROM public.merchants m WHERE m.owner_user_id = v_user;
      IF v_shops = 1 THEN
        SELECT m.id INTO v_row FROM public.merchants m WHERE m.owner_user_id = v_user;
      ELSE
        v_row := NULL;
        v_cat := p_service_category;
      END IF;
    END IF;"""
assert s.count(old) == 1, 'guard anchor'
s = s.replace(old, new)

old = """  v_row  uuid := p_entity_id;
  v_gov  uuid := p_governorate_id;"""
new = """  v_row  uuid := p_entity_id;
  v_gov  uuid := p_governorate_id;
  v_shops integer;"""
assert s.count(old) == 1, 'declare anchor'
s = s.replace(old, new)

# 2. POS call sites
anchor = "-- \u2500\u2500 Postcheck: one reader, both tables, no silent rate"
assert s.count(anchor) == 1, 'postcheck header anchor'

pos_block = """-- \u2500\u2500 The POS call sites: they hold the merchant row, so pass it \u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500
-- pos_create_sale and cashier_sync_push both had v_merchant in hand and passed
-- only its owner's user id, which the resolver can no longer use to pick a shop
-- when the owner has more than one. They pass the row now, so each shop keeps
-- its own rate instead of falling back to the platform level. A body that no
-- longer carries the line exactly once fails here rather than being
-- half-patched.
DO $pos$
DECLARE
  v_sig text;
  v_def text;
  v_a constant text := $q$v_rate := public.get_commission_rate('merchant', v_merchant.type, v_merchant.owner_user_id);$q$;
  v_r constant text := $q$v_rate := public._resolve_commission_rate('merchant', v_merchant.id, NULL);$q$;
  v_n int;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY['pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text)',
                               'cashier_sync_push(uuid,jsonb,uuid,text)'] LOOP
    v_def := pg_get_functiondef(('public.'||v_sig)::regprocedure);
    IF position('public._resolve_commission_rate(''merchant'', v_merchant.id' in v_def) > 0 THEN
      RAISE NOTICE '888: % already passes the merchant row', v_sig;
      CONTINUE;
    END IF;
    v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
    IF v_n <> 1 THEN
      RAISE EXCEPTION '888: % has % uses of the owner-id commission call, expected exactly 1 (body drifted)', v_sig, v_n;
    END IF;
    EXECUTE replace(v_def, v_a, v_r);
  END LOOP;
END $pos$;

"""
s = s.replace(anchor, pos_block + anchor)

# 3. postcheck additions
old = """  -- and the fail-loud the money path needs is still in the settlement body"""
new = """  -- a merchant resolved from a user id must never derive a shop row by
  -- picking one: with two shops the answer has to come from a level above it
  IF position('ORDER BY m.created_at LIMIT 1' in v_res) > 0 THEN
    v_bad := array_append(v_bad, 'the merchant branch still picks a shop by created_at');
  END IF;
  IF position('v_shops' in v_res) = 0 THEN
    v_bad := array_append(v_bad, 'the merchant branch has no single-shop guard');
  END IF;
  -- the two POS callers pass the row, not the owner id
  IF position('get_commission_rate(''merchant'', v_merchant.type, v_merchant.owner_user_id)' in
              pg_get_functiondef('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text)'::regprocedure)) > 0
     OR position('get_commission_rate(''merchant'', v_merchant.type, v_merchant.owner_user_id)' in
                 pg_get_functiondef('public.cashier_sync_push(uuid,jsonb,uuid,text)'::regprocedure)) > 0 THEN
    v_bad := array_append(v_bad, 'a POS caller still passes only the owner id');
  END IF;
  -- and the fail-loud the money path needs is still in the settlement body"""
assert s.count(old) == 1, 'postcheck fail-loud anchor'
s = s.replace(old, new)

open(p, 'w').write(s)
print('migration edited')
