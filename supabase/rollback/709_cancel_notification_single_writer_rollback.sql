-- 709 rollback: restore the duplicate notification + raw reason codes +
-- the 'en' language default. Reverse of the 709 migration (same 617
-- pattern, swapped pat/rep). Notifications already sent stay sent.
DO $do709a_rb$
DECLARE
  v_def text; v_new text; v_cnt int;
  v_pat text := $$  -- 709: the notify_order_events trigger is the single writer of the
  -- cancel notification (503 precedent for cancel_order). This insert
  -- duplicated it: two pushes in the same second, the Arabic generic one
  -- without a reason and the trigger's localized one with it. The
  -- refund/coupon sentences move into the trigger (OLD row).$$;
  v_rep text := $$  v_short := right(p_order_id::text, 6);
  insert into public.notifications (user_id, title, body, type, data, send_push)
  values (v_order.user_id,
          'المتجر اعتذر عن طلبك',
          'المتجر اعتذر عن تنفيذ الطلب رقم ' || v_short || '.' ||
            case when v_order.payment_status = 'paid'
                 then ' رجّعنا فلوسك كاملة في محفظتك.' else '' end ||
            case when v_order.coupon_id is not null
                 then ' والكوبون اللي استخدمته رجعلك تاني.' else '' end,
          'order',
          jsonb_build_object('order_id', p_order_id, 'status', 'cancelled',
                             'reason', 'merchant_rejected'),
          true);$$;
  v_pat2 text := $$  v_order public.orders%rowtype;
begin$$;
  v_rep2 text := $$  v_order public.orders%rowtype;
  v_short text;
begin$$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'merchant_reject_order';
  IF v_def IS NULL THEN RAISE EXCEPTION '709rb/a: merchant_reject_order not found'; END IF;
  v_cnt := (length(v_def) - length(replace(v_def, v_pat, ''))) / length(v_pat);
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '709rb/a: merchant_reject_order 709 comment changed, expected 1 got %', v_cnt;
  END IF;
  v_new := replace(v_def, v_pat, v_rep);
  v_cnt := (length(v_new) - length(replace(v_new, v_pat2, ''))) / length(v_pat2);
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '709rb/a: merchant_reject_order declare block changed, expected 1 got %', v_cnt;
  END IF;
  v_new := replace(v_new, v_pat2, v_rep2);
  EXECUTE v_new;
END $do709a_rb$;

DO $do709b_rb$
DECLARE
  v_def text; v_new text; v_cnt int;
  v_pat_ar text := $$        -- 709: localize the customer cancel-reason codes (the app sends
        -- 'changed_mind' etc.; the push must not echo the raw code), and
        -- keep the refund/coupon sentences the merchant-reject RPC used
        -- to add (OLD row: the payment/coupon state before the cancel).
        v_ba := CASE WHEN NEW.cancelled_by = 'admin' THEN U&'\0627\062A\0623\0633\0641\0646\0627\060C \0627\0644\0637\0644\0628 \0627\062A\0644\063A\0649'
                     ELSE COALESCE(NULLIF(CASE NEW.cancelled_reason
                       WHEN 'changed_mind' THEN U&'\063A\064A\0631\062A \0631\0623\064A\064A'
                       WHEN 'wrong_address' THEN U&'\062A\0645 \0625\062F\062E\0627\0644 \0639\0646\0648\0627\0646 \062E\0627\0637\0626'
                       WHEN 'other' THEN U&'\0633\0628\0628 \0622\062E\0631'
                       ELSE NEW.cancelled_reason END, ''), U&'\0627\062A\0623\0633\0641\0646\0627\060C \0627\0644\0637\0644\0628 \0627\062A\0644\063A\0649') END
               || CASE WHEN OLD.payment_status = 'paid' THEN U&' \0631\062C\0651\0639\0646\0627 \0641\0644\0648\0633\0643 \0643\0627\0645\0644\0629 \0641\064A \0645\062D\0641\0638\062A\0643.' ELSE '' END
               || CASE WHEN OLD.coupon_id IS NOT NULL THEN U&' \0648\0627\0644\0643\0648\0628\0648\0646 \0627\0644\0644\064A \0627\0633\062A\062E\062F\0645\062A\0647 \0631\062C\0639\0644\0643 \062A\0627\0646\064A.' ELSE '' END;$$;
  v_rep_ar text := $$        v_ba := CASE WHEN NEW.cancelled_by = 'admin' THEN U&'\0627\062A\0623\0633\0641\0646\0627\060C \0627\0644\0637\0644\0628 \0627\062A\0644\063A\0649'
                     ELSE COALESCE(NULLIF(NEW.cancelled_reason, ''), U&'\0627\062A\0623\0633\0641\0646\0627\060C \0627\0644\0637\0644\0628 \0627\062A\0644\063A\0649') END;$$;
  v_pat_en text := $$        v_be := CASE WHEN NEW.cancelled_by = 'admin' THEN U&'Sorry, the order was cancelled'
                     ELSE COALESCE(NULLIF(CASE NEW.cancelled_reason
                       WHEN 'changed_mind' THEN 'Changed my mind'
                       WHEN 'wrong_address' THEN 'Wrong address entered'
                       WHEN 'other' THEN 'Other reason'
                       ELSE NEW.cancelled_reason END, ''), U&'Sorry, the order was cancelled') END
               || CASE WHEN OLD.payment_status = 'paid' THEN ' We refunded your money in full to your wallet.' ELSE '' END
               || CASE WHEN OLD.coupon_id IS NOT NULL THEN ' And the coupon you used is back to you.' ELSE '' END;$$;
  v_rep_en text := $$        v_be := CASE WHEN NEW.cancelled_by = 'admin' THEN U&'Sorry, the order was cancelled'
                     ELSE COALESCE(NULLIF(NEW.cancelled_reason, ''), U&'Sorry, the order was cancelled') END;$$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'notify_order_events';
  IF v_def IS NULL THEN RAISE EXCEPTION '709rb/b: notify_order_events not found'; END IF;
  v_cnt := (length(v_def) - length(replace(v_def, v_pat_ar, ''))) / length(v_pat_ar);
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '709rb/b: notify_order_events Arabic cancel body changed, expected 1 got %', v_cnt;
  END IF;
  v_new := replace(v_def, v_pat_ar, v_rep_ar);
  v_cnt := (length(v_new) - length(replace(v_new, v_pat_en, ''))) / length(v_pat_en);
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '709rb/b: notify_order_events English cancel body changed, expected 1 got %', v_cnt;
  END IF;
  v_new := replace(v_new, v_pat_en, v_rep_en);
  EXECUTE v_new;
END $do709b_rb$;

ALTER TABLE public.users ALTER COLUMN language SET DEFAULT 'en';

NOTIFY pgrst, 'reload schema';
