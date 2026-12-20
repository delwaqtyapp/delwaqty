-- 1339_merchant_penalty_collection_and_refusal_earning_type_rollback.sql
--
-- Puts back the four bodies 1339 patched and the day view it re-emitted,
-- proves each restore by hash rather than
-- by its own comment, then drops what 1339 added: the admin settlement door, the
-- debit stub behind it, the outstanding view, the outstanding index, the admin
-- review doors (decide, list, pending-review view, disputed index) and the two
-- columns on merchant_penalties. Last, it takes 'refusal_fee' back out of the
-- driver_earnings type check - and refuses if any row still carries it, because a
-- type dropped while rows use it is a table that will not take its own rows back.
--
-- The bodies come back to exactly the ones 1338, 749 and 617 leave:
--   captain_report_customer_refused(uuid,text,boolean)  a5937e2b / 12312  (1338)
--   driver_dashboard_stats(uuid)                        ddb12ef9 / 2705   (749)
--   get_driver_earnings_summary(uuid)                   4444fa07 / 1520   (617)
--   _driver_withdrawable_balance(uuid)                  3414f4d1 / 406    (749)
--   account_day_totals                                  919's view, in_hand
--                                                       without refusal_fee
-- and the file refuses to overwrite a body that is not the one 1339 installed:
--   captain_report_customer_refused  3d59a311 / 12319
--   driver_dashboard_stats           ae159af1 / 2789
--   get_driver_earnings_summary      0b418756 / 1689
--   _driver_withdrawable_balance     61c70576 / 467
--
-- The dashboard's ancestor is 749, not 231: 231 defines the function, 749 patches
-- that body by anchor, so the body the chain has at 1339 is 749's. Rolling back to
-- 231's body would put the cash fare back into the withdrawable balance and the
-- old ownership gate back on the dashboard, which is a rollback that undoes 749.
--
-- 1338's pgTAP file asserted type = 'trip' for the collected refusal and 1339 moved
-- that assertion to 'refusal_fee'; the assertion moves back with this file, in the
-- same commit, because it is the behaviour being undone.
--
-- Restore first, drop last: a rollback that drops and then fails leaves less than
-- it started with.
--
-- Fail closed before anything moves: if refusal_fee rows exist, or a penalty
-- settlement was recorded in the columns this file drops, the guard below
-- refuses with the counts before a single body is restored - the old shape
-- restored three bodies and only then discovered the type could not be
-- removed. The money rows are preserved in place; archiving them is an
-- operator decision, not a silent drop.
-- Agent: arrival-penalty lane

-- 1384 lands on top of this file: it re-emits admin_decide_merchant_penalty
-- and admin_list_merchant_penalties and recreates the pending-review view,
-- so running this undo under it would restore 1338-era bodies over 1384's
-- and strand its deadline machinery on a decision door that no longer
-- knows 'escalated'. Detected first, before anything moves; 1384's sweep
-- is proof it has landed.
DO $pre1384$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
              WHERE n.nspname = 'public' AND p.proname = '_merchant_penalty_ack_sweep') THEN
    RAISE EXCEPTION '1339 rollback: 1384 is still installed (_merchant_penalty_ack_sweep); run 1384''s rollback first';
  END IF;
END $pre1384$;

DO $data_guard$
DECLARE v_fee_rows bigint := 0; v_settled bigint := 0; v_disputed bigint := 0;
BEGIN
  SELECT count(*) INTO v_fee_rows
    FROM public.driver_earnings WHERE type = 'refusal_fee';
  IF to_regclass('public.merchant_penalties') IS NOT NULL
     AND EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'merchant_penalties'
                    AND column_name = 'collected_by') THEN
    SELECT count(*) INTO v_settled
      FROM public.merchant_penalties
     WHERE collected_by IS NOT NULL OR settle_note IS NOT NULL OR state = 'collected';
  END IF;
  -- Dropping admin_decide_merchant_penalty while a penalty sits disputed
  -- strands it: the merchant already objected, his acknowledgement door
  -- answers IN_ADMIN_REVIEW, and the only door that could decide it would
  -- be gone. Decide or export those rows first.
  IF to_regclass('public.merchant_penalties') IS NOT NULL THEN
    SELECT count(*) INTO v_disputed
      FROM public.merchant_penalties WHERE state = 'disputed';
  END IF;
  IF v_fee_rows > 0 OR v_settled > 0 OR v_disputed > 0 THEN
    RAISE EXCEPTION '1339 rollback: refusing before changing anything - % driver_earnings row(s) still carry refusal_fee, % merchant_penalties row(s) carry a recorded settlement (collected_by/settle_note/state=''collected''), and % penalty row(s) sit disputed awaiting the admin decision this file drops; removing the type, dropping the settlement columns, or dropping the decision door would destroy money records or strand undecided claims. Archive/export and settle or decide these rows first, then re-run; nothing has been restored or dropped.',
      v_fee_rows, v_settled, v_disputed;
  END IF;
END $data_guard$;

DO $restore$
DECLARE
  v_def text;
  v_md5 text;
  v_len integer;
  v_n integer;
  c_installed constant text := $lit$(v_driver, v_ride, p_order_id, 'refusal_fee', v_fee - v_commission, 'EGP',$lit$;
  c_original constant text := $lit$(v_driver, v_ride, p_order_id, 'trip', v_fee - v_commission, 'EGP',$lit$;
  d_installed constant text := $lit$IN ('trip','bonus','tip','refusal_fee','cancellation_compensation')$lit$;
  d_original constant text := $lit$IN ('trip','bonus','tip')$lit$;
  s_installed constant text := $lit$IN ('trip', 'bonus', 'tip', 'adjustment', 'refusal_fee')$lit$;
  s_original constant text := $lit$IN ('trip', 'bonus', 'tip', 'adjustment')$lit$;
  s_net_installed constant text := $lit$'trip_net', COALESCE(sum(amount) FILTER (WHERE type = 'trip'), 0),
    'refusal_fees', COALESCE(sum(amount) FILTER (WHERE type = 'refusal_fee'), 0),
    'trip_count', count(*) FILTER (WHERE type = 'trip'),$lit$;
  s_net_original constant text := $lit$'trip_net', COALESCE(sum(amount) FILTER (WHERE type = 'trip'), 0),$lit$;
  w_installed constant text := $lit$       - COALESCE(SUM(CASE WHEN de.type = 'refusal_fee'
                            OR (de.type = 'trip'
                                AND (o.payment_method = 'cash' OR r.payment_method = 'cash'))
                           THEN de.amount ELSE 0 END), 0)$lit$;
  w_original constant text := $lit$       - COALESCE(SUM(CASE WHEN de.type = 'trip'
                            AND (o.payment_method = 'cash' OR r.payment_method = 'cash')
                           THEN de.amount ELSE 0 END), 0)$lit$;
BEGIN
  -- (a) the refusal report
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '3d59a311ed58c629d6e73dfc9456ff73' OR v_len IS DISTINCT FROM 12319 THEN
    RAISE EXCEPTION '1339 rollback: captain_report_customer_refused is md5 % length %, not the body 1339 installed (3d59a311 / 12319); refusing to overwrite a body this file did not write', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, c_installed, ''))) / length(c_installed);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1339 rollback: the refusal_fee booking occurs % times in captain_report_customer_refused, expected exactly 1', v_n;
  END IF;
  EXECUTE replace(v_def, c_installed, c_original);
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'a5937e2bfa458e31938ee7e3867689a7' OR v_len IS DISTINCT FROM 12312 THEN
    RAISE EXCEPTION '1339 rollback: the restored captain_report_customer_refused is md5 % length %, not the body 1338 leaves (a5937e2b / 12312)', v_md5, v_len;
  END IF;

  -- (b) the dashboard
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.driver_dashboard_stats(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'ae159af1e8746decbac6518961492ced' OR v_len IS DISTINCT FROM 2789 THEN
    RAISE EXCEPTION '1339 rollback: driver_dashboard_stats is md5 % length %, not the body 1339 installed (ae159af1 / 2789); refusing to overwrite a body this file did not write', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.driver_dashboard_stats(uuid)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, d_installed, ''))) / length(d_installed);
  IF v_n <> 2 THEN
    RAISE EXCEPTION '1339 rollback: the refusal_fee filter occurs % times in driver_dashboard_stats, expected exactly 2', v_n;
  END IF;
  EXECUTE replace(v_def, d_installed, d_original);
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.driver_dashboard_stats(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'ddb12ef98f88a6397a031e6b0c3c5c25' OR v_len IS DISTINCT FROM 2705 THEN
    RAISE EXCEPTION '1339 rollback: the restored driver_dashboard_stats is md5 % length %, not the body 749 leaves (ddb12ef9 / 2705 = 231''s body after 749''s patches)', v_md5, v_len;
  END IF;

  -- (c) the earnings summary
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.get_driver_earnings_summary(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '0b41875650f150cd2286ef8cee7ac5fb' OR v_len IS DISTINCT FROM 1689 THEN
    RAISE EXCEPTION '1339 rollback: get_driver_earnings_summary is md5 % length %, not the body 1339 installed (0b418756 / 1689); refusing to overwrite a body this file did not write', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.get_driver_earnings_summary(uuid)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, s_net_installed, ''))) / length(s_net_installed);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1339 rollback: the refusal_fees/trip_count lines occur % times in get_driver_earnings_summary, expected exactly 1', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, s_installed, ''))) / length(s_installed);
  IF v_n <> 2 THEN
    RAISE EXCEPTION '1339 rollback: the refusal_fee type list occurs % times in get_driver_earnings_summary, expected exactly 2', v_n;
  END IF;
  EXECUTE replace(replace(v_def, s_net_installed, s_net_original), s_installed, s_original);
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.get_driver_earnings_summary(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '4444fa07682ff31a89d27c53ab57139a' OR v_len IS DISTINCT FROM 1520 THEN
    RAISE EXCEPTION '1339 rollback: the restored get_driver_earnings_summary is md5 % length %, not the body 617 leaves (4444fa07 / 1520)', v_md5, v_len;
  END IF;

  -- (d) the withdrawable balance, back to 749's body
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._driver_withdrawable_balance(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '61c70576438b5ee38d455f2f57c78f23' OR v_len IS DISTINCT FROM 467 THEN
    RAISE EXCEPTION '1339 rollback: _driver_withdrawable_balance is md5 % length %, not the body 1339 installed (61c70576 / 467); refusing to overwrite a body this file did not write', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public._driver_withdrawable_balance(uuid)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, w_installed, ''))) / length(w_installed);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1339 rollback: the refusal_fee subtraction occurs % times in _driver_withdrawable_balance, expected exactly 1', v_n;
  END IF;
  EXECUTE replace(v_def, w_installed, w_original);
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._driver_withdrawable_balance(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '3414f4d1430f2ca5bb158f1e8e2b3e53' OR v_len IS DISTINCT FROM 406 THEN
    RAISE EXCEPTION '1339 rollback: the restored _driver_withdrawable_balance is md5 % length %, not the body 749 leaves (3414f4d1 / 406)', v_md5, v_len;
  END IF;
END $restore$;

-- The day view back to 919's body: same six branches, in_hand for cash trips
-- only. Guarded on the refusal_fee marker 1339 installed, so a view another
-- file has since taught is refused, not overwritten.
DO $view_guard$
DECLARE v_def text;
BEGIN
  IF to_regclass('public.account_day_totals') IS NULL THEN
    RAISE EXCEPTION '1339 rollback: account_day_totals is missing; refusing to recreate a view whose absence this file cannot explain';
  END IF;
  v_def := pg_get_viewdef('public.account_day_totals'::regclass);
  IF position('refusal_fee' IN v_def) = 0 THEN
    RAISE EXCEPTION '1339 rollback: account_day_totals does not know refusal_fee, so it is not the view 1339 installed; refusing to overwrite it';
  END IF;
  IF position('order_direct_payments' IN v_def) = 0 THEN
    RAISE EXCEPTION '1339 rollback: account_day_totals has no direct-payment branch, so it is not built on 919; refusing to overwrite it';
  END IF;
END $view_guard$;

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
  SELECT 'merchant', d.merchant_id, COALESCE(d.confirmed_at, d.created_at), 'earnings',
         'direct_payment', o.subtotal, false
    FROM public.order_direct_payments d
    JOIN public.orders o ON o.id = d.order_id
   WHERE d.state = 'confirmed' AND o.status = 'delivered'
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

REVOKE ALL ON public.account_day_totals FROM PUBLIC, anon, authenticated;

-- The type, once nothing uses it.
DO $type$
DECLARE v_n integer;
BEGIN
  SELECT count(*) INTO v_n FROM public.driver_earnings WHERE type = 'refusal_fee';
  IF v_n > 0 THEN
    RAISE EXCEPTION '1339 rollback: % driver_earnings row(s) still carry refusal_fee; the type cannot be removed while rows use it', v_n;
  END IF;
  ALTER TABLE public.driver_earnings DROP CONSTRAINT IF EXISTS driver_earnings_type_check;
  ALTER TABLE public.driver_earnings ADD CONSTRAINT driver_earnings_type_check
    CHECK (type = ANY (ARRAY['trip'::text, 'bonus'::text, 'tip'::text,
                             'withdrawal'::text, 'adjustment'::text,
                             'cancellation_compensation'::text]));
END $type$;

-- Then the objects.
DROP FUNCTION IF EXISTS public.admin_settle_merchant_penalty(uuid, text);
DROP FUNCTION IF EXISTS public.admin_decide_merchant_penalty(uuid, text, text);
DROP FUNCTION IF EXISTS public.admin_list_merchant_penalties(text, integer);
DROP FUNCTION IF EXISTS public._merchant_penalty_debit(public.merchant_penalties);
DROP VIEW IF EXISTS public.merchant_penalties_outstanding;
DROP VIEW IF EXISTS public.merchant_penalties_pending_review;
DROP INDEX IF EXISTS public.merchant_penalties_outstanding_idx;
DROP INDEX IF EXISTS public.merchant_penalties_disputed_idx;
ALTER TABLE public.merchant_penalties
  DROP COLUMN IF EXISTS collected_by,
  DROP COLUMN IF EXISTS settle_note;

DO $post$
DECLARE v_md5 text; v_len integer; v_def text;
BEGIN
  IF to_regprocedure('public.admin_settle_merchant_penalty(uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION '1339 rollback postcheck: admin_settle_merchant_penalty is still present';
  END IF;
  IF to_regprocedure('public.admin_decide_merchant_penalty(uuid,text,text)') IS NOT NULL
     OR to_regprocedure('public.admin_list_merchant_penalties(text,integer)') IS NOT NULL THEN
    RAISE EXCEPTION '1339 rollback postcheck: an admin penalty review door is still present';
  END IF;
  IF to_regclass('public.merchant_penalties_pending_review') IS NOT NULL THEN
    RAISE EXCEPTION '1339 rollback postcheck: the pending-review view is still present';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_indexes
              WHERE schemaname = 'public'
                AND indexname = 'merchant_penalties_disputed_idx') THEN
    RAISE EXCEPTION '1339 rollback postcheck: the disputed index is still present';
  END IF;
  IF to_regprocedure('public._merchant_penalty_debit(public.merchant_penalties)') IS NOT NULL THEN
    RAISE EXCEPTION '1339 rollback postcheck: the penalty debit stub is still present';
  END IF;
  IF to_regclass('public.merchant_penalties_outstanding') IS NOT NULL THEN
    RAISE EXCEPTION '1339 rollback postcheck: the outstanding view is still present';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_indexes
              WHERE schemaname = 'public'
                AND indexname = 'merchant_penalties_outstanding_idx') THEN
    RAISE EXCEPTION '1339 rollback postcheck: the outstanding index is still present';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'merchant_penalties'
                AND column_name IN ('collected_by','settle_note')) THEN
    RAISE EXCEPTION '1339 rollback postcheck: the settlement columns are still present';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conname = 'driver_earnings_type_check'
                AND pg_get_constraintdef(oid) LIKE '%refusal_fee%') THEN
    RAISE EXCEPTION '1339 rollback postcheck: driver_earnings_type_check still accepts refusal_fee';
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'a5937e2bfa458e31938ee7e3867689a7' OR v_len IS DISTINCT FROM 12312 THEN
    RAISE EXCEPTION '1339 rollback postcheck: captain_report_customer_refused is %/%, not the body 1338 leaves', v_md5, v_len;
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._driver_withdrawable_balance(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '3414f4d1430f2ca5bb158f1e8e2b3e53' OR v_len IS DISTINCT FROM 406 THEN
    RAISE EXCEPTION '1339 rollback postcheck: _driver_withdrawable_balance is %/%, not the body 749 leaves', v_md5, v_len;
  END IF;
  v_def := pg_get_viewdef('public.account_day_totals'::regclass);
  IF position('refusal_fee' IN v_def) > 0 THEN
    RAISE EXCEPTION '1339 rollback postcheck: account_day_totals still marks refusal_fee in_hand';
  END IF;
  IF position('order_direct_payments' IN v_def) = 0 THEN
    RAISE EXCEPTION '1339 rollback postcheck: account_day_totals lost 919''s direct-payment branch';
  END IF;
  IF has_table_privilege('anon', 'public.account_day_totals', 'SELECT')
     OR has_table_privilege('authenticated', 'public.account_day_totals', 'SELECT') THEN
    RAISE EXCEPTION '1339 rollback postcheck: a client role can select the day view';
  END IF;
END $post$;
