-- Rollback of 806 PART A. Refuses to drop the two tables if any compensation
-- or charge row exists: those rows are money records (a paid 10, a collected
-- charge). Drop them by hand after the owner has reconciled them.
-- Step 0: put report_delivery_refusal back to the 393 text (reverse of 806 section 14).
DO $r0$
DECLARE
  v_oid oid := to_regprocedure('public.report_delivery_refusal(uuid,text)');
  v_def text;
  n1 text := $a$  -- 806: a refusal needs a recorded arrival at the customer (captain_arrived_customer).
  if not exists (select 1 from public.rides rr
                  where rr.order_id = p_order_id and rr.driver_id = v_order.driver_id
                    and rr.status not in ('completed','cancelled')
                    and rr.arrived_customer_at is not null) then
    raise exception 'ARRIVAL_NOT_RECORDED';
  end if;

$a$;
  n2 text := $a$  -- 806: the goods are with the captain. No refund, restock or cancel here:
  -- the order goes to 'returning' and closes through merchant_confirm_return
  -- or link_redelivery, each of which calls the finalizer once.
  perform public._refusal_accrue(p_order_id, p_reason);
$a$;
  n3 text := $a$    perform public._refusal_accrue(p_order_id, p_reason);
$a$;
  n4 text := $a$            'الطلب راجع للمحل',
            'العميل رفض استلام الطلب رقم ' || v_short || '. الكابتن راجع بالبضاعة، أكد استلامها لما توصل.',$a$;
  a2 text := $a$  -- 194: shared finalizer (coupon release included since 193's policy).
  perform public._finalize_order_cancel(
    p_order_id, 'customer_refusal', coalesce(p_reason, 'رفض الاستلام'),
    true, true, true, 'system');
$a$;
  a4 text := $a$            'العميل رفض استلام الطلب',
            'تم إلغاء الطلب رقم ' || v_short || ' بسبب رفض العميل الاستلام.',$a$;
BEGIN
  IF v_oid IS NULL THEN RAISE EXCEPTION '806 rollback: report_delivery_refusal missing'; END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('_refusal_accrue' in v_def) = 0 THEN
    RAISE NOTICE '806 rollback: report_delivery_refusal is not patched, nothing to reverse';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, n1, ''))) / length(n1) <> 1
     OR (length(v_def) - length(replace(v_def, n2, ''))) / length(n2) <> 1
     OR (length(v_def) - length(replace(v_def, n3, ''))) / length(n3) <> 1
     OR (length(v_def) - length(replace(v_def, n4, ''))) / length(n4) <> 1 THEN
    RAISE EXCEPTION '806 rollback: report_delivery_refusal drifted since 806; reverse by hand';
  END IF;
  v_def := replace(v_def, n2, a2);
  v_def := replace(v_def, n3, '');
  v_def := replace(v_def, n4, a4);
  v_def := replace(v_def, n1, '');
  EXECUTE v_def;
END $r0$;
DO $rb$
BEGIN
  IF to_regclass('public.captain_refusal_compensation') IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.captain_refusal_compensation) THEN
    RAISE EXCEPTION '806 rollback: captain_refusal_compensation has rows; reconcile them first';
  END IF;
  IF to_regclass('public.customer_charges') IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.customer_charges) THEN
    RAISE EXCEPTION '806 rollback: customer_charges has rows; reconcile them first';
  END IF;
  IF EXISTS (SELECT 1 FROM public.orders WHERE return_status IS NOT NULL OR redelivery_of IS NOT NULL) THEN
    RAISE EXCEPTION '806 rollback: orders carry return/redelivery state; reconcile them first';
  END IF;
END $rb$;
DROP FUNCTION IF EXISTS public.set_refusal_settings(numeric,integer,text,text,integer,integer,text);
DROP FUNCTION IF EXISTS public.get_refusal_status(uuid);
DROP FUNCTION IF EXISTS public.customer_open_refusal_charge(uuid);
DROP FUNCTION IF EXISTS public.owner_waive_refusal_charge(uuid,text);
DROP FUNCTION IF EXISTS public.settle_my_refusal_charge(uuid);
DROP FUNCTION IF EXISTS public.link_redelivery(uuid,uuid);
DROP FUNCTION IF EXISTS public.merchant_confirm_return(uuid);
DROP FUNCTION IF EXISTS public.captain_arrived_customer(uuid);
DROP FUNCTION IF EXISTS public._refusal_accrue(uuid,text);
DROP FUNCTION IF EXISTS public._refusal_strike_no(uuid,uuid);
DROP TABLE IF EXISTS public.customer_charges;
DROP TABLE IF EXISTS public.captain_refusal_compensation;
DROP INDEX IF EXISTS public.orders_redelivery_of_uidx;
ALTER TABLE public.orders DROP COLUMN IF EXISTS redelivery_of;
ALTER TABLE public.orders DROP COLUMN IF EXISTS return_status;
ALTER TABLE public.rides DROP COLUMN IF EXISTS arrived_customer_at;
ALTER TABLE public.platform_settings
  DROP COLUMN IF EXISTS refusal_comp_amount, DROP COLUMN IF EXISTS refusal_free_strikes,
  DROP COLUMN IF EXISTS refusal_window, DROP COLUMN IF EXISTS refusal_comp_bucket,
  DROP COLUMN IF EXISTS arrival_radius_m, DROP COLUMN IF EXISTS arrival_location_max_age_s;
NOTIFY pgrst, 'reload schema';
