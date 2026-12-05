-- 784 — the owner queue says who is asking, and a pending top-up does not live
-- forever.
--
-- The queue row carried only an account uuid, so the Owner approving from a
-- bank statement had to look up who each request came from and could not tell a
-- customer from a merchant or a captain. It now carries the account holder's
-- name and phone and which of the three is asking.
--
-- Two behaviours come with it, both about a request that nobody acts on:
--   * the customer can withdraw their own request while it is still pending,
--     with a reason recorded, and only they are told;
--   * a pending request older than topup_request_expiry_days (default 14) is
--     marked 'expired' by a sweep, the customer is told, and the queue marks the
--     ones inside their last two days so the Owner can act before they lapse.
-- No top-level BEGIN/COMMIT.

ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS topup_request_expiry_days integer NOT NULL DEFAULT 14;

ALTER TABLE public.topup_requests DROP CONSTRAINT IF EXISTS topup_requests_status_check;
-- NOT VALID first, then validate: adding a CHECK scans the table under
-- ACCESS EXCLUSIVE, and top-up reads and writes wait for that scan.
-- Validating separately takes SHARE UPDATE EXCLUSIVE, which does not block
-- them, and new writes are checked from the moment the constraint exists.
ALTER TABLE public.topup_requests ADD CONSTRAINT topup_requests_status_check
  CHECK (status = ANY (ARRAY['pending','under_review','approved','rejected','cancelled','expired'])) NOT VALID;
ALTER TABLE public.topup_requests VALIDATE CONSTRAINT topup_requests_status_check;

-- ─── the queue row ───────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.list_all_topup_requests(p_status text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_days integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN NULL;
  END IF;
  SELECT COALESCE(topup_request_expiry_days, 14) INTO v_days FROM public.platform_settings LIMIT 1;
  v_days := COALESCE(v_days, 14);
  RETURN jsonb_build_object(
    'requests',
    COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', t.id,
          'account_id', t.account_id,
          'account_name', u.full_name,
          'account_phone', u.phone,
          -- who is asking: an owner of a shop, a captain, or a customer
          'requester_kind', CASE
            WHEN EXISTS (SELECT 1 FROM public.merchants m WHERE m.owner_user_id = t.account_id) THEN 'merchant'
            WHEN EXISTS (SELECT 1 FROM public.drivers d WHERE d.user_id = t.account_id) THEN 'captain'
            ELSE 'customer' END,
          'region_id', t.region_id,
          'amount', t.amount,
          'currency', t.currency,
          'status', t.status,
          'payment_method', t.payment_method,
          'transfer_reference', t.transfer_reference,
          'proof_path', t.proof_path,
          'message', t.message,
          'receiver', t.receiver_wallet_snapshot,
          'created_at', t.created_at,
          'expires_at', t.created_at + make_interval(days => v_days),
          -- inside the last two days: act now or it lapses
          'expires_soon', (t.status = 'pending'
                           AND t.created_at + make_interval(days => v_days) <= now() + interval '2 days'),
          'reviewed_by', t.reviewed_by,
          'reviewed_at', t.reviewed_at,
          'rejection_reason', t.rejection_reason
        )
        ORDER BY t.created_at DESC
      )
      FROM public.topup_requests t
      LEFT JOIN public.users u ON u.id = t.account_id
      WHERE (p_status IS NULL OR t.status = p_status)
    ), '[]'::jsonb)
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.list_all_topup_requests(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_all_topup_requests(text) TO authenticated;

-- ─── the customer withdraws a pending request ────────────────────────────
CREATE OR REPLACE FUNCTION public.cancel_my_topup_request(p_request_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid := auth.uid(); r public.topup_requests%ROWTYPE; v_reason text;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO r FROM public.topup_requests WHERE id = p_request_id FOR UPDATE;
  IF r IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF r.account_id IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- Only while it is still pending: once approved the money has moved and this
  -- is a refund question, not a cancellation.
  IF r.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_PENDING', 'status', r.status);
  END IF;
  v_reason := NULLIF(btrim(COALESCE(p_reason, '')), '');
  UPDATE public.topup_requests
     SET status = 'cancelled',
         rejection_reason = 'cancelled by the customer' || COALESCE(': ' || v_reason, ''),
         reviewed_at = now(), reviewed_by = v_uid
   WHERE id = r.id;
  -- Nobody but the customer is told: the Owner's queue simply no longer shows
  -- it as pending, and a cancellation is not an event he has to act on.
  INSERT INTO public.notifications (user_id, title, body, type, data)
  VALUES (r.account_id, 'Top-up request cancelled',
          'Your top-up request for ' || r.amount::text || ' ' || COALESCE(r.currency,'EGP') || ' was cancelled.',
          'topup_cancelled',
          jsonb_build_object('topup_request_id', r.id, 'amount', r.amount, 'deep_link', '/wallet'));
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled');
END;
$function$;
REVOKE ALL ON FUNCTION public.cancel_my_topup_request(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_my_topup_request(uuid, text) TO authenticated;

-- ─── a pending request that nobody reviews expires ───────────────────────
CREATE OR REPLACE FUNCTION public.expire_stale_topup_requests()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_days integer; v_n integer := 0; r RECORD;
BEGIN
  -- Callable by the owner or by the scheduler (no auth.uid()).
  IF auth.uid() IS NOT NULL AND NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;
  SELECT COALESCE(topup_request_expiry_days, 14) INTO v_days FROM public.platform_settings LIMIT 1;
  v_days := COALESCE(v_days, 14);
  FOR r IN
    UPDATE public.topup_requests
       SET status = 'expired',
           rejection_reason = 'expired without review after ' || v_days || ' days',
           reviewed_at = now()
     WHERE status = 'pending'
       AND created_at < now() - make_interval(days => v_days)
    RETURNING id, account_id, amount, currency
  LOOP
    v_n := v_n + 1;
    INSERT INTO public.notifications (user_id, title, body, type, data)
    VALUES (r.account_id, 'Top-up request expired',
            'Your top-up request for ' || r.amount::text || ' ' || COALESCE(r.currency,'EGP')
              || ' expired without review. You can submit it again with the same transfer reference.',
            'topup_expired',
            jsonb_build_object('topup_request_id', r.id, 'amount', r.amount, 'deep_link', '/wallet'));
  END LOOP;
  RETURN jsonb_build_object('ok', true, 'expired', v_n, 'days', v_days);
END;
$function$;
REVOKE ALL ON FUNCTION public.expire_stale_topup_requests() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.expire_stale_topup_requests() TO authenticated, service_role;

-- Daily, when the scheduler is available. A database without pg_cron keeps the
-- function; the sweep can then be driven by whatever runs the other sweeps.
DO $cron$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    IF NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'topup-request-expiry') THEN
      PERFORM cron.schedule('topup-request-expiry', '15 2 * * *',
                            'SELECT public.expire_stale_topup_requests()');
    END IF;
  ELSE
    RAISE NOTICE '784: pg_cron is not installed; expire_stale_topup_requests() must be scheduled elsewhere';
  END IF;
END
$cron$;

DO $post$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='platform_settings'
                    AND column_name='topup_request_expiry_days') THEN
    RAISE EXCEPTION '784 postcheck: the expiry setting is missing';
  END IF;
  IF position('expires_soon' in pg_get_functiondef('public.list_all_topup_requests(text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '784 postcheck: the queue does not mark requests about to expire';
  END IF;
  IF position('requester_kind' in pg_get_functiondef('public.list_all_topup_requests(text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '784 postcheck: the queue does not say who is asking';
  END IF;
  IF position('''expired''' in pg_get_constraintdef((SELECT oid FROM pg_constraint
        WHERE conname='topup_requests_status_check' AND conrelid='public.topup_requests'::regclass))) = 0 THEN
    RAISE EXCEPTION '784 postcheck: the status check still rejects expired';
  END IF;
END
$post$;
