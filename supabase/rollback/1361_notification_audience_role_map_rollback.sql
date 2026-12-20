-- Rollback for 1361: the recipient-role map goes back to the seven values the
-- baseline carried, and delivery plus the four regional admin roles fall
-- through to 'all' again.
--
-- WHAT IT REVERSES: only the two step-4 branches 1361 widened. The function is
-- replaced in place, so its OID, grants and the search_path hardening from 550
-- are not touched, and no other function, column or row is affected. 1361
-- wrote no data, so there is nothing to restore; notifications inserted while
-- 1361 was live keep the audience they were inserted with, and pushes that
-- failed with no_active_tokens under the narrowed map are not replayed.
--
-- WHAT CHANGES BACK, stated because it is a widening. Users holding delivery,
-- country_admin, governorate_admin, center_admin or village_admin go back to
-- audience 'all', which the client shows in every app context and send-push
-- does not filter by token app. That is the defect 1361 fixed, and undoing it
-- restores the defect on purpose.
--
-- IT PINS BOTH SIDES, which is the fix for two defects a reviewer found in the
-- first cut of this file (#1794):
--   - its postcheck rejected any body containing 'delivery', including the
--     pre-image it had just restored, whose step 1 legitimately names delivery
--     as a driver payload marker - the supported rollback raised on its own
--     output and restored nothing. The checks below name the step-4 branches,
--     which are the only text 1361 changed, and the pre-image digest itself.
--   - its guard raised a NOTICE when the marker was absent and then replaced
--     the body anyway, so it could not tell "1361 never ran" from "someone
--     changed this since" and would have overwritten either. Below, the
--     already-restored body RETURNs before the EXECUTE, and any body that is
--     neither side's digest refuses.
--   before restoring - the live body must be the one 1361 wrote, by digest;
--   after restoring  - the body must be the recorded pre-image, by digest.
--
-- THE TWO PINS (prosrc md5 / characters, from the tree at master 3566248c;
-- see the forward file's header for how they were derived):
--   1361's body, the one this file overwrites: 74b8d3d0ef5a513c376b58efe7ee0d88 / 2791
--   the pre-image this file restores:          532d46173aa6c3b291e003f32a91c7f2 / 1927
--
-- RE-APPLYING 1361 AFTER THIS ROLLBACK: the applier records 1361 as applied,
-- so it will skip 1361 on the next chain run. Re-applying means clearing that
-- registry row first (or applying the forward file directly); this file does
-- not clear it, because a rollback that silently made its migration
-- re-runnable would hide that a rollback happened.
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch.

DO $guard1361rb$
DECLARE
  v_enc text;
  v_md5 text;
  v_len int;
  v_src text;
  v_cfg text[];
  v_secdef boolean;
  v_vol "char";
  v_bad text[] := ARRAY[]::text[];
  v_stripped text;
BEGIN
  -- length(prosrc) is a character count only on a UTF8 database; on SQL_ASCII it counts
  -- bytes. A pin checked on the wrong encoding is a pin that fails for the wrong reason.
  SELECT pg_encoding_to_char(d.encoding) INTO v_enc FROM pg_database d WHERE d.datname = current_database();
  IF v_enc IS DISTINCT FROM 'UTF8' THEN
    RAISE EXCEPTION '1361: refusing to pin _notification_audience_for on a % database; length(prosrc) is only a character count on UTF8', v_enc;
  END IF;
  -- Resolved by name and identity arguments, never by a regprocedure cast: the cast
  -- raises for a missing function before the IS NULL branch below can name it.
  SELECT md5(p.prosrc), length(p.prosrc), p.prosrc, p.proconfig, p.prosecdef, p.provolatile
    INTO v_md5, v_len, v_src, v_cfg, v_secdef, v_vol
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = '_notification_audience_for'
     AND pg_get_function_identity_arguments(p.oid) = 'p_type text, p_deep_link text, p_data jsonb, p_user_id uuid';
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '1361 rollback: public._notification_audience_for(text,text,jsonb,uuid) does not exist; there is nothing to restore over';
  END IF;
  -- Already the pre-image: 1361 never ran here, or this rollback already ran.
  -- Leave the block before the EXECUTE so nothing is rewritten.
  IF v_md5 = '532d46173aa6c3b291e003f32a91c7f2' AND v_len = 1927 THEN
    RAISE NOTICE '1361 rollback: _notification_audience_for is already the pre-1361 body (% characters), nothing to undo', v_len;
    RETURN;
  END IF;
  IF v_md5 <> '74b8d3d0ef5a513c376b58efe7ee0d88' OR v_len <> 2791 THEN
    RAISE EXCEPTION '1361 rollback: _notification_audience_for is % / %, expected 74b8d3d0ef5a513c376b58efe7ee0d88 / 2791 (the body 1361 wrote). Either a later migration changed this function or the body drifted; refusing to overwrite it with the pre-image, because this file cannot tell restoring 1361 apart from discarding that later change. Roll back the later change first', v_md5, v_len;
  END IF;

  EXECUTE $ddl1361rb$CREATE OR REPLACE FUNCTION public._notification_audience_for(p_type text, p_deep_link text, p_data jsonb, p_user_id uuid)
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
$function$$ddl1361rb$;

  -- Post-check: the restored body, read from the live function. RAISE, never
  -- ASSERT: an applier can switch plpgsql.check_asserts off.
  SELECT md5(p.prosrc), length(p.prosrc), p.prosrc, p.proconfig, p.prosecdef, p.provolatile
    INTO v_md5, v_len, v_src, v_cfg, v_secdef, v_vol
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = '_notification_audience_for'
     AND pg_get_function_identity_arguments(p.oid) = 'p_type text, p_deep_link text, p_data jsonb, p_user_id uuid';
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1361 rollback post-check: _notification_audience_for is missing after this file restored it';
  END IF;
  IF v_md5 <> '532d46173aa6c3b291e003f32a91c7f2' OR v_len <> 1927 THEN
    v_bad := v_bad || format('the restored body is %s / %s, not the recorded pre-image 532d46173aa6c3b291e003f32a91c7f2 / 1927', v_md5, v_len);
  END IF;
  -- The step-4 branches 1361 widened must be gone, checked on the body with
  -- comments stripped and naming the branches themselves. A bare 'delivery'
  -- test would reject this very pre-image: step 1 names delivery as a driver
  -- payload marker, and that line is part of what a rollback restores.
  v_stripped := regexp_replace(v_src, '--[^\n]*', '', 'g');
  IF position($p$if v_role in ('driver','delivery')$p$ IN v_stripped) <> 0 THEN
    v_bad := v_bad || 'the step-4 delivery -> driver branch is still in the restored body; 1361 is not undone';
  END IF;
  IF position('village_admin' IN v_stripped) <> 0 THEN
    v_bad := v_bad || 'a regional admin role is still named in the restored body; 1361 is not undone';
  END IF;
  IF position($p$if v_role = 'driver' then return 'driver'; end if;$p$ IN v_stripped) = 0 THEN
    v_bad := v_bad || 'the pre-image step-4 driver branch is missing; the restore lost a line it was meant to bring back';
  END IF;
  IF position($p$if v_marker in ('driver','delivery','courier') then return 'driver'; end if;$p$ IN v_src) = 0 THEN
    v_bad := v_bad || 'the step-1 payload marker for driver is gone; the restore dropped a line the pre-image carries';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM unnest(COALESCE(v_cfg, '{}'::text[])) c WHERE c LIKE 'search_path=%pg_temp%'
  ) THEN
    v_bad := v_bad || 'the configured search_path no longer ends in pg_temp; 550''s hardening must survive this file';
  END IF;
  IF NOT v_secdef THEN
    v_bad := v_bad || 'the function is no longer SECURITY DEFINER';
  END IF;
  IF v_vol <> 's' THEN
    v_bad := v_bad || format('the function volatility is %s, not STABLE (s)', v_vol);
  END IF;
  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION '1361 rollback post-check: % problem(s), all of them: %', array_length(v_bad, 1), array_to_string(v_bad, ' | ');
  END IF;
  RAISE NOTICE '1361 rollback: _notification_audience_for restored to 532d4617 / 1927; the five roles fall through to all again';
END
$guard1361rb$;
