-- 625: let a signed-in account claim (or change) its login username.
--
-- Why: the cashier's create-account screen collects a username (approved
-- mockup v3) and username is the platform's primary login identifier, but
-- nothing writes users.username today - handle_new_user only writes email,
-- full_name and phone, and there is no self-service RPC. The client could
-- PATCH users through the own-profile RLS policy, but that leaves the format
-- rules, the case-insensitive uniqueness race and rate limiting to the
-- client. This RPC owns all three server-side.
--
-- Rules (mirror 439 so the cashier and the app agree):
--   username ~ '^[a-zA-Z0-9_]{3,30}$'  (ASCII slug)
--   username !~ '^[0-9]+$'             (never phone-shaped)
--   case-insensitive uniqueness across the platform
--   at most 3 claims/changes per user per 24 hours
-- Caller may only ever write its OWN row. It does not depend on which
-- users_username_unique_idx variant is applied (439 may not be in prod): the
-- case-insensitive check is done here, under an advisory lock on the
-- lowercased name so two accounts cannot claim the same spelling at once.
-- Additive only. Re-runnable. No top-level BEGIN/COMMIT.

CREATE TABLE IF NOT EXISTS public.cashier_username_changes (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  username text NOT NULL,
  changed_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS cashier_username_changes_user_idx
  ON public.cashier_username_changes (user_id, changed_at DESC);
ALTER TABLE public.cashier_username_changes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cashier_username_changes FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.cashier_set_username(p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_uid uuid := auth.uid();
  v_name text := btrim(COALESCE(p_username, ''));
  v_changes integer;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  IF v_name !~ '^[a-zA-Z0-9_]{3,30}$' OR v_name ~ '^[0-9]+$' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_USERNAME');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users WHERE id = v_uid) THEN
    RAISE EXCEPTION 'PROFILE_NOT_READY';
  END IF;
  -- Same spelling already on my account: success, nothing logged, no quota used.
  IF EXISTS (SELECT 1 FROM public.users
              WHERE id = v_uid AND username IS NOT NULL AND lower(username) = lower(v_name)) THEN
    RETURN jsonb_build_object('ok', true, 'username', v_name, 'unchanged', true);
  END IF;
  SELECT count(*) INTO v_changes
    FROM public.cashier_username_changes
   WHERE user_id = v_uid AND changed_at > now() - interval '24 hours';
  IF v_changes >= 3 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'TOO_MANY_CHANGES');
  END IF;
  -- Serialize claims of the same spelling (case-insensitively) so the check
  -- below cannot be raced; released at the end of the transaction.
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_uname:' || lower(v_name))::bigint);
  IF EXISTS (SELECT 1 FROM public.users
              WHERE username IS NOT NULL AND lower(username) = lower(v_name) AND id <> v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'USERNAME_TAKEN');
  END IF;
  BEGIN
    UPDATE public.users SET username = v_name, updated_at = now() WHERE id = v_uid;
  EXCEPTION
    WHEN unique_violation THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'USERNAME_TAKEN');
    WHEN check_violation THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_USERNAME');
  END;
  INSERT INTO public.cashier_username_changes (user_id, username) VALUES (v_uid, v_name);
  RETURN jsonb_build_object('ok', true, 'username', v_name);
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_set_username(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_set_username(text) TO authenticated;
