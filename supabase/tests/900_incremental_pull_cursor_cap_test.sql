-- Run after 858, 865, 898 and 900. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 900: the incremental-pull cursor is capped at the server's now(), so a product stamped
-- in the FUTURE cannot make the stock changes that follow it invisible.
--
-- The case, in the order that shows it:
--   1. a product whose updated_at is a day ahead;
--   2. a pull that delivers it - 865 derives the outgoing cursor from the data, so the
--      cursor it hands back is that future instant;
--   3. a real stock write, which stamps now() and therefore lands BEHIND the cursor;
--   4. a pull with that cursor. Without the cap the row fails "updated_at >= cursor" and
--      the stock change never arrives; with the cap the cursor stops at now(), the row is
--      re-delivered until the clock passes it, and the change arrives.
--
-- A future updated_at is only ever produced by an explicit write (an import, a data fix, a
-- backfill): the 898 trigger writes now(), and so does every writer that omits the column.
BEGIN;
DO $$
DECLARE
  own uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  p1 uuid := gen_random_uuid();
  mer2 uuid := gen_random_uuid();
  cur timestamptz;
  r jsonb;
  seen int;
  bad text[] := '{}';
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own, 'z900.owner@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status,latitude,longitude)
    VALUES (mer, 'z900-shop', own, 'food', 'active',30.0444,31.2357);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (mer, '900-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available, updated_at)
    VALUES (p1, mer, 'p1', 10, 100, true, now() - interval '1 hour');
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', own, 'role', 'authenticated')::text, true);

  -- 1 and 2: the future stamp, and the cursor the pull hands back.
  UPDATE public.products SET updated_at = now() + interval '1 day' WHERE id = p1;
  r := public.cashier_sync_pull(mer, NULL, NULL, NULL);
  ASSERT r->>'ok' = 'true', '900 setup: the first pull failed';
  cur := (r->'cursor'->>'products_since')::timestamptz;
  IF cur > now() THEN
    bad := array_append(bad, '900: the pull handed back a cursor ahead of real time: ' || cur);
  END IF;

  -- 3 and 4: the real stock write, and the pull that has to deliver it.
  PERFORM public.set_stock_absolute(p1, 2, NULL);
  r := public.cashier_sync_pull(mer, cur, NULL, NULL);
  SELECT count(*) INTO seen FROM jsonb_array_elements(r->'products') x
   WHERE (x->>'id')::uuid = p1 AND (x->>'stock')::numeric = 2;
  IF seen <> 1 THEN
    bad := array_append(bad, '900: a row stamped in the future hid a later stock change from the pull');
  END IF;

  -- F: an EMPTY, cursorless pull publishes no cursor at all. The cap is a LEAST, and
  -- LEAST ignores NULLs, so without a guard it turns "there was nothing to resume from"
  -- into now() - and a write that was in flight and commits after this pull is then
  -- behind the cursor, with the till persisting an ok cursor and never seeing it. Same
  -- failure as E, from the other side.
  INSERT INTO public.merchants(id, name, owner_user_id, type, status,latitude,longitude)
    VALUES (mer2, 'z900-empty', own, 'food', 'active',30.0444,31.2357);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (mer2, '900-K2', 'core_monthly', true, 'active', 3);
  r := public.cashier_sync_pull(mer2, NULL, NULL, NULL);
  ASSERT r->>'ok' = 'true', '900 F setup: the empty pull failed';
  IF (r->'cursor'->>'products_since') IS NOT NULL THEN
    bad := array_append(bad, 'F: an empty cursorless pull invented a cursor: ' || (r->'cursor'->>'products_since'));
  END IF;

  IF coalesce(array_length(bad, 1), 0) > 0 THEN
    RAISE EXCEPTION '900: % case(s) failed: %', array_length(bad, 1), array_to_string(bad, ' | ');
  END IF;
END $$;
ROLLBACK;
