-- 489: notifications for money outcomes (requester side). Trigger based, no RPC bodies changed.
CREATE OR REPLACE FUNCTION public._notify_user(
  p_user uuid, p_title_ar text, p_body_ar text, p_title_en text, p_body_en text,
  p_type text, p_entity_type text, p_entity_id uuid, p_action text,
  p_deep_link text, p_key text, p_audience text DEFAULT 'all')
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_lang text;
BEGIN
  IF p_user IS NULL OR p_key IS NULL THEN RETURN; END IF;
  SELECT COALESCE(language, 'ar') INTO v_lang FROM public.users WHERE id = p_user;
  IF NOT FOUND THEN RETURN; END IF;
  INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, priority, send_push, audience)
  VALUES (p_user,
    CASE WHEN v_lang = 'en' THEN p_title_en ELSE p_title_ar END,
    CASE WHEN v_lang = 'en' THEN p_body_en ELSE p_body_ar END,
    p_type,
    jsonb_build_object('entity_type', p_entity_type, 'entity_id', p_entity_id, 'action', p_action),
    p_deep_link, p_key, 'normal', true, p_audience)
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
EXCEPTION WHEN OTHERS THEN
  RETURN; -- a notification failure must never block a money action
END $$;
REVOKE ALL ON FUNCTION public._notify_user(uuid,text,text,text,text,text,text,uuid,text,text,text,text) FROM PUBLIC, anon, authenticated;

-- wallet funding
CREATE OR REPLACE FUNCTION public._trg_notify_wallet_funding() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  BEGIN
  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN RETURN NEW; END IF;
  IF NEW.status = 'approved' THEN
    PERFORM public._notify_user(NEW.user_id, U&'\062A\0645 \0634\062D\0646 \0645\062D\0641\0638\062A\0643',
      U&'\062A\0645\062A \0627\0644\0645\0648\0627\0641\0642\0629 \0639\0644\0649 \0637\0644\0628 \0634\062D\0646 \0627\0644\0645\062D\0641\0638\0629 \0628\0645\0628\0644\063A ' || to_char(NEW.amount, 'FM999999990.00'),
      'Wallet top-up approved', 'Your wallet top-up of ' || to_char(NEW.amount, 'FM999999990.00') || ' was approved.',
      'wallet', 'wallet_funding', NEW.id, 'approved', '/wallet/transactions', 'wfr:' || NEW.id || ':approved');
  ELSIF NEW.status = 'rejected' THEN
    PERFORM public._notify_user(NEW.user_id, U&'\062A\0645 \0631\0641\0636 \0637\0644\0628 \0634\062D\0646 \0627\0644\0645\062D\0641\0638\0629',
      U&'\062A\0645 \0631\0641\0636 \0637\0644\0628 \0634\062D\0646 \0627\0644\0645\062D\0641\0638\0629' || COALESCE(U&' \002D ' || NEW.rejection_reason, ''),
      'Wallet top-up rejected', 'Your wallet top-up request was rejected.' || COALESCE(' Reason: ' || NEW.rejection_reason, ''),
      'wallet', 'wallet_funding', NEW.id, 'rejected', '/wallet/topup', 'wfr:' || NEW.id || ':rejected');
  END IF;
  EXCEPTION WHEN OTHERS THEN NULL; -- never block the money update
  END;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public._trg_notify_wallet_funding() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_notify_wallet_funding ON public.wallet_funding_requests;
CREATE TRIGGER trg_notify_wallet_funding AFTER UPDATE OF status ON public.wallet_funding_requests
  FOR EACH ROW EXECUTE FUNCTION public._trg_notify_wallet_funding();

-- platform settlements (requester is admin_id)
CREATE OR REPLACE FUNCTION public._trg_notify_settlement() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  BEGIN
  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN RETURN NEW; END IF;
  IF NEW.status = 'approved' THEN
    PERFORM public._notify_user(NEW.admin_id, U&'\062A\0645\062A \0627\0644\0645\0648\0627\0641\0642\0629 \0639\0644\0649 \0627\0644\062A\0633\0648\064A\0629',
      U&'\062A\0645 \0642\0628\0648\0644 \062A\0633\0648\064A\062A\0643 \0628\0645\0628\0644\063A ' || to_char(NEW.amount, 'FM999999990.00'),
      'Settlement approved', 'Your settlement of ' || to_char(NEW.amount, 'FM999999990.00') || ' was approved.',
      'settlement', 'platform_settlement', NEW.id, 'approved', '/admin/settlements', 'pset:' || NEW.id || ':approved', 'admin');
  ELSIF NEW.status = 'rejected' THEN
    PERFORM public._notify_user(NEW.admin_id, U&'\062A\0645 \0631\0641\0636 \0627\0644\062A\0633\0648\064A\0629',
      U&'\062A\0645 \0631\0641\0636 \062A\0633\0648\064A\062A\0643' || COALESCE(U&' \002D ' || NEW.rejection_reason, ''),
      'Settlement rejected', 'Your settlement was rejected.' || COALESCE(' Reason: ' || NEW.rejection_reason, ''),
      'settlement', 'platform_settlement', NEW.id, 'rejected', '/admin/settlements', 'pset:' || NEW.id || ':rejected', 'admin');
  END IF;
  EXCEPTION WHEN OTHERS THEN NULL; -- never block the money update
  END;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public._trg_notify_settlement() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_notify_settlement ON public.platform_settlements;
CREATE TRIGGER trg_notify_settlement AFTER UPDATE OF status ON public.platform_settlements
  FOR EACH ROW EXECUTE FUNCTION public._trg_notify_settlement();

-- merchant payouts (requester is requested_by)
CREATE OR REPLACE FUNCTION public._trg_notify_merchant_payout() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  BEGIN
  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN RETURN NEW; END IF;
  IF NEW.status = 'approved' THEN
    PERFORM public._notify_user(NEW.requested_by, U&'\062A\0645\062A \0627\0644\0645\0648\0627\0641\0642\0629 \0639\0644\0649 \0637\0644\0628 \0627\0644\0633\062D\0628',
      U&'\062A\0645\062A \0627\0644\0645\0648\0627\0641\0642\0629 \0639\0644\0649 \0637\0644\0628 \0627\0644\0633\062D\0628 \0628\0645\0628\0644\063A ' || to_char(NEW.amount, 'FM999999990.00'),
      'Payout approved', 'Your payout request of ' || to_char(NEW.amount, 'FM999999990.00') || ' was approved.',
      'payout', 'merchant_payout', NEW.id, 'approved', '/provider-financial-center', 'mpr:' || NEW.id || ':approved', 'provider');
  ELSIF NEW.status = 'rejected' THEN
    PERFORM public._notify_user(NEW.requested_by, U&'\062A\0645 \0631\0641\0636 \0637\0644\0628 \0627\0644\0633\062D\0628',
      U&'\062A\0645 \0631\0641\0636 \0637\0644\0628 \0627\0644\0633\062D\0628' || COALESCE(U&' \002D ' || NEW.rejection_reason, ''),
      'Payout rejected', 'Your payout request was rejected.' || COALESCE(' Reason: ' || NEW.rejection_reason, ''),
      'payout', 'merchant_payout', NEW.id, 'rejected', '/provider-financial-center', 'mpr:' || NEW.id || ':rejected', 'provider');
  END IF;
  EXCEPTION WHEN OTHERS THEN NULL; -- never block the money update
  END;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public._trg_notify_merchant_payout() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_notify_merchant_payout ON public.merchant_payout_requests;
CREATE TRIGGER trg_notify_merchant_payout AFTER UPDATE OF status ON public.merchant_payout_requests
  FOR EACH ROW EXECUTE FUNCTION public._trg_notify_merchant_payout();

-- driver withdrawals
CREATE OR REPLACE FUNCTION public._trg_notify_withdrawal() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_user uuid;
BEGIN
  BEGIN
  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN RETURN NEW; END IF;
  SELECT user_id INTO v_user FROM public.drivers WHERE id = NEW.driver_id;
  IF NEW.status = 'paid' THEN
    PERFORM public._notify_user(v_user, U&'\062A\0645 \062A\062D\0648\064A\0644 \0623\0631\0628\0627\062D\0643',
      U&'\062A\0645 \062A\062D\0648\064A\0644 \0645\0628\0644\063A \0627\0644\0633\062D\0628 ' || to_char(NEW.amount, 'FM999999990.00'),
      'Withdrawal paid', 'Your withdrawal of ' || to_char(NEW.amount, 'FM999999990.00') || ' was paid out.',
      'payout', 'withdrawal', NEW.id, 'paid', '/driver/financial-center', 'wd:' || NEW.id || ':paid', 'driver');
  ELSIF NEW.status = 'approved' THEN
    PERFORM public._notify_user(v_user, U&'\062A\0645\062A \0627\0644\0645\0648\0627\0641\0642\0629 \0639\0644\0649 \0637\0644\0628 \0627\0644\0633\062D\0628',
      U&'\062A\0645\062A \0627\0644\0645\0648\0627\0641\0642\0629 \0639\0644\0649 \0637\0644\0628 \0633\062D\0628 \0623\0631\0628\0627\062D\0643 \0628\0645\0628\0644\063A ' || to_char(NEW.amount, 'FM999999990.00'),
      'Withdrawal approved', 'Your withdrawal of ' || to_char(NEW.amount, 'FM999999990.00') || ' was approved.',
      'payout', 'withdrawal', NEW.id, 'approved', '/driver/financial-center', 'wd:' || NEW.id || ':approved', 'driver');
  ELSIF NEW.status = 'rejected' THEN
    PERFORM public._notify_user(v_user, U&'\062A\0645 \0631\0641\0636 \0637\0644\0628 \0627\0644\0633\062D\0628',
      U&'\062A\0645 \0631\0641\0636 \0637\0644\0628 \0633\062D\0628 \0623\0631\0628\0627\062D\0643',
      'Withdrawal rejected', 'Your withdrawal request was rejected.',
      'payout', 'withdrawal', NEW.id, 'rejected', '/driver/financial-center', 'wd:' || NEW.id || ':rejected', 'driver');
  END IF;
  EXCEPTION WHEN OTHERS THEN NULL; -- never block the money update
  END;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public._trg_notify_withdrawal() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_notify_withdrawal ON public.withdrawal_requests;
CREATE TRIGGER trg_notify_withdrawal AFTER UPDATE OF status ON public.withdrawal_requests
  FOR EACH ROW EXECUTE FUNCTION public._trg_notify_withdrawal();
