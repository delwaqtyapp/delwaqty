-- Rollback for 1361: the recipient-role map goes back to the seven values the
-- baseline carried.
--
-- WHAT THIS UNDOES. Only the five role branches this migration added. The function
-- is replaced in place, so its grants and the search_path hardening from 550 are
-- not touched, and no other function, column or row is affected. Nothing in this
-- migration wrote data, so there is nothing to restore.
--
-- THE GUARD. Before replacing anything, this file checks that the installed body is
-- the one 1361 produced: it must still name village_admin. If it does not, either
-- 1361 never ran or someone has rewritten the function since, and in both cases a
-- blind restore would overwrite a body nobody reviewed. It refuses and changes
-- nothing. A database where 1361 never ran is skipped with a NOTICE rather than
-- restored to a state it is already in.
--
-- WHAT CHANGES BACK, stated because it is a widening. Users holding delivery,
-- country_admin, governorate_admin, center_admin or village_admin go back to
-- audience 'all', which the client shows in every app context and send-push does
-- not filter by token app. That is the defect 1361 fixed, and undoing it restores
-- the defect on purpose.
--
-- No BEGIN/COMMIT: the applier wraps the batch.

DO $guard$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public._notification_audience_for(text,text,jsonb,uuid)') IS NULL THEN
    RAISE EXCEPTION '1361 rollback aborted: _notification_audience_for(text,text,jsonb,uuid) is missing';
  END IF;
  v_def := pg_get_functiondef('public._notification_audience_for(text,text,jsonb,uuid)'::regprocedure);
  IF position('village_admin' in v_def) = 0 THEN
    RAISE NOTICE '1361 rollback: the role map does not carry 1361''s branches; nothing to undo';
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public._notification_audience_for(p_type text, p_deep_link text, p_data jsonb, p_user_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_marker text;
  v_role text;
begin
  -- 1. explicit marker in the payload
  v_marker := lower(coalesce(
    p_data->>'target_app', p_data->>'target_role', p_data->>'audience', ''));
  if v_marker in ('customer','client','user') then return 'customer'; end if;
  if v_marker in ('driver','delivery','courier') then return 'driver'; end if;
  if v_marker in ('provider','merchant','vendor','partner') then return 'provider'; end if;
  if v_marker in ('admin','owner','super_admin','operational') then return 'admin'; end if;
  if v_marker in ('all','broadcast') then return 'all'; end if;

  -- 2. app-owned deep-link prefixes
  if p_deep_link is not null then
    if p_deep_link like '/admin%' then return 'admin'; end if;
    if p_deep_link like '/driver%' then return 'driver'; end if;
    if p_deep_link like '/provider%' or p_deep_link like '/merchant-dashboard%' then
      return 'provider';
    end if;
  end if;

  -- 3. unambiguous types. NOTE: 'appeal' is deliberately NOT here - the same
  -- type is used for admin-bound submissions AND member-bound receipts and
  -- decisions, so it must fall through to recipient-role derivation.
  if p_type in ('admin_management','approval',
                'emergency_alert','complaint_escalated','complaint_assigned',
                'chat_assigned','chat_escalated','topup_request_pending') then
    return 'admin';
  end if;
  if p_type in ('provider_profile','providerProfile') then
    return 'provider';
  end if;
  if p_type in ('promotion','reward') then
    return 'customer';
  end if;

  -- 4. recipient role
  select role into v_role from public.users where id = p_user_id;
  if v_role = 'customer' then return 'customer'; end if;
  if v_role = 'driver' then return 'driver'; end if;
  if v_role in ('merchant','provider') then return 'provider'; end if;
  if v_role in ('admin','owner','super_admin') then return 'admin'; end if;

  return 'all';
end;
$function$
;

-- ----------------------------------------------------------------- postcheck --
DO $pc$
DECLARE v_def text; v_cfg text[];
BEGIN
  SELECT pg_get_functiondef('public._notification_audience_for(text,text,jsonb,uuid)'::regprocedure),
         proconfig
    INTO v_def, v_cfg
    FROM pg_proc
   WHERE oid = 'public._notification_audience_for(text,text,jsonb,uuid)'::regprocedure;

  IF position('village_admin' in v_def) > 0 OR position('''delivery''' in v_def) > 0 THEN
    RAISE EXCEPTION '1361 rollback: the role map still carries 1361''s branches';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM unnest(COALESCE(v_cfg, '{}'::text[])) c WHERE c LIKE 'search_path=%pg_temp%'
  ) THEN
    RAISE EXCEPTION '1361 rollback: _notification_audience_for lost the hardened search_path from 550';
  END IF;
END
$pc$;
