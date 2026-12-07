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
-- FLIP CONDITION, not a caution: wallet_checkout may be set to true only once a build that
-- contains the checkout wallet tile is the only build installed. The tile reads this switch, so
-- in such a build the tile and every top-up entry turn on together in one instant. An older
-- build has neither the tile nor the client gate, so flipping the key while one is installed
-- opens top-up with nothing able to spend it - the trap in the worse direction. 'The tile is in
-- the repo' is not the condition; 'no installed build lacks it' is.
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

-- THE CLOSE GUARD
--   A one-way door opens in both directions. Turning this switch on lets customers put money in;
--   turning it off again would leave every balance already sitting in public.wallets unspendable,
--   and there is no exit for it: nothing in the customer app calls withdrawal_requests - the only
--   callers are the admin page and the merchant payouts API - and a refund credits the wallet
--   rather than draining it. Money would have entered by transfer with no way out except spending,
--   which the close has just closed. So the close direction refuses while any customer holds a
--   positive balance, and the refusal names the outstanding total, because a refusal that says
--   what is owed is a lock the owner can open and a refusal that does not is a wall.
--
--   It is a trigger on public.platform_settings rather than a function the admin page has to
--   remember to call, because the key is flipped by hand-written SQL as well as by the admin page.
--   A guard that only one write path obeys is not a guard.
--
--   What counts as a close: the key reading true before the update and not reading true after it.
--   That covers writing false and deleting the key, since a missing key reads false by design.
--   Every other update to the row, including one that sets a different column or a different
--   flag, passes through untouched.
--
--   The total it names is grouped by the currency on the wallet row, and 606 makes EGP the only
--   currency a wallet can hold today (wallets_currency_egp_check), so in practice there is one
--   group. The grouping is there for the day that constraint is widened, not for today.
--
--   What it does not do: it does not refund, transfer or move a piastre. Settling a balance is the
--   owner's manual transfer back plus an admin debit on the wallet, exactly what a refund is
--   today. A customer-initiated withdrawal is a feature of its own and is not built here.

CREATE OR REPLACE FUNCTION public._wallet_checkout_close_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $guard$
DECLARE
  v_open_before boolean;
  v_open_after  boolean;
  v_wallets     integer;
  v_totals      text;
BEGIN
  v_open_before := COALESCE(OLD.feature_flags->>'wallet_checkout', 'false') = 'true';
  v_open_after  := COALESCE(NEW.feature_flags->>'wallet_checkout', 'false') = 'true';
  IF NOT v_open_before OR v_open_after THEN
    RETURN NEW;
  END IF;

  WITH b AS (
    SELECT currency, count(*) AS n, sum(balance) AS total
      FROM public.wallets
     WHERE balance > 0
     GROUP BY currency
  )
  SELECT COALESCE(sum(n), 0),
         string_agg(to_char(total, 'FM999999990.00') || ' ' || currency, ', ' ORDER BY currency)
    INTO v_wallets, v_totals
    FROM b;

  IF v_wallets = 0 THEN
    RETURN NEW;
  END IF;

  RAISE EXCEPTION '1016: wallet_checkout stays on - % customer wallet(s) hold %, and no customer can withdraw it. Settle those balances first (manual transfer back plus an admin debit), then close the switch.', v_wallets, v_totals;
END
$guard$;

REVOKE ALL ON FUNCTION public._wallet_checkout_close_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS wallet_checkout_close_guard ON public.platform_settings;
CREATE TRIGGER wallet_checkout_close_guard
  BEFORE UPDATE ON public.platform_settings
  FOR EACH ROW
  EXECUTE FUNCTION public._wallet_checkout_close_guard();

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
  IF to_regprocedure('public._wallet_checkout_close_guard()') IS NULL THEN
    RAISE EXCEPTION '1016: the close guard function was not created';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'wallet_checkout_close_guard'
                    AND tgrelid = 'public.platform_settings'::regclass
                    AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1016: the close guard trigger is not on platform_settings';
  END IF;
  IF has_function_privilege('authenticated', 'public._wallet_checkout_close_guard()', 'EXECUTE') THEN
    RAISE EXCEPTION '1016: a client can execute the close guard directly';
  END IF;
END
$postcheck$;
