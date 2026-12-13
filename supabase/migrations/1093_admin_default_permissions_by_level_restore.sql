-- 1093: carries 875's level-aware admin permissions above the applied high-water mark.
--
-- WHY THIS FILE EXISTS. Production's high-water passed 875's number, and no route can apply a
-- file at or below the high-water: tool/apply_migration.py refuses it by design and the
-- registry cannot be rewritten to say otherwise. 875 was never applied there, so every active
-- admin still holds the flat 22-code default set of 651, whatever his level. 885:88 asserts the
-- level reader this file installs, so 885 refuses until this carrier runs. This carrier
-- installs the same objects through a number the applier will run, and leaves alone any
-- database where a later file already owns them.
--
-- HOW FAR ITS EVIDENCE GOES, stated plainly because it is the weakest in the set. The other
-- four carriers were rehearsed against a load of production and applied there. This one could
-- not be: its guard needs six objects, five of which the load carried, and the sixth was
-- public.regions, whose CREATE TABLE fails on that load because its defaults call functions the
-- dump defines later. Creating that table by hand on the load made this file apply cleanly, and
-- 885 straight after it. So the correctness of this carrier rests on production's inventory
-- having those six objects, which is what the guard checks at run time, rather than on a
-- rehearsal that ran against production. The rehearsal showed the file is applicable to a
-- database that has them; it did not show that production has them, and this file does not
-- pretend otherwise.
--
-- ROLLBACK. 875's rollback is marker-driven and was demonstrated against a database where 875
-- never committed: with no marker it reports nothing to undo, and with the marker it replaces
-- the inserted block with 651's anchor and re-reads, refusing if the marker or the level helper
-- is still referenced. It cannot print success over a broken has_permission.
--
-- PROVENANCE. The text below is 875's text, header and all, under this one, with ONE deliberate
-- divergence: the install of _default_admin_permissions_for is conditional, because 876 turned
-- that function into a wrapper around _level_default_permissions and this file must not put the
-- flat body back over it. The block at "the default set" states the condition and why it exists.
-- Everything else is 875's text. 875 remains the original: if the two files ever disagree outside
-- that block, this file is the one that is wrong.
--
-- NO REGISTRY ROW FOR 875 IS WRITTEN. A gap is a record problem, not an ordering problem, and an
-- 875 row would say it ran in order when it did not. The gap stays a gap, recorded in
-- docs/MIGRATION_NUMBERS.md.
--
-- ORDER: this is the last file of the restore pass, which runs before the chain resumes. It runs
-- after 1092. It is not the file that goes in last on the strength of a guard that fails
-- closed: it goes in last because 885 is the last of the eight refusals the rehearsal named.
--
-- 885 IS STRANDED THE SAME WAY, and this file is where its dependency lives. 885:79 asserts
-- _admin_level_uid, which this file installs at :125-147 (875:79 is the original), so 885 refuses
-- without 875 until this carrier runs, and 885 <= 1093 bars it for good once 1093 is recorded.
-- 876 is the other half of that failure: its A0 does not assert the level reader, so it installs
-- without 875 and its wrapper at 876:218 fails at call time instead of refusing. In 876-884 the
-- only other file a later migration requires is 877 (_driver_insurance_release, 877:32, called at
-- 894:130); 881's cashier_daily_close is dropped and re-created by 984:757-759 rather than
-- required, and nothing later needs 885's own _admin_level_rank, _region_level or _assert_may_appoint.
--
-- Idempotent, and it says so itself: each patch block returns early when its own marker comment
-- is already in the live definition, the default-set block re-reads the body it installed and
-- refuses if it is not the shape its condition chose, and the final block is a postcheck on the
-- matrix. No top-level BEGIN/COMMIT (the applier wraps the file).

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
--
-- 1093 REVIEW FIX. This block used to install 875's flat CASE unconditionally, and that
-- overwrote 876 wherever 876 had run - which is every fresh chain, because 876 sits below 1093.
-- 876:170-221 moved the codes for a level into _level_default_permissions(text) and turned
-- _default_admin_permissions_for(uuid) into a wrapper over it, so there is exactly one place a
-- level's codes live (876:172-175). Re-installing 875's body leaves two, and the next change to a
-- level would move one of them and not the other: a village admin's set would follow the role
-- that reads _level_default_permissions and not the default that reads this.
--
-- So the shape installed here depends on what the target has, and the condition is stated
-- instead of assumed:
--   * _level_default_permissions(text) present - 876 has run: install 876's wrapper verbatim.
--     It differs from 875's body in one case only: the owner gets ARRAY[] rather than the country
--     set, because _level_default_permissions has no 'owner' branch. That case decides no
--     authority - has_permission returns true for the owner before any default is consulted
--     (876:47-52) - and reporting the owner's defaults as empty is what 876:215-217 says it
--     should do.
--   * absent - 876 has not run: install 875's flat CASE, unchanged, or the level sets do not
--     exist at all.
-- Both are CREATE OR REPLACE with the same signature and the same attributes, so a re-run on
-- either target is a no-op. The block then re-reads the installed body and refuses if the shape
-- it chose is not the shape it got, so neither branch can pass silently over the other.
DO $m1093_default_for$
DECLARE
  v_level boolean := to_regprocedure('public._level_default_permissions(text)') IS NOT NULL;
  v_flat constant text := $def$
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
$def$;
  -- 876:209-219, verbatim.
  v_wrapper constant text := $def$
CREATE OR REPLACE FUNCTION public._default_admin_permissions_for(p_uid uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  -- 876: the codes for a level live in _level_default_permissions; this asks it
  -- about the admin's own level. An owner holds no "default": his authority
  -- comes from _is_owner_uid, which has_permission checks before this. /* 876 */
  SELECT public._level_default_permissions(public._admin_level_uid(p_uid));
$f$;
$def$;
  v_def text;
  v_body text;
BEGIN
  EXECUTE CASE WHEN v_level THEN v_wrapper ELSE v_flat END;
  v_def := pg_get_functiondef(to_regprocedure('public._default_admin_permissions_for(uuid)'));
  -- The re-read compares the body it installed, not the name inside it. A body that mentions
  -- _level_default_permissions in a comment or in a dead reference would satisfy a name test
  -- while not being 876's wrapper, so the expected body is taken from the literal above - the two
  -- cannot drift - and required in what the catalog now holds. Whitespace is normalised on both
  -- sides, so the comparison turns on the text being that text and not on how pg_get_functiondef
  -- frames it.
  v_body := btrim(regexp_replace(
              substr(v_wrapper, position('AS $f$' in v_wrapper) + length('AS $f$')), '\$f\$.*$', '', 'n'));
  IF v_level AND position(regexp_replace(v_body, '\s+', ' ', 'g')
                          in regexp_replace(v_def, '\s+', ' ', 'g')) = 0 THEN
    RAISE EXCEPTION '1093: 876 is present but _default_admin_permissions_for is not 876''s wrapper body';
  END IF;
  v_body := btrim(regexp_replace(
              substr(v_flat, position('AS $f$' in v_flat) + length('AS $f$')), '\$f\$.*$', '', 'n'));
  IF NOT v_level AND position(regexp_replace(v_body, '\s+', ' ', 'g')
                               in regexp_replace(v_def, '\s+', ' ', 'g')) = 0 THEN
    RAISE EXCEPTION '1093: 876 is absent but the installed body is not 875''s flat body';
  END IF;
END
$m1093_default_for$;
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
  -- 1774: the per-level map is the second copy of the ladder, and it goes stale the moment a level
  -- changes. Where 876 is present the codes are read from _level_default_permissions, the one place
  -- they live (876:172-175); the inline map survives only for a target that has no such function,
  -- where there is nothing to read. Same branch as the default-set block above.
  v_level boolean := to_regprocedure('public._level_default_permissions(text)') IS NOT NULL;
  v_anchor constant text := $A$    'defaults', to_jsonb(public._default_admin_permissions()),$A$;
  v_head constant text := $I$    -- 875: the defaults shown are the defaults the reader actually has, and
    -- the per-level map is there for the page that wants to explain the ladder. /* 875 */
    'defaults', to_jsonb(public._default_admin_permissions_for(auth.uid())),
    'defaults_by_level', jsonb_build_object($I$;
  v_map_level constant text := $I$
      'country', to_jsonb(public._level_default_permissions('country')),
      'governorate', to_jsonb(public._level_default_permissions('governorate')),
      'center', to_jsonb(public._level_default_permissions('center')),
      'village', to_jsonb(public._level_default_permissions('village'))),$I$;
  v_map_flat constant text := $I$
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
  v_map constant text := CASE WHEN v_level THEN v_map_level ELSE v_map_flat END;
  v_insert text := v_head || v_map;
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
  -- The map the branch chose must be the map that landed, derived from the same literal.
  IF position(v_map in v_def) = 0 THEN
    RAISE EXCEPTION '875 postcheck failed for get_permission_matrix: the % per-level map is not installed',
      CASE WHEN v_level THEN '876-reading' ELSE 'inline' END;
  END IF;
END $m875_matrix$;
