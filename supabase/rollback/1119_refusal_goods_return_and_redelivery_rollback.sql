-- Rollback for 1119: the returns table, its functions and the redelivery link.
--
-- ORDER: 912 stays installed. This file removes only what 1119 added, and it
-- refuses to run while a return is still open, because dropping the record of
-- goods that are physically with a captain is not a rollback, it is a loss of the
-- only evidence of where they went. Close or resolve them first.
DO $rb1119$
DECLARE v_open integer;
BEGIN
  IF to_regclass('public.goods_returns') IS NULL THEN
    RAISE NOTICE '1119 rollback: nothing to remove';
    RETURN;
  END IF;
  SELECT count(*) INTO v_open FROM public.goods_returns WHERE status = 'returning';
  IF v_open > 0 THEN
    RAISE EXCEPTION '1119 rollback: % return(s) are still open; goods are physically out with a captain and this table is the only record of it. Close them first.', v_open;
  END IF;
END
$rb1119$;

DROP TRIGGER IF EXISTS trg_open_goods_return ON public.delivery_incidents;
DROP FUNCTION IF EXISTS public._open_goods_return();
DROP FUNCTION IF EXISTS public._restock_goods_return(uuid);
DROP FUNCTION IF EXISTS public.merchant_confirm_return(uuid);
DROP FUNCTION IF EXISTS public.link_redelivery(uuid, uuid);
DROP FUNCTION IF EXISTS public.get_return_status(uuid);
DROP FUNCTION IF EXISTS public.set_refusal_return_window(integer);
DROP FUNCTION IF EXISTS public.refusal_return_autoclose_sweep();

ALTER TABLE public.orders DROP COLUMN IF EXISTS redelivery_of;
DROP TABLE IF EXISTS public.goods_returns;
ALTER TABLE public.platform_settings DROP COLUMN IF EXISTS refusal_return_window_hours;

DO $rb1119post$
BEGIN
  IF to_regclass('public.goods_returns') IS NOT NULL THEN
    RAISE EXCEPTION '1119 rollback: goods_returns still exists';
  END IF;
  IF to_regprocedure('public.merchant_confirm_return(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '1119 rollback: a returns function still exists';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='orders' AND column_name='status') THEN
    RAISE EXCEPTION '1119 rollback: the orders table is not what it was';
  END IF;
  RAISE NOTICE '1119 rollback: the returns table, its functions and the redelivery link are gone; 912 is untouched';
END
$rb1119post$;
