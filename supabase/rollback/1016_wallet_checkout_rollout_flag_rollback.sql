-- Rollback of 1016_wallet_checkout_rollout_flag.
--
-- Drops the client-readable switch and takes the key back out of the flag row, so the state is
-- the one before this file: no key, no function. Removing the key rather than setting it false is
-- deliberate - a leftover false key would look like a decision someone made, and the next person
-- flipping it would not know whether the surfaces that read it still exist.
--
-- If the key is absent already, the UPDATE is a no-op and the notice says so. Nothing else in the
-- database reads this key, so no other object needs restoring.
DO $rollback$
DECLARE
  v_had boolean;
BEGIN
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
