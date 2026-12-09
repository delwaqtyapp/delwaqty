-- 1275_merchant_penalty_collection_and_refusal_earning_type_rollback.sql
--
-- Puts back the three bodies 1275 patched, proves each restore by hash rather than
-- by its own comment, then drops what 1275 added: the collection door, the debit
-- behind it, the appeal and the cancel, the platform-side queue, the outstanding
-- view, the outstanding index, the seven columns on merchant_penalties, the
-- 'penalty' kind on the merchant insurance ledger, and the 'merchant_penalty'
-- reference type on platform_commissions. Last, it takes 'refusal_fee'
-- back out of the driver_earnings type check - and refuses if any row still carries
-- it, because a type dropped while rows use it is a table that will not take its
-- own rows back. The ledger kind refuses the same way, for the same reason: a
-- 'penalty' row left behind would fail the narrower check on the next update.
--
-- The money this file's objects took cannot be given back by a rollback: a
-- collected penalty leaves a ledger row and a lower balance, and dropping the
-- functions does not move either. That is stated here rather than repaired, because
-- inventing a credit on the way out is how a rollback becomes a second money path.
--
-- The bodies come back to exactly the ones 1274, 231 and 617 leave:
--   captain_report_customer_refused(uuid,text,boolean)  e9e02622 / 11931  (1274)
--   driver_dashboard_stats(uuid)                        5d38c1c6 / 2395   (231)
--   get_driver_earnings_summary(uuid)                   4444fa07 / 1520   (617)
-- and the file refuses to overwrite a body that is not the one 1275 installed:
--   captain_report_customer_refused  0aa44825 / 11938
--   driver_dashboard_stats           ea061128 / 2479
--   get_driver_earnings_summary      0b418756 / 1689
--
-- 1274's pgTAP file asserted type = 'trip' for the collected refusal and 1275 moved
-- that assertion to 'refusal_fee'; the assertion moves back with this file, in the
-- same commit, because it is the behaviour being undone.
--
-- Restore first, drop last: a rollback that drops and then fails leaves less than
-- it started with.
-- Agent: arrival-penalty lane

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
BEGIN
  -- (a) the refusal report
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '0aa4482589bfeabd42ffefd369125ecc' OR v_len IS DISTINCT FROM 11938 THEN
    RAISE EXCEPTION '1275 rollback: captain_report_customer_refused is md5 % length %, not the body 1275 installed (0aa44825 / 11938); refusing to overwrite a body this file did not write', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, c_installed, ''))) / length(c_installed);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1275 rollback: the refusal_fee booking occurs % times in captain_report_customer_refused, expected exactly 1', v_n;
  END IF;
  EXECUTE replace(v_def, c_installed, c_original);
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'e9e02622745088bb41de38548ae9a37b' OR v_len IS DISTINCT FROM 11931 THEN
    RAISE EXCEPTION '1275 rollback: the restored captain_report_customer_refused is md5 % length %, not the body 1274 leaves (e9e02622 / 11931)', v_md5, v_len;
  END IF;

  -- (b) the dashboard
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.driver_dashboard_stats(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'ea06112842d65edbf77c6473c6c84254' OR v_len IS DISTINCT FROM 2479 THEN
    RAISE EXCEPTION '1275 rollback: driver_dashboard_stats is md5 % length %, not the body 1275 installed (ea061128 / 2479); refusing to overwrite a body this file did not write', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.driver_dashboard_stats(uuid)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, d_installed, ''))) / length(d_installed);
  IF v_n <> 2 THEN
    RAISE EXCEPTION '1275 rollback: the refusal_fee filter occurs % times in driver_dashboard_stats, expected exactly 2', v_n;
  END IF;
  EXECUTE replace(v_def, d_installed, d_original);
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.driver_dashboard_stats(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '5d38c1c61151b329c21d8a777b47a67c' OR v_len IS DISTINCT FROM 2395 THEN
    RAISE EXCEPTION '1275 rollback: the restored driver_dashboard_stats is md5 % length %, not the body 231 leaves (5d38c1c6 / 2395)', v_md5, v_len;
  END IF;

  -- (c) the earnings summary
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.get_driver_earnings_summary(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '0b41875650f150cd2286ef8cee7ac5fb' OR v_len IS DISTINCT FROM 1689 THEN
    RAISE EXCEPTION '1275 rollback: get_driver_earnings_summary is md5 % length %, not the body 1275 installed (0b418756 / 1689); refusing to overwrite a body this file did not write', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.get_driver_earnings_summary(uuid)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, s_net_installed, ''))) / length(s_net_installed);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1275 rollback: the refusal_fees/trip_count lines occur % times in get_driver_earnings_summary, expected exactly 1', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, s_installed, ''))) / length(s_installed);
  IF v_n <> 2 THEN
    RAISE EXCEPTION '1275 rollback: the refusal_fee type list occurs % times in get_driver_earnings_summary, expected exactly 2', v_n;
  END IF;
  EXECUTE replace(replace(v_def, s_net_installed, s_net_original), s_installed, s_original);
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.get_driver_earnings_summary(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '4444fa07682ff31a89d27c53ab57139a' OR v_len IS DISTINCT FROM 1520 THEN
    RAISE EXCEPTION '1275 rollback: the restored get_driver_earnings_summary is md5 % length %, not the body 617 leaves (4444fa07 / 1520)', v_md5, v_len;
  END IF;
END $restore$;

-- The type, once nothing uses it.
DO $type$
DECLARE v_n integer;
BEGIN
  SELECT count(*) INTO v_n FROM public.driver_earnings WHERE type = 'refusal_fee';
  IF v_n > 0 THEN
    RAISE EXCEPTION '1275 rollback: % driver_earnings row(s) still carry refusal_fee; the type cannot be removed while rows use it', v_n;
  END IF;
  ALTER TABLE public.driver_earnings DROP CONSTRAINT IF EXISTS driver_earnings_type_check;
  ALTER TABLE public.driver_earnings ADD CONSTRAINT driver_earnings_type_check
    CHECK (type = ANY (ARRAY['trip'::text, 'bonus'::text, 'tip'::text,
                             'withdrawal'::text, 'adjustment'::text,
                             'cancellation_compensation'::text]));
END $type$;

-- The ledger kind, once nothing uses it.
DO $ledger_kind$
DECLARE v_n integer;
BEGIN
  SELECT count(*) INTO v_n FROM public.merchant_insurance_ledger WHERE kind = 'penalty';
  IF v_n > 0 THEN
    RAISE EXCEPTION '1275 rollback: % merchant_insurance_ledger row(s) still carry the penalty kind; the ledger cannot take its narrower check back while they are there', v_n;
  END IF;
  ALTER TABLE public.merchant_insurance_ledger DROP CONSTRAINT IF EXISTS merchant_insurance_ledger_kind_check;
  ALTER TABLE public.merchant_insurance_ledger
    ADD CONSTRAINT merchant_insurance_ledger_kind_check
    CHECK (kind = ANY (ARRAY['topup'::text, 'withdraw'::text, 'refund_payout'::text, 'adjust'::text]));
END $ledger_kind$;

-- The reference_type check, once nothing uses it.
DO $commission_kind$
DECLARE v_n integer;
BEGIN
  SELECT count(*) INTO v_n FROM public.platform_commissions WHERE reference_type = 'merchant_penalty';
  IF v_n > 0 THEN
    RAISE EXCEPTION '1275 rollback: % platform_commissions row(s) still carry the merchant_penalty reference type; the check cannot be narrowed while they are there, and deleting revenue rows is not a rollback', v_n;
  END IF;
  ALTER TABLE public.platform_commissions DROP CONSTRAINT IF EXISTS platform_commissions_reference_type_check;
  ALTER TABLE public.platform_commissions
    ADD CONSTRAINT platform_commissions_reference_type_check
    CHECK (reference_type = ANY (ARRAY['order'::text, 'order_driver'::text, 'ride'::text,
                                       'service_booking'::text, 'pos_sale'::text]));
END $commission_kind$;

-- Then the objects.
DROP FUNCTION IF EXISTS public.admin_merchant_penalties_outstanding(uuid, integer);
DROP FUNCTION IF EXISTS public.admin_waive_merchant_penalty(uuid, text);
DROP FUNCTION IF EXISTS public.merchant_appeal_penalty(uuid, text);
DROP FUNCTION IF EXISTS public.admin_settle_merchant_penalty(uuid, text);
DROP FUNCTION IF EXISTS public._merchant_penalty_debit(public.merchant_penalties);
DROP VIEW IF EXISTS public.merchant_penalties_outstanding;
DROP INDEX IF EXISTS public.merchant_penalties_outstanding_idx;
ALTER TABLE public.merchant_penalties
  DROP COLUMN IF EXISTS collected_by,
  DROP COLUMN IF EXISTS settle_note,
  DROP COLUMN IF EXISTS appealed_at,
  DROP COLUMN IF EXISTS appeal_reason,
  DROP COLUMN IF EXISTS waived_at,
  DROP COLUMN IF EXISTS waived_by,
  DROP COLUMN IF EXISTS waive_reason;

DO $post$
DECLARE v_md5 text; v_len integer;
BEGIN
  IF to_regprocedure('public.admin_settle_merchant_penalty(uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION '1275 rollback postcheck: admin_settle_merchant_penalty is still present';
  END IF;
  IF to_regprocedure('public._merchant_penalty_debit(public.merchant_penalties)') IS NOT NULL THEN
    RAISE EXCEPTION '1275 rollback postcheck: the penalty debit is still present';
  END IF;
  IF to_regprocedure('public.admin_waive_merchant_penalty(uuid,text)') IS NOT NULL
     OR to_regprocedure('public.merchant_appeal_penalty(uuid,text)') IS NOT NULL
     OR to_regprocedure('public.admin_merchant_penalties_outstanding(uuid,integer)') IS NOT NULL THEN
    RAISE EXCEPTION '1275 rollback postcheck: the appeal, the cancel or the platform queue is still present';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conname = 'merchant_insurance_ledger_kind_check'
                AND pg_get_constraintdef(oid) LIKE '%penalty%') THEN
    RAISE EXCEPTION '1275 rollback postcheck: merchant_insurance_ledger_kind_check still accepts penalty';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conname = 'platform_commissions_reference_type_check'
                AND pg_get_constraintdef(oid) LIKE '%merchant_penalty%') THEN
    RAISE EXCEPTION '1275 rollback postcheck: platform_commissions_reference_type_check still accepts merchant_penalty';
  END IF;
  IF to_regclass('public.merchant_penalties_outstanding') IS NOT NULL THEN
    RAISE EXCEPTION '1275 rollback postcheck: the outstanding view is still present';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_indexes
              WHERE schemaname = 'public'
                AND indexname = 'merchant_penalties_outstanding_idx') THEN
    RAISE EXCEPTION '1275 rollback postcheck: the outstanding index is still present';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'merchant_penalties'
                AND column_name IN ('collected_by','settle_note','appealed_at','appeal_reason',
                                    'waived_at','waived_by','waive_reason')) THEN
    RAISE EXCEPTION '1275 rollback postcheck: the settlement or appeal columns are still present';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conname = 'driver_earnings_type_check'
                AND pg_get_constraintdef(oid) LIKE '%refusal_fee%') THEN
    RAISE EXCEPTION '1275 rollback postcheck: driver_earnings_type_check still accepts refusal_fee';
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'e9e02622745088bb41de38548ae9a37b' OR v_len IS DISTINCT FROM 11931 THEN
    RAISE EXCEPTION '1275 rollback postcheck: captain_report_customer_refused is %/%, not the body 1274 leaves', v_md5, v_len;
  END IF;
END $post$;
