-- 624: Windows cashier accounts, user-level subscriptions, owner activation,
-- server-held plan catalog and server clock.
--
-- Owner voice note, Dec 2 2026 15:12 (WhatsApp) for the prices and the
-- support terms; the rest restates the standing cashier brief:
--  * an account created in the cashier is a platform account (customer), no
--    papers; it may become a merchant later by attaching papers;
--  * platform members log in with the same email/username + password;
--  * the OWNER activates subscriptions from inside the app (N months or
--    lifetime) and one activation covers the provider app and the cashier;
--  * the program must sync its clock with the server (anti-crack): the
--    server is the only time authority;
--  * all prices come from the server, never hardcoded in a client.
-- Additive only: it does NOT change cashier_license_check, _cashier_has_pro or
-- _cashier_entitlement_ok (612 pins them). Merchant shops stay covered through
-- ordinary cashier_licenses rows written by the activation.
-- Re-runnable. No top-level BEGIN/COMMIT.

-- 1. Plans: add the 2-month and custom-length plans -----------------------
DO $p$
DECLARE v_con text;
BEGIN
  FOR v_con IN
    SELECT c.conname FROM pg_constraint c
     WHERE c.conrelid = 'public.cashier_licenses'::regclass
       AND c.contype = 'c'
       AND pg_get_constraintdef(c.oid) ILIKE '%core_monthly%'
  LOOP
    EXECUTE format('ALTER TABLE public.cashier_licenses DROP CONSTRAINT %I', v_con);
  END LOOP;
  ALTER TABLE public.cashier_licenses ADD CONSTRAINT cashier_licenses_plan_check
    CHECK (plan IN ('trial','core_monthly','core_bimonthly','core_quarterly',
                    'core_semiannual','core_annual','core_lifetime','core_custom'));
END $p$;

-- 2. Server-held catalog and public config --------------------------------
CREATE TABLE IF NOT EXISTS public.cashier_plans (
  plan text PRIMARY KEY CHECK (plan IN ('core_monthly','core_bimonthly','core_quarterly',
                                        'core_semiannual','core_annual','core_lifetime')),
  label_ar text NOT NULL,
  months integer CHECK (months IS NULL OR months > 0),   -- NULL = lifetime
  price_egp numeric(10,2) CHECK (price_egp IS NULL OR price_egp > 0), -- NULL = not confirmed yet
  sort_order integer NOT NULL,
  is_active boolean NOT NULL DEFAULT true
);
ALTER TABLE public.cashier_plans ENABLE ROW LEVEL SECURITY;
-- no policies: read only through cashier_plan_catalog(); writes service_role only.
REVOKE ALL ON public.cashier_plans FROM PUBLIC, anon, authenticated;

INSERT INTO public.cashier_plans (plan, label_ar, months, price_egp, sort_order) VALUES
  ('core_monthly',    'شهر واحد', 1,    100,  1),
  ('core_bimonthly',  'شهرين',    2,    180,  2),
  ('core_quarterly',  '3 أشهر',   3,    250,  3),
  ('core_semiannual', '6 أشهر',   6,    NULL, 4),   -- owner has not confirmed the price
  ('core_annual',     '12 شهر',   12,   NULL, 5),   -- owner has not confirmed the price
  ('core_lifetime',   'مدى الحياة', NULL, 3999, 6)
ON CONFLICT (plan) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.cashier_public_config (
  key text PRIMARY KEY,
  value text NOT NULL
);
ALTER TABLE public.cashier_public_config ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cashier_public_config FROM PUBLIC, anon, authenticated;
INSERT INTO public.cashier_public_config (key, value) VALUES
  ('support_whatsapp',        '01555570885'),
  ('sync_every_days',         '3'),
  ('offline_hard_stop_days',  '5'),
  ('renew_grace_days',        '3'),
  ('renew_banner_days',       '7'),
  ('lifetime_free_support_months', '12'),
  ('support_fee_egp_month',   '30')
ON CONFLICT (key) DO NOTHING;

-- 3. Cashier accounts (label only: the account IS a platform customer) -----
CREATE TABLE IF NOT EXISTS public.cashier_accounts (
  user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  source text NOT NULL DEFAULT 'cashier_app'
);
ALTER TABLE public.cashier_accounts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cashier_accounts FROM PUBLIC, anon, authenticated;

-- 4. User-level subscriptions (standalone buyers are not merchants) --------
CREATE TABLE IF NOT EXISTS public.cashier_user_licenses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  plan text NOT NULL CHECK (plan IN ('core_monthly','core_bimonthly','core_quarterly',
                                     'core_semiannual','core_annual','core_lifetime','core_custom')),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','suspended')),
  source text NOT NULL CHECK (source IN ('owner','wallet','code')),
  starts_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz,                 -- NULL = lifetime
  support_until timestamptz,              -- lifetime: 12 months free support
  months integer,
  created_by uuid REFERENCES public.users(id),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS cashier_user_licenses_user_idx
  ON public.cashier_user_licenses (user_id, expires_at);
ALTER TABLE public.cashier_user_licenses ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cashier_user_licenses FROM PUBLIC, anon;
REVOKE INSERT, UPDATE, DELETE ON public.cashier_user_licenses FROM authenticated;
GRANT SELECT ON public.cashier_user_licenses TO authenticated;
DROP POLICY IF EXISTS cashier_user_licenses_own_read ON public.cashier_user_licenses;
CREATE POLICY cashier_user_licenses_own_read ON public.cashier_user_licenses
  FOR SELECT TO authenticated USING (user_id = auth.uid());

-- 5. Public catalog (login screen, before sign-in) --------------------------
CREATE OR REPLACE FUNCTION public.cashier_plan_catalog()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT jsonb_build_object(
    'plans', COALESCE((SELECT jsonb_agg(jsonb_build_object(
                'plan', plan, 'label_ar', label_ar, 'months', months,
                'price_egp', price_egp) ORDER BY sort_order)
              FROM public.cashier_plans WHERE is_active), '[]'::jsonb),
    'config', COALESCE((SELECT jsonb_object_agg(key, value) FROM public.cashier_public_config),
                       '{}'::jsonb),
    'server_now', now());
$f$;
REVOKE ALL ON FUNCTION public.cashier_plan_catalog() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cashier_plan_catalog() TO anon, authenticated, service_role;

-- 6. Server clock -------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.cashier_server_time()
 RETURNS timestamptz
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$ SELECT now(); $f$;
REVOKE ALL ON FUNCTION public.cashier_server_time() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cashier_server_time() TO anon, authenticated, service_role;

-- 7. Register the caller as a cashier account ---------------------------------
-- Called by the cashier right after sign-up/login. The platform's sign-up
-- trigger already made the customer profile; this only labels the source.
CREATE OR REPLACE FUNCTION public.cashier_register_account()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users WHERE id = v_uid) THEN
    RAISE EXCEPTION 'PROFILE_NOT_READY';
  END IF;
  INSERT INTO public.cashier_accounts (user_id) VALUES (v_uid) ON CONFLICT DO NOTHING;
  RETURN jsonb_build_object('ok', true);
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_register_account() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_register_account() TO authenticated;

-- 8. My subscription (cashier settings + platform profile) --------------------
-- Best entitlement for the caller across: owner exemption, user licenses and
-- licenses of shops they own. Server time is returned so the client can
-- anchor its monotonic counter.
CREATE OR REPLACE FUNCTION public.cashier_my_subscription()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_uid uuid := auth.uid();
  v_now timestamptz := now();
  v_best_exp timestamptz;
  v_best_plan text;
  v_lifetime boolean := false;
  v_has boolean := false;
  v_support timestamptz;
  r record;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  IF public._is_owner_uid(v_uid) THEN
    RETURN jsonb_build_object('status', 'owner_exempt', 'server_now', v_now);
  END IF;
  FOR r IN
    SELECT plan, expires_at, support_until FROM public.cashier_user_licenses
     WHERE user_id = v_uid AND status = 'active'
    UNION ALL
    SELECT l.plan, l.expires_at, NULL FROM public.cashier_licenses l
      JOIN public.merchants m ON m.id = l.merchant_id
     WHERE m.owner_user_id = v_uid AND l.status IN ('issued','active')
  LOOP
    IF r.expires_at IS NULL THEN
      v_lifetime := true; v_has := true; v_best_plan := r.plan; v_best_exp := NULL;
      v_support := COALESCE(v_support, r.support_until);
    ELSIF r.expires_at > v_now AND NOT v_lifetime
          AND (v_best_exp IS NULL OR r.expires_at > v_best_exp) THEN
      v_has := true; v_best_plan := r.plan; v_best_exp := r.expires_at;
    END IF;
  END LOOP;
  IF NOT v_has THEN
    RETURN jsonb_build_object('status', 'none', 'server_now', v_now);
  END IF;
  RETURN jsonb_build_object(
    'status', 'active', 'plan', v_best_plan, 'expires_at', v_best_exp,
    'lifetime', v_lifetime, 'support_until', v_support,
    'days_left', CASE WHEN v_best_exp IS NULL THEN NULL
                      ELSE GREATEST(0, ceil(extract(epoch FROM (v_best_exp - v_now)) / 86400.0)::int) END,
    'server_now', v_now);
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_my_subscription() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_my_subscription() TO authenticated;

-- 9. Owner activation (one activation covers cashier + provider app) ----------
-- Platform OWNER only (users.role = 'owner'); scoped admins cannot call it.
-- The identifier may be an e-mail, a username, or an Egyptian phone number in
-- any common spelling (matched on the normalized number).
-- p_months NULL = lifetime. Extends from the later of now and the current
-- expiry. Writes the user-level license and, for every shop the user owns, a
-- cashier_licenses row, so the provider-app gates (cashier_license_check) see
-- it with no change to their bodies.
CREATE OR REPLACE FUNCTION public._cashier_plan_for_months(p_months integer)
 RETURNS text
 LANGUAGE sql IMMUTABLE
AS $f$
  SELECT CASE
    WHEN p_months IS NULL THEN 'core_lifetime'
    WHEN p_months = 1 THEN 'core_monthly'
    WHEN p_months = 2 THEN 'core_bimonthly'
    WHEN p_months = 3 THEN 'core_quarterly'
    WHEN p_months = 6 THEN 'core_semiannual'
    WHEN p_months = 12 THEN 'core_annual'
    ELSE 'core_custom' END;
$f$;
REVOKE ALL ON FUNCTION public._cashier_plan_for_months(integer) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._cashier_new_license_code()
 RETURNS text
 LANGUAGE plpgsql
 VOLATILE
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE v_code text; v_try integer := 0;
BEGIN
  LOOP
    v_try := v_try + 1;
    v_code := lpad((('x' || substr(replace(gen_random_uuid()::text, '-', ''), 14, 15))::bit(60)::bigint
                    % 1000000000000)::text, 12, '0');
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.cashier_licenses
                           WHERE short_code = v_code OR license_key = v_code);
    IF v_try >= 5 THEN RAISE EXCEPTION 'KEY_GENERATION_FAILED'; END IF;
  END LOOP;
  RETURN v_code;
END;
$f$;
REVOKE ALL ON FUNCTION public._cashier_new_license_code() FROM PUBLIC, anon, authenticated;

-- Shared grant: used by the owner activation and by code redemption.
-- Internal only (no client EXECUTE). Caller holds the per-user lock.
CREATE OR REPLACE FUNCTION public._cashier_grant(p_user uuid, p_months integer, p_source text, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_plan text := public._cashier_plan_for_months(p_months);
  v_expires timestamptz;
  v_support timestamptz;
  v_cur timestamptz;
  v_cur_life boolean;
  m record;
  v_code text;
  v_lic uuid;
  v_shops integer := 0;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_user_lic:' || p_user::text)::bigint);
  SELECT max(expires_at), bool_or(expires_at IS NULL) INTO v_cur, v_cur_life
    FROM public.cashier_user_licenses WHERE user_id = p_user AND status = 'active';
  IF COALESCE(v_cur_life, false) THEN
    RETURN jsonb_build_object('ok', true, 'already_lifetime', true, 'user_id', p_user);
  END IF;
  IF p_months IS NULL THEN
    v_expires := NULL;
    v_support := now() + interval '12 months';
  ELSE
    v_expires := GREATEST(now(), COALESCE(v_cur, now())) + (p_months || ' months')::interval;
  END IF;
  INSERT INTO public.cashier_user_licenses
    (user_id, plan, source, starts_at, expires_at, support_until, months, created_by)
  VALUES (p_user, v_plan, p_source, now(), v_expires, v_support, p_months, p_actor)
  RETURNING id INTO v_lic;
  -- Shops this user owns: ordinary license rows, so provider-app gates pass.
  FOR m IN SELECT id FROM public.merchants WHERE owner_user_id = p_user LOOP
    v_code := public._cashier_new_license_code();
    INSERT INTO public.cashier_licenses
      (merchant_id, license_key, short_code, plan, pro, status, activated_at, expires_at, created_by)
    VALUES (m.id, v_code, v_code, v_plan, false, 'active', now(), v_expires, p_actor);
    v_shops := v_shops + 1;
  END LOOP;
  RETURN jsonb_build_object('ok', true, 'user_id', p_user, 'plan', v_plan,
                            'expires_at', v_expires, 'support_until', v_support,
                            'shops_covered', v_shops, 'license_id', v_lic);
END;
$f$;
REVOKE ALL ON FUNCTION public._cashier_grant(uuid, integer, text, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.cashier_owner_activate(p_identifier text, p_months integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_actor uuid := auth.uid();
  v_raw text := btrim(COALESCE(p_identifier, ''));
  v_ident text := lower(btrim(COALESCE(p_identifier, '')));
  v_phone text;
  v_n integer;
  v_user uuid;
BEGIN
  IF v_actor IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  IF NOT public._is_owner_uid(v_actor) THEN RAISE EXCEPTION 'OWNER_ONLY'; END IF;
  IF v_ident = '' THEN RAISE EXCEPTION 'IDENTIFIER_REQUIRED'; END IF;
  IF p_months IS NOT NULL AND (p_months < 1 OR p_months > 120) THEN
    RAISE EXCEPTION 'INVALID_MONTHS';
  END IF;
  -- Phone branch: the owner will type the number the customer sent him, in
  -- whatever shape it arrived. Normalized exactly like the login resolver
  -- (472) and matched against users.phone. Verification is deliberately NOT
  -- required: this is the owner deciding, not a stranger logging in, and most
  -- buyers' numbers were never verified.
  IF position('@' IN v_ident) = 0
     AND v_raw ~ '^[+0-9 ()-]+$'
     AND length(regexp_replace(v_raw, '[^0-9]', '', 'g')) >= 9 THEN
    v_phone := public._normalize_egypt_phone(v_raw);
    IF v_phone ~ '^\+201[0-9]{9}$' THEN
      SELECT count(*), (array_agg(id))[1] INTO v_n, v_user
        FROM public.users
       WHERE phone IS NOT NULL AND btrim(phone) <> ''
         AND public._normalize_egypt_phone(phone) = v_phone;
      IF v_n > 1 THEN RAISE EXCEPTION 'AMBIGUOUS_IDENTIFIER'; END IF;
      IF v_n = 0 THEN RAISE EXCEPTION 'USER_NOT_FOUND'; END IF;
      RETURN public._cashier_grant(v_user, p_months, 'owner', v_actor);
    END IF;
  END IF;
  -- Exact match on email or username (lowercased); never a LIKE.
  IF (SELECT count(*) FROM public.users
       WHERE lower(email) = v_ident OR (username IS NOT NULL AND lower(username) = v_ident)) > 1 THEN
    RAISE EXCEPTION 'AMBIGUOUS_IDENTIFIER';
  END IF;
  SELECT id INTO v_user FROM public.users
   WHERE lower(email) = v_ident OR (username IS NOT NULL AND lower(username) = v_ident);
  IF v_user IS NULL THEN RAISE EXCEPTION 'USER_NOT_FOUND'; END IF;
  RETURN public._cashier_grant(v_user, p_months, 'owner', v_actor);
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_owner_activate(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_owner_activate(text, integer) TO authenticated;

-- 9b. Activation codes: the owner makes a code for a buyer who paid through
-- support; the buyer types it on the buy screen. Single use, fixed length,
-- expires after 30 days, stored only as a SHA-256 hash, redeemed by the
-- signed-in buyer's own account. Redeem attempts reuse the 454 failure
-- throttle (10 failures per hour per user).
CREATE TABLE IF NOT EXISTS public.cashier_activation_codes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code_hash text NOT NULL UNIQUE,
  months integer CHECK (months IS NULL OR (months >= 1 AND months <= 120)), -- NULL = lifetime
  created_by uuid NOT NULL REFERENCES public.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL DEFAULT (now() + interval '30 days'),
  redeemed_by uuid REFERENCES public.users(id),
  redeemed_at timestamptz,
  revoked_at timestamptz
);
ALTER TABLE public.cashier_activation_codes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cashier_activation_codes FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.cashier_owner_create_code(p_months integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_actor uuid := auth.uid();
  v_code text; v_hash text; v_try integer := 0;
  v_exp timestamptz;
BEGIN
  IF v_actor IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  IF NOT public._is_owner_uid(v_actor) THEN RAISE EXCEPTION 'OWNER_ONLY'; END IF;
  IF p_months IS NOT NULL AND (p_months < 1 OR p_months > 120) THEN
    RAISE EXCEPTION 'INVALID_MONTHS';
  END IF;
  LOOP
    v_try := v_try + 1;
    v_code := lpad((('x' || substr(replace(gen_random_uuid()::text, '-', ''), 14, 15))::bit(60)::bigint
                    % 1000000000000)::text, 12, '0');
    v_hash := encode(sha256(convert_to(v_code, 'utf8')), 'hex');
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.cashier_activation_codes WHERE code_hash = v_hash);
    IF v_try >= 5 THEN RAISE EXCEPTION 'KEY_GENERATION_FAILED'; END IF;
  END LOOP;
  INSERT INTO public.cashier_activation_codes (code_hash, months, created_by)
  VALUES (v_hash, p_months, v_actor) RETURNING expires_at INTO v_exp;
  -- The plain code is returned once and never stored.
  RETURN jsonb_build_object('ok', true, 'code', v_code, 'months', p_months,
                            'plan', public._cashier_plan_for_months(p_months),
                            'expires_at', v_exp);
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_owner_create_code(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_owner_create_code(integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.cashier_redeem_code(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_uid uuid := auth.uid();
  v_norm text := regexp_replace(COALESCE(p_code, ''), '[^0-9]', '', 'g');
  v_row record;
  v_res jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  IF public._cashier_key_throttled(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'TOO_MANY_ATTEMPTS');
  END IF;
  SELECT * INTO v_row FROM public.cashier_activation_codes
   WHERE code_hash = encode(sha256(convert_to(v_norm, 'utf8')), 'hex')
   FOR UPDATE;
  IF NOT FOUND OR length(v_norm) <> 12 THEN
    PERFORM public._cashier_key_fail(v_uid);
    RETURN jsonb_build_object('ok', false, 'reason', 'UNKNOWN_CODE');
  END IF;
  IF v_row.revoked_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'CODE_REVOKED');
  END IF;
  IF v_row.redeemed_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'CODE_USED');
  END IF;
  IF v_row.expires_at < now() THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'CODE_EXPIRED');
  END IF;
  v_res := public._cashier_grant(v_uid, v_row.months, 'code', v_row.created_by);
  UPDATE public.cashier_activation_codes
     SET redeemed_by = v_uid, redeemed_at = now() WHERE id = v_row.id;
  RETURN v_res;
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_redeem_code(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_redeem_code(text) TO authenticated;

-- 10. A customer who later becomes a merchant inherits their subscription ------
CREATE OR REPLACE FUNCTION public._cashier_inherit_user_license()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE u record; v_code text;
BEGIN
  IF NEW.owner_user_id IS NULL THEN RETURN NEW; END IF;
  -- Best active user license: lifetime first, else the latest expiry.
  SELECT plan, expires_at INTO u FROM public.cashier_user_licenses
   WHERE user_id = NEW.owner_user_id AND status = 'active'
     AND (expires_at IS NULL OR expires_at > now())
   ORDER BY (expires_at IS NULL) DESC, expires_at DESC LIMIT 1;
  IF FOUND THEN
    v_code := public._cashier_new_license_code();
    INSERT INTO public.cashier_licenses
      (merchant_id, license_key, short_code, plan, pro, status, activated_at, expires_at)
    VALUES (NEW.id, v_code, v_code, u.plan, false, 'active', now(), u.expires_at);
  END IF;
  RETURN NEW;
END;
$f$;
REVOKE ALL ON FUNCTION public._cashier_inherit_user_license() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS cashier_inherit_user_license ON public.merchants;
CREATE TRIGGER cashier_inherit_user_license
  AFTER INSERT ON public.merchants
  FOR EACH ROW EXECUTE FUNCTION public._cashier_inherit_user_license();
