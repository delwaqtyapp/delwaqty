-- 1272_obligation_cause_and_refund_outcome_rollback.sql
--
-- Puts _obligation_reminder_sweep back to 1237's body, removes the three triggers,
-- their functions, and the cause column with its check.
--
-- The body is pinned at the md5 and length 1272 installs, and restored by reversing the
-- two replacements 1272 made, each asserted to appear exactly once. Nothing here
-- rewrites a body it does not recognise.
--
-- The data is not reversed: a waived obligation stays waived and a recorded cause stays
-- recorded. Re-holding a waived row would put back the debt this file's forward
-- migration resolved, and dropping the column discards the causes with it, which is
-- what a rollback of this change means - there is nothing to restore them from.

DO $r1272_body$
DECLARE
  v_def text; v_md5 text; v_len integer;
  v_a1 constant text := $q$    SELECT o.*, d.user_id AS driver_uid,
           -- 1272: an obligation that survives a refund is not an ordinary unpaid
           -- debt, and the reminder has to say why he still owes.
           EXISTS (SELECT 1 FROM public.orders od
                    WHERE od.id = o.order_id AND od.payment_status = 'refunded') AS v_order_refunded
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.due_at < now() AND o.reminded_overdue_at IS NULL AND d.user_id IS NOT NULL
     FOR UPDATE OF o SKIP LOCKED$q$;
  v_b1 constant text := $q$    SELECT o.*, d.user_id AS driver_uid
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.due_at < now() AND o.reminded_overdue_at IS NULL AND d.user_id IS NOT NULL
     FOR UPDATE OF o SKIP LOCKED$q$;
  v_a2 constant text := $q$            'عدّى ميعاد توريد ' || ob.amount::text || ' ' || ob.currency ||
              '. سددها عشان تفضل قادر تاخد طلبات كاش.' ||
              -- 1272: keyed on the refund and on the recorded cause, in two branches.
              -- A refund recorded before the captain's refusal leaves the row open
              -- carrying customer_refused, so a sentence keyed on the refund alone has to
              -- cover that row too - and on a refusal the goods went back to the merchant,
              -- not out with the captain, so it cannot be the delivered wording. The
              -- ordinary pay-it text is for rows with no recorded cause: the platform does
              -- not know why that order was refunded and will not pretend it does.
              CASE WHEN ob.v_order_refunded AND ob.cause = 'customer_refused' THEN
                ' الطلب ده اترجع فلوسه للعميل، والبضاعة رجعت للتاجر، فالمبلغ لسه عليك.'
              WHEN ob.v_order_refunded AND ob.cause IS NOT NULL THEN
                ' الطلب ده اترجع فلوسه للعميل، بس البضاعة خرجت معاك ومحدش دفعها للتاجر — عشان كده المبلغ لسه عليك.'
              ELSE '' END,$q$;
  v_b2 constant text := $q$            'عدّى ميعاد توريد ' || ob.amount::text || ' ' || ob.currency ||
              '. سددها عشان تفضل قادر تاخد طلبات كاش.',$q$;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._obligation_reminder_sweep()'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'b086f5751546e81883cac371a34cbde6' OR v_len IS DISTINCT FROM 3123 THEN
    RAISE EXCEPTION 'rollback 1272 pins the installed _obligation_reminder_sweep body at md5 b086f5751546e81883cac371a34cbde6 length 3123; the installed body is md5 % length %. Read the difference before rolling back.', v_md5, v_len;
  END IF;

  v_def := pg_get_functiondef('public._obligation_reminder_sweep()'::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION 'rollback 1272: anchor 1 (the refunded-order flag) does not appear exactly once in the installed body';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION 'rollback 1272: anchor 2 (the refunded-order sentence) does not appear exactly once in the installed body';
  END IF;
  v_def := replace(v_def, v_a1, v_b1);
  v_def := replace(v_def, v_a2, v_b2);
  EXECUTE v_def;
END
$r1272_body$;

DROP TRIGGER IF EXISTS obligations_on_order_refunded ON public.orders;
DROP TRIGGER IF EXISTS delivery_incidents_cause_customer_refused ON public.delivery_incidents;
DROP TRIGGER IF EXISTS driver_obligations_cause_default ON public.driver_obligations;

DROP FUNCTION IF EXISTS public._obligations_on_order_refunded();
DROP FUNCTION IF EXISTS public._obligation_cause_customer_refused();
DROP FUNCTION IF EXISTS public._obligation_cause_default();

ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_cause_check;
ALTER TABLE public.driver_obligations DROP COLUMN IF EXISTS cause;

DO $r1272_pc$
DECLARE v_md5 text; v_len integer; v_left integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._obligation_reminder_sweep()'::regprocedure;
  IF v_md5 IS DISTINCT FROM '429c234ef450ec6394ca6ffd7b6b68e3' OR v_len IS DISTINCT FROM 1820 THEN
    RAISE EXCEPTION 'rollback 1272 postcheck: _obligation_reminder_sweep is not back to 1237''s body (installed md5 % length %)', v_md5, v_len;
  END IF;

  SELECT count(*)::integer INTO v_left FROM pg_trigger
   WHERE NOT tgisinternal
     AND tgname IN ('obligations_on_order_refunded','delivery_incidents_cause_customer_refused','driver_obligations_cause_default');
  IF v_left <> 0 THEN
    RAISE EXCEPTION 'rollback 1272 postcheck: % trigger(s) of this file are still installed', v_left;
  END IF;

  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'driver_obligations' AND column_name = 'cause') THEN
    RAISE EXCEPTION 'rollback 1272 postcheck: driver_obligations.cause still exists';
  END IF;
END
$r1272_pc$;
