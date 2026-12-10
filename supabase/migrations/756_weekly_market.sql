-- 756: سوق الأسبوع (Weekly Market) — a fixed weekly offers day.
--
-- What this file does
--   1. offers.is_weekly_market boolean NOT NULL DEFAULT false — the
--      merchant opt-in flag for the weekly market.
--   2. platform_settings.weekly_market_day smallint NOT NULL DEFAULT 5
--      CHECK (0..6) — the market day (Postgres DOW: 0=Sunday .. 6=Saturday;
--      5 = Friday, the main weekend/shopping day in Egypt). Singleton row
--      id='default', following the 672 platform_settings pattern.
--   3. admin_set_weekly_market_day(p_day smallint): the owner/country
--      admin setter. Mirrors 672's admin_set_default_delivery_radius
--      (SETTINGS_EDIT + platform scope + validation + write_audit).
--   4. guard_weekly_market_day: a BEFORE UPDATE trigger on platform_settings
--      requiring the same pair as the setter for a change to this column
--      (mirrors 672's guard_default_delivery_radius).
--   5. manage_offer CREATE patch (617 anchor): the INSERT accepts
--      is_weekly_market (default false). The UPDATE path is untouched on
--      purpose — the merchant changes the flag after creation via the
--      dedicated RPC below, which never touches is_active/approval_status
--      and so never trips H2's offers_guard_approval_state.
--   6. merchant_set_weekly_market(p_offer_id, p_opt_in): the merchant
--      opt-in/out RPC. Merchant-owner-only (same check as manage_offer).
--      Updates ONLY is_weekly_market.
--   7. list_weekly_market_offers(p_limit): the customer read path. Returns
--      the current market's offers: approved (H2) + active + automatic +
--      opted-in + window covers the market date + merchant not demo
--      (726 is_demo / is_demo_hidden). Ordered by discount_value DESC,
--      created_at ASC. market_date = this week's market day (today if today
--      is the market day, else the NEXT market day), so customers preview
--      the coming Friday all week and see it live on Friday.
--
-- Dependencies (enforced by A0, abort on drift):
--   * H2 (745) must be merged AND applied first — offers.approval_status
--     is the approval gate (D-64). This PR merges AFTER H2.
--   * 726 must be applied — merchants.is_demo / is_demo_hidden filter
--     out demo shops (D-36/D-66).
--   * 672 must be applied — platform_settings singleton + the setter/guard
--     pattern this file mirrors.
--
-- Rollback: supabase/rollback/756_weekly_market_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $apply$
DECLARE
  v_def  text;
  v_new  text;
  v_hits int;
  v_old_cols text := E'       product_ids, is_active, is_automatic, starts_at, expires_at)';
  v_new_cols text := E'       product_ids, is_active, is_automatic, is_weekly_market, starts_at, expires_at)';
  v_old_vals text := E'      COALESCE((p_offer->>\'is_active\')::boolean, true),\n      COALESCE((p_offer->>\'is_automatic\')::boolean, false),';
  v_new_vals text := E'      COALESCE((p_offer->>\'is_active\')::boolean, true),\n      COALESCE((p_offer->>\'is_automatic\')::boolean, false),\n      COALESCE((p_offer->>\'is_weekly_market\')::boolean, false),';
BEGIN
  -- A0: platform_settings singleton (672 pattern).
  IF to_regclass('public.platform_settings') IS NULL THEN
    RAISE EXCEPTION 'A0: platform_settings missing (672 not applied)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.platform_settings WHERE id = 'default') THEN
    RAISE EXCEPTION 'A0: the platform_settings singleton row is missing';
  END IF;
  -- A0: H2 (745) must be applied — approval_status is the approval gate.
  IF NOT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid = 'public.offers'::regclass
                    AND attname = 'approval_status') THEN
    RAISE EXCEPTION 'A0: offers.approval_status missing — H2 (745) must be applied first';
  END IF;
  -- A0: 726 demo columns (demo-shop filter).
  IF NOT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid = 'public.merchants'::regclass
                    AND attname = 'is_demo') THEN
    RAISE EXCEPTION 'A0: merchants.is_demo missing (726 not applied)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid = 'public.merchants'::regclass
                    AND attname = 'is_demo_hidden') THEN
    RAISE EXCEPTION 'A0: merchants.is_demo_hidden missing (726 not applied)';
  END IF;
  -- A0: manage_offer pre-image pins (617 body, live).
  IF to_regprocedure('public.manage_offer(text,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'A0: manage_offer(text,jsonb) missing';
  END IF;
  v_def := pg_get_functiondef('public.manage_offer(text,jsonb)'::regprocedure);
  SELECT count(*) INTO v_hits
    FROM (SELECT 1 WHERE position(v_old_cols IN v_def) > 0) s;
  IF v_hits <> 1 THEN
    RAISE EXCEPTION 'A0: manage_offer INSERT column anchor must occur exactly once, got %', v_hits;
  END IF;
  -- count occurrences of the two-line VALUES anchor (INSERT only; the
  -- UPDATE lines carry the "is_active = " / "is_automatic = " prefixes)
  SELECT count(*) INTO v_hits
    FROM (SELECT 1
            FROM regexp_matches(v_def, 'COALESCE\(\(p_offer->>''is_active''\)::boolean, true\),\s*\n\s*COALESCE\(\(p_offer->>''is_automatic''\)::boolean, false\),', 'g')) s;
  IF v_hits <> 1 THEN
    RAISE EXCEPTION 'A0: manage_offer INSERT VALUES anchor must occur exactly once, got %', v_hits;
  END IF;

  -- 1. opt-in flag on offers.
  ALTER TABLE public.offers
    ADD COLUMN IF NOT EXISTS is_weekly_market boolean NOT NULL DEFAULT false;

  -- 2. market-day setting on the platform_settings singleton.
  ALTER TABLE public.platform_settings
    ADD COLUMN IF NOT EXISTS weekly_market_day smallint NOT NULL DEFAULT 5;
  ALTER TABLE public.platform_settings
    DROP CONSTRAINT IF EXISTS platform_settings_weekly_market_day_check;
  ALTER TABLE public.platform_settings
    ADD CONSTRAINT platform_settings_weekly_market_day_check
    CHECK (weekly_market_day BETWEEN 0 AND 6);

  -- 5. manage_offer CREATE patch (anchor-gated surgery on the 617 body).
  v_new := replace(v_def, v_old_cols, v_new_cols);
  v_new := replace(v_new, v_old_vals, v_new_vals);
  IF v_new = v_def THEN
    RAISE EXCEPTION 'A0: manage_offer patch applied nothing (anchors drifted)';
  END IF;
  EXECUTE v_new;
END
$apply$;

-- 3. owner/country admin setter (mirrors 672's admin_set_default_delivery_radius).
CREATE OR REPLACE FUNCTION public.admin_set_weekly_market_day(p_day smallint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_day smallint;
BEGIN
  -- SETTINGS_EDIT is not in the default admin matrix, so it reaches an admin
  -- only as a deliberate grant (or the owner, who holds every permission).
  IF NOT public.has_permission('SETTINGS_EDIT') THEN
    RAISE EXCEPTION 'insufficient_privilege: SETTINGS_EDIT required';
  END IF;
  -- Platform-wide value, not a regional one: owner or a country-level admin.
  IF NOT public._admin_write_scope(public._ops_scope_region(NULL)) THEN
    RAISE EXCEPTION 'insufficient_privilege: the weekly market day is platform-wide (owner or country scope)';
  END IF;
  IF p_day IS NULL OR p_day < 0 OR p_day > 6 THEN
    RAISE EXCEPTION 'invalid_market_day: must be between 0 (Sunday) and 6 (Saturday)';
  END IF;

  v_day := p_day;
  UPDATE public.platform_settings
     SET weekly_market_day = v_day,
         updated_at = now()
   WHERE id = 'default';

  PERFORM public.write_audit(
    'WEEKLY_MARKET_DAY_CHANGED', 'platform_settings', 'default',
    jsonb_build_object('weekly_market_day', v_day,
                       'actor', auth.uid()::text));

  RETURN jsonb_build_object('weekly_market_day', v_day);
END
$fn$;
REVOKE ALL ON FUNCTION public.admin_set_weekly_market_day(smallint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_weekly_market_day(smallint) TO authenticated, service_role;

-- 4. guard trigger (mirrors 672's guard_default_delivery_radius).
CREATE OR REPLACE FUNCTION public.guard_weekly_market_day()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  -- Server-side writes (auth.uid() IS NULL: migrations, jobs, service role)
  -- pass; a client write of this column needs SETTINGS_EDIT at platform scope.
  IF auth.uid() IS NOT NULL
     AND NEW.weekly_market_day IS DISTINCT FROM OLD.weekly_market_day
     AND NOT (public.has_permission('SETTINGS_EDIT')
              AND public._admin_write_scope(public._ops_scope_region(NULL))) THEN
    RAISE EXCEPTION 'insufficient_privilege: SETTINGS_EDIT at platform scope is required to change the weekly market day';
  END IF;
  RETURN NEW;
END
$fn$;
REVOKE ALL ON FUNCTION public.guard_weekly_market_day() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_guard_weekly_market_day ON public.platform_settings;
CREATE TRIGGER trg_guard_weekly_market_day
  BEFORE UPDATE ON public.platform_settings
  FOR EACH ROW EXECUTE FUNCTION public.guard_weekly_market_day();

-- 6. merchant opt-in/out RPC. Updates ONLY is_weekly_market, so it never
-- touches is_active / approval_status and never trips H2's guard.
CREATE OR REPLACE FUNCTION public.merchant_set_weekly_market(p_offer_id uuid, p_opt_in boolean)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
  v_row public.offers%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_offer_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MISSING_ID');
  END IF;
  SELECT merchant_id INTO v_merchant FROM public.offers WHERE id = p_offer_id;
  IF v_merchant IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF NOT public._is_merchant_owner_only(v_merchant) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  UPDATE public.offers
     SET is_weekly_market = COALESCE(p_opt_in, false)
   WHERE id = p_offer_id
  RETURNING * INTO v_row;
  RETURN jsonb_build_object('ok', true, 'offer_id', p_offer_id,
                            'is_weekly_market', v_row.is_weekly_market);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_set_weekly_market(uuid, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.merchant_set_weekly_market(uuid, boolean) TO authenticated;

-- 7. customer read path: the current market's offers.
-- market_date = this week's market day (today if today is the market day,
-- else the NEXT market day), computed in Africa/Cairo. Only approved (H2) +
-- active + automatic + opted-in offers whose window covers the market date,
-- from non-demo merchants. Ordered by discount first, then oldest first.
CREATE OR REPLACE FUNCTION public.list_weekly_market_offers(p_limit int DEFAULT 20)
RETURNS TABLE (
  offer_id uuid,
  merchant_id uuid,
  merchant_name text,
  title text,
  description text,
  discount_type text,
  discount_value numeric,
  minimum_order numeric,
  maximum_discount numeric,
  product_ids jsonb,
  starts_at timestamptz,
  expires_at timestamptz,
  market_date date,
  is_live boolean
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_day smallint;
  v_today date;
  v_dow int;
  v_delta int;
  v_market date;
  v_start timestamptz;
  v_end timestamptz;
BEGIN
  SELECT COALESCE(s.weekly_market_day, 5) INTO v_day
    FROM public.platform_settings s WHERE s.id = 'default';
  v_today := (now() AT TIME ZONE 'Africa/Cairo')::date;
  v_dow := EXTRACT(DOW FROM v_today)::int;
  v_delta := (v_day - v_dow + 7) % 7;
  v_market := v_today + v_delta;
  v_start := (v_market::timestamp AT TIME ZONE 'Africa/Cairo');
  v_end := ((v_market + 1)::timestamp AT TIME ZONE 'Africa/Cairo');

  RETURN QUERY
  SELECT o.id, o.merchant_id, m.name, o.title, o.description,
         o.discount_type, o.discount_value, o.minimum_order,
         o.maximum_discount, o.product_ids, o.starts_at, o.expires_at,
         v_market, (v_delta = 0)
    FROM public.offers o
    JOIN public.merchants m ON m.id = o.merchant_id
   WHERE o.is_active IS TRUE
     AND o.is_automatic IS TRUE
     AND o.is_weekly_market IS TRUE
     AND o.approval_status = 'approved'
     AND (o.starts_at IS NULL OR o.starts_at < v_end)
     AND (o.expires_at IS NULL OR o.expires_at >= v_start)
     AND NOT COALESCE(m.is_demo, false)
     AND NOT COALESCE(m.is_demo_hidden, false)
   ORDER BY o.discount_value DESC, o.created_at ASC
   LIMIT GREATEST(COALESCE(p_limit, 20), 1);
END;
$function$;
REVOKE ALL ON FUNCTION public.list_weekly_market_offers(int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_weekly_market_offers(int) TO anon, authenticated;
