-- 1361: the recipient-role step of the audience derivation does not cover every
-- value users.role may hold, so five legal roles fall through to 'all'.
--
-- NUMBER 1361 IS PROPOSED. The number is the merge lane's to allocate, the way
-- 1122's was; nothing below depends on it.
--
-- WHAT THIS FIXES, measured at master da42f978 rather than assumed.
-- _notification_audience_for (000_baseline.sql:2458) derives an audience in four
-- steps: an explicit payload marker, an app-owned deep link, an unambiguous type
-- list, and finally the recipient's role. Step 4 mapped customer, driver,
-- merchant/provider and admin/owner/super_admin. users.role is NOT NULL with a
-- CHECK over twelve values (000_baseline.sql:443), so delivery, country_admin,
-- governorate_admin, center_admin and village_admin reached the end of the
-- function and were given 'all'.
--
-- WHAT 'all' MEANS, because it is more than an in-app filter. The client shows an
-- 'all' row in every app context
-- (lib/shared/notifications/notification_channels.dart:275-277), where a 'driver'
-- row shows only in the driver context (:291-293); and the push worker narrows its
-- token query to app IS NULL OR app = audience whenever the audience is not 'all'
-- (supabase/functions/send-push/index.ts:152-153). So 'all' is the widest reach
-- this column has, not a neutral default.
--
-- BLAST RADIUS. Exactly one live caller: _notifications_set_audience(), the BEFORE
-- INSERT trigger on public.notifications (000_baseline.sql:19476), which calls this
-- function at :2520. Nothing else in the applied chain calls it; the two files that
-- do, migrations_archive/189_notification_audience_targeting.sql and
-- 190_squad_review_fixes.sql, are archive and not part of the chain, and their use
-- was a one-off backfill of existing rows, not a read at runtime. So this change
-- reaches the audience column at insert time and nothing else: no reader, no
-- reporting query and no backfill asks this function for an answer.
--
-- THE POPULATION TODAY. Production's role distribution at the time of writing is
-- customer 22, provider 6, merchant 4, driver 3, delivery 1, owner 1: exactly one
-- account holds one of the five unmapped roles, and no row holds any of the four
-- regional admin roles. That is context, not the justification. The fix rests on
-- five legal values falling through a map of seven, which is a defect whether or
-- not anyone holds the role today.
--
-- WHAT CHANGES FOR THOSE USERS, said here because it is a narrowing rather than a
-- correction in place. A notification addressed to a user whose role is delivery
-- now carries audience 'driver' instead of 'all': it reaches their driver-app
-- tokens and their unlabelled tokens, no longer their other apps' tokens, and it
-- appears in the driver app rather than in every app. If such a user's only active
-- token is labelled with another app, send-push records the notification as failed
-- with no_active_tokens (index.ts:157-160) instead of delivering it. That is the
-- intended outcome - a delivery notice is not a customer notice - but it is a
-- change in reach, so it is written down rather than discovered later from a
-- failed-push count.
--
-- WHY THE PIN BELOW IS NOT 550'S RECORDED HASH. 550_definer_search_path_pg_temp.sql:11
-- records 7859e17d414ad23151477ebb2214433a for this function, and that value is
-- unusable here. 550 then ran ALTER FUNCTION ... SET search_path = public, pg_temp,
-- and pg_get_functiondef prints the SET clause, so the recorded hash describes the
-- definition before that hardening. Pinning it would abort this migration on a
-- production that is exactly right. The constant below was read from production as
-- md5(pg_get_functiondef(oid)) with length(pg_get_functiondef(oid)). A later reader
-- who finds 550's hash first should read this paragraph before using it.
--
-- THE BODY KEEPS THE HARDENED search_path. A CREATE OR REPLACE that omitted
-- `SET search_path TO 'public', 'pg_temp'` would undo 550 for this function - a
-- security hardening reverted by a bug fix - so the clause is in the body below and
-- the postcheck asserts the configured setting survived, not just the text. A clause
-- someone can drop in a later edit is a clause; an assertion is a rule.
--
-- No BEGIN/COMMIT: the applier wraps the batch.

-- ------------------------------------------------------------- pre-image pin
-- Fail-closed by construction: a constant that is empty, malformed or still a
-- placeholder RAISES, so there is no branch in which an unfilled pin compares
-- against nothing and passes. A database where this file already ran is skipped
-- with a NOTICE, because the installed body then carries the change.
DO $pin$
DECLARE
  c_md5    constant text    := '5a56daa1834b8aa7c90f4415713da076';
  c_len    constant integer := 2170;
  v_def text;
  v_md5 text;
BEGIN
  IF c_md5 !~ '^[0-9a-f]{32}$' OR c_len < 1 THEN
    RAISE EXCEPTION '1361 aborted: the pre-image pin constants are not filled in (% / %)', c_md5, c_len;
  END IF;

  IF to_regprocedure('public._notification_audience_for(text,text,jsonb,uuid)') IS NULL THEN
    RAISE EXCEPTION '1361 aborted: _notification_audience_for(text,text,jsonb,uuid) is missing - 000_baseline has not run';
  END IF;

  v_def := pg_get_functiondef('public._notification_audience_for(text,text,jsonb,uuid)'::regprocedure);
  IF position('village_admin' in v_def) > 0 THEN
    RAISE NOTICE '1361: the role map already covers the five roles; pre-image pin skipped';
  ELSE
    v_md5 := md5(v_def);
    IF v_md5 <> c_md5 OR length(v_def) <> c_len THEN
      RAISE EXCEPTION '1361 refused: the installed _notification_audience_for is not the pinned pre-image (md5 % length %, pinned md5 % length %). Refusing to replace a body this file was not written against.',
        v_md5, length(v_def), c_md5, c_len;
    END IF;
  END IF;
END
$pin$;

-- --------------------------------------------------------------- the function
-- CREATE OR REPLACE keeps the function's OID, so its grants and the search_path
-- hardening from 550 follow it; nothing is dropped and no grant is re-applied.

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

  -- 4. recipient role. Every value users_role_check allows (000_baseline.sql:443)
  -- is mapped here on purpose. A role that reaches the end of this function falls
  -- through to 'all', and 'all' is the widest reach this column has: every app
  -- context in the client, and no token filter in send-push. 1361 added the five
  -- that used to fall through - delivery, country_admin, governorate_admin,
  -- center_admin and village_admin.
  select role into v_role from public.users where id = p_user_id;
  if v_role = 'customer' then return 'customer'; end if;
  if v_role in ('driver','delivery') then return 'driver'; end if;
  if v_role in ('merchant','provider') then return 'provider'; end if;
  if v_role in ('admin','owner','super_admin','country_admin','governorate_admin','center_admin','village_admin') then return 'admin'; end if;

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

  -- The five roles this migration exists for.
  IF position('''delivery''' in v_def) = 0
     OR position('village_admin' in v_def) = 0
     OR position('governorate_admin' in v_def) = 0
     OR position('center_admin' in v_def) = 0
     OR position('country_admin' in v_def) = 0 THEN
    RAISE EXCEPTION '1361: the role map does not cover the five roles it was written for';
  END IF;

  -- 550's hardening must survive. pg_proc.proconfig carries the SET clause, so this
  -- reads the configured value rather than searching the body text for the clause.
  IF NOT EXISTS (
    SELECT 1 FROM unnest(COALESCE(v_cfg, '{}'::text[])) c WHERE c LIKE 'search_path=%pg_temp%'
  ) THEN
    RAISE EXCEPTION '1361: _notification_audience_for lost the hardened search_path from 550 - the configured search_path must end in pg_temp';
  END IF;
END
$pc$;
