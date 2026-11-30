-- 527: Problem Radar, step 1 (owner-only, existing data, signals 1-6 of the spec).
-- Tables radar_thresholds and radar_rules (RLS on, no client grants, written only by the
-- owner RPCs below). radar_overview(window) returns one level (green/amber/red) per signal,
-- computed server-side; radar_drilldown(signal) returns the few rows behind a signal with
-- short ids, first names, masked phone tails and ages only (no addresses, no full phones,
-- no message text). Every RPC is owner-only (_is_owner_uid) and refuses everyone else.
-- Not in this migration: client_events/logger (step 3), snapshots, auto-issue to GitHub
-- (needs a token in edge secrets; only the data model for rules/class/action is here).
-- radar_rules.match is stored for step 3; v1 uses the rule with an empty match per signal.

CREATE TABLE IF NOT EXISTS public.radar_thresholds (
  signal_key text PRIMARY KEY,
  kind text NOT NULL CHECK (kind IN ('state', 'window')),
  unit text NOT NULL DEFAULT 'count',
  amber numeric NOT NULL CHECK (amber >= 0),
  red numeric NOT NULL,
  enabled boolean NOT NULL DEFAULT true,
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT radar_thresholds_order CHECK (red >= amber)
);
ALTER TABLE public.radar_thresholds ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.radar_thresholds FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS public.radar_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  signal_key text NOT NULL REFERENCES public.radar_thresholds(signal_key) ON DELETE CASCADE,
  match jsonb NOT NULL DEFAULT '{}'::jsonb,
  class text NOT NULL DEFAULT 'ops' CHECK (class IN ('code', 'ops', 'ux')),
  severity_min text NOT NULL DEFAULT 'amber' CHECK (severity_min IN ('amber', 'red')),
  suggested_action_en text NOT NULL CHECK (length(suggested_action_en) BETWEEN 1 AND 300),
  suggested_action_ar text NOT NULL CHECK (length(suggested_action_ar) BETWEEN 1 AND 300),
  where_template text NOT NULL CHECK (length(where_template) BETWEEN 1 AND 120),
  auto_issue boolean NOT NULL DEFAULT false,
  enabled boolean NOT NULL DEFAULT true,
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS radar_rules_default_per_signal
  ON public.radar_rules (signal_key) WHERE match = '{}'::jsonb;
ALTER TABLE public.radar_rules ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.radar_rules FROM PUBLIC, anon, authenticated;

INSERT INTO public.radar_thresholds (signal_key, kind, unit, amber, red) VALUES
  ('order_pending_unconfirmed', 'state',  'orders',    1, 3),
  ('order_ready_no_driver',     'state',  'orders',    1, 3),
  ('order_dispatch_failed',     'state',  'orders',    1, 3),
  ('order_prep_late',           'state',  'orders',    2, 5),
  ('order_delivery_late',       'state',  'orders',    1, 3),
  ('merchant_unanswered',       'state',  'merchants', 1, 3),
  ('cash_not_collected',        'state',  'orders',    1, 3),
  ('topup_pending_long',        'state',  'requests',  1, 3),
  ('driver_delays',             'window', 'events',    3, 8),
  ('push_failed',               'window', 'pushes',    5, 20),
  ('payment_failed',            'window', 'orders',    1, 3),
  ('otp_lockouts',              'window', 'phones',    3, 10),
  ('otp_expired_unverified',    'window', 'codes',     10, 30)
ON CONFLICT (signal_key) DO NOTHING;

INSERT INTO public.radar_rules (signal_key, class, suggested_action_en, suggested_action_ar, where_template) VALUES
  ('order_pending_unconfirmed', 'ops',  'Call the merchant or ask him to confirm the order.', U&'\0627\062A\0635\0644 \0628\0627\0644\0645\062A\062C\0631 \0623\0648 \0627\0637\0644\0628 \0645\0646\0647 \062A\0623\0643\064A\062F \0627\0644\0637\0644\0628.', 'orders / merchant confirm'),
  ('order_ready_no_driver',     'ops',  'Dispatch a driver by hand or call a nearby driver.', U&'\0627\0631\0633\0644 \0633\0627\0626\0642\0627 \064A\062F\0648\064A\0627 \0623\0648 \0627\062A\0635\0644 \0628\0633\0627\0626\0642 \0642\0631\064A\0628.', 'dispatch / order_dispatch'),
  ('order_dispatch_failed',     'ops',  'Offers expired or were declined: dispatch again or call a driver.', U&'\0627\0646\062A\0647\062A \0627\0644\0639\0631\0648\0636 \0623\0648 \062A\0645 \0631\0641\0636\0647\0627: \0623\0639\062F \0627\0644\0625\0631\0633\0627\0644 \0623\0648 \0627\062A\0635\0644 \0628\0633\0627\0626\0642.', 'dispatch / redispatch'),
  ('order_prep_late',           'ops',  'Ask the merchant for a new prep time and tell the customer.', U&'\0627\0633\0623\0644 \0627\0644\0645\062A\062C\0631 \0639\0646 \0648\0642\062A \062C\062F\064A\062F \0644\0644\062A\062D\0636\064A\0631 \0648\0623\062E\0628\0631 \0627\0644\0639\0645\064A\0644.', 'orders / preparing'),
  ('order_delivery_late',       'ops',  'Contact the driver and update the customer.', U&'\0627\062A\0635\0644 \0628\0627\0644\0633\0627\0626\0642 \0648\0623\062E\0628\0631 \0627\0644\0639\0645\064A\0644.', 'delivery / in transit'),
  ('merchant_unanswered',       'ops',  'Merchants are not answering: call them, or close their store.', U&'\062A\062C\0627\0631 \0644\0627 \064A\0631\062F\0648\0646: \0627\062A\0635\0644 \0628\0647\0645 \0623\0648 \0623\063A\0644\0642 \0645\062A\062C\0631\0647\0645.', 'orders / merchant confirm'),
  ('cash_not_collected',        'ops',  'Delivered cash orders with no collection recorded: ask the driver to confirm.', U&'\0637\0644\0628\0627\062A \0646\0642\062F\064A\0629 \0645\0633\0644\0645\0629 \0628\062F\0648\0646 \062A\062D\0635\064A\0644: \0627\0637\0644\0628 \0645\0646 \0627\0644\0633\0627\0626\0642 \0627\0644\062A\0623\0643\064A\062F.', 'delivery / cash collection'),
  ('topup_pending_long',        'ops',  'Top-up requests are waiting for review: confirm or reject them.', U&'\0637\0644\0628\0627\062A \0634\062D\0646 \0628\0627\0646\062A\0638\0627\0631 \0627\0644\0645\0631\0627\062C\0639\0629: \0623\0643\062F \0623\0648 \0627\0631\0641\0636.', 'wallet / topup review'),
  ('driver_delays',             'ops',  'Drivers are reporting delays: check traffic or dispatch.', U&'\0633\0627\0626\0642\0648\0646 \064A\0628\0644\063A\0648\0646 \0639\0646 \062A\0623\062E\064A\0631: \0631\0627\062C\0639 \0627\0644\0623\062D\0648\0627\0644 \0623\0648 \0627\0644\0625\0631\0633\0627\0644.', 'delivery / driver delay'),
  ('push_failed',               'code', 'Push notifications fail: check the push provider setup and tokens.', U&'\0641\0634\0644 \0625\0634\0639\0627\0631\0627\062A \0627\0644\062F\0641\0639: \0631\0627\062C\0639 \0625\0639\062F\0627\062F \0645\0632\0648\062F \0627\0644\0625\0634\0639\0627\0631\0627\062A \0648\0627\0644\0640 tokens.', 'notifications / push'),
  ('payment_failed',            'code', 'Orders with failed payment: check the payment provider and the checkout error.', U&'\0637\0644\0628\0627\062A \0628\062F\0641\0639 \0641\0627\0634\0644: \0631\0627\062C\0639 \0645\0632\0648\062F \0627\0644\062F\0641\0639 \0648\062E\0637\0623 \0627\0644\062F\0641\0639.', 'checkout / payment'),
  ('otp_lockouts',              'ux',   'Many phones are locked out of OTP: check delivery of the code and the screen wording.', U&'\0623\0631\0642\0627\0645 \0643\062B\064A\0631\0629 \0645\0642\0641\0644\0629 \0645\0646 \0631\0645\0632 \0627\0644\062A\062D\0642\0642: \0631\0627\062C\0639 \0648\0635\0648\0644 \0627\0644\0631\0645\0632 \0648\0635\064A\0627\063A\0629 \0627\0644\0634\0627\0634\0629.', 'login / verify_otp'),
  ('otp_expired_unverified',    'ux',   'Codes expire unused: the code may not arrive or the screen is unclear.', U&'\0631\0645\0648\0632 \062A\0646\062A\0647\064A \062F\0648\0646 \0627\0633\062A\062E\062F\0627\0645: \0642\062F \0644\0627 \062A\0635\0644 \0623\0648 \0627\0644\0634\0627\0634\0629 \063A\064A\0631 \0648\0627\0636\062D\0629.', 'login / otp_sent')
ON CONFLICT DO NOTHING;

-- Current value of every signal. State signals look at now(); window signals at [from, to).
CREATE OR REPLACE FUNCTION public._radar_values(p_from timestamptz, p_to timestamptz)
 RETURNS TABLE(signal_key text, value numeric)
 LANGUAGE sql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT 'order_pending_unconfirmed', count(*)::numeric FROM public.orders
   WHERE status = 'pending' AND created_at < now() - interval '5 minutes'
  UNION ALL
  SELECT 'order_ready_no_driver', count(*)::numeric FROM public.orders
   WHERE status = 'ready' AND driver_id IS NULL AND updated_at < now() - interval '5 minutes'
  UNION ALL
  SELECT 'order_dispatch_failed', count(*)::numeric FROM public.orders
   WHERE status IN ('confirmed', 'preparing', 'ready') AND driver_id IS NULL
     AND dispatch_status IN ('EXPIRED', 'DECLINED', 'RETURNED')
     AND updated_at < now() - interval '3 minutes'
  UNION ALL
  SELECT 'order_prep_late', count(*)::numeric
    FROM public.orders o
    LEFT JOIN public.restaurant_settings rs ON rs.merchant_id = o.merchant_id
   WHERE o.status IN ('confirmed', 'preparing')
     AND COALESCE(o.confirmed_at, o.updated_at)
         < now() - (COALESCE(rs.average_prep_time, 15) + 15) * interval '1 minute'
  UNION ALL
  SELECT 'order_delivery_late', count(*)::numeric
    FROM public.orders o
    LEFT JOIN public.merchants m ON m.id = o.merchant_id
   WHERE o.status = 'delivering'
     AND o.updated_at < now() - (COALESCE(m.delivery_time_min, 30) + 20) * interval '1 minute'
  UNION ALL
  SELECT 'merchant_unanswered', count(DISTINCT merchant_id)::numeric FROM public.orders
   WHERE status = 'pending' AND created_at < now() - interval '5 minutes'
  UNION ALL
  SELECT 'cash_not_collected', count(*)::numeric FROM public.orders
   WHERE status = 'delivered' AND payment_method = 'cash' AND cash_collected_at IS NULL
     AND updated_at < now() - interval '24 hours'
  UNION ALL
  SELECT 'topup_pending_long', count(*)::numeric FROM public.topup_requests
   WHERE status = 'pending' AND created_at < now() - interval '60 minutes'
  UNION ALL
  SELECT 'driver_delays', count(*)::numeric FROM public.driver_delay_events
   WHERE created_at >= p_from AND created_at < p_to
  UNION ALL
  SELECT 'push_failed', count(*)::numeric FROM public.notifications
   WHERE send_push IS TRUE AND created_at >= p_from AND created_at < p_to
     AND (push_status = 'failed'
          OR (push_status = 'pending' AND created_at < now() - interval '10 minutes'))
  UNION ALL
  SELECT 'payment_failed', count(*)::numeric FROM public.orders
   WHERE payment_status = 'failed' AND created_at >= p_from AND created_at < p_to
  UNION ALL
  SELECT 'otp_lockouts', count(DISTINCT phone)::numeric FROM public.whatsapp_otp_verifications
   WHERE locked_until IS NOT NULL AND created_at >= p_from AND created_at < p_to
  UNION ALL
  SELECT 'otp_expired_unverified', count(*)::numeric FROM public.whatsapp_otp_verifications
   WHERE verified IS NOT TRUE AND consumed_at IS NULL AND expires_at < now()
     AND created_at >= p_from AND created_at < p_to;
$function$;
REVOKE ALL ON FUNCTION public._radar_values(timestamptz, timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._radar_values(timestamptz, timestamptz) TO service_role;

CREATE OR REPLACE FUNCTION public.radar_overview(p_window_minutes integer DEFAULT 60)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_win integer := COALESCE(p_window_minutes, 60);
  v_now timestamptz := now();
  v_signals jsonb;
  v_worst integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_win NOT IN (15, 60, 1440) THEN
    RAISE EXCEPTION 'INVALID_WINDOW';
  END IF;

  WITH cur AS (
    SELECT * FROM public._radar_values(v_now - make_interval(mins => v_win), v_now)
  ), prev AS (
    SELECT * FROM public._radar_values(v_now - make_interval(mins => 2 * v_win),
                                       v_now - make_interval(mins => v_win))
  ), rows AS (
    SELECT t.signal_key, t.kind, t.unit, t.amber, t.red, c.value,
           CASE WHEN t.kind = 'window' THEN c.value - p.value END AS trend,
           CASE WHEN c.value >= t.red THEN 'red'
                WHEN c.value >= t.amber THEN 'amber' ELSE 'green' END AS level,
           r.class, r.where_template, r.suggested_action_en, r.suggested_action_ar, r.auto_issue
      FROM public.radar_thresholds t
      JOIN cur c ON c.signal_key = t.signal_key
      JOIN prev p ON p.signal_key = t.signal_key
      LEFT JOIN public.radar_rules r
             ON r.signal_key = t.signal_key AND r.match = '{}'::jsonb AND r.enabled
     WHERE t.enabled
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'key', signal_key, 'label_key', 'radar.signal.' || signal_key,
           'kind', kind, 'value', value, 'unit', unit, 'level', level,
           'threshold_amber', amber, 'threshold_red', red,
           'trend_vs_prev_window', trend,
           'class', COALESCE(class, 'ops'),
           'where', where_template,
           'suggested_action_en', suggested_action_en,
           'suggested_action_ar', suggested_action_ar,
           'auto_issue', COALESCE(auto_issue, false))
         ORDER BY CASE level WHEN 'red' THEN 0 WHEN 'amber' THEN 1 ELSE 2 END, signal_key), '[]'::jsonb),
         COALESCE(max(CASE level WHEN 'red' THEN 2 WHEN 'amber' THEN 1 ELSE 0 END), 0)
    INTO v_signals, v_worst
    FROM rows;

  RETURN jsonb_build_object(
    'window_minutes', v_win,
    'generated_at', v_now,
    'overall_level', CASE v_worst WHEN 2 THEN 'red' WHEN 1 THEN 'amber' ELSE 'green' END,
    'signals', v_signals);
END;
$function$;
REVOKE ALL ON FUNCTION public.radar_overview(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.radar_overview(integer) TO authenticated, service_role;

-- Rows behind one signal. Privacy: short ids, status, age, merchant name, first name,
-- phone tail (last 3 digits), code. Never an address, a full phone or message text.
CREATE OR REPLACE FUNCTION public.radar_drilldown(p_signal text, p_limit integer DEFAULT 50, p_window_minutes integer DEFAULT 60)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_lim integer := LEAST(GREATEST(COALESCE(p_limit, 50), 1), 100);
  v_win integer := COALESCE(p_window_minutes, 60);
  v_from timestamptz;
  v_rows jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF v_win NOT IN (15, 60, 1440) THEN
    RAISE EXCEPTION 'INVALID_WINDOW';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.radar_thresholds WHERE signal_key = p_signal) THEN
    RAISE EXCEPTION 'UNKNOWN_SIGNAL';
  END IF;
  v_from := now() - make_interval(mins => v_win);

  IF p_signal IN ('order_pending_unconfirmed', 'order_ready_no_driver', 'order_dispatch_failed',
                  'order_prep_late', 'order_delivery_late', 'merchant_unanswered',
                  'cash_not_collected', 'payment_failed') THEN
    SELECT COALESCE(jsonb_agg(x ORDER BY (x->>'age_minutes')::int DESC), '[]'::jsonb) INTO v_rows FROM (
      SELECT jsonb_build_object(
               'ref', left(o.id::text, 8),
               'order_id', o.id,
               'status', o.status,
               'dispatch_status', o.dispatch_status,
               'age_minutes', GREATEST(0, floor(extract(epoch FROM (now() - COALESCE(
                    CASE WHEN p_signal = 'order_pending_unconfirmed' OR p_signal = 'merchant_unanswered' OR p_signal = 'payment_failed' THEN o.created_at
                         WHEN p_signal = 'order_prep_late' THEN COALESCE(o.confirmed_at, o.updated_at)
                         ELSE o.updated_at END, o.created_at))) / 60))::int,
               'merchant_name', o.merchant_name,
               'customer_first_name', split_part(COALESCE(u.full_name, ''), ' ', 1),
               'phone_tail', CASE WHEN u.phone IS NULL THEN NULL ELSE right(regexp_replace(u.phone, '\D', '', 'g'), 3) END,
               'payment_method', o.payment_method) AS x
        FROM public.orders o
        LEFT JOIN public.users u ON u.id = o.user_id
        LEFT JOIN public.merchants m ON m.id = o.merchant_id
        LEFT JOIN public.restaurant_settings rs ON rs.merchant_id = o.merchant_id
       WHERE CASE p_signal
         WHEN 'order_pending_unconfirmed' THEN o.status = 'pending' AND o.created_at < now() - interval '5 minutes'
         WHEN 'merchant_unanswered'       THEN o.status = 'pending' AND o.created_at < now() - interval '5 minutes'
         WHEN 'order_ready_no_driver'     THEN o.status = 'ready' AND o.driver_id IS NULL AND o.updated_at < now() - interval '5 minutes'
         WHEN 'order_dispatch_failed'     THEN o.status IN ('confirmed', 'preparing', 'ready') AND o.driver_id IS NULL
                                               AND o.dispatch_status IN ('EXPIRED', 'DECLINED', 'RETURNED')
                                               AND o.updated_at < now() - interval '3 minutes'
         WHEN 'order_prep_late'           THEN o.status IN ('confirmed', 'preparing')
                                               AND COALESCE(o.confirmed_at, o.updated_at)
                                                   < now() - (COALESCE(rs.average_prep_time, 15) + 15) * interval '1 minute'
         WHEN 'order_delivery_late'       THEN o.status = 'delivering'
                                               AND o.updated_at < now() - (COALESCE(m.delivery_time_min, 30) + 20) * interval '1 minute'
         WHEN 'cash_not_collected'        THEN o.status = 'delivered' AND o.payment_method = 'cash'
                                               AND o.cash_collected_at IS NULL AND o.updated_at < now() - interval '24 hours'
         WHEN 'payment_failed'            THEN o.payment_status = 'failed' AND o.created_at >= v_from
         ELSE false END
       ORDER BY o.created_at ASC
       LIMIT v_lim) s;
  ELSIF p_signal = 'topup_pending_long' THEN
    SELECT COALESCE(jsonb_agg(x ORDER BY (x->>'age_minutes')::int DESC), '[]'::jsonb) INTO v_rows FROM (
      SELECT jsonb_build_object(
               'ref', left(t.id::text, 8), 'status', t.status,
               'age_minutes', floor(extract(epoch FROM (now() - t.created_at)) / 60)::int,
               'amount', t.amount, 'payment_method', t.payment_method,
               'customer_first_name', split_part(COALESCE(u.full_name, ''), ' ', 1),
               'phone_tail', CASE WHEN u.phone IS NULL THEN NULL ELSE right(regexp_replace(u.phone, '\D', '', 'g'), 3) END) AS x
        FROM public.topup_requests t
        LEFT JOIN public.users u ON u.id = t.account_id
       WHERE t.status = 'pending' AND t.created_at < now() - interval '60 minutes'
       ORDER BY t.created_at ASC LIMIT v_lim) s;
  ELSIF p_signal = 'driver_delays' THEN
    SELECT COALESCE(jsonb_agg(x ORDER BY (x->>'age_minutes')::int ASC), '[]'::jsonb) INTO v_rows FROM (
      SELECT jsonb_build_object(
               'ref', left(e.id::text, 8), 'status', CASE WHEN e.within_allowance THEN 'within_allowance' ELSE 'over_allowance' END,
               'age_minutes', floor(extract(epoch FROM (now() - e.created_at)) / 60)::int,
               'driver_first_name', split_part(COALESCE(u.full_name, ''), ' ', 1),
               'code', e.reason) AS x
        FROM public.driver_delay_events e
        LEFT JOIN public.users u ON u.id = e.driver_id
       WHERE e.created_at >= v_from
       ORDER BY e.created_at DESC LIMIT v_lim) s;
  ELSIF p_signal = 'push_failed' THEN
    SELECT COALESCE(jsonb_agg(x ORDER BY (x->>'age_minutes')::int ASC), '[]'::jsonb) INTO v_rows FROM (
      SELECT jsonb_build_object(
               'ref', left(n.id::text, 8), 'status', n.push_status,
               'age_minutes', floor(extract(epoch FROM (now() - n.created_at)) / 60)::int,
               'code', left(COALESCE(n.push_error, ''), 60),
               'kind', n.type, 'audience', n.audience) AS x
        FROM public.notifications n
       WHERE n.send_push IS TRUE AND n.created_at >= v_from
         AND (n.push_status = 'failed' OR (n.push_status = 'pending' AND n.created_at < now() - interval '10 minutes'))
       ORDER BY n.created_at DESC LIMIT v_lim) s;
  ELSE
    -- otp_lockouts, otp_expired_unverified: phone tail only
    SELECT COALESCE(jsonb_agg(x ORDER BY (x->>'age_minutes')::int ASC), '[]'::jsonb) INTO v_rows FROM (
      SELECT jsonb_build_object(
               'ref', left(w.id::text, 8),
               'status', CASE WHEN w.locked_until IS NOT NULL THEN 'locked' ELSE 'expired' END,
               'age_minutes', floor(extract(epoch FROM (now() - w.created_at)) / 60)::int,
               'phone_tail', right(regexp_replace(w.phone, '\D', '', 'g'), 3),
               'code', w.purpose, 'attempts', w.attempts) AS x
        FROM public.whatsapp_otp_verifications w
       WHERE w.created_at >= v_from
         AND CASE p_signal
               WHEN 'otp_lockouts' THEN w.locked_until IS NOT NULL
               ELSE (w.verified IS NOT TRUE AND w.consumed_at IS NULL AND w.expires_at < now()) END
       ORDER BY w.created_at DESC LIMIT v_lim) s;
  END IF;

  RETURN jsonb_build_object('signal', p_signal, 'window_minutes', v_win, 'rows', v_rows);
END;
$function$;
REVOKE ALL ON FUNCTION public.radar_drilldown(text, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.radar_drilldown(text, integer, integer) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.radar_set_threshold(p_signal text, p_amber numeric, p_red numeric, p_enabled boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_old public.radar_thresholds;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  SELECT * INTO v_old FROM public.radar_thresholds WHERE signal_key = p_signal FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'UNKNOWN_SIGNAL'; END IF;
  IF p_amber IS NULL OR p_red IS NULL OR p_amber < 0 OR p_red < p_amber OR p_red > 100000 THEN
    RAISE EXCEPTION 'INVALID_THRESHOLD';
  END IF;
  UPDATE public.radar_thresholds
     SET amber = p_amber, red = p_red, enabled = COALESCE(p_enabled, true),
         updated_by = auth.uid(), updated_at = now()
   WHERE signal_key = p_signal;
  PERFORM public.write_audit('radar_set_threshold', 'radar_thresholds', p_signal,
    jsonb_build_object('amber_before', v_old.amber, 'red_before', v_old.red, 'enabled_before', v_old.enabled,
                       'amber', p_amber, 'red', p_red, 'enabled', COALESCE(p_enabled, true)));
  RETURN jsonb_build_object('ok', true);
END;
$function$;
REVOKE ALL ON FUNCTION public.radar_set_threshold(text, numeric, numeric, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.radar_set_threshold(text, numeric, numeric, boolean) TO authenticated, service_role;

-- Edit the default rule of a signal (class, action text, auto-issue flag, enabled).
CREATE OR REPLACE FUNCTION public.radar_set_rule(p_signal text, p_class text, p_action_en text, p_action_ar text, p_auto_issue boolean DEFAULT false, p_enabled boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF p_class IS NULL OR p_class NOT IN ('code', 'ops', 'ux') THEN RAISE EXCEPTION 'INVALID_CLASS'; END IF;
  IF length(btrim(COALESCE(p_action_en, ''))) NOT BETWEEN 1 AND 300
     OR length(btrim(COALESCE(p_action_ar, ''))) NOT BETWEEN 1 AND 300 THEN
    RAISE EXCEPTION 'INVALID_ACTION';
  END IF;
  UPDATE public.radar_rules
     SET class = p_class, suggested_action_en = btrim(p_action_en), suggested_action_ar = btrim(p_action_ar),
         auto_issue = COALESCE(p_auto_issue, false), enabled = COALESCE(p_enabled, true), updated_at = now()
   WHERE signal_key = p_signal AND match = '{}'::jsonb;
  IF NOT FOUND THEN RAISE EXCEPTION 'UNKNOWN_SIGNAL'; END IF;
  PERFORM public.write_audit('radar_set_rule', 'radar_rules', p_signal,
    jsonb_build_object('class', p_class, 'auto_issue', COALESCE(p_auto_issue, false), 'enabled', COALESCE(p_enabled, true)));
  RETURN jsonb_build_object('ok', true);
END;
$function$;
REVOKE ALL ON FUNCTION public.radar_set_rule(text, text, text, text, boolean, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.radar_set_rule(text, text, text, text, boolean, boolean) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.radar_list_rules()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  RETURN COALESCE((SELECT jsonb_agg(jsonb_build_object(
      'signal_key', t.signal_key, 'label_key', 'radar.signal.' || t.signal_key, 'kind', t.kind, 'unit', t.unit,
      'amber', t.amber, 'red', t.red, 'threshold_enabled', t.enabled,
      'class', r.class, 'suggested_action_en', r.suggested_action_en, 'suggested_action_ar', r.suggested_action_ar,
      'where', r.where_template, 'auto_issue', r.auto_issue, 'rule_enabled', r.enabled)
    ORDER BY t.signal_key)
    FROM public.radar_thresholds t
    LEFT JOIN public.radar_rules r ON r.signal_key = t.signal_key AND r.match = '{}'::jsonb), '[]'::jsonb);
END;
$function$;
REVOKE ALL ON FUNCTION public.radar_list_rules() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.radar_list_rules() TO authenticated, service_role;
