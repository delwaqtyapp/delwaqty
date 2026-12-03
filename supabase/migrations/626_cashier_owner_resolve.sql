-- 626: show the owner WHICH account an identifier resolves to, before he
-- grants anything.
--
-- Why: 624's cashier_owner_activate accepts an e-mail, a username or an
-- Egyptian phone number, and the phone branch deliberately does not require a
-- verified number (the owner is deciding, not a stranger logging in - and per
-- 472 almost no buyer's number is verified). That is the right rule for
-- activation, but it makes a mistyped number dangerous: it would silently
-- license the wrong person, and the money side of a subscription is not
-- something to guess at.
--
-- This RPC resolves the identifier with EXACTLY the same rules as the
-- activation (same phone normalization, same case-insensitive e-mail and
-- username match, same AMBIGUOUS_IDENTIFIER refusal) and returns who it is
-- plus what they already have, so the owner panel can show a name and a
-- confirmation step before activating. It reads only: it grants nothing and
-- writes nothing.
--
-- The identifier rules live in ONE place (_cashier_resolve_user) and both the
-- resolver and the activation call it: what the owner confirms is exactly what
-- gets granted, and a later edit cannot split the two.
--
-- Owner only. Additive, re-runnable. No top-level BEGIN/COMMIT.

-- One copy of the identifier rules: e-mail, username, or an Egyptian phone in
-- any common spelling, case-insensitively, ambiguity refused rather than
-- guessed. Internal only - both callers are SECURITY DEFINER.
CREATE OR REPLACE FUNCTION public._cashier_resolve_user(p_identifier text)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_raw text := btrim(COALESCE(p_identifier, ''));
  v_ident text := lower(v_raw);
  v_phone text;
  v_n integer;
  v_uid uuid;
BEGIN
  IF v_ident = '' THEN RAISE EXCEPTION 'IDENTIFIER_REQUIRED'; END IF;
  IF position('@' IN v_ident) = 0
     AND v_raw ~ '^[+0-9 ()-]+$'
     AND length(regexp_replace(v_raw, '[^0-9]', '', 'g')) >= 9 THEN
    v_phone := public._normalize_egypt_phone(v_raw);
    IF v_phone ~ '^\+201[0-9]{9}$' THEN
      SELECT count(*), (array_agg(id))[1] INTO v_n, v_uid
        FROM public.users
       WHERE phone IS NOT NULL AND btrim(phone) <> ''
         AND public._normalize_egypt_phone(phone) = v_phone;
      IF v_n > 1 THEN RAISE EXCEPTION 'AMBIGUOUS_IDENTIFIER'; END IF;
      IF v_n = 0 THEN RAISE EXCEPTION 'USER_NOT_FOUND'; END IF;
      RETURN v_uid;
    END IF;
  END IF;
  IF (SELECT count(*) FROM public.users
       WHERE lower(email) = v_ident OR (username IS NOT NULL AND lower(username) = v_ident)) > 1 THEN
    RAISE EXCEPTION 'AMBIGUOUS_IDENTIFIER';
  END IF;
  SELECT id INTO v_uid FROM public.users
   WHERE lower(email) = v_ident OR (username IS NOT NULL AND lower(username) = v_ident);
  IF v_uid IS NULL THEN RAISE EXCEPTION 'USER_NOT_FOUND'; END IF;
  RETURN v_uid;
END;
$f$;
REVOKE ALL ON FUNCTION public._cashier_resolve_user(text) FROM PUBLIC, anon, authenticated;

-- The owner panel's read: who is this identifier, and what do they already have?
CREATE OR REPLACE FUNCTION public.cashier_owner_resolve(p_identifier text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_actor uuid := auth.uid();
  v_uid uuid;
  v_user public.users%ROWTYPE;
  v_exp timestamptz;
  v_life boolean := false;
  v_plan text;
  v_shops jsonb;
BEGIN
  IF v_actor IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  IF NOT public._is_owner_uid(v_actor) THEN RAISE EXCEPTION 'OWNER_ONLY'; END IF;

  v_uid := public._cashier_resolve_user(p_identifier);

  SELECT * INTO v_user FROM public.users WHERE id = v_uid;
  IF v_user.id IS NULL THEN RAISE EXCEPTION 'USER_NOT_FOUND'; END IF;

  -- What they already have (the same union cashier_my_subscription uses: their
  -- own licenses plus the licenses of the shops they own).
  SELECT max(s.expires_at), bool_or(s.expires_at IS NULL),
         (array_agg(s.plan ORDER BY (s.expires_at IS NULL) DESC, s.expires_at DESC))[1]
    INTO v_exp, v_life, v_plan
    FROM (
      SELECT plan, expires_at FROM public.cashier_user_licenses
       WHERE user_id = v_uid AND status = 'active'
      UNION ALL
      SELECT l.plan, l.expires_at FROM public.cashier_licenses l
        JOIN public.merchants m ON m.id = l.merchant_id
       WHERE m.owner_user_id = v_uid AND l.status IN ('issued','active')
    ) s
   WHERE s.expires_at IS NULL OR s.expires_at > now();

  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', m.id, 'name', m.name) ORDER BY m.name), '[]'::jsonb)
    INTO v_shops
    FROM public.merchants m WHERE m.owner_user_id = v_uid;

  RETURN jsonb_build_object(
    'ok', true,
    'user_id', v_uid,
    'full_name', v_user.full_name,
    'email', v_user.email,
    'username', v_user.username,
    'phone', v_user.phone,
    'role', v_user.role,
    'account_status', v_user.account_status,
    'owner_exempt', public._is_owner_uid(v_uid),
    'lifetime', COALESCE(v_life, false),
    'plan', v_plan,
    'expires_at', v_exp,
    'shops', v_shops);
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_owner_resolve(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_owner_resolve(text) TO authenticated;

-- The grant path uses the same rules, so confirmation and grant cannot drift.
CREATE OR REPLACE FUNCTION public.cashier_owner_activate(p_identifier text, p_months integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_actor uuid := auth.uid();
  v_user uuid;
BEGIN
  IF v_actor IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  IF NOT public._is_owner_uid(v_actor) THEN RAISE EXCEPTION 'OWNER_ONLY'; END IF;
  IF p_months IS NOT NULL AND (p_months < 1 OR p_months > 120) THEN
    RAISE EXCEPTION 'INVALID_MONTHS';
  END IF;
  v_user := public._cashier_resolve_user(p_identifier);
  RETURN public._cashier_grant(v_user, p_months, 'owner', v_actor);
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_owner_activate(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_owner_activate(text, integer) TO authenticated;
