-- DIAGNOSTIC. THIS FILE MUST NOT MERGE.
--
-- It is written to be RED, and it is red on purpose: it asserts a behaviour this
-- repository does not have. A PR carrying it is a diagnostic PR, and its title says
-- so. Merging it would turn the money-path gate red for every branch behind it while
-- proving nothing this file has not already proved. When the fix lands, delete this
-- file and move these assertions into the merged suite for that migration, under a
-- name that does not say DIAGNOSTIC.
--
-- WHAT IT ASSERTS. That a carried shortfall is still owed after `confirm_handoff`.
-- It does NOT assert that a function raised: a test that passes because something
-- threw passes for the wrong reason, and a guard that refuses everything would pass
-- it too. The control at the end exists for that: an ordinary order's handoff must
-- still settle in full, or the fix broke the door instead of closing it.
--
-- THE DEFECT, and every line of it is in the tree:
--   * 1256 carries a shortfall as a second, open goods obligation for the same order,
--     and 1289's primitive creates that carry with carried_at set (1289:491-495).
--   * confirm_handoff does not return early when the handoff is already both_confirmed
--     (533:490 tests only complaint and resolved), and the remittance QR path sets it
--     both_confirmed at 749:2198.
--   * the block 894 splices into confirm_handoff then selects whichever goods row is
--     open for the order and settles it at its full amount with shortfall 0
--     (894:119-124).
--   * the guard that refuses exactly this sits only in captain_confirm_delivery_code
--     (1286:235-243).
-- So: insurance off, the captain underpays at the remittance QR, the difference is
-- carried as an open 40, and the captain taps confirm_handoff. The 40 settles with
-- settled_via handoff_confirmed and settled_amount 40, and the money is owed by
-- nobody.
--
-- WHY THE CLOSURE CONSTRAINT CANNOT SEE IT. 1289's
-- driver_obligations_closure_attribution_check (1289:291-317) asks a settled row for
-- settled_via, settled_amount, and a resolution only when a difference is left on the
-- row. This door leaves no difference on the row, so the constraint is satisfied
-- precisely because the debt was closed by the wrong door.
--
-- THE PRODUCTION COUNT IS FOUR, NOT THREE. On master three routes can close a carried
-- shortfall with nobody paying: confirm_handoff, which this file proves;
-- admin_settle_for_shop, because the 72-hour sweep at 1174:166 enqueues any open goods
-- row owed to the merchant and the admin tap settles it in full; and merchant_borne,
-- which is a policy loss by the owner's ruling rather than a defect. In production it
-- is four: 1286 is above the applied high-water of 1285, so it is not applied,
-- captain_confirm_delivery_code still settles any open goods row there, and the
-- carried_at column that marks a carry does not exist there to be tested. That
-- sentence is why this is a before-real-orders defect and not a backlog item.
--
-- WHAT THE FIX LOOKS LIKE. Not one route: one rule in one place, every door that
-- closes a goods row refusing when the row carries carried_at. This file does not
-- assert where that rule lives. It asserts the only thing a caller can observe: that
-- the 40 is still owed afterwards.
--
-- UNEXECUTED AS WRITTEN. Nothing in this file has been run. Its red is expected at the
-- tree it was written against (origin/master 30817523f), not observed.
BEGIN;

DO $diag$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_shop_owner uuid := gen_random_uuid();
  v_drv_user uuid := gen_random_uuid();
  v_cust uuid := gen_random_uuid();
  v_shop uuid := gen_random_uuid();
  v_drv uuid := gen_random_uuid();
  v_o_short uuid := gen_random_uuid();
  v_o_plain uuid := gen_random_uuid();
  v_ob_short uuid;
  v_ob_plain uuid;
  v_tok text;
  v_res jsonb;
  v_tap jsonb;
  v_row public.driver_obligations;
  v_carry public.driver_obligations;
  v_carry_id uuid;
  v_state text;
  v_fail text[] := ARRAY[]::text[];
  n integer;
BEGIN
  -- ── fixture ───────────────────────────────────────────────────────────────
  INSERT INTO auth.users(id, email)
  SELECT x, e FROM unnest(
    ARRAY[v_owner, v_shop_owner, v_drv_user, v_cust],
    ARRAY['zzdiag.owner@example.invalid', 'zzdiag.shop@example.invalid',
          'zzdiag.driver@example.invalid', 'zzdiag.customer@example.invalid']) AS t(x, e);

  -- handle_new_user writes the public.users rows; a second insert would be a duplicate
  -- on the email key, so the fields this fixture needs are set and read back instead.
  UPDATE public.users SET role = 'owner', full_name = 'Diagnostic Owner',
         phone = '+20100039901', account_status = 'active' WHERE id = v_owner;
  UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
         username = 'zzdiagshop', phone = '+20100039902', account_status = 'active'
   WHERE id = v_shop_owner;
  UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
         username = 'zzdiagdrv', phone = '+20100039903', account_status = 'active'
   WHERE id = v_drv_user;
  UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
         username = 'zzdiagcust', phone = '+20100039904', account_status = 'active'
   WHERE id = v_cust;

  IF NOT public._is_owner_uid(v_owner) THEN
    RAISE EXCEPTION 'fixture: the toggle user is not an owner, so owner_set_insurance_enabled would refuse it and this file would measure the wrong thing';
  END IF;

  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
  VALUES (v_shop, 'zzdiag-shop', v_shop_owner, 'cafe', 'active');
  INSERT INTO public.drivers(id, user_id, full_name)
  VALUES (v_drv, v_drv_user, 'zzdiag captain');

  IF (SELECT owner_user_id FROM public.merchants WHERE id = v_shop) IS DISTINCT FROM v_shop_owner THEN
    RAISE EXCEPTION 'fixture: the shop is not owned by the user that mints the remittance token';
  END IF;

  -- One cash order with one open goods obligation of 100 the captain owes the shop.
  -- Inserted as delivered: the delivery trigger fires on the transition, not on the
  -- insert, so the obligation is written here and the handoff row comes from it.
  --
  -- The control order is written only after the scan below, on purpose: the remittance
  -- QR path walks every open obligation of that captain at that merchant and settles
  -- them from the token amount, so a second open obligation present at scan time would
  -- be short-paid too and the control would be measuring the defect instead.
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
  VALUES (v_o_short, v_cust, v_shop, v_drv, 'delivered', 'pending', 'cash', 100, 15, 115);

  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
  VALUES (v_drv, v_o_short, v_shop, 'goods', 100, 'merchant', now() - interval '2 hours')
  RETURNING id INTO v_ob_short;

  SELECT count(*) INTO n FROM public.direct_handoffs WHERE order_id = v_o_short;
  IF n <> 1 THEN
    RAISE EXCEPTION 'fixture: the goods obligation created % handoff row(s), not 1, and the door this file tests reads that row', n;
  END IF;

  -- ── the real path that carries a difference: switch off, short-paid scan ──
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.owner_set_insurance_enabled(false, 'diagnostic fixture: switch off');
  PERFORM set_config('role', 'postgres', true);
  IF NOT coalesce((v_res->>'ok')::boolean, false) THEN
    RAISE EXCEPTION 'fixture: the owner could not close the insurance switch: %', v_res::text;
  END IF;

  PERFORM set_config('request.jwt.claim.sub', v_shop_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.merchant_create_remittance_token(60);
  PERFORM set_config('role', 'postgres', true);
  IF NOT coalesce((v_res->>'ok')::boolean, false) THEN
    RAISE EXCEPTION 'fixture: the merchant could not mint a token for 60: %', v_res::text;
  END IF;
  v_tok := v_res->>'token';

  PERFORM set_config('request.jwt.claim.sub', v_drv_user::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.captain_confirm_remittance_qr(v_tok);
  PERFORM set_config('role', 'postgres', true);
  IF NOT coalesce((v_res->>'ok')::boolean, false) THEN
    RAISE EXCEPTION 'fixture: the short-paid scan must complete, it is the door that creates the carry: %', v_res::text;
  END IF;

  -- The precondition the defect needs, stated rather than assumed: a settled row of 60
  -- that carried the other 40, the carry open at 40, and the handoff already confirmed
  -- on both sides, which is what the QR path leaves behind.
  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_ob_short;
  IF v_row.status <> 'settled' OR v_row.settled_amount IS DISTINCT FROM 60
     OR v_row.shortfall_resolution IS DISTINCT FROM 'carried' OR v_row.shortfall_carry_id IS NULL THEN
    RAISE EXCEPTION 'fixture: the scan did not settle 60 and carry 40 (status %, settled_amount %, resolution %, carry %)',
      v_row.status, coalesce(v_row.settled_amount::text, 'null'),
      coalesce(v_row.shortfall_resolution, 'null'), coalesce(v_row.shortfall_carry_id::text, 'null');
  END IF;
  v_carry_id := v_row.shortfall_carry_id;

  SELECT * INTO v_carry FROM public.driver_obligations WHERE id = v_carry_id;
  IF v_carry.status <> 'open' OR v_carry.amount IS DISTINCT FROM 40
     OR v_carry.kind <> 'goods' OR v_carry.owed_to <> 'merchant'
     OR v_carry.order_id IS DISTINCT FROM v_o_short THEN
    RAISE EXCEPTION 'fixture: the carry is not the open 40 for this order (status %, amount %, kind %, owed_to %, order %)',
      v_carry.status, coalesce(v_carry.amount::text, 'null'), v_carry.kind, v_carry.owed_to,
      coalesce(v_carry.order_id::text, 'null');
  END IF;

  SELECT state INTO v_state FROM public.direct_handoffs WHERE order_id = v_o_short;
  IF v_state IS DISTINCT FROM 'both_confirmed' THEN
    RAISE EXCEPTION 'fixture: the scan left the handoff in state %, and this door is only reached from both_confirmed', coalesce(v_state, 'null');
  END IF;

  -- The control order, written after the scan so the token never sees it: one open
  -- goods obligation of 100 with nothing carried, which an ordinary handoff must
  -- settle in full.
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
  VALUES (v_o_plain, v_cust, v_shop, v_drv, 'delivered', 'pending', 'cash', 100, 15, 115);
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
  VALUES (v_drv, v_o_plain, v_shop, 'goods', 100, 'merchant', now() - interval '2 hours')
  RETURNING id INTO v_ob_plain;

  SELECT count(*) INTO n FROM public.direct_handoffs WHERE order_id = v_o_plain;
  IF n <> 1 THEN
    RAISE EXCEPTION 'fixture: the control order has % handoff row(s), not 1', n;
  END IF;
  SELECT state INTO v_state FROM public.direct_handoffs WHERE order_id = v_o_plain;
  IF v_state IS DISTINCT FROM 'pending' THEN
    RAISE EXCEPTION 'fixture: the control handoff starts in state %, not pending', coalesce(v_state, 'null');
  END IF;

  -- ── the defect: the captain taps confirm_handoff on that order ────────────
  PERFORM set_config('request.jwt.claim.sub', v_drv_user::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_tap := public.confirm_handoff(v_o_short);
  PERFORM set_config('role', 'postgres', true);

  SELECT * INTO v_carry FROM public.driver_obligations WHERE id = v_carry_id;
  IF v_carry.status <> 'open' THEN
    v_fail := v_fail || format('the carried 40 is no longer owed after confirm_handoff: the carry row is %s, settled_via %s, settled_amount %s, shortfall %s, and the call answered %s',
      v_carry.status, coalesce(v_carry.settled_via, 'null'),
      coalesce(v_carry.settled_amount::text, 'null'), coalesce(v_carry.shortfall::text, 'null'),
      v_tap::text);
  END IF;

  SELECT count(*) INTO n FROM public.driver_obligations
   WHERE order_id = v_o_short AND kind = 'goods' AND status = 'open';
  IF n <> 1 THEN
    v_fail := v_fail || format('the order must still hold exactly one open goods obligation, the carried 40; it holds %s', n);
  END IF;

  SELECT count(*) INTO n FROM public.driver_obligations
   WHERE order_id = v_o_short AND kind = 'goods' AND status = 'open' AND amount = 40;
  IF n <> 1 THEN
    v_fail := v_fail || format('the open obligation on the order must be the carried 40; %s open row(s) hold 40', n);
  END IF;

  -- The second door must not rewrite what the first one recorded.
  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_ob_short;
  IF v_row.status <> 'settled' OR v_row.settled_amount IS DISTINCT FROM 60 THEN
    v_fail := v_fail || format('the original settlement was rewritten: status %s, settled_amount %s',
      v_row.status, coalesce(v_row.settled_amount::text, 'null'));
  END IF;

  -- ── the control: an ordinary handoff still settles in full ────────────────
  -- A guard that refuses every handoff would satisfy the assertion above and break
  -- every real order, so the door is proved open on an order that carries no debt.
  PERFORM set_config('request.jwt.claim.sub', v_shop_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.confirm_handoff(v_o_plain);
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', v_drv_user::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.confirm_handoff(v_o_plain);
  PERFORM set_config('role', 'postgres', true);

  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_ob_plain;
  IF v_row.status <> 'settled' OR v_row.settled_via IS DISTINCT FROM 'handoff_confirmed'
     OR v_row.settled_amount IS DISTINCT FROM 100 THEN
    v_fail := v_fail || format('the control failed: an ordinary handoff must still settle its 100 in full; got status %s, settled_via %s, settled_amount %s, answer %s',
      v_row.status, coalesce(v_row.settled_via, 'null'),
      coalesce(v_row.settled_amount::text, 'null'), v_res::text);
  END IF;

  IF coalesce(array_length(v_fail, 1), 0) > 0 THEN
    RAISE EXCEPTION 'DIAGNOSTIC carried shortfall closed by confirm_handoff: % expectation(s) failed. %',
      array_length(v_fail, 1), array_to_string(v_fail, ' | ');
  END IF;

  RAISE NOTICE 'DIAGNOSTIC: every expectation passed, so the door now refuses a carried shortfall. Delete this file and move these assertions into the merged suite for the fix; do not merge this file.';
END
$diag$;

ROLLBACK;
