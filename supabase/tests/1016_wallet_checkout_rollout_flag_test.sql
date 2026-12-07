-- Run after 1016. Fixtures roll back.
--
-- The filename carries the migration's own number because this is that migration's canonical
-- test, which is the case tool/test_number_collisions.txt's header carves out: a file that is
-- NOT a migration's canonical test is the one that takes a different number and names the
-- migration it covers. 1016 is free on every ref, so nothing has to move.
--
-- The switch exists so the checkout wallet tile and every top-up entry read one answer instead of
-- two constants that drift. What the test proves: it is off out of the box, the key is recorded as
-- false rather than left to its absence, flipping the key flips the answer, an absent key reads
-- false (fail-closed), and the surface is one boolean question - authenticated can ask it, anon
-- cannot, and nothing else about the settings row leaks through it.
BEGIN;
DO $$
DECLARE
  v_val boolean;
  v_flags jsonb;
  v_json jsonb;
  v_blocked boolean;
  v_err text;
BEGIN
  -- 1. off by default
  SELECT public.wallet_checkout_enabled() INTO v_val;
  IF v_val IS NOT FALSE THEN
    RAISE EXCEPTION '1016: the switch reads % on a fresh database, expected false', v_val;
  END IF;

  -- 2. the decision is recorded, not implied by a missing key
  SELECT feature_flags INTO v_flags FROM public.platform_settings WHERE id = 'default';
  IF (v_flags->>'wallet_checkout') IS DISTINCT FROM 'false' THEN
    RAISE EXCEPTION '1016: the flag row says wallet_checkout is %, expected the string false', COALESCE(v_flags->>'wallet_checkout', '<absent>');
  END IF;

  -- 3. flipping the key flips the answer, with no redeploy
  UPDATE public.platform_settings
     SET feature_flags = feature_flags || '{"wallet_checkout": true}'::jsonb
   WHERE id = 'default';
  SELECT public.wallet_checkout_enabled() INTO v_val;
  IF v_val IS NOT TRUE THEN
    RAISE EXCEPTION '1016: the switch reads % after the key was set true', v_val;
  END IF;

  -- 4. fail-closed: a missing key is off, not on and not an error
  UPDATE public.platform_settings
     SET feature_flags = feature_flags - 'wallet_checkout'
   WHERE id = 'default';
  SELECT public.wallet_checkout_enabled() INTO v_val;
  IF v_val IS NOT FALSE THEN
    RAISE EXCEPTION '1016: the switch reads % with the key absent, expected false', v_val;
  END IF;

  -- put the row back the way the migration left it
  UPDATE public.platform_settings
     SET feature_flags = feature_flags || '{"wallet_checkout": false}'::jsonb
   WHERE id = 'default';

  -- 5. one boolean question: authenticated can ask it, anon cannot
  IF has_function_privilege('anon', 'public.wallet_checkout_enabled()', 'EXECUTE') THEN
    RAISE EXCEPTION '1016: anon can execute wallet_checkout_enabled';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.wallet_checkout_enabled()', 'EXECUTE') THEN
    RAISE EXCEPTION '1016: authenticated cannot execute wallet_checkout_enabled';
  END IF;

  -- 6. it answers a boolean, not the settings row
  SELECT to_jsonb(public.wallet_checkout_enabled()) INTO v_json;
  IF jsonb_typeof(v_json) <> 'boolean' THEN
    RAISE EXCEPTION '1016: the surface returned % instead of a boolean', jsonb_typeof(v_json);
  END IF;
  -- 7. the close direction refuses while a customer holds money, and names the total.
  --    Fixtures seed balances the way every other wallet test does, under 410's ledger flag;
  --    the whole file rolls back, so none of this survives the run.
  -- EGP only: 606's wallets_currency_egp_check allows nothing else. The guard groups by the
  -- row's own currency so the refusal stays honest if that constraint is ever widened; today
  -- that means one group.
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  INSERT INTO public.wallets (user_id, balance, currency) VALUES
    (gen_random_uuid(), 250.00, 'EGP'),
    (gen_random_uuid(),  12.50, 'EGP'),
    (gen_random_uuid(),   0.00, 'EGP'),
    (gen_random_uuid(),  -5.00, 'EGP');
  PERFORM set_config('delwaqty.ledger_write', 'off', true);

  UPDATE public.platform_settings
     SET feature_flags = feature_flags || '{"wallet_checkout": true}'::jsonb
   WHERE id = 'default';

  v_blocked := false; v_err := NULL;
  BEGIN
    UPDATE public.platform_settings
       SET feature_flags = feature_flags || '{"wallet_checkout": false}'::jsonb
     WHERE id = 'default';
  EXCEPTION WHEN OTHERS THEN
    v_blocked := true; v_err := SQLERRM;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION '1016: the switch was closed while 262.50 sat in customer wallets';
  END IF;
  IF position('2 customer wallet' in v_err) = 0 THEN
    RAISE EXCEPTION '1016: the refusal does not say how many wallets hold money (zero and negative balances are not money): %', v_err;
  END IF;
  IF position('262.50 EGP' in v_err) = 0 THEN
    RAISE EXCEPTION '1016: the refusal does not name the outstanding total in the currency the wallet row carries: %', v_err;
  END IF;
  SELECT public.wallet_checkout_enabled() INTO v_val;
  IF v_val IS NOT TRUE THEN
    RAISE EXCEPTION '1016: the refused close still moved the switch, it reads %', v_val;
  END IF;

  -- 8. deleting the key is a close too, because a missing key reads false by design
  v_blocked := false; v_err := NULL;
  BEGIN
    UPDATE public.platform_settings
       SET feature_flags = feature_flags - 'wallet_checkout'
     WHERE id = 'default';
  EXCEPTION WHEN OTHERS THEN
    v_blocked := true; v_err := SQLERRM;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION '1016: the switch was closed by deleting the key while customers held money';
  END IF;
  IF position('262.50 EGP' in v_err) = 0 THEN
    RAISE EXCEPTION '1016: the refused key deletion does not name the outstanding total: %', v_err;
  END IF;

  -- 9. an unrelated write to the same row passes while the switch is open
  UPDATE public.platform_settings
     SET feature_flags = feature_flags || '{"_test_unrelated": true}'::jsonb
   WHERE id = 'default';
  SELECT public.wallet_checkout_enabled() INTO v_val;
  IF v_val IS NOT TRUE THEN
    RAISE EXCEPTION '1016: writing another flag closed the wallet switch, it reads %', v_val;
  END IF;

  -- 10. once the balances are settled, the close goes through - and a negative balance is not
  --     money to settle, so it does not keep the switch open
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  UPDATE public.wallets SET balance = 0 WHERE balance > 0;
  PERFORM set_config('delwaqty.ledger_write', 'off', true);
  UPDATE public.platform_settings
     SET feature_flags = feature_flags || '{"wallet_checkout": false}'::jsonb
   WHERE id = 'default';
  SELECT public.wallet_checkout_enabled() INTO v_val;
  IF v_val IS NOT FALSE THEN
    RAISE EXCEPTION '1016: the switch reads % after the balances were settled and the close was allowed', v_val;
  END IF;

END
$$;
ROLLBACK;
