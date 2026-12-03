-- Rollback for 672: create_order's reach check goes back to the pre-672 body
-- (no platform fallback, the merchant's own numbers only), the admin setter and
-- its permission backstop are dropped, and the setting column is removed.
--
-- Order matters: the guard trigger goes first (its function reads
-- NEW.default_max_delivery_radius_km), then the setter, then create_order is
-- restored, then the column. Run as the migration owner (postgres). No
-- top-level BEGIN/COMMIT.
--
-- WARNING: after this rollback a merchant that declares no reach of its own is
-- unbounded again - create_order will accept a delivery anywhere. That is the
-- pre-672 behaviour, restored deliberately, and it is the hole 672 closed.

DO $rollback$
DECLARE
  v_oid oid := 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)'::regprocedure;
  v_def text;
  v_new text;
  v_hits int;
  v_new_c text := E'  -- the fallback. A merchant with neither used to have no limit at all; 672 makes\n  -- platform_settings.default_max_delivery_radius_km the last fallback, so every\n  -- merchant with coordinates now has an enforced reach.\n';
  v_old_c text := E'  -- the fallback. A merchant with neither declares no reach, so no limit is\n  -- enforced for them.\n';
  v_new_r text := E'    -- 672: platform-wide fallback. A merchant that declares no reach of its own\n'
               || E'    -- is bounded by platform_settings.default_max_delivery_radius_km instead of\n'
               || E'    -- being unbounded, and the check below therefore always runs.\n'
               || E'    if v_max_radius_km is null then\n'
               || E'      select coalesce(s.default_max_delivery_radius_km, 15) into v_max_radius_km\n'
               || E'      from public.platform_settings s where s.id = ''default'';\n'
               || E'    end if;\n'
               || E'    v_max_radius_km := coalesce(v_max_radius_km, 15);\n'
               || E'    if v_max_radius_km is not null then\n'
               || E'      v_distance_km := 6371.0 * 2.0 * asin(sqrt(';
  v_old_r text := E'    if v_max_radius_km is not null then\n      v_distance_km := 6371.0 * 2.0 * asin(sqrt(';
BEGIN
  -- ─── 1. the permission backstop ─────────────────────────────────────────
  DROP TRIGGER IF EXISTS trg_guard_default_delivery_radius ON public.platform_settings;
  DROP FUNCTION IF EXISTS public.guard_default_delivery_radius();

  -- ─── 2. the admin setter ────────────────────────────────────────────────
  DROP FUNCTION IF EXISTS public.admin_set_default_delivery_radius(numeric);

  -- ─── 3. create_order back to the pre-672 body ───────────────────────────
  IF v_oid IS NOT NULL THEN
    v_def := pg_get_functiondef(v_oid);
    IF position('672: platform-wide fallback' in v_def) = 0 THEN
      RAISE NOTICE '672 rollback: create_order carries no 672 marker; body left alone';
    ELSE
      v_hits := (length(v_def) - length(replace(v_def, v_new_c, ''))) / length(v_new_c);
      IF v_hits <> 1 THEN
        RAISE EXCEPTION '672 rollback: the 672 comment appears % times (expected 1) - body drifted', v_hits;
      END IF;
      v_hits := (length(v_def) - length(replace(v_def, v_new_r, ''))) / length(v_new_r);
      IF v_hits <> 1 THEN
        RAISE EXCEPTION '672 rollback: the 672 reach block appears % times (expected 1) - body drifted', v_hits;
      END IF;
      v_new := replace(replace(v_def, v_new_c, v_old_c), v_new_r, v_old_r);
      IF v_new = v_def THEN
        RAISE EXCEPTION '672 rollback: create_order body was not changed';
      END IF;
      EXECUTE v_new;
      v_def := pg_get_functiondef(v_oid);
      IF position('672: platform-wide fallback' in v_def) > 0 THEN
        RAISE EXCEPTION '672 rollback: create_order still carries the 672 block';
      END IF;
      IF position('DELIVERY_OUT_OF_ZONE' in v_def) = 0 THEN
        RAISE EXCEPTION '672 rollback: create_order lost the out-of-zone rejection';
      END IF;
      IF position('delivery_zones' in v_def) = 0
         OR position('max_delivery_radius_km' in v_def) = 0 THEN
        RAISE EXCEPTION '672 rollback: create_order lost the merchant radius precedence';
      END IF;
      IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
        RAISE EXCEPTION '672 rollback: authenticated lost EXECUTE on create_order';
      END IF;
    END IF;
  END IF;

  -- ─── 4. the setting column ──────────────────────────────────────────────
  ALTER TABLE public.platform_settings
    DROP CONSTRAINT IF EXISTS platform_settings_default_radius_check;
  IF EXISTS (SELECT 1 FROM pg_attribute
              WHERE attrelid = 'public.platform_settings'::regclass
                AND attname = 'default_max_delivery_radius_km'
                AND NOT attisdropped) THEN
    ALTER TABLE public.platform_settings
      DROP COLUMN default_max_delivery_radius_km;
  END IF;

  -- ─── 5. postconditions ──────────────────────────────────────────────────
  IF EXISTS (SELECT 1 FROM pg_attribute
              WHERE attrelid = 'public.platform_settings'::regclass
                AND attname = 'default_max_delivery_radius_km'
                AND NOT attisdropped) THEN
    RAISE EXCEPTION '672 rollback: the radius column survived';
  END IF;
  IF to_regprocedure('public.admin_set_default_delivery_radius(numeric)') IS NOT NULL THEN
    RAISE EXCEPTION '672 rollback: the admin setter survived';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger
              WHERE tgrelid = 'public.platform_settings'::regclass
                AND tgname = 'trg_guard_default_delivery_radius') THEN
    RAISE EXCEPTION '672 rollback: the guard trigger survived';
  END IF;

  RAISE NOTICE '672 rolled back';
END
$rollback$;
