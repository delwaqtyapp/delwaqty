-- 482: let a member add or change their own phone number (WhatsApp
-- verification is retired).
--  * New RPC set_my_phone(text): normalizes to +201xxxxxxxxx, rejects an
--    invalid number or one already used by another account.
--  * The number is stored UNVERIFIED (phone_verified_at NULL), so it is not
--    a login identifier: auth_login_resolve_email only resolves verified
--    phones. That stops anyone from typing a stranger's number to hijack or
--    block it as a login.
--  * Lockout guard: an account whose only login is its phone (technical
--    email phone_<digits>@delwaqty.app) keeps its number verified after a
--    change, so it can still log in with the new number.
--  * users_guard_account_fields is NOT changed: direct client writes to
--    users.phone stay blocked; this RPC is the only path.
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

CREATE OR REPLACE FUNCTION public.set_my_phone(p_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_norm text;
  v_email text;
  v_phone_only boolean;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_AUTHENTICATED');
  END IF;
  IF p_phone IS NULL OR length(p_phone) > 32 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PHONE');
  END IF;
  v_norm := public._normalize_egypt_phone(p_phone);
  IF v_norm !~ '^\+201[0-9]{9}$' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PHONE');
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.users
     WHERE public._normalize_egypt_phone(phone) = v_norm
       AND id <> v_uid
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PHONE_ALREADY_REGISTERED');
  END IF;
  SELECT email INTO v_email FROM public.users WHERE id = v_uid;
  v_phone_only := coalesce(v_email, '') LIKE 'phone\_%@delwaqty.app';
  UPDATE public.users
     SET phone = v_norm,
         phone_verified_at = CASE WHEN v_phone_only THEN now() ELSE NULL END,
         updated_at = now()
   WHERE id = v_uid;
  RETURN jsonb_build_object('ok', true, 'phone', v_norm);
EXCEPTION WHEN unique_violation THEN
  RETURN jsonb_build_object('ok', false, 'code', 'PHONE_ALREADY_REGISTERED');
END;
$function$;

REVOKE ALL ON FUNCTION public.set_my_phone(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_my_phone(text) TO authenticated;
