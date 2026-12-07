-- Rollback of 1016_wallet_checkout_rollout_flag.
--
-- Drops the client-readable switch and takes the key back out of the flag row, so the state is
-- the one before this file: no key, no function. Removing the key rather than setting it false is
-- deliberate - a leftover false key would look like a decision someone made, and the next person
-- flipping it would not know whether the surfaces that read it still exist.
--
-- If the key is absent already, the UPDATE is a no-op and the notice says so. Nothing else in the
-- database reads this key, so no other object needs restoring.
--
-- The close guard comes off first, on purpose. Removing the key is a close in the guard's eyes, and
-- a rollback that the guard it is removing refuses is a rollback that cannot run. Order matters:
-- drop the trigger, drop its function, then take the key out.
--
-- What the rollback does NOT check: whether customers are holding wallet balances. A close refuses
-- while they are, but a rollback must never be blocked, so it does not. That makes settling the
-- balances the operator's job before rolling this back, for the same reason the close guard exists:
-- with the switch gone the tile and every top-up entry go with it, and a balance left in
-- public.wallets has no way out. Settle first, then roll back.
DO $rollback$
DECLARE
  v_had boolean;
BEGIN
  DROP TRIGGER IF EXISTS wallet_checkout_close_guard ON public.platform_settings;
  DROP FUNCTION IF EXISTS public._wallet_checkout_close_guard();

  SELECT feature_flags ? 'wallet_checkout' INTO v_had FROM public.platform_settings WHERE id = 'default';
  IF v_had THEN
    UPDATE public.platform_settings
       SET feature_flags = feature_flags - 'wallet_checkout'
     WHERE id = 'default';
    RAISE NOTICE '1016 rolled back: wallet_checkout removed from the flag row';
  ELSE
    RAISE NOTICE '1016 rolled back: wallet_checkout was not in the flag row';
  END IF;

  DROP FUNCTION IF EXISTS public.wallet_checkout_enabled();
END
$rollback$;
