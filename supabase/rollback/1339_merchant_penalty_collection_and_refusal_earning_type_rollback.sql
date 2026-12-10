-- 1339_merchant_penalty_collection_and_refusal_earning_type_rollback.sql
--
-- Puts back the three bodies 1339 patched, proves each restore by hash rather than
-- by its own comment, then drops what 1339 added: the admin settlement door, the
-- debit stub behind it, the outstanding view, the outstanding index and the two
-- columns on merchant_penalties. Last, it takes 'refusal_fee' back out of the
-- driver_earnings type check - and refuses if any row still carries it, because a
-- type dropped while rows use it is a table that will not take its own rows back.
--
-- The bodies come back to exactly the ones 1338, 749 and 617 leave:
--   captain_report_customer_refused(uuid,text,boolean)  b4921c92 / 11931  (1338)
--   driver_dashboard_stats(uuid)                        ddb12ef9 / 2705   (749)
--   get_driver_earnings_summary(uuid)                   4444fa07 / 1520   (617)
-- and the file refuses to overwrite a body that is not the one 1339 installed:
--   captain_report_customer_refused  d0edc8b1 / 11938
--   driver_dashboard_stats           ae159af1 / 2789
--   get_driver_earnings_summary      0b418756 / 1689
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
  IF v_md5 IS DISTINCT FROM 'd0edc8b16c2cff786969d7f6535ea3fc' OR v_len IS DISTINCT FROM 11938 THEN
    RAISE EXCEPTION '1339 rollback: captain_report_customer_refused is md5 % length %, not the body 1339 installed (d0edc8b1 / 11938); refusing to overwrite a body this file did not write', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, c_installed, ''))) / length(c_installed);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1339 rollback: the refusal_fee booking occurs % times in captain_report_customer_refused, expected exactly 1', v_n;
  END IF;
  EXECUTE replace(v_def, c_installed, c_original);
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'b4921c92efc6946561812c3288d9b3f2' OR v_len IS DISTINCT FROM 11931 THEN
    RAISE EXCEPTION '1339 rollback: the restored captain_report_customer_refused is md5 % length %, not the body 1338 leaves (b4921c92 / 11931)', v_md5, v_len;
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
END $restore$;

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
DROP FUNCTION IF EXISTS public._merchant_penalty_debit(public.merchant_penalties);
DROP VIEW IF EXISTS public.merchant_penalties_outstanding;
DROP INDEX IF EXISTS public.merchant_penalties_outstanding_idx;
ALTER TABLE public.merchant_penalties
  DROP COLUMN IF EXISTS collected_by,
  DROP COLUMN IF EXISTS settle_note;

DO $post$
DECLARE v_md5 text; v_len integer;
BEGIN
  IF to_regprocedure('public.admin_settle_merchant_penalty(uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION '1339 rollback postcheck: admin_settle_merchant_penalty is still present';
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
  IF v_md5 IS DISTINCT FROM 'b4921c92efc6946561812c3288d9b3f2' OR v_len IS DISTINCT FROM 11931 THEN
    RAISE EXCEPTION '1339 rollback postcheck: captain_report_customer_refused is %/%, not the body 1338 leaves', v_md5, v_len;
  END IF;
END $post$;
