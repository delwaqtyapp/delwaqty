-- Rollback for 919_direct_payments_day_totals.sql.
-- Restores account_day_totals and my_day_movement to their 851 bodies, verbatim. No data is
-- touched: 919 only reads 528's rows.

CREATE OR REPLACE VIEW public.account_day_totals AS
WITH rows_ AS (
  SELECT 'merchant'::text AS account_type, l.merchant_id AS account_id, l.created_at, l.bucket,
         l.entry_type AS kind,
         CASE WHEN l.entry_type = 'credit' THEN l.amount ELSE -l.amount END AS amt,
         false AS in_hand
    FROM public.merchant_ledger l
  UNION ALL
  SELECT 'merchant', l.merchant_id, l.created_at, l.bucket, l.kind, l.amount, false
    FROM public.merchant_cash_ledger l
  UNION ALL
  SELECT 'merchant', l.merchant_id, l.created_at, l.bucket, l.kind, l.amount, false
    FROM public.merchant_commission_ledger l
  UNION ALL
  SELECT 'captain', e.driver_id, COALESCE(e.created_at, now()), e.bucket, e.type, e.amount,
         (e.type = 'trip' AND (lower(COALESCE(o.payment_method, '')) = 'cash'
                               OR lower(COALESCE(r.payment_method, '')) = 'cash'))
    FROM public.driver_earnings e
    LEFT JOIN public.orders o ON o.id = e.order_id
    LEFT JOIN public.rides  r ON r.id = e.ride_id
  UNION ALL
  SELECT 'captain', l.driver_id, l.created_at, l.bucket, l.kind, l.amount, false
    FROM public.driver_commission_ledger l
)
SELECT account_type,
       account_id,
       (created_at AT TIME ZONE 'Africa/Cairo')::date AS day,
       bucket,
       kind,
       in_hand,
       COALESCE(sum(amt) FILTER (WHERE amt > 0), 0)::numeric(14,2)  AS added,
       COALESCE(-sum(amt) FILTER (WHERE amt < 0), 0)::numeric(14,2) AS deducted,
       COALESCE(sum(amt), 0)::numeric(14,2)                         AS net,
       count(*)::integer                                            AS entries
  FROM rows_
 GROUP BY account_type, account_id, (created_at AT TIME ZONE 'Africa/Cairo')::date, bucket, kind, in_hand;

CREATE OR REPLACE FUNCTION public.my_day_movement(p_account_type text DEFAULT NULL, p_account_id uuid DEFAULT NULL,
                                                  p_day date DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r record; v_day date; v_lines jsonb; v_t record;
BEGIN
  SELECT * INTO r FROM public._wallet_resolve_account(p_account_type, p_account_id);
  IF r.o_code IS DISTINCT FROM 'OK' THEN
    RETURN jsonb_build_object('ok', false, 'code', COALESCE(r.o_code, 'NOT_FOUND'));
  END IF;
  v_day := COALESCE(p_day, (now() AT TIME ZONE 'Africa/Cairo')::date);
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'bucket', bucket, 'kind', kind, 'in_hand', in_hand,
           'added', added, 'deducted', deducted, 'net', net, 'entries', entries)
           ORDER BY bucket, kind), '[]'::jsonb)
    INTO v_lines
    FROM public.account_day_totals
   WHERE account_type = r.o_type AND account_id = r.o_id AND day = v_day;
  SELECT COALESCE(sum(added) FILTER (WHERE bucket = 'earnings'), 0)       AS earned,
         COALESCE(sum(added) FILTER (WHERE bucket = 'compensations'), 0)  AS comp_added,
         COALESCE(sum(added), 0)                                          AS added,
         COALESCE(sum(deducted), 0)                                       AS deducted,
         COALESCE(sum(net), 0)                                            AS net,
         COALESCE(sum(entries), 0)                                        AS entries
    INTO v_t
    FROM public.account_day_totals
   WHERE account_type = r.o_type AND account_id = r.o_id AND day = v_day;
  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'account_type', r.o_type, 'account_id', r.o_id, 'day', v_day,
    'has_movement', v_t.entries > 0,
    'earned', v_t.earned, 'compensations_added', v_t.comp_added,
    'added', v_t.added, 'deducted', v_t.deducted, 'net', v_t.net,
    'lines', v_lines, 'currency', 'EGP');
END;
$function$;

DO $post$
BEGIN
  IF position('order_direct_payments' IN pg_get_viewdef('public.account_day_totals'::regclass)) > 0 THEN
    RAISE EXCEPTION '919 rollback postcheck: the day view still reads order_direct_payments';
  END IF;
  IF position('direct_added' IN pg_get_functiondef('public.my_day_movement(text,uuid,date)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '919 rollback postcheck: my_day_movement still returns direct_added';
  END IF;
END
$post$;
