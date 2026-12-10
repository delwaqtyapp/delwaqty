-- 1293 rollback: the year goes back to 638's price and the six-month plan stays where 638 left it.
--
-- The state this returns to is the one 638 installs - both plans on sale, 480 for six months and 960
-- for twelve - because that is the last state a file in this tree defines. If 638 never ran on this
-- database, the rows were NULL and switched off before 1293, and this file cannot restore that: the
-- price it would have to write is not recorded anywhere, and inventing NULL here would put two
-- plans on sale without a price, which 637 refuses.
--
-- So: this restores the priced-but-wrong state, not the unpriced state. Said plainly rather than
-- guessed at.
--
-- Idempotent. No top-level BEGIN/COMMIT.

DO $c$
BEGIN
  IF to_regclass('public.cashier_plans') IS NULL THEN
    RAISE EXCEPTION '1293 rollback precondition failed: 624 cashier_plans missing';
  END IF;
END
$c$;

UPDATE public.cashier_plans
   SET price_egp = 960, months = 12, is_active = true
 WHERE plan = 'core_annual';

DO $post$
DECLARE
  v_price numeric;
BEGIN
  SELECT price_egp INTO v_price FROM public.cashier_plans WHERE plan = 'core_annual';
  IF v_price IS DISTINCT FROM 960 THEN
    RAISE EXCEPTION '1293 rollback post-check failed: the year is at %, not 960', v_price;
  END IF;
END
$post$;
