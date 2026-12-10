-- 1288: retire merchant_wallet_settings.delivery_commission_pct
--
-- 533 shipped the merchant wallet with two percentages and a header stating the
-- model as "3% of orders.subtotal (before discounts) + 5% of the accepted
-- delivery quote" (533:5). The second leg lived in _direct_commission_post,
-- which read the accepted quote, multiplied by delivery_commission_pct
-- (533:270), and posted a 'delivery_commission' debit to the merchant wallet.
--
-- 749 removed that leg (749:3909, Q-5 DECIDED) and its postcheck raises if the
-- leg is ever posted again (749:4553). The column was not removed with it. It
-- stayed on a live table as NOT NULL DEFAULT 5, writable through
-- owner_update_wallet_settings, returned by owner_get_wallet_settings, and
-- asserted as "the default" by 533_merchant_commission_wallet_test.sql.
--
-- Nothing charges it. That is the hazard: a reader who goes looking for where
-- the 5% lives finds a column that defaults to 5 and wires it back up. The
-- cancelled rate is only safe once the column cannot be mistaken for an active
-- one. This migration makes it unmistakable:
--
--   1. rename it to retired_delivery_commission_pct (the historical value is
--      kept, not silently dropped);
--   2. drop NOT NULL and the DEFAULT so it cannot supply a number;
--   3. comment it with the decision that retired it;
--   4. stop owner_update_wallet_settings accepting the key, and refuse that key
--      by name (RETIRED_DELIVERY_COMMISSION) so an owner client learns why;
--   5. withhold it from owner_get_wallet_settings so the owner UI cannot read
--      it back as a live setting.
--
-- Not touched, deliberately: merchant_commission_ledger.kind still allows
-- 'delivery_commission', because rows posted before 749 are history and must
-- stay readable, and the Flutter merchant wallet still labels those rows.
--
-- The merchant rate itself is unchanged by this file: still
-- merchant_commission_pct DEFAULT 3, still resolved through
-- _resolve_commission_rate (749:545) at charge time.
--
-- Numbering: 1288. What is measured: check_migration_numbers --next-free
-- reported the highest number on origin/master as 1273 when this branch was
-- cut, and 1286 is held by the carried-shortfall migration in its own PR.
-- What is not measured: which number another lane is about to open. This file
-- first took 1287; the ledger keeper is re-cutting a duplicate 1286 to 1287,
-- and that takes precedence, so this file moved up one. The ledger allocates
-- from here; if it says otherwise this file renumbers before merge.

-- ---------- 1-3. the column ----------
ALTER TABLE public.merchant_wallet_settings
  RENAME COLUMN delivery_commission_pct TO retired_delivery_commission_pct;

ALTER TABLE public.merchant_wallet_settings
  ALTER COLUMN retired_delivery_commission_pct DROP NOT NULL,
  ALTER COLUMN retired_delivery_commission_pct DROP DEFAULT;

DO $c1288$
BEGIN
  -- the CHECK follows the rename; rename it too so it does not advertise the
  -- retired name. Auto-generated name, so guard it.
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conrelid = 'public.merchant_wallet_settings'::regclass
                AND conname = 'merchant_wallet_settings_delivery_commission_pct_check') THEN
    ALTER TABLE public.merchant_wallet_settings
      RENAME CONSTRAINT merchant_wallet_settings_delivery_commission_pct_check
      TO merchant_wallet_settings_retired_delivery_commission_pct_check;
  END IF;
END $c1288$;

COMMENT ON COLUMN public.merchant_wallet_settings.retired_delivery_commission_pct IS
  'RETIRED by 1288. This drove the 5% delivery-quote leg that 749 removed from _direct_commission_post (Q-5 DECIDED). Nothing reads it; no default; do not wire it up again without an owner decision recorded in the migration that does it.';

-- ---------- 4-5. the two owner RPCs, patched from their installed bodies ----------
-- Both bodies are pinned by md5(prosrc) and length(prosrc) so a drift in 533 is
-- a loud failure here instead of a silent overwrite of someone else's change.
DO $g1288$
DECLARE v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.owner_update_wallet_settings(jsonb)'::regprocedure;
  IF v_src LIKE '%RETIRED_DELIVERY_COMMISSION%' THEN
    RAISE NOTICE '1288: owner_update_wallet_settings already patched';
  ELSIF md5(v_src) <> '36d4ce2afe0d81262105775b01924e36' OR length(v_src) <> 1434 THEN
    RAISE EXCEPTION '1288: owner_update_wallet_settings body drifted (md5 % length %), expected 36d4ce2afe0d81262105775b01924e36 / 1434',
      md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.owner_get_wallet_settings()'::regprocedure;
  IF v_src LIKE '%retired_delivery_commission_pct%' THEN
    RAISE NOTICE '1288: owner_get_wallet_settings already patched';
  ELSIF md5(v_src) <> 'cbe1541634f54ebbeb7299cf4a77d99f' OR length(v_src) <> 499 THEN
    RAISE EXCEPTION '1288: owner_get_wallet_settings body drifted (md5 % length %), expected cbe1541634f54ebbeb7299cf4a77d99f / 499',
      md5(v_src), length(v_src);
  END IF;
END $g1288$;

-- 1288: the 5% delivery-quote setting is retired; the key is refused by name
-- and the assignment removed. Everything else in this body is 533's, verbatim.
CREATE OR REPLACE FUNCTION public.owner_update_wallet_settings(p_settings jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE k text; allowed text[] := ARRAY['merchant_commission_pct','unlock_buffer','warn_lead_hours','lock_enabled','override_hours'];
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_settings IS NULL OR jsonb_typeof(p_settings) <> 'object' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID'); END IF;
  -- 1288: the 5% delivery-quote leg was removed by 749 (Q-5 DECIDED). The
  -- setting that drove it is retired: refuse it by name so an owner client
  -- learns why, rather than a generic UNKNOWN_KEY or silence.
  IF p_settings ? 'delivery_commission_pct' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'RETIRED_DELIVERY_COMMISSION');
  END IF;
  FOR k IN SELECT jsonb_object_keys(p_settings) LOOP
    IF NOT (k = ANY (allowed)) THEN RETURN jsonb_build_object('ok', false, 'code', 'UNKNOWN_KEY'); END IF;
  END LOOP;
  UPDATE public.merchant_wallet_settings SET
    merchant_commission_pct = COALESCE((p_settings->>'merchant_commission_pct')::numeric, merchant_commission_pct),
    unlock_buffer = COALESCE((p_settings->>'unlock_buffer')::numeric, unlock_buffer),
    warn_lead_hours = COALESCE((p_settings->>'warn_lead_hours')::integer, warn_lead_hours),
    lock_enabled = COALESCE((p_settings->>'lock_enabled')::boolean, lock_enabled),
    override_hours = COALESCE((p_settings->>'override_hours')::integer, override_hours),
    updated_by = auth.uid(), updated_at = now()
   WHERE id = 1;
  INSERT INTO public.merchant_wallet_changes (actor_id, area, detail) VALUES (auth.uid(), 'settings', p_settings);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- 1288: the retired setting is withheld from the owner UI.
CREATE OR REPLACE FUNCTION public.owner_get_wallet_settings()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 1288: the retired 5% delivery-quote setting is not a live number; it is
  -- withheld from the owner UI so it cannot be read back as one.
  RETURN jsonb_build_object('ok', true,
    'settings', (SELECT to_jsonb(s) - 'id' - 'retired_delivery_commission_pct' FROM public.merchant_wallet_settings s WHERE id = 1),
    'limits', COALESCE((SELECT jsonb_agg(jsonb_build_object('region_id', region_id, 'grace_hours', grace_hours, 'debt_cap', debt_cap) ORDER BY region_id NULLS FIRST)
                          FROM public.merchant_wallet_limits), '[]'::jsonb));
END;
$function$;

-- ---------- postcheck ----------
DO $p1288$
DECLARE v text; r record;
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'merchant_wallet_settings'
                AND column_name = 'delivery_commission_pct') THEN
    RAISE EXCEPTION '1288 postcheck: delivery_commission_pct still exists';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'merchant_wallet_settings'
                    AND column_name = 'retired_delivery_commission_pct'
                    AND is_nullable = 'YES' AND column_default IS NULL) THEN
    RAISE EXCEPTION '1288 postcheck: retired column is missing, NOT NULL, or still carries a default';
  END IF;
  IF (SELECT column_default::numeric FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'merchant_wallet_settings'
         AND column_name = 'merchant_commission_pct') IS DISTINCT FROM 3 THEN
    RAISE EXCEPTION '1288 postcheck: merchant_commission_pct default is no longer 3';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.merchant_commission_ledger'::regclass
                    AND pg_get_constraintdef(oid) LIKE '%delivery_commission%') THEN
    RAISE EXCEPTION '1288 postcheck: merchant_commission_ledger no longer accepts the historical delivery_commission kind';
  END IF;
  v := pg_get_functiondef('public.owner_update_wallet_settings(jsonb)'::regprocedure);
  IF position('delivery_commission_pct = COALESCE' in v) > 0 THEN
    RAISE EXCEPTION '1288 postcheck: owner_update_wallet_settings still writes the retired column';
  END IF;
  IF position('RETIRED_DELIVERY_COMMISSION' in v) = 0 THEN
    RAISE EXCEPTION '1288 postcheck: owner_update_wallet_settings does not refuse the retired key by name';
  END IF;
  v := pg_get_functiondef('public.owner_get_wallet_settings()'::regprocedure);
  IF position('retired_delivery_commission_pct' in v) = 0 THEN
    RAISE EXCEPTION '1288 postcheck: owner_get_wallet_settings still exposes the retired setting';
  END IF;

  -- The other half of "the column is gone": nothing may still READ it. plpgsql resolves a
  -- column name when the body runs, so a stale reader applies cleanly and fails the first time
  -- that path executes - on a live money path, with the rename already in production.
  --
  -- Two text traps decide whether this works. The retired name CONTAINS the live name, so
  -- `retired_delivery_commission_pct` is removed first; and a comment mentioning the column is
  -- not a reader, so line and block comments are stripped before the search. What the scan
  -- cannot do: it is a tripwire, not a parser - a `--` inside a string literal strips the rest of
  -- that line, so a read sharing that line would be missed.
  --
  -- owner_update_wallet_settings names the retired key once on purpose, to refuse it by name.
  -- It is excluded from the sweep and pinned separately: exactly one occurrence, and that
  -- occurrence must be the guard statement, so a second reference cannot hide behind the
  -- exclusion.
  FOR r IN
    SELECT p.oid::regprocedure::text AS fn,
           replace(regexp_replace(regexp_replace(p.prosrc, '--[^\n]*', '', 'g'),
                                  '/\*([^*]|\*+[^*/])*\*+/', '', 'g'),
                   'retired_delivery_commission_pct', '') AS src
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public'
       AND p.oid <> 'public.owner_update_wallet_settings(jsonb)'::regprocedure
  LOOP
    IF position('delivery_commission_pct' in r.src) > 0 THEN
      RAISE EXCEPTION '1288 postcheck: % still reads delivery_commission_pct', r.fn;
    END IF;
  END LOOP;

  v := replace(regexp_replace(regexp_replace(
         (SELECT prosrc FROM pg_proc
           WHERE oid = 'public.owner_update_wallet_settings(jsonb)'::regprocedure),
         '--[^\n]*', '', 'g'),
         '/\*([^*]|\*+[^*/])*\*+/', '', 'g'),
       'retired_delivery_commission_pct', '');
  IF (length(v) - length(replace(v, 'delivery_commission_pct', ''))) / length('delivery_commission_pct') <> 1
     OR position('IF p_settings ? ''delivery_commission_pct'' THEN' in v) = 0 THEN
    RAISE EXCEPTION '1288 postcheck: owner_update_wallet_settings names delivery_commission_pct somewhere other than the retired-key guard';
  END IF;
END $p1288$;

-- Rollback: supabase/rollback/1288_retire_delivery_commission_pct_rollback.sql
-- (renames the column back to NOT NULL DEFAULT 5, drops the comment, renames the
-- CHECK back, and reinstates 533's two owner RPC bodies behind a pin on what
-- this file installed).
