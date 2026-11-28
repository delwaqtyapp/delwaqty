-- 471: cashier actor foundation (step 2 of the staff/device/audit design).
-- NO BEHAVIOR CHANGE: nothing calls the new functions yet. Adds
--   * cashier_permission_catalog   fixed list of flags with type and bounds
--   * cashier_role_ceiling         per-role maximum for each flag (in the DB, not the client)
--   * merchant_staff.permissions   jsonb, validated by trigger (keys, types, bounds, ceiling)
--   * cashier_devices              named devices, server-issued secret stored as a salted hash
--   * _cashier_actor()             the single authorization choke point (live checks on every call)
--   * F7 rule                      a staff user id can never be a merchant id or that shop's owner
--   * cashier_policy_pins          snapshot of the policy set on shop tables + assert function (E3)
-- Design: staff and devices narrow the owner's authority; effective flag =
-- min(staff, device, role ceiling). Admins are NOT accepted by the helper
-- (admin actions use admin functions); is_merchant_owner is never used here
-- because it includes admin write scope.
-- Additive only. Re-runnable (idempotent against an already-applied 471).
-- NO top-level BEGIN/COMMIT: the applier owns the transaction (lock_timeout, the
-- registry insert and the commit are one unit). CI lints this (tool/migration_txn_lint.sh).

-- ─── 0. preconditions (A0) ──────────────────────────────────────────────
DO $a0$
DECLARE v_oid oid; v_def text;
BEGIN
  IF to_regclass('public.merchant_staff') IS NULL
     OR to_regclass('public.merchants') IS NULL
     OR to_regclass('public.branches') IS NULL
     OR to_regprocedure('public._is_merchant_owner_only(uuid)') IS NULL
     OR to_regprocedure('public.cashier_license_check(uuid)') IS NULL THEN
    RAISE EXCEPTION '471 precondition failed: 442/359/419 objects missing';
  END IF;
  -- 471 was applied once by mistake (2026-11-28, before registry insert). If the
  -- actor already exists it must be the pinned live version or this file's own.
  v_oid := to_regprocedure('public._cashier_actor(uuid,text,uuid,text,boolean)');
  IF v_oid IS NOT NULL THEN
    v_def := pg_get_functiondef(v_oid);   -- only read when the function exists (fresh DBs have none)
    IF position('471/g1-g2' in v_def) = 0 AND md5(v_def) <> '477a79a128274b54a29c0ff3304441f5' THEN
      RAISE EXCEPTION '471 precondition failed: _cashier_actor drifted from the pinned live version';
    END IF;
  END IF;
  IF to_regprocedure('extensions.digest(bytea,text)') IS NULL
     OR to_regprocedure('extensions.gen_random_bytes(integer)') IS NULL THEN
    RAISE EXCEPTION '471 precondition failed: pgcrypto not in schema extensions';
  END IF;
END
$a0$;

-- ─── 1. permission catalog ──────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.cashier_permission_catalog (
  flag text PRIMARY KEY CHECK (flag ~ '^[a-z][a-z0-9_]{2,40}$'),
  kind text NOT NULL CHECK (kind IN ('bool', 'int')),
  min_int integer,
  max_int integer,
  default_roles text[] NOT NULL DEFAULT '{}',   -- roles that have it ON when the owner set nothing
  description text NOT NULL,
  CHECK ((kind = 'bool' AND min_int IS NULL AND max_int IS NULL)
      OR (kind = 'int' AND min_int IS NOT NULL AND max_int IS NOT NULL AND min_int <= max_int))
);
ALTER TABLE public.cashier_permission_catalog ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cashier_permission_catalog FROM PUBLIC, anon, authenticated;

INSERT INTO public.cashier_permission_catalog(flag, kind, min_int, max_int, default_roles, description) VALUES
 ('can_sell',             'bool', NULL, NULL, '{cashier,branch_manager}', 'make sales, customers, debt payments'),
 ('can_discount_pct',     'int',  0, 100,     '{}',                       'maximum discount percent (0 = none)'),
 ('can_void',             'bool', NULL, NULL, '{}',                       'void a sale (reason required)'),
 ('can_return',           'bool', NULL, NULL, '{}',                       'return items (negative quantity)'),
 ('can_edit_invoice',     'bool', NULL, NULL, '{}',                       'edit a saved invoice'),
 ('can_change_price',     'bool', NULL, NULL, '{}',                       'change prices and sell client-priced lines'),
 ('can_add_product',      'bool', NULL, NULL, '{cashier,branch_manager}', 'create products (hidden until owner approves)'),
 ('can_edit_product',     'bool', NULL, NULL, '{}',                       'edit or hide products, replace images'),
 ('can_stock_count',      'bool', NULL, NULL, '{cashier,branch_manager}', 'record stock counts'),
 ('can_stock_in',         'bool', NULL, NULL, '{}',                       'record stock received'),
 ('can_request_delivery', 'bool', NULL, NULL, '{cashier,branch_manager}', 'request a Delwaqty delivery captain'),
 ('can_cancel_delivery',  'bool', NULL, NULL, '{}',                       'cancel a delivery request'),
 ('can_book_table',       'bool', NULL, NULL, '{cashier,branch_manager}', 'book or cancel tables'),
 ('can_manage_orders',    'bool', NULL, NULL, '{kitchen,branch_manager}', 'accept, prepare and hand over platform orders'),
 ('can_close_shift',      'bool', NULL, NULL, '{cashier,branch_manager}', 'open and close a shift'),
 ('can_see_reports',      'bool', NULL, NULL, '{branch_manager}',         'see sales reports'),
 ('can_manage_devices',   'bool', NULL, NULL, '{}',                       'register or disable devices')
ON CONFLICT (flag) DO NOTHING;

-- ─── 2. role ceiling (owner cannot grant above this) ────────────────────
CREATE TABLE IF NOT EXISTS public.cashier_role_ceiling (
  role text NOT NULL CHECK (role IN ('branch_manager', 'cashier', 'kitchen')),
  flag text NOT NULL REFERENCES public.cashier_permission_catalog(flag),
  max_int integer,   -- for int flags; bool flags use allowed only
  allowed boolean NOT NULL,
  PRIMARY KEY (role, flag)
);
ALTER TABLE public.cashier_role_ceiling ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cashier_role_ceiling FROM PUBLIC, anon, authenticated;

-- Fail-closed seed: every (role, flag) pair has an explicit row, allowed
-- only where listed. A cashier never gets price, product-edit, invoice-edit,
-- return, void, report or device powers; the owner uses a branch_manager
-- for those. kitchen only handles orders. Only a migration changes this.
INSERT INTO public.cashier_role_ceiling(role, flag, max_int, allowed)
SELECT r.role, c.flag,
       CASE WHEN c.kind = 'int' THEN
         CASE r.role WHEN 'branch_manager' THEN 50 WHEN 'cashier' THEN 10 ELSE 0 END
       END,
       CASE r.role
         WHEN 'branch_manager' THEN c.flag <> 'can_manage_devices'
         WHEN 'cashier' THEN c.flag IN ('can_sell', 'can_discount_pct', 'can_add_product', 'can_stock_count',
                                        'can_stock_in', 'can_request_delivery', 'can_cancel_delivery',
                                        'can_book_table', 'can_close_shift')
         ELSE c.flag = 'can_manage_orders'
       END
FROM (VALUES ('branch_manager'), ('cashier'), ('kitchen')) AS r(role)
CROSS JOIN public.cashier_permission_catalog c
ON CONFLICT (role, flag) DO NOTHING;

-- ─── 3. permissions column + validator (trigger) ────────────────────────
ALTER TABLE public.merchant_staff
  ADD COLUMN IF NOT EXISTS permissions jsonb NOT NULL DEFAULT '{}'::jsonb;

-- Raises on: non-object, unknown key, wrong type, out of bounds, above the
-- role ceiling. p_role NULL (device rows) skips the ceiling (devices only
-- narrow; the ceiling is applied to the staff side at read time).
CREATE OR REPLACE FUNCTION public._cashier_validate_permissions(p_role text, p_perms jsonb)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  k text;
  v jsonb;
  c public.cashier_permission_catalog%ROWTYPE;
  r public.cashier_role_ceiling%ROWTYPE;
  n integer;
BEGIN
  IF p_perms IS NULL OR jsonb_typeof(p_perms) <> 'object' THEN
    RAISE EXCEPTION 'permissions must be a json object' USING ERRCODE = '22023';
  END IF;
  IF length(p_perms::text) > 2048 THEN
    RAISE EXCEPTION 'permissions too large' USING ERRCODE = '22023';
  END IF;
  FOR k, v IN SELECT key, value FROM jsonb_each(p_perms) LOOP
    SELECT * INTO c FROM public.cashier_permission_catalog WHERE flag = k;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'unknown permission %', left(k, 40) USING ERRCODE = '22023';
    END IF;
    IF c.kind = 'bool' THEN
      IF jsonb_typeof(v) <> 'boolean' THEN
        RAISE EXCEPTION 'permission % must be true or false', k USING ERRCODE = '22023';
      END IF;
    ELSE
      IF jsonb_typeof(v) <> 'number' OR (v #>> '{}') !~ '^[0-9]{1,4}$' THEN
        RAISE EXCEPTION 'permission % must be a whole number', k USING ERRCODE = '22023';
      END IF;
      n := (v #>> '{}')::integer;
      IF n < c.min_int OR n > c.max_int THEN
        RAISE EXCEPTION 'permission % out of range', k USING ERRCODE = '22023';
      END IF;
    END IF;
    IF p_role IS NOT NULL THEN
      SELECT * INTO r FROM public.cashier_role_ceiling WHERE role = p_role AND flag = k;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'no ceiling row for % / %', p_role, k USING ERRCODE = '22023';
      END IF;
      IF c.kind = 'bool' AND v = 'true'::jsonb AND NOT r.allowed THEN
        RAISE EXCEPTION 'role % cannot hold %', p_role, k USING ERRCODE = '42501';
      END IF;
      IF c.kind = 'int' AND (v #>> '{}')::integer > COALESCE(r.max_int, 0) THEN
        RAISE EXCEPTION 'role % cannot hold % above %', p_role, k, COALESCE(r.max_int, 0) USING ERRCODE = '42501';
      END IF;
    END IF;
  END LOOP;
END;
$function$;
REVOKE ALL ON FUNCTION public._cashier_validate_permissions(text, jsonb) FROM PUBLIC, anon, authenticated;

-- Trigger on merchant_staff: validate flags against the role ceiling, apply
-- the F7 rule, and refuse direct client roles (defense in depth: writes
-- come only from the service-role edge function and definer functions;
-- the client check lives in the separate SECURITY INVOKER trigger function
-- _cashier_block_client_writes below: inside a definer function current_user is
-- the owner, and the 'role' setting would still read authenticated while a
-- client calls a legitimate definer RPC that writes here, which must keep working).
CREATE OR REPLACE FUNCTION public._merchant_staff_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- F7: a staff user id is never a merchant id (is_merchant_owner treats
  -- merchants.id = auth.uid() as the owner) and never the shop owner.
  IF EXISTS (SELECT 1 FROM public.merchants m
              WHERE m.id = NEW.user_id
                 OR (m.id = NEW.merchant_id AND m.owner_user_id = NEW.user_id)) THEN
    RAISE EXCEPTION 'a staff user cannot be a merchant account or the shop owner' USING ERRCODE = '42501';
  END IF;
  PERFORM public._cashier_validate_permissions(NEW.role, NEW.permissions);
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._merchant_staff_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS merchant_staff_guard_trg ON public.merchant_staff;
CREATE TRIGGER merchant_staff_guard_trg
  BEFORE INSERT OR UPDATE OF permissions, role, user_id, merchant_id ON public.merchant_staff
  FOR EACH ROW EXECUTE FUNCTION public._merchant_staff_guard();

-- Client-write block (SECURITY INVOKER on purpose). A trigger function that is
-- INVOKER sees current_user = the role that issued the statement: a direct client
-- write is anon/authenticated and is refused; a write made inside a definer RPC
-- (current_user = the function owner) and the service role pass. No EXECUTE grant
-- is needed at fire time. The trigger is the second line: the first is that
-- anon/authenticated hold no INSERT/UPDATE/DELETE grant on these tables (the
-- policy pins below hash those grants). DELETE protection rests on both.
CREATE OR REPLACE FUNCTION public._cashier_block_client_writes()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF current_user IN ('anon', 'authenticated') THEN
    RAISE EXCEPTION '% is not writable by clients', TG_TABLE_NAME USING ERRCODE = '42501';
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._cashier_block_client_writes() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS merchant_staff_a_block_clients_trg ON public.merchant_staff;
CREATE TRIGGER merchant_staff_a_block_clients_trg
  BEFORE INSERT OR UPDATE OR DELETE ON public.merchant_staff
  FOR EACH ROW EXECUTE FUNCTION public._cashier_block_client_writes();

-- ─── 4. devices ─────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.cashier_devices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id uuid NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (char_length(btrim(name)) BETWEEN 1 AND 60),
  branch_id uuid REFERENCES public.branches(id),
  secret_salt bytea NOT NULL,
  secret_hash bytea NOT NULL,
  permissions jsonb NOT NULL DEFAULT '{}'::jsonb,   -- device flags only NARROW: absent = no restriction, false/lower = restricted
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'disabled')),
  registered_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  last_seen_at timestamptz,
  disabled_at timestamptz,
  disabled_by uuid
);
-- A disabled device's name can be reused: uniqueness only among active devices.
DROP INDEX IF EXISTS public.cashier_devices_name_key;
CREATE UNIQUE INDEX IF NOT EXISTS cashier_devices_name_active_key
  ON public.cashier_devices (merchant_id, lower(btrim(name))) WHERE status = 'active';
CREATE INDEX IF NOT EXISTS cashier_devices_merchant_idx ON public.cashier_devices (merchant_id, status);
ALTER TABLE public.cashier_devices ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cashier_devices FROM PUBLIC, anon, authenticated;
-- Read: owner (and in-scope admin) of the shop; secrets are never selectable.
GRANT SELECT (id, merchant_id, name, branch_id, permissions, status, registered_by,
              created_at, last_seen_at, disabled_at, disabled_by)
  ON public.cashier_devices TO authenticated;
DROP POLICY IF EXISTS cashier_devices_owner_read ON public.cashier_devices;
CREATE POLICY cashier_devices_owner_read ON public.cashier_devices
  FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id));

CREATE OR REPLACE FUNCTION public._cashier_devices_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.branch_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.branches b WHERE b.id = NEW.branch_id AND b.merchant_id = NEW.merchant_id) THEN
    RAISE EXCEPTION 'branch does not belong to this shop' USING ERRCODE = '22023';
  END IF;
  PERFORM public._cashier_validate_permissions(NULL, NEW.permissions);
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._cashier_devices_guard() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS cashier_devices_guard_trg ON public.cashier_devices;
CREATE TRIGGER cashier_devices_guard_trg
  BEFORE INSERT OR UPDATE ON public.cashier_devices
  FOR EACH ROW EXECUTE FUNCTION public._cashier_devices_guard();

DROP TRIGGER IF EXISTS cashier_devices_a_block_clients_trg ON public.cashier_devices;
CREATE TRIGGER cashier_devices_a_block_clients_trg
  BEFORE INSERT OR UPDATE OR DELETE ON public.cashier_devices
  FOR EACH ROW EXECUTE FUNCTION public._cashier_block_client_writes();

-- Secret scheme: 256-bit random secret generated by the SERVER once at
-- registration (step 5), returned once, stored only as sha256(salt || secret).
-- The secret is high-entropy, so a plain salted sha256 is enough and the
-- comparison does not need to be slow; the compare is on hashes.
CREATE OR REPLACE FUNCTION public._cashier_device_secret_hash(p_salt bytea, p_secret text)
 RETURNS bytea
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $$ SELECT extensions.digest(p_salt || convert_to(p_secret, 'UTF8'), 'sha256') $$;
REVOKE ALL ON FUNCTION public._cashier_device_secret_hash(bytea, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._cashier_device_verify(p_merchant_id uuid, p_device_id uuid, p_secret text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $$
  SELECT COALESCE((
    SELECT d.secret_hash = public._cashier_device_secret_hash(d.secret_salt, p_secret)
      FROM public.cashier_devices d
     WHERE d.id = p_device_id
       AND d.merchant_id = p_merchant_id
       AND d.status = 'active'
       AND p_secret IS NOT NULL AND length(p_secret) BETWEEN 32 AND 200
  ), false)
$$;
REVOKE ALL ON FUNCTION public._cashier_device_verify(uuid, uuid, text) FROM PUBLIC, anon, authenticated;

-- ─── 5. entitlement hook (step 4 replaces the body) ─────────────────────
-- Same eligibility rule as cashier_license_check (419 v2) but WITHOUT its
-- "caller must be owner" guard, which would refuse staff. Step 4 replaces
-- the body with the entitlement table.
CREATE OR REPLACE FUNCTION public._cashier_entitlement_ok(p_merchant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.cashier_licenses l
     WHERE l.merchant_id = p_merchant_id AND (
       (l.status IN ('issued','active')
        AND (l.expires_at IS NULL
             OR l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now()))
       OR (l.status = 'expired'
           AND l.expires_at IS NOT NULL
           AND l.expires_at <= now()
           AND l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now())))
$$;
REVOKE ALL ON FUNCTION public._cashier_entitlement_ok(uuid) FROM PUBLIC, anon, authenticated;

-- ─── 6. effective flags ────────────────────────────────────────────────
-- Staff side: explicit value, else the catalog default for the role; then
-- capped by the role ceiling. Device side only narrows: absent key = no
-- restriction. Owner: everything the catalog allows (ints at max), narrowed
-- only by a device the owner presented.
CREATE OR REPLACE FUNCTION public._cashier_effective_flags(p_role text, p_staff_perms jsonb, p_device_perms jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  c record;
  v_out jsonb := '{}'::jsonb;
  sv jsonb; dv jsonb;
  b boolean; i integer; ceil_i integer; ceil_ok boolean;
BEGIN
  FOR c IN SELECT * FROM public.cashier_permission_catalog ORDER BY flag LOOP
    sv := CASE WHEN p_role IS NULL THEN NULL ELSE p_staff_perms -> c.flag END;
    dv := p_device_perms -> c.flag;
    IF p_role IS NULL THEN                     -- owner
      IF c.kind = 'bool' THEN b := true; ELSE i := c.max_int; END IF;
    ELSE
      SELECT r.allowed, COALESCE(r.max_int, 0) INTO ceil_ok, ceil_i
        FROM public.cashier_role_ceiling r WHERE r.role = p_role AND r.flag = c.flag;
      IF NOT FOUND THEN ceil_ok := false; ceil_i := 0; END IF;
      IF c.kind = 'bool' THEN
        b := COALESCE((sv #>> '{}')::boolean, p_role = ANY (c.default_roles)) AND COALESCE(ceil_ok, false);
      ELSE
        i := LEAST(COALESCE((sv #>> '{}')::integer, 0), ceil_i);
      END IF;
    END IF;
    IF c.kind = 'bool' THEN
      IF dv IS NOT NULL THEN b := b AND (dv #>> '{}')::boolean; END IF;
      v_out := v_out || jsonb_build_object(c.flag, b);
    ELSE
      IF dv IS NOT NULL THEN i := LEAST(i, (dv #>> '{}')::integer); END IF;
      v_out := v_out || jsonb_build_object(c.flag, i);
    END IF;
  END LOOP;
  RETURN v_out;
END;
$function$;
REVOKE ALL ON FUNCTION public._cashier_effective_flags(text, jsonb, jsonb) FROM PUBLIC, anon, authenticated;

-- ─── 7. the actor helper ────────────────────────────────────────────────
DO $t$
BEGIN
  IF to_regtype('public.cashier_actor_t') IS NULL THEN
    CREATE TYPE public.cashier_actor_t AS (
      actor_kind text,        -- 'owner' | 'staff'  (never 'admin': admins use admin functions)
      user_id uuid,           -- always auth.uid(), never a username
      staff_id uuid,
      merchant_id uuid,
      branch_id uuid,         -- NULL = all branches
      device_id uuid,
      flags jsonb,
      flag_value integer);    -- 1 for an allowed bool flag, the number for an int flag
  END IF;
END
$t$;

CREATE OR REPLACE FUNCTION public._cashier_actor(
  p_merchant_id uuid,
  p_flag text DEFAULT NULL,
  p_device_id uuid DEFAULT NULL,
  p_device_secret text DEFAULT NULL,
  p_require_device boolean DEFAULT true)
 RETURNS public.cashier_actor_t
 LANGUAGE plpgsql
 VOLATILE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_m public.merchants%ROWTYPE;
  v_s public.merchant_staff%ROWTYPE;
  v_d public.cashier_devices%ROWTYPE;
  v_cat public.cashier_permission_catalog%ROWTYPE;
  a public.cashier_actor_t;
  v_dev_perms jsonb := '{}'::jsonb;
BEGIN
  -- One generic denial for every failure: no oracle about which check failed.
  IF v_uid IS NULL OR p_merchant_id IS NULL THEN
    RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
  END IF;
  -- 471/g1-g2: the caller's account and the shop must both be live.
  SELECT * INTO v_m FROM public.merchants WHERE id = p_merchant_id;
  IF NOT FOUND OR v_m.status IN ('suspended', 'rejected') THEN
    RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id = v_uid AND u.account_status = 'active') THEN
    RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
  END IF;

  IF p_flag IS NOT NULL THEN
    SELECT * INTO v_cat FROM public.cashier_permission_catalog WHERE flag = p_flag;
    IF NOT FOUND THEN RAISE EXCEPTION 'unknown cashier flag' USING ERRCODE = '22023'; END IF;  -- programming error
  END IF;

  -- who is calling (live read every call, nothing cached)
  IF public._is_merchant_owner_only(p_merchant_id) THEN
    a.actor_kind := 'owner';
    a.staff_id := NULL;
    a.branch_id := NULL;
  ELSE
    SELECT * INTO v_s FROM public.merchant_staff
     WHERE merchant_id = p_merchant_id AND user_id = v_uid AND is_active AND NOT must_change_password;
    IF NOT FOUND OR v_s.user_id = v_m.id OR v_s.user_id = v_m.owner_user_id THEN
      RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
    END IF;
    a.actor_kind := 'staff';
    a.staff_id := v_s.id;
    a.branch_id := v_s.branch_id;
  END IF;

  -- subscription / license live
  IF NOT public._cashier_entitlement_ok(p_merchant_id) THEN
    RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
  END IF;

  -- device (server-issued secret, hash verified, live status)
  IF p_device_id IS NOT NULL OR p_device_secret IS NOT NULL OR p_require_device THEN
    IF p_device_id IS NULL OR NOT public._cashier_device_verify(p_merchant_id, p_device_id, p_device_secret) THEN
      RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_d FROM public.cashier_devices WHERE id = p_device_id;
    v_dev_perms := v_d.permissions;
    a.device_id := v_d.id;
    IF v_d.branch_id IS NOT NULL AND a.actor_kind = 'staff'
       AND v_s.branch_id IS NOT NULL AND v_s.branch_id <> v_d.branch_id THEN
      RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';   -- staff branch must match the device branch
    END IF;
    -- G1: the narrower scope wins. A device bound to a branch narrows an owner or
    -- an all-branch staff user to that branch; both set and different was denied above.
    a.branch_id := COALESCE(a.branch_id, v_d.branch_id);
    IF v_d.last_seen_at IS NULL OR v_d.last_seen_at < now() - interval '5 minutes' THEN
      UPDATE public.cashier_devices SET last_seen_at = now() WHERE id = v_d.id;
    END IF;
  END IF;

  a.user_id := v_uid;
  a.merchant_id := p_merchant_id;
  a.flags := public._cashier_effective_flags(
               CASE WHEN a.actor_kind = 'owner' THEN NULL ELSE v_s.role END,
               CASE WHEN a.actor_kind = 'owner' THEN '{}'::jsonb ELSE v_s.permissions END,
               v_dev_perms);

  IF p_flag IS NOT NULL THEN
    IF v_cat.kind = 'bool' THEN
      IF (a.flags ->> p_flag)::boolean IS NOT TRUE THEN
        RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
      END IF;
      a.flag_value := 1;
    ELSE
      a.flag_value := (a.flags ->> p_flag)::integer;
      IF COALESCE(a.flag_value, 0) <= 0 THEN
        RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
      END IF;
    END IF;
  END IF;
  RETURN a;
END;
$function$;
-- G5: not callable by clients. Later definer RPCs (owned by postgres) call it;
-- a direct client call would hand a caller-chosen flag and device to the helper.
REVOKE ALL ON FUNCTION public._cashier_actor(uuid, text, uuid, text, boolean) FROM PUBLIC, anon, authenticated;

-- ─── 8. policy-set pins (E3): snapshot now, assert in later migrations/CI ─
CREATE TABLE IF NOT EXISTS public.cashier_policy_pins (
  table_name text PRIMARY KEY,
  pin text NOT NULL,
  pinned_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.cashier_policy_pins ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cashier_policy_pins FROM PUBLIC, anon, authenticated;

-- md5 of a table's whole access surface: every policy (name, command,
-- permissive, roles, USING, WITH CHECK), the RLS and force-RLS flags, and the
-- effective table and column privileges of anon and authenticated. Policy
-- bodies and grants are in the hash, so a changed body or a new grant drifts.
CREATE OR REPLACE FUNCTION public._cashier_policy_set_md5(p_table text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
  v_oid oid := to_regclass(format('public.%I', p_table));
  v_pol text; v_flags text; v_tbl text; v_col text;
BEGIN
  IF v_oid IS NULL THEN RETURN md5('missing:' || p_table); END IF;
  SELECT COALESCE(string_agg(policyname || ':' || cmd || ':' || permissive || ':' || roles::text || ':'
           || COALESCE(qual, '<null>') || ':' || COALESCE(with_check, '<null>'), '|' ORDER BY policyname, cmd), '')
    INTO v_pol FROM pg_policies WHERE schemaname = 'public' AND tablename = p_table;
  SELECT relrowsecurity::text || ':' || relforcerowsecurity::text INTO v_flags FROM pg_class WHERE oid = v_oid;
  SELECT string_agg(r || '.' || pr || '=' || has_table_privilege(r, v_oid, pr)::text, ',' ORDER BY r, pr)
    INTO v_tbl
    FROM unnest(ARRAY['anon', 'authenticated']) r,
         unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) pr;
  SELECT string_agg(r || '.' || a.attname || '.' || pr || '=' || has_column_privilege(r, v_oid, a.attnum, pr)::text,
                    ',' ORDER BY r, a.attnum, pr)
    INTO v_col
    FROM unnest(ARRAY['anon', 'authenticated']) r, pg_attribute a,
         unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'REFERENCES']) pr
   WHERE a.attrelid = v_oid AND a.attnum > 0 AND NOT a.attisdropped;
  RETURN md5(v_pol || '#' || v_flags || '#' || v_tbl || '#' || COALESCE(v_col, ''));
END;
$$;
REVOKE ALL ON FUNCTION public._cashier_policy_set_md5(text) FROM PUBLIC, anon, authenticated;

-- Pins are (re)taken here, after every table grant above is final.
-- A pin update is a deliberate, reviewed act: this file re-pins the 13 tables.
INSERT INTO public.cashier_policy_pins(table_name, pin)
SELECT t, public._cashier_policy_set_md5(t)
FROM unnest(ARRAY['pos_sales','pos_sale_payments','pos_shifts','pos_customers','pos_debt_ledger',
                  'pos_stock_moves','pos_price_history','products','product_inventory',
                  'reservations','merchant_staff','cashier_devices','cashier_licenses']) AS t
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

-- Returns the tables whose policy set drifted from the pin (empty = ok).
-- Call it from A0 blocks of later migrations and from the pgTAP suite;
-- updating a pin is a deliberate, reviewed act.
CREATE OR REPLACE FUNCTION public.cashier_policy_pin_drift()
 RETURNS SETOF text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT p.table_name FROM public.cashier_policy_pins p
   WHERE public._cashier_policy_set_md5(p.table_name) <> p.pin
$$;
REVOKE ALL ON FUNCTION public.cashier_policy_pin_drift() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.cashier_policy_pin_drift() TO service_role;

-- ─── 9. postcheck ───────────────────────────────────────────────────────
DO $post$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n FROM public.cashier_permission_catalog;
  IF n < 17 THEN RAISE EXCEPTION '471 postcheck: catalog has % flags', n; END IF;
  SELECT count(*) INTO n FROM public.cashier_role_ceiling;
  IF n <> 3 * (SELECT count(*) FROM public.cashier_permission_catalog) THEN
    RAISE EXCEPTION '471 postcheck: ceiling is not exhaustive (% rows)', n;
  END IF;
  IF has_function_privilege('anon', 'public._cashier_actor(uuid,text,uuid,text,boolean)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public._cashier_actor(uuid,text,uuid,text,boolean)', 'EXECUTE') THEN
    RAISE EXCEPTION '471 postcheck: a client role can execute _cashier_actor';
  END IF;
  IF (SELECT count(*) FROM pg_trigger WHERE NOT tgisinternal
        AND tgname IN ('merchant_staff_a_block_clients_trg', 'cashier_devices_a_block_clients_trg')) <> 2 THEN
    RAISE EXCEPTION '471 postcheck: client-write block triggers missing';
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '471 postcheck: policy pins drifted right after pinning';
  END IF;
  IF has_table_privilege('authenticated', 'public.cashier_devices', 'INSERT')
     OR has_table_privilege('authenticated', 'public.cashier_devices', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.cashier_devices', 'DELETE') THEN
    RAISE EXCEPTION '471 postcheck: authenticated can write cashier_devices';
  END IF;
  IF has_column_privilege('authenticated', 'public.cashier_devices', 'secret_hash', 'SELECT') THEN
    RAISE EXCEPTION '471 postcheck: secret_hash is selectable';
  END IF;
END
$post$;
