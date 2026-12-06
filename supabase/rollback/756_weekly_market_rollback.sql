-- Rollback for migration 756 (Weekly Market). Restores the pre-756 state
-- byte-identically where a body is replaced (manage_offer) and drops the
-- objects 756 added. Run as a single transaction (the applier wraps it).
-- Order: triggers/functions first, then the manage_offer restore, then the
-- columns (a column drop would break the functions that read it).

DO $rb$
DECLARE
  v_def  text;
  v_new  text;
  v_hits int;
  v_new_cols text := E'       product_ids, is_active, is_automatic, is_weekly_market, starts_at, expires_at)';
  v_old_cols text := E'       product_ids, is_active, is_automatic, starts_at, expires_at)';
  v_new_vals text := E'      COALESCE((p_offer->>\'is_active\')::boolean, true),\n      COALESCE((p_offer->>\'is_automatic\')::boolean, false),\n      COALESCE((p_offer->>\'is_weekly_market\')::boolean, false),';
  v_old_vals text := E'      COALESCE((p_offer->>\'is_active\')::boolean, true),\n      COALESCE((p_offer->>\'is_automatic\')::boolean, false),';
BEGIN
  -- manage_offer must still carry the 756 patch (else the rollback target
  -- has drifted and a blind restore would corrupt it).
  IF to_regprocedure('public.manage_offer(text,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'RB-756: manage_offer(text,jsonb) missing — rollback target drifted';
  END IF;
  v_def := pg_get_functiondef('public.manage_offer(text,jsonb)'::regprocedure);
  SELECT count(*) INTO v_hits
    FROM (SELECT 1 WHERE position(v_new_cols IN v_def) > 0) s;
  IF v_hits <> 1 THEN
    RAISE EXCEPTION 'RB-756: manage_offer patched column anchor must occur exactly once, got %', v_hits;
  END IF;
  SELECT count(*) INTO v_hits
    FROM (SELECT 1
            FROM regexp_matches(v_def, 'COALESCE\(\(p_offer->>''is_weekly_market''\)::boolean, false\),', 'g')) s;
  IF v_hits <> 1 THEN
    RAISE EXCEPTION 'RB-756: manage_offer patched VALUES anchor must occur exactly once, got %', v_hits;
  END IF;
  v_new := replace(v_def, v_new_cols, v_old_cols);
  v_new := replace(v_new, v_new_vals, v_old_vals);
  IF v_new = v_def THEN
    RAISE EXCEPTION 'RB-756: manage_offer restore applied nothing (anchors drifted)';
  END IF;
  EXECUTE v_new;
END
$rb$;

DROP TRIGGER IF EXISTS trg_guard_weekly_market_day ON public.platform_settings;
DROP FUNCTION IF EXISTS public.guard_weekly_market_day();
DROP FUNCTION IF EXISTS public.admin_set_weekly_market_day(smallint);
DROP FUNCTION IF EXISTS public.merchant_set_weekly_market(uuid, boolean);
DROP FUNCTION IF EXISTS public.list_weekly_market_offers(int);

ALTER TABLE public.platform_settings
  DROP CONSTRAINT IF EXISTS platform_settings_weekly_market_day_check;
ALTER TABLE public.platform_settings
  DROP COLUMN IF EXISTS weekly_market_day;
ALTER TABLE public.offers
  DROP COLUMN IF EXISTS is_weekly_market;
