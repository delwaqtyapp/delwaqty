-- 1016_wallet_checkout_rollout_flag.sql
--
-- 1016 is the number the merger allocated for this file. The allocation table lives at the end
-- of DEPENDENCIES.txt and this PR adds the rows above 1001 to it.
--
-- WHAT THIS IS
--   One server-owned switch that says "wallet payment is rolled out", read by every surface that
--   offers wallet money: the checkout wallet tile and every top-up entry. It is not a capability
--   probe. A probe would answer yes on production today, because 623 is applied and the server
--   charges a wallet order, and turning that on would reopen top-up into a client that still has
--   no wallet tile - the same trap in the worse direction.
--
-- SHAPE: 672's, the only client-readable surface
--   public.wallet_checkout_enabled() returns boolean, STABLE SECURITY DEFINER, search_path
--   pinned, granted to authenticated, revoked from PUBLIC and anon. It reads
--   public.feature_enabled('wallet_checkout'); platform_settings itself stays admin-only, so
--   this function is the whole client-readable surface, one question with a boolean answer.
--
--   Fail-closed twice over: feature_enabled answers false for a key it cannot read, and this
--   file writes the key as false rather than relying on its absence. A key that is missing and a
--   key that is false both read as "off", so a half-applied deploy cannot turn wallet payment on.
--
-- WHY THE SERVER DOES NOT ALSO REFUSE WALLET ORDERS HERE
--   673 enforces its flag inside create_order as well. Doing that here would mean this file
--   rebuilding create_order, which 1012 is already rebuilding, and the two would then have to
--   land in a fixed order or refuse each other. More to the point, this flag means "the client
--   offers wallet payment"; a server that refused a wallet order while the client showed no tile
--   is the trap from the other side. The server-side refusal belongs with the contract that drops
--   1012's default, once both surfaces read this switch.
--
-- THE BUILD CONDITION, next to that caveat because it is the same kind of fact
--   wallet_checkout may be flipped to true only once a build containing the checkout wallet tile
--   is the only build installed. Not once the tile exists in the repository. An older build carries
--   neither the tile nor the top-up gate, so with the flag on it would still offer a top-up into a
--   wallet nothing in that build can spend. The flip is the moment both surfaces open together, and
--   the tile shipping with the flag read at runtime is what makes that instant safe: the client
--   reads this function and stays false on any error, so a build without the migration behind it
--   stays off rather than guessing.
--
-- THE MULTI-STORE CAVEAT, for whoever reads this next
--   The same machinery opens the multi-store cart, and that switch is off in production because
--   the key is absent from platform_settings.feature_flags rather than set to false: turning it
--   on is one key in that jsonb. The client's per-store total mirror therefore has to be exact
--   BEFORE that key is written, not after. With the mirror wrong, 1012's total check refuses
--   every grouped checkout - a money path protected into an outage.

DO $migration$
DECLARE
  v_flags jsonb;
BEGIN
  IF to_regprocedure('public.feature_enabled(text)') IS NULL THEN
    RAISE EXCEPTION '1016 aborted: feature_enabled(text) is not installed, so this file is being applied to a database it was not written against';
  END IF;
  SELECT feature_flags INTO v_flags FROM public.platform_settings WHERE id = 'default';
  IF v_flags IS NULL THEN
    RAISE EXCEPTION '1016 aborted: there is no platform_settings row with id = default, so there is nowhere to record the switch';
  END IF;
  IF v_flags ? 'wallet_checkout' THEN
    RAISE NOTICE '1016: wallet_checkout is already set to %; leaving it as it is', v_flags->>'wallet_checkout';
  ELSE
    UPDATE public.platform_settings
       SET feature_flags = COALESCE(feature_flags, '{}'::jsonb) || jsonb_build_object('wallet_checkout', false)
     WHERE id = 'default';
  END IF;
END
$migration$;

CREATE OR REPLACE FUNCTION public.wallet_checkout_enabled()
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $flag$
  SELECT public.feature_enabled('wallet_checkout');
$flag$;
REVOKE ALL ON FUNCTION public.wallet_checkout_enabled() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wallet_checkout_enabled() TO authenticated;

DO $postcheck$
DECLARE
  v_val boolean;
BEGIN
  IF to_regprocedure('public.wallet_checkout_enabled()') IS NULL THEN
    RAISE EXCEPTION '1016: wallet_checkout_enabled() was not created';
  END IF;
  SELECT public.wallet_checkout_enabled() INTO v_val;
  IF v_val IS DISTINCT FROM false THEN
    RAISE EXCEPTION '1016: the switch does not read false after this file ran, it reads %', v_val;
  END IF;
  IF has_function_privilege('anon', 'public.wallet_checkout_enabled()', 'EXECUTE') THEN
    RAISE EXCEPTION '1016: anon can execute wallet_checkout_enabled';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.wallet_checkout_enabled()', 'EXECUTE') THEN
    RAISE EXCEPTION '1016: authenticated cannot execute wallet_checkout_enabled, so no client can read the switch';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.platform_settings
                  WHERE id = 'default' AND feature_flags ? 'wallet_checkout') THEN
    RAISE EXCEPTION '1016: the wallet_checkout key is not in the flag row';
  END IF;
END
$postcheck$;
