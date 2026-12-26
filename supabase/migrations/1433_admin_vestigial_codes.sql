-- Migration 1433: retire the ADMIN_* permission family.
--
-- FINDING (admin panel measurement, 2026-12-26): the ADMIN_ prefix is a
-- retired family. Its six members today - ADMIN_CREATE, ADMIN_ASSIGN,
-- ADMIN_ROLE_ASSIGN, ADMIN_REGION_ASSIGN, ADMIN_SUPERVISOR_ASSIGN,
-- ADMIN_SUSPEND - are validated by _valid_permission, handed to every active
-- admin by _default_admin_permissions, rendered in the permission picker, and
-- consulted by no live guard anywhere. The one place that ever read one -
-- admin_apply_role_template's has_permission('ADMIN_ROLE_ASSIGN') - is now
-- _legacy_admin_apply_role_template, revoked from authenticated by 534. Admin
-- authority on the server is the owner plus the supervisor tree plus region
-- containment (534's fourteen owner-only wrappers), not these codes.
--
-- A grantable permission that gates nothing is worse than no permission: it
-- tells an admin they were given authority they do not have. So the codes stay
-- in _valid_permission (recognised, so an old client cannot smuggle a typo
-- through as a new code) but they are no longer handed out by default and
-- grant_admin_permission refuses the whole prefix.
--
-- Three parts land together, because any two of them is worse than none:
--   1. admin_caller_authority() reports is_owner / is_country_admin, so the
--      web shell can gate its nav on the rule the server actually applies.
--   2. the five codes leave the default set (this migration).
--   3. grant_admin_permission refuses them by PREFIX (this migration). The
--      check is LIKE 'ADMIN\_%', not a list of six, so a future code under
--      this prefix is refused without anyone choosing it - which is the
--      intent: the prefix names a kind of authority the server does not read,
--      so nothing under it may be granted.
-- Without part 1 the web nav's "holds any ADMIN_*" rule would go from always
-- true to always false and hide Admin Management and Region Scope from every
-- admin, including the owner.
--
-- WHY PART 3 IS A PATCH AND NOT A REWRITE. grant_admin_permission has been
-- patched in place since 610: 744 added the owner-only refusal, 1353 added the
-- appointment level check (APPOINT_NOT_BELOW), 876 added the denial rules.
-- Rewriting the body from any one of those files silently reverts every patch
-- after it - which is exactly what the first cut of this migration did, and
-- what the 1353 and 878 pgTAP suites caught. This file therefore patches the
-- INSTALLED definition with pg_get_functiondef, asserts its anchor appears
-- exactly once, and postchecks the marker, the way 1353 and 876 do.
-- get_admin_permissions is NOT rewritten for the same reason (876 patches it),
-- which is why part 1 is a new function rather than two more fields on that
-- payload.
--
-- The owner's effective set (v_all inside get_admin_permissions) therefore
-- still lists the six codes. That is deliberate and it is the smaller of two
-- evils: taking them out means rewriting that body, and rewriting it reverts
-- 876's denials. Nothing grants them, the picker does not offer them, and the
-- owner's own set is a description of what he may do rather than a grant - but
-- it is a loose end, and the change that removes it is a patch of v_all with
-- its own pins (648 and 1366 both assert 50).
--
-- DEPLOY ORDER: the admin web build ships before or together with this
-- migration, never after. The old web build gates two of its sections on the
-- ADMIN_* codes this migration stops handing out, so while an old build is
-- live against a migrated database a country admin loses Admin Management and
-- every admin loses Region Scope, until the new build lands. The reverse
-- window is harmless: a new build against an old server reads the authority
-- fields as absent, treats the lookup as unresolved, and shows every section -
-- which is exactly today's behaviour. Only one direction of that window bites,
-- which is why the order is not optional.
--
-- Rollback: supabase/rollback/1433_admin_vestigial_codes_rollback.sql
-- Security reviewer GO is required before this is applied to prod.

-- ── 1. the caller's authority, in the terms the server uses --------------
CREATE OR REPLACE FUNCTION public.admin_caller_authority()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT jsonb_build_object(
    'is_owner', public._is_owner_uid(auth.uid()),
    'is_country_admin', public._is_country_admin_uid(auth.uid())
  );
$function$;
REVOKE ALL ON FUNCTION public.admin_caller_authority() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_caller_authority() TO authenticated, service_role;

-- ── 2. the default set stops handing out the family ----------------------
CREATE OR REPLACE FUNCTION public._default_admin_permissions()
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT ARRAY[
    -- 1433: the ADMIN_* family is out. Nothing on the server reads these
    -- codes - 534 made every delegation RPC owner-only - so handing them to
    -- every admin only told them they had authority they did not have. The
    -- no-arg default set has exactly one definer (651) and no later patch, so
    -- this rewrite cannot drop anyone else's work.
    'MEMBER_VIEW', 'MEMBER_VIEW_LOCATION', 'MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_MODERATE',
    'MEMBER_WARN', 'MEMBER_RESTRICT', 'MEMBER_SUSPEND',
    'EMERGENCY_VIEW', 'OFFER_CREATE', 'OFFER_REVIEW',
    'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW',
    'ANALYTICS_VIEW', 'AUDIT_LOG_VIEW'
  ]::text[];
$function$;

-- ── 3. grant_admin_permission refuses the prefix --------------------------
-- Patched in place, not rewritten: see the header. The anchor is the
-- _valid_permission gate 610 put at the top of the body, which no later patch
-- touches - 1353 anchors on the v_owner line and 876 on the RETURN, so both
-- sit after it.
DO $m1433_prefix$
DECLARE
  v_def text;
  v_anchor constant text := $A$  IF NOT public._valid_permission(p_permission) THEN
    RAISE EXCEPTION 'Unknown permission';
  END IF;
$A$;
  v_insert constant text := $A$  IF NOT public._valid_permission(p_permission) THEN
    RAISE EXCEPTION 'Unknown permission';
  END IF;
  -- 1433: recognised, never granted. The ADMIN_ prefix names a kind of
  -- authority no guard reads - admin authority follows the supervisor tree and
  -- the owner - so a stored grant would only tell its holder they have
  -- authority they do not have. Refused for the owner too: nobody may hold
  -- what nobody enforces. /* 1433 ADMIN_PREFIX */
  IF p_permission LIKE 'ADMIN\_%' THEN
    RAISE EXCEPTION 'Permission % is not delegable: admin authority follows the supervisor tree and the owner', p_permission
      USING ERRCODE = '42501';
  END IF;
$A$;
BEGIN
  IF to_regprocedure('public.grant_admin_permission(uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '1433 aborted: grant_admin_permission(uuid,text,uuid) missing - reconcile the chain before patching';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 1433 ADMIN_PREFIX */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1433 aborted: the _valid_permission anchor was not found exactly once in grant_admin_permission - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 1433 ADMIN_PREFIX */' in v_def) = 0
     OR position('APPOINT_NOT_BELOW' in v_def) = 0
     OR position('v_owner := public._is_owner_uid(v_actor);' in v_def) = 0 THEN
    RAISE EXCEPTION '1433 postcheck failed: the prefix refusal is absent, or the patch dropped the 1353 level check';
  END IF;
END $m1433_prefix$;
