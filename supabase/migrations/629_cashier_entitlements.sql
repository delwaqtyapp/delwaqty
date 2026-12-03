-- 629: cashier plan limits, read from the server plan catalog (624).
--
-- Backlog step 4. The numbers live in ONE place: 624's public.cashier_plans.
-- This migration adds the three limit columns to that table and nothing else
-- seeds them - a NULL limit means "not configured yet" (no ceiling), so the
-- owner decides the numbers in the catalog, not in a migration.
--
--   cashier_plans.max_devices / max_staff / max_branches   NULL = no ceiling,
--                                                          missing row = DENY
--   cashier_entitlements                                   paid extras per shop
--   _cashier_limits(merchant)   plan of the best eligible license + extras
--   _cashier_usage(merchant)    live active counts
--   _cashier_assert_room(m,k)   called by creation paths BEFORE inserting
--   cashier_my_entitlements(m)  owner/staff read of plan, limits and usage
--
-- A shop with no eligible license has zero of everything. So does a shop whose
-- plan has NO row in cashier_plans: missing configuration denies, it never
-- fails open (the v2 patch failed open here, and a trial shop with no catalog
-- row registered 12 devices on live). Only an explicit row with NULL limit
-- columns means unlimited, which is how 'core_custom' is expressed.
--   trial       1 device / 3 staff / 1 branch, not for sale (is_active false)
--   core_custom NULL everywhere: custom terms are set per deal
-- Extra-device pricing is still an owner decision and is not encoded here.
--
-- Idempotent. No top-level BEGIN/COMMIT.

DO $a0$
BEGIN
  IF to_regclass('public.cashier_licenses') IS NULL OR to_regclass('public.merchant_staff') IS NULL
     OR to_regclass('public.cashier_devices') IS NULL OR to_regclass('public.branches') IS NULL
     OR to_regclass('public.cashier_plans') IS NULL
     OR to_regprocedure('public._cashier_entitlement_ok(uuid)') IS NULL THEN
    RAISE EXCEPTION '629 precondition failed: 340/471/624 objects missing';
  END IF;
END
$a0$;

-- 624's plan check predates the two non-sale plans this migration needs, so it
-- is widened once, by name, before the rows go in.
DO $p$
DECLARE v_con text;
BEGIN
  FOR v_con IN
    SELECT c.conname FROM pg_constraint c
     WHERE c.conrelid = 'public.cashier_plans'::regclass
       AND c.contype = 'c'
       AND pg_get_constraintdef(c.oid) ILIKE '%core_monthly%'
  LOOP
    EXECUTE format('ALTER TABLE public.cashier_plans DROP CONSTRAINT %I', v_con);
  END LOOP;
  ALTER TABLE public.cashier_plans ADD CONSTRAINT cashier_plans_plan_check
    CHECK (plan IN ('trial','core_monthly','core_bimonthly','core_quarterly',
                    'core_semiannual','core_annual','core_lifetime','core_custom'));
END $p$;

-- The limits live on the plan catalog 624 already owns. Nullable on purpose.
ALTER TABLE public.cashier_plans ADD COLUMN IF NOT EXISTS max_devices  integer;
ALTER TABLE public.cashier_plans ADD COLUMN IF NOT EXISTS max_staff    integer;
ALTER TABLE public.cashier_plans ADD COLUMN IF NOT EXISTS max_branches integer;

DO $c$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'cashier_plans_limits_nonneg') THEN
    ALTER TABLE public.cashier_plans ADD CONSTRAINT cashier_plans_limits_nonneg CHECK (
      (max_devices  IS NULL OR max_devices  BETWEEN 0 AND 500) AND
      (max_staff    IS NULL OR max_staff    BETWEEN 0 AND 2000) AND
      (max_branches IS NULL OR max_branches BETWEEN 0 AND 500));
  END IF;
END
$c$;

-- The two rows that are not for sale: the trial ceiling (a trial shop must not
-- be uncapped) and the custom deal (explicitly unlimited). is_active = false
-- keeps both out of cashier_plan_catalog(), which only lists sellable plans.
INSERT INTO public.cashier_plans (plan, label_ar, months, price_egp, sort_order, is_active,
                                  max_devices, max_staff, max_branches)
VALUES ('trial',       'تجربة',      NULL, NULL, 90, false, 1,    3,    1),
       ('core_custom', 'اتفاق خاص', NULL, NULL, 91, false, NULL, NULL, NULL)
ON CONFLICT (plan) DO UPDATE
  SET max_devices = EXCLUDED.max_devices, max_staff = EXCLUDED.max_staff,
      max_branches = EXCLUDED.max_branches, is_active = false;

-- Extras granted per shop (paid add-ons; an owner/admin act, clients cannot write).
CREATE TABLE IF NOT EXISTS public.cashier_entitlements (
  merchant_id uuid PRIMARY KEY REFERENCES public.merchants(id) ON DELETE CASCADE,
  extra_devices integer NOT NULL DEFAULT 0 CHECK (extra_devices BETWEEN 0 AND 499),
  extra_staff integer NOT NULL DEFAULT 0 CHECK (extra_staff BETWEEN 0 AND 1999),
  extra_branches integer NOT NULL DEFAULT 0 CHECK (extra_branches BETWEEN 0 AND 499),
  note text CHECK (note IS NULL OR char_length(note) <= 200),
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.cashier_entitlements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cashier_entitlements FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.cashier_entitlements TO authenticated;
DROP POLICY IF EXISTS cashier_entitlements_owner_read ON public.cashier_entitlements;
CREATE POLICY cashier_entitlements_owner_read ON public.cashier_entitlements
  FOR SELECT TO authenticated USING (public.is_merchant_owner(merchant_id));
DROP TRIGGER IF EXISTS cashier_entitlements_a_block_clients_trg ON public.cashier_entitlements;
CREATE TRIGGER cashier_entitlements_a_block_clients_trg
  BEFORE INSERT OR UPDATE OR DELETE ON public.cashier_entitlements
  FOR EACH ROW EXECUTE FUNCTION public._cashier_block_client_writes();

-- Effective limits for a shop: plan of its best eligible license + extras.
-- JSON null means "no ceiling configured"; a shop with no eligible license is
-- zero everywhere (nothing can be created).
CREATE OR REPLACE FUNCTION public._cashier_limits(p_merchant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE v_plan record; e public.cashier_entitlements%ROWTYPE;
BEGIN
  IF NOT public._cashier_entitlement_ok(p_merchant_id) THEN
    RETURN jsonb_build_object('plan', NULL, 'devices', 0, 'staff', 0, 'branches', 0);
  END IF;
  -- Best plan among the shop's licenses; 624 owns the catalog rows.
  SELECT cp.plan, cp.max_devices, cp.max_staff, cp.max_branches INTO v_plan
    FROM public.cashier_licenses l
    JOIN public.cashier_plans cp ON cp.plan = l.plan
   WHERE l.merchant_id = p_merchant_id AND l.status IN ('issued','active','expired')
   ORDER BY (l.expires_at IS NULL) DESC, l.expires_at DESC NULLS LAST
   LIMIT 1;
  IF NOT FOUND THEN
    -- Fail CLOSED: a plan with no catalog row is a configuration gap, and an
    -- unconfigured shop must not be able to create anything.
    RETURN jsonb_build_object('plan', NULL, 'devices', 0, 'staff', 0, 'branches', 0);
  END IF;
  SELECT * INTO e FROM public.cashier_entitlements WHERE merchant_id = p_merchant_id;
  RETURN jsonb_build_object(
    'plan',     v_plan.plan,
    'devices',  CASE WHEN v_plan.max_devices  IS NULL THEN NULL
                     ELSE v_plan.max_devices  + COALESCE(e.extra_devices, 0)  END,
    'staff',    CASE WHEN v_plan.max_staff    IS NULL THEN NULL
                     ELSE v_plan.max_staff    + COALESCE(e.extra_staff, 0)    END,
    'branches', CASE WHEN v_plan.max_branches IS NULL THEN NULL
                     ELSE v_plan.max_branches + COALESCE(e.extra_branches, 0) END);
END;
$f$;
REVOKE ALL ON FUNCTION public._cashier_limits(uuid) FROM PUBLIC, anon, authenticated;

-- Live usage counts (active devices, active staff, branches).
CREATE OR REPLACE FUNCTION public._cashier_usage(p_merchant_id uuid)
 RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT jsonb_build_object(
    'devices',  (SELECT count(*) FROM public.cashier_devices d WHERE d.merchant_id = p_merchant_id AND d.status = 'active'),
    'staff',    (SELECT count(*) FROM public.merchant_staff s WHERE s.merchant_id = p_merchant_id AND s.is_active),
    'branches', (SELECT count(*) FROM public.branches b WHERE b.merchant_id = p_merchant_id))
$$;
REVOKE ALL ON FUNCTION public._cashier_usage(uuid) FROM PUBLIC, anon, authenticated;

-- Called by creation paths BEFORE inserting. kind: devices | staff | branches.
-- Locks the merchant row so two concurrent creations cannot both take the last
-- slot. A null limit means no ceiling.
CREATE OR REPLACE FUNCTION public._cashier_assert_room(p_merchant_id uuid, p_kind text)
 RETURNS void
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE v_limit integer; v_used integer;
BEGIN
  IF p_kind NOT IN ('devices', 'staff', 'branches') THEN
    RAISE EXCEPTION 'unknown limit kind' USING ERRCODE = '22023';
  END IF;
  PERFORM 1 FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  v_limit := (public._cashier_limits(p_merchant_id) ->> p_kind)::integer;
  v_used  := COALESCE((public._cashier_usage(p_merchant_id) ->> p_kind)::integer, 0);
  IF v_limit IS NOT NULL AND v_used >= v_limit THEN
    RAISE EXCEPTION 'LIMIT_REACHED:%', p_kind USING ERRCODE = 'P0001';
  END IF;
END;
$f$;
REVOKE ALL ON FUNCTION public._cashier_assert_room(uuid, text) FROM PUBLIC, anon, authenticated;

-- Owner/staff read of own plan, limits and usage (staff need can_see_reports).
CREATE OR REPLACE FUNCTION public.cashier_my_entitlements(
  p_merchant_id uuid, p_device_id uuid DEFAULT NULL, p_device_secret text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE a public.cashier_actor_t;
BEGIN
  a := public._cashier_actor(p_merchant_id, 'can_see_reports', p_device_id, p_device_secret, p_device_id IS NOT NULL);
  RETURN jsonb_build_object('limits', public._cashier_limits(p_merchant_id),
                            'usage', public._cashier_usage(p_merchant_id));
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_my_entitlements(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_my_entitlements(uuid, uuid, text) TO authenticated;

-- The extras table is new; pin it. cashier_plans belongs to 624 and keeps its
-- own pin state.
INSERT INTO public.cashier_policy_pins(table_name, pin)
SELECT t, public._cashier_policy_set_md5(t) FROM unnest(ARRAY['cashier_entitlements']) t
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
