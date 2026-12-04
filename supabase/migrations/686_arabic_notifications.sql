-- 686 (R4-CAP-13): notifications arrive in Arabic, with real reasons.
--
-- Live hole, proven on prod 2026-12-04 (Round 4, captain team):
-- notifications arrive in English with raw codes — "Your order was
-- cancelled" with body "changed_mind", "New message" for chat. Two
-- causes:
--   1. notify_order_events (503) pastes orders.cancelled_reason into
--      the notification body verbatim, in BOTH languages. The column
--      holds a stable CODE (changed_mind / wrong_address / other), not
--      display text — so an Arabic user reads "changed_mind".
--   2. users.language DEFAULT 'en', and the app never tells the server
--      which language it uses. _notify_user picks the notification
--      language from users.language, so every user reads as English —
--      even though the app itself already defaults to Arabic and the
--      chat notifier (619) already has Arabic text. The English the
--      users saw was the server's choice, not the app's.
--
-- Fix:
--   * notify_order_events maps the three known cancel codes to AR/EN
--     (same wording as the app's cancelReason* strings); an unknown or
--     empty reason gets the generic text — the same rule 503 already
--     applied to admin cancels: never show untranslated system text.
--     The merchant/driver cancel texts were already proper AR/EN and
--     are untouched, as is 619.
--   * users.language default becomes 'ar' (Egypt-first, matching the
--     app). Existing rows are NOT backfilled: the stored value was
--     never a real preference (nothing ever wrote it), and a blind
--     flip would also flip genuine English users. The app sync below
--     fixes each user on their next launch.
--   * new set_my_language RPC: the caller sets their own language
--     ('ar'/'en' only, anything else is invalid_language). The app
--     calls it from LocaleNotifier — on sign-in, on warm start while
--     signed in, and on every language toggle.
--
-- Pre-image, pinned: the live 503 body was reproduced byte-for-byte
-- from supabase/migrations/503_admin_order_hardening.sql — prosrc md5
-- f3799f95865432daa79362ea29f5b656, length 7625. The gate below aborts on
-- any drift, so this file can never patch a body it was not written
-- against. Security reviewer to confirm the pin against live prod before
-- apply. CREATE OR REPLACE keeps the existing grants (503 set none of
-- its own for this trigger function).
--
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Apply order: after 685. Rollback:
-- supabase/rollback/686_arabic_notifications_rollback.sql.

DO $pre686$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc
          WHERE oid = 'public.notify_order_events()'::regprocedure))
     <> 'f3799f95865432daa79362ea29f5b656' THEN
    RAISE EXCEPTION '686 aborted: notify_order_events pre-image md5 mismatch - re-pin from prod';
  END IF;
END
$pre686$;

ALTER TABLE public.users ALTER COLUMN language SET DEFAULT 'ar';

CREATE OR REPLACE FUNCTION public.set_my_language(p_language text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'unauthenticated');
  END IF;
  IF p_language IS NULL OR lower(btrim(p_language)) NOT IN ('ar', 'en') THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_language');
  END IF;
  UPDATE public.users SET language = lower(btrim(p_language))
   WHERE id = auth.uid();
  RETURN jsonb_build_object('success', true, 'language', lower(btrim(p_language)));
END;
$function$;

REVOKE ALL ON FUNCTION public.set_my_language(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.set_my_language(text) FROM anon;
GRANT EXECUTE ON FUNCTION public.set_my_language(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_my_language(text) TO postgres;
GRANT EXECUTE ON FUNCTION public.set_my_language(text) TO service_role;

CREATE OR REPLACE FUNCTION public.notify_order_events()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner uuid;
  v_driver_uid uuid;
  v_lang text;
  v_ta text; v_ba text; v_te text; v_be text;
  v_cancel_ar text; v_cancel_en text;
BEGIN
  BEGIN
    IF TG_OP = 'INSERT' THEN
      SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = NEW.merchant_id;
      IF v_owner IS NOT NULL THEN
        SELECT COALESCE(language, 'ar') INTO v_lang FROM public.users WHERE id = v_owner;
        INSERT INTO public.notifications
          (user_id, title, body, type, data, deep_link, idempotency_key, sender_id, priority, send_push)
        VALUES
          (v_owner,
           CASE WHEN v_lang = 'en' THEN U&'New order \+01F6CE\FE0F' ELSE U&'\0637\0644\0628 \062C\062F\064A\062F \+01F6CE\FE0F' END,
           CASE WHEN v_lang = 'en' THEN U&'You have a new order worth ' || COALESCE(NEW.total_amount::text, '?') || U&' EGP'
                ELSE U&'\0639\0646\062F\0643 \0637\0644\0628 \062C\062F\064A\062F \0628\0642\064A\0645\0629 ' || COALESCE(NEW.total_amount::text, '?') || U&' \062C\0646\064A\0647' END,
           'order',
           jsonb_build_object('entity_type', 'order', 'entity_id', NEW.id::text, 'action', 'new'),
           '/merchant-dashboard/orders', 'order-new-' || NEW.id::text, NEW.user_id, 'high', true)
        ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
      END IF;
      RETURN NULL;
    END IF;

    IF TG_OP = 'UPDATE' AND NEW.status IS DISTINCT FROM OLD.status THEN
      IF NEW.status = 'cancelled' THEN
        v_ta := U&'\062A\0645 \0625\0644\063A\0627\0621 \0627\0644\0637\0644\0628 \274C';
        v_te := U&'Your order was cancelled \274C';
        -- 686: cancelled_reason holds a stable CODE (changed_mind /
        -- wrong_address / other — see cancelReasonCodes in the app), not
        -- display text. The old code pasted the raw code into the body
        -- in BOTH languages, so an Arabic user read "changed_mind".
        -- Map the known codes to AR/EN (same wording as the app's
        -- cancelReason* strings); anything else gets the generic text —
        -- the same rule 503 already applied to admin cancels: never
        -- show untranslated system text.
        v_cancel_ar := CASE NULLIF(btrim(NEW.cancelled_reason), '')
          WHEN 'changed_mind' THEN 'غيرت رأيي'
          WHEN 'wrong_address' THEN 'تم إدخال عنوان خاطئ'
          WHEN 'other' THEN 'سبب آخر'
          ELSE NULL END;
        v_cancel_en := CASE NULLIF(btrim(NEW.cancelled_reason), '')
          WHEN 'changed_mind' THEN 'Changed my mind'
          WHEN 'wrong_address' THEN 'Wrong address entered'
          WHEN 'other' THEN 'Other reason'
          ELSE NULL END;
        v_ba := CASE WHEN NEW.cancelled_by = 'admin' THEN U&'\0627\0627\0633\0641\0646\0627\060C \0627\0644\0637\0644\0628 \0627\062A\0644\063A\0649'
                     WHEN v_cancel_ar IS NOT NULL THEN U&'\0627\0627\0633\0641\0646\0627\060C \0627\0644\0637\0644\0628 \0627\062A\0644\063A\0649. \0627\0644\0633\0628\0628: ' || v_cancel_ar
                     ELSE U&'\0627\0627\0633\0641\0646\0627\060C \0627\0644\0637\0644\0628 \0627\062A\0644\063A\0649' END;
        v_be := CASE WHEN NEW.cancelled_by = 'admin' THEN U&'Sorry, the order was cancelled'
                     WHEN v_cancel_en IS NOT NULL THEN U&'Sorry, the order was cancelled. Reason: ' || v_cancel_en
                     ELSE U&'Sorry, the order was cancelled' END;
      ELSE
        v_ta := CASE NEW.status
      WHEN 'confirmed' THEN U&'\062A\0645 \062A\0623\0643\064A\062F \0637\0644\0628\0643 \2705'
      WHEN 'preparing' THEN U&'\0637\0644\0628\0643 \0628\064A\062A\062D\0636\0631 \+01F468\200D\+01F373'
      WHEN 'ready' THEN U&'\0637\0644\0628\0643 \062C\0627\0647\0632 \+01F4E6'
      WHEN 'delivering' THEN U&'\0637\0644\0628\0643 \0641\064A \0627\0644\0637\0631\064A\0642 \+01F6F5'
      WHEN 'delivered' THEN U&'\062A\0645 \062A\0648\0635\064A\0644 \0637\0644\0628\0643 \+01F389'
      ELSE NULL
    END;
        v_ba := CASE NEW.status
      WHEN 'confirmed' THEN U&'\0627\0644\0645\062A\062C\0631 \0623\0643\062F \0637\0644\0628\0643 \0648\0647\064A\0628\062F\0623 \064A\062C\0647\0632\0647'
      WHEN 'preparing' THEN U&'\0627\0644\0645\062A\062C\0631 \0628\064A\062D\0636\0631 \0637\0644\0628\0643 \062F\0644\0648\0642\062A\064A'
      WHEN 'ready' THEN U&'\0637\0644\0628\0643 \062C\0627\0647\0632 \0648\0645\0633\062A\0646\064A \0627\0644\062A\0648\0635\064A\0644'
      WHEN 'delivering' THEN U&'\0627\0644\0637\064A\0627\0631 \0641\064A \0627\0644\0637\0631\064A\0642 \0625\0644\064A\0643 \0628\0637\0644\0628\0643'
      WHEN 'delivered' THEN U&'\0637\0644\0628\0643 \0648\0635\0644\060C \0628\0627\0644\0647\0646\0627 \0648\0627\0644\0634\0641\0627 \+01F339'
      ELSE NULL
    END;
        v_te := CASE NEW.status
      WHEN 'confirmed' THEN U&'Your order is confirmed \2705'
      WHEN 'preparing' THEN U&'Your order is being prepared \+01F468\200D\+01F373'
      WHEN 'ready' THEN U&'Your order is ready \+01F4E6'
      WHEN 'delivering' THEN U&'Your order is on the way \+01F6F5'
      WHEN 'delivered' THEN U&'Your order was delivered \+01F389'
      ELSE NULL
    END;
        v_be := CASE NEW.status
      WHEN 'confirmed' THEN U&'The store confirmed your order and will start preparing it'
      WHEN 'preparing' THEN U&'The store is preparing your order now'
      WHEN 'ready' THEN U&'Your order is ready and waiting for delivery'
      WHEN 'delivering' THEN U&'The courier is on the way to you with your order'
      WHEN 'delivered' THEN U&'Your order has arrived. Enjoy!'
      ELSE NULL
    END;
      END IF;

      IF v_ta IS NOT NULL THEN
        PERFORM public._notify_user(NEW.user_id, v_ta, v_ba, v_te, v_be,
          'order', 'order', NEW.id, NEW.status, '/orders/' || NEW.id::text || '/tracking',
          'order-' || NEW.id::text || '-' || NEW.status);
      END IF;

      IF NEW.status = 'cancelled' THEN
        -- The merchant, unless the merchant cancelled it. No reason text (it can hold customer details).
        IF NEW.cancelled_by IS DISTINCT FROM 'merchant' THEN
          SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = NEW.merchant_id;
          PERFORM public._notify_user(v_owner, U&'\062A\0645 \0625\0644\063A\0627\0621 \0637\0644\0628', CASE NEW.cancelled_by WHEN 'customer' THEN U&'\0623\0644\063A\0649 \0627\0644\0639\0645\064A\0644 \0627\0644\0637\0644\0628 \0631\0642\0645 ' || right(NEW.id::text, 6) || '.' WHEN 'admin' THEN U&'\0623\0644\063A\062A \0627\0644\0625\062F\0627\0631\0629 \0627\0644\0637\0644\0628 \0631\0642\0645 ' || right(NEW.id::text, 6) || '.' ELSE U&'\062A\0645 \0625\0644\063A\0627\0621 \0623\062D\062F \0637\0644\0628\0627\062A\0643. \0631\0627\062C\0639 \0642\0627\0626\0645\0629 \0627\0644\0637\0644\0628\0627\062A.' END,
            'An order was cancelled', CASE NEW.cancelled_by WHEN 'customer' THEN 'The customer cancelled order ' || right(NEW.id::text, 6) || '.' WHEN 'admin' THEN 'The platform cancelled order ' || right(NEW.id::text, 6) || '.' ELSE 'One of your orders was cancelled. Check your orders list.' END,
            'order', 'order', NEW.id, 'cancelled', '/merchant-dashboard/orders',
            'order-' || NEW.id::text || '-cancelled-m');
        END IF;
        -- The assigned driver, if any.
        IF OLD.driver_id IS NOT NULL AND NEW.cancelled_by IS DISTINCT FROM 'driver' THEN
          SELECT d.user_id INTO v_driver_uid FROM public.drivers d WHERE d.id = OLD.driver_id;
          PERFORM public._notify_user(v_driver_uid, U&'\062A\0645 \0625\0644\063A\0627\0621 \0627\0644\0637\0644\0628', CASE NEW.cancelled_by WHEN 'customer' THEN U&'\0623\0644\063A\0649 \0627\0644\0639\0645\064A\0644 \0627\0644\0637\0644\0628. \0644\0627 \062A\062A\0648\062C\0647 \0644\0644\0627\0633\062A\0644\0627\0645.' WHEN 'admin' THEN U&'\0623\0644\063A\062A \0627\0644\0625\062F\0627\0631\0629 \0627\0644\0637\0644\0628. \0644\0627 \062A\062A\0648\062C\0647 \0644\0644\0627\0633\062A\0644\0627\0645.' ELSE U&'\0627\0644\0637\0644\0628 \0627\0644\0644\064A \0643\0627\0646 \0645\0639\0627\0643 \0627\062A\0644\063A\0649. \0645\0641\064A\0634 \062D\0627\062C\0629 \0645\0637\0644\0648\0628\0629 \0645\0646\0643.' END,
            'Order cancelled', CASE NEW.cancelled_by WHEN 'customer' THEN 'The customer cancelled the order. Do not head to pickup.' WHEN 'admin' THEN 'The platform cancelled the order. Do not head to pickup.' ELSE 'The order assigned to you was cancelled. Nothing is needed from you.' END,
            'delivery', 'order', NEW.id, 'cancelled', '/driver/hub',
            'order-' || NEW.id::text || '-cancelled-d');
        END IF;
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL; -- a notification failure must never block an order update
  END;
  RETURN NULL;
END $function$;
