-- 1040: the level-aware default permission set, verbatim from 875.
--
-- WHY THIS EXISTS AS A NEW NUMBER. 875 never reached production: production's
-- registry has no row for it, and its high-water is 877, so the applier refuses
-- 875 in place - it refuses any version at or below the recorded high-water.
-- 885 needs what 875 creates: public._admin_level_uid(uuid). So a pass of the
-- files above 877 stops at 885 until this file supplies it. This is the same
-- pattern as 910 being a renumbered 752 and 881 carrying 837.
--
-- WHY VERBATIM. The body is 875's, unchanged, including its DO block labels
-- ($m875_*) and its /* 875 */ marker. The marker is deliberately kept: it is
-- what makes the file idempotent (each block returns early if it finds the
-- marker already in the live body) and what pairs it with the rollback in
-- supabase/rollback/1040_admin_default_permissions_by_level_rollback.sql, which
-- keys on the same string. Renaming the marker would break both.
--
-- MEASURED, on production's catalog, 2026-12-07: all three anchors this file
-- patches are present exactly once in the live bodies and /* 875 */ is absent
-- from all three, so the patch is applicable rather than merely plausible:
--   has_permission(text,uuid,uuid)   anchor present, 1 occurrence, marker absent
--   get_admin_permissions(uuid)      anchor present, 1 occurrence, marker absent
--   get_permission_matrix()          anchor present, 1 occurrence, marker absent
-- and every object its precondition guard requires exists, except
-- _admin_level_uid, which this file creates.
--
-- HOW IT SHOULD RUN. Alone, as its own reversible call, immediately before 885 -
-- not inside a batch. 885 aborts if public._admin_level_uid(uuid) is missing
-- (885_admin_appointment_hierarchy.sql:78-82), and this file is what creates it.
-- The registry matters as much as the order: the single-file applier refuses a
-- file at or below the target's high-water unless that version is already
-- recorded (tool/apply_migration.py:931-933), so on a target whose high-water is
-- at or above 885 with no 885 row, 885 is refused as unrecorded. That is the
-- target's registry disagreeing with its schema and it has to be reconciled
-- before the pass, not worked around here. Apply this file first, alone, then the
-- batch. A pass that mixes a hole-filling successor into the atomic set makes
-- failure attribution harder for no gain: if the combined transaction aborts, the
-- first failure could be this file or a file that depended on it, and there is no
-- way to tell without unbundling it.
--
-- WHAT THIS FILE DELIBERATELY UNDOES, AND THEN PUTS BACK. 876 replaced 875's
-- _default_admin_permissions_for with a thin wrapper over
-- _level_default_permissions, so a level's codes live in one place, and it
-- dropped the 'owner' branch 875 had carried: an owner holds no default, because
-- has_permission consults _is_owner_uid first (876_admin_multi_role_and_denials,
-- "the level, one source, two readers"). The body below is 875's, verbatim, so
-- applying it after 876 would replace that wrapper with the old hardcoded table
-- and give an owner the country set again in get_admin_permissions and
-- get_permission_matrix. The final block restores 876's wrapper so this file
-- adds the functions 885 needs without reverting 876's decision. Guarded,
-- because on a target where 876 never ran the level function is absent and this
-- file must not fail on its account.
--
-- Provenance: supabase/migrations/875_admin_default_permissions_by_level.sql at
-- origin/master, byte-for-byte. Number 1040 assigned by the merge lane, derived
-- from a scan of master, the open PR heads and every commit reachable from all
-- PR refs.

-- 875: the default permission set follows the admin's level, so a village admin
-- is what the owner described - orders in his village, and nothing above it.
--
-- WHY. _default_admin_permissions() (651) is one flat list of 22 codes and
-- has_permission() gives every active admin in scope every code in it, with no
-- idea what level he is. So a village admin held ADMIN_ASSIGN,
-- ADMIN_ROLE_ASSIGN, ADMIN_REGION_ASSIGN, ADMIN_SUPERVISOR_ASSIGN,
-- ADMIN_SUSPEND, MEMBER_SUSPEND, MEMBER_VIEW_CHAT_HISTORY and
-- MEMBER_VIEW_LOCATION without anyone granting them. The owner's rule
-- (November 30) is that a village admin does orders in his village only. The
-- appointment machinery of 744 is careful about who may grant what, and the
-- default set walks past all of it.
--
-- WHAT. The level comes from where he is assigned, not from a new table:
--   country      - an assignment to a region with type 'country'
--   governorate  - an assignment to a region with type 'governorate'
--   center       - markaz, city, new_city, district, area
--   village      - village
--   none         - an active admin with no assignment
-- and the highest level among his assignments wins. The set per level:
--   country               16 codes: the operating set. The four appointing
--                         codes are NOT here: every RPC that acts on them is
--                         owner-only or country-admin-only (534's lockdown
--                         wrappers, admin_assign_region_by_id's
--                         _is_country_admin_uid gate), so a control offered by
--                         them cannot act. A control that appears and does
--                         nothing is worse than an absent one: the person who
--                         uses it believes he appointed someone and finds out
--                         weeks later that he did not.
--   governorate           13 codes: the operating set, without
--                         MEMBER_VIEW_CHAT_HISTORY, MEMBER_VIEW_LOCATION and
--                         OFFER_CREATE - reading citizens' private
--                         conversations and their live location, and creating a
--                         discount the platform pays for, are not running a
--                         governorate - and without the appointing codes, for
--                         the same reason as country
--   center                10 codes: member view/moderate/warn/restrict, offer
--                         review, order/merchant/driver view. No ADMIN_ASSIGN
--                         either, for the same reason: creating an admin is
--                         owner-only today
--   village               ORDER_VIEW only
--   none                  no codes
-- Every code in every level is a code that was already in the flat 22. Nobody
-- gains a permission; three levels lose some. Owner paths are untouched.
--
-- WHAT THIS MAKES TRUE AND WHAT IT DOES NOT. A village admin can no longer
-- appoint or suspend an admin, suspend a member, or read a member's chat
-- history or location, and the panel stops offering them. It does not create
-- the "general admin" (support scoped to a region the owner sets): that is a
-- role marker the owner sets per account, and it belongs with the multi-role
-- work. A country-level admin gets the governorate set, because a country admin
-- is above a governorate admin and his set must not be smaller.
--
-- WHO CAN REACH IT, BEFORE AND AFTER. The same callers, the same codes minus
-- some. Narrowing only: no caller gains a permission, and the panel's matrix
-- now reports the defaults for the level of the person reading it rather than
-- one flat list that no longer matches what has_permission grants.
--
-- Anchor patches of the live bodies (649/658/744 pattern): each block aborts
-- unless its anchor is present exactly once and the 875 marker is absent, so
-- this is re-runnable and drift is loud.
--
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $a0$
BEGIN
  IF to_regprocedure('public._default_admin_permissions()') IS NULL
     OR to_regprocedure('public.has_permission(text,uuid,uuid)') IS NULL
     OR to_regprocedure('public.get_admin_permissions(uuid)') IS NULL
     OR to_regprocedure('public.get_permission_matrix()') IS NULL
     OR to_regclass('public.admin_region_assignments') IS NULL
     OR to_regclass('public.regions') IS NULL THEN
    RAISE EXCEPTION '875 aborted: 651 objects missing';
  END IF;
END $a0$;

-- ---------------------------------------------------------------- the level --

CREATE OR REPLACE FUNCTION public._admin_level_uid(p_uid uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT CASE
    WHEN p_uid IS NULL THEN 'none'
    WHEN public._is_owner_uid(p_uid) THEN 'owner'
    ELSE COALESCE((
      SELECT CASE
        WHEN bool_or(r.type = 'country') THEN 'country'
        WHEN bool_or(r.type = 'governorate') THEN 'governorate'
        WHEN bool_or(r.type IN ('markaz','city','new_city','district','area')) THEN 'center'
        WHEN bool_or(r.type = 'village') THEN 'village'
        ELSE 'none'
      END
        FROM public.admin_region_assignments a
        JOIN public.regions r ON r.id = a.region_id
       WHERE a.admin_id = p_uid
    ), 'none')
  END;
$f$;
REVOKE ALL ON FUNCTION public._admin_level_uid(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._admin_level_uid(uuid) TO service_role;

-- ------------------------------------------------------- the default set --

CREATE OR REPLACE FUNCTION public._default_admin_permissions_for(p_uid uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT CASE
    -- an owner and a country-level admin hold the same operating set; the
    -- owner's authority does not come from here (has_permission returns true
    -- for him before this function is consulted).
    WHEN public._admin_level_uid(p_uid) IN ('country', 'owner') THEN ARRAY[
      'MEMBER_VIEW', 'MEMBER_VIEW_LOCATION', 'MEMBER_VIEW_CHAT_HISTORY',
      'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_MODERATE',
      'MEMBER_WARN', 'MEMBER_RESTRICT',
      'EMERGENCY_VIEW', 'OFFER_CREATE', 'OFFER_REVIEW',
      'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW', 'ANALYTICS_VIEW', 'AUDIT_LOG_VIEW'
    ]::text[]
    WHEN public._admin_level_uid(p_uid) = 'governorate' THEN ARRAY[
      'MEMBER_VIEW', 'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_MODERATE',
      'MEMBER_WARN', 'MEMBER_RESTRICT',
      'EMERGENCY_VIEW', 'OFFER_REVIEW',
      'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW', 'ANALYTICS_VIEW', 'AUDIT_LOG_VIEW'
    ]::text[]
    WHEN public._admin_level_uid(p_uid) = 'center' THEN ARRAY[
      'MEMBER_VIEW', 'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE',
      'MEMBER_MODERATE', 'MEMBER_WARN', 'MEMBER_RESTRICT',
      'OFFER_REVIEW', 'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW'
    ]::text[]
    WHEN public._admin_level_uid(p_uid) = 'village' THEN ARRAY['ORDER_VIEW']::text[]
    ELSE ARRAY[]::text[]
  END;
$f$;
REVOKE ALL ON FUNCTION public._default_admin_permissions_for(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._default_admin_permissions_for(uuid) TO service_role;

-- --------------------------------------------- has_permission: the default arm --

DO $m875_has_permission$
DECLARE
  v_def text;
  v_anchor constant text := $A$  v_default_in_scope := p_permission = ANY (public._default_admin_permissions());$A$;
  v_insert constant text := $I$  -- 875: the default set follows the caller's level, not one flat list. /* 875 */
  v_default_in_scope := p_permission = ANY (public._default_admin_permissions_for(v_actor));$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.has_permission(text,uuid,uuid)'));
  IF position('/* 875 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '875 aborted: has_permission default anchor not found exactly once - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.has_permission(text,uuid,uuid)'));
  IF position('/* 875 */' in v_def) = 0 THEN
    RAISE EXCEPTION '875 postcheck failed for has_permission';
  END IF;
END $m875_has_permission$;

-- ---------------------------------------- get_admin_permissions: the default set --

DO $m875_get_admin_permissions$
DECLARE
  v_def text;
  v_anchor constant text := $A$  v_default_set text[] := public._default_admin_permissions();$A$;
  v_insert constant text := $I$  -- 875: the default set of the admin being inspected, by his level. /* 875 */
  v_default_set text[] := public._default_admin_permissions_for(p_admin_id);$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'));
  IF position('/* 875 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '875 aborted: get_admin_permissions default anchor not found exactly once - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'));
  IF position('/* 875 */' in v_def) = 0 THEN
    RAISE EXCEPTION '875 postcheck failed for get_admin_permissions';
  END IF;
END $m875_get_admin_permissions$;

-- ------------------------------------------- get_permission_matrix: honest defaults --

DO $m875_matrix$
DECLARE
  v_def text;
  v_anchor constant text := $A$    'defaults', to_jsonb(public._default_admin_permissions()),$A$;
  v_insert constant text := $I$    -- 875: the defaults shown are the defaults the reader actually has, and
    -- the per-level map is there for the page that wants to explain the ladder. /* 875 */
    'defaults', to_jsonb(public._default_admin_permissions_for(auth.uid())),
    'defaults_by_level', jsonb_build_object(
      'country', to_jsonb(ARRAY[
          'MEMBER_VIEW', 'MEMBER_VIEW_LOCATION', 'MEMBER_VIEW_CHAT_HISTORY',
        'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_MODERATE',
        'MEMBER_WARN', 'MEMBER_RESTRICT',
        'EMERGENCY_VIEW', 'OFFER_CREATE', 'OFFER_REVIEW',
        'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW', 'ANALYTICS_VIEW', 'AUDIT_LOG_VIEW']::text[]),
      'governorate', to_jsonb(ARRAY[
          'MEMBER_VIEW', 'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_MODERATE',
        'MEMBER_WARN', 'MEMBER_RESTRICT',
        'EMERGENCY_VIEW', 'OFFER_REVIEW',
        'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW', 'ANALYTICS_VIEW', 'AUDIT_LOG_VIEW']::text[]),
      'center', to_jsonb(ARRAY[
          'MEMBER_VIEW', 'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE',
        'MEMBER_MODERATE', 'MEMBER_WARN', 'MEMBER_RESTRICT',
        'OFFER_REVIEW', 'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW']::text[]),
      'village', to_jsonb(ARRAY['ORDER_VIEW']::text[])),$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.get_permission_matrix()'));
  IF position('/* 875 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '875 aborted: get_permission_matrix defaults anchor not found exactly once - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.get_permission_matrix()'));
  IF position('/* 875 */' in v_def) = 0 THEN
    RAISE EXCEPTION '875 postcheck failed for get_permission_matrix';
  END IF;
END $m875_matrix$;

-- ------------------------------- 876's wrapper, restored on purpose --
-- See the header. Without this, the verbatim body above would leave
-- _default_admin_permissions_for hardcoded and an owner holding the country set,
-- which is the behaviour 876 removed.
--
-- The branch below that keeps 875's body when _level_default_permissions is absent
-- is a safety net, not a supported path: 876 runs before 1040 on every target this
-- file can reach, and the chain run applies 876 first. It is not exercised by
-- supabase/tests/1040_admin_default_permissions_by_level_test.sql, which requires
-- the wrapper - so a target that took the notice branch would fail that test rather
-- than be covered by it.
DO $m1040_keep_876_wrapper$
BEGIN
  IF to_regprocedure('public._level_default_permissions(text)') IS NULL THEN
    RAISE NOTICE '1040: _level_default_permissions is absent (876 not applied on this target); the verbatim 875 body stays in place';
    RETURN;
  END IF;
  EXECUTE $w$
CREATE OR REPLACE FUNCTION public._default_admin_permissions_for(p_uid uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT public._level_default_permissions(public._admin_level_uid(p_uid));
$f$;
$w$;
  EXECUTE 'REVOKE ALL ON FUNCTION public._default_admin_permissions_for(uuid) FROM PUBLIC, anon, authenticated';
  EXECUTE 'GRANT EXECUTE ON FUNCTION public._default_admin_permissions_for(uuid) TO service_role';
END $m1040_keep_876_wrapper$;
