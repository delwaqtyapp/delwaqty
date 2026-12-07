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

-- The refusal names the object and the file that owes it. The message this replaced was
-- '875 aborted: 651 objects missing', which named a file and a number when the true state was
-- one missing table: a guard whose error describes the check instead of the finding sends the
-- next reader to the wrong place.
--
-- The owing file decides the advice, and the two cases are kept apart because the same words
-- are right for one and destructive for the other. For an ordinary migration, applying that
-- file before 875 is the repair. For an object 000_baseline.sql creates, it is not: this guard
-- runs on an existing database, where the object is missing from the database and not from the
-- tree, so applying the baseline there would re-run the whole load instead of creating one
-- table. Production is in exactly that state today - public.regions is absent because the
-- dump's CREATE TABLE fails on a load whose defaults call functions defined later - and the
-- repair is to create that table and re-run 875. A message that said 'apply the file that
-- creates it' for both cases would send a tired operator at the most destructive file in the
-- tree.
DO $a0$
DECLARE
  v_missing text[] := ARRAY[]::text[];   -- owed by an ordinary migration: apply that file
  v_baseline text[] := ARRAY[]::text[];  -- owed by 000_baseline.sql: repair the object instead
BEGIN
  IF to_regprocedure('public._default_admin_permissions()') IS NULL THEN
    v_missing := array_append(v_missing, 'function public._default_admin_permissions() - created by 651_default_admin_permissions_single_source.sql');
  END IF;
  IF to_regprocedure('public.get_permission_matrix()') IS NULL THEN
    v_missing := array_append(v_missing, 'function public.get_permission_matrix() - created by 651_default_admin_permissions_single_source.sql');
  END IF;
  IF to_regprocedure('public.has_permission(text,uuid,uuid)') IS NULL THEN
    v_baseline := array_append(v_baseline, 'function public.has_permission(text,uuid,uuid) - created by 000_baseline.sql');
  END IF;
  IF to_regprocedure('public.get_admin_permissions(uuid)') IS NULL THEN
    v_baseline := array_append(v_baseline, 'function public.get_admin_permissions(uuid) - created by 000_baseline.sql');
  END IF;
  IF to_regclass('public.admin_region_assignments') IS NULL THEN
    v_baseline := array_append(v_baseline, 'table public.admin_region_assignments - created by 000_baseline.sql');
  END IF;
  IF to_regclass('public.regions') IS NULL THEN
    v_baseline := array_append(v_baseline, 'table public.regions - created by 000_baseline.sql');
  END IF;
  IF cardinality(v_missing) + cardinality(v_baseline) > 0 THEN
    RAISE EXCEPTION '875 aborted: % prerequisite object(s) missing.%',
      cardinality(v_missing) + cardinality(v_baseline),
      CASE WHEN cardinality(v_missing) > 0 THEN
             E'\n  An ordinary migration owes these - apply that file before 875:\n    '
             || array_to_string(v_missing, E'\n    ')
           ELSE '' END
      || CASE WHEN cardinality(v_baseline) > 0 THEN
             E'\n  These are created by 000_baseline.sql. Do not apply the baseline to an existing database:'
             || E'\n  the object is missing from the database, not from the tree, so repair the object itself and re-run 875.\n    '
             || array_to_string(v_baseline, E'\n    ')
           ELSE '' END;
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
