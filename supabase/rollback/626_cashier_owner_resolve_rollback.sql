-- Rollback of 626. Puts cashier_owner_activate back to its 624 body (which
-- carried its own copy of the identifier rules) and drops the resolver and the
-- shared helper. The owner panel then falls back to activating without a
-- confirmation step.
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

DROP FUNCTION IF EXISTS public.cashier_owner_resolve(text);
DROP FUNCTION IF EXISTS public._cashier_resolve_user(text);
