-- Rollback for 876: remove the multi-role tables and the denial table, restore
-- the patched bodies to their pre-876 state, and drop the four level roles.
--
-- ORDER. Nothing is dropped until every restore above has succeeded and the
-- dependency check has passed. The drops live in one guarded block at the end
-- and nowhere else: this file is meant to run without ON_ERROR_STOP, and a raise
-- does not undo the statements that already committed. A rollback that drops a
-- table a live function still reads is worse than no rollback at all.
--
-- THE CHECK IS IN THE SAME BLOCK AS THE DROPS, and it looks for BOTH kinds of
-- reference: a call to a helper this file drops, and a direct mention of a table
-- this file drops. Helper-only was not enough: a restore that missed on
-- whitespace drift leaves has_permission reading admin_permission_denials with
-- no helper call in sight, and the table drop would then break the live
-- permission check.
--
-- What this does NOT undo, in the sense an operator has to weigh before running
-- it: a successful rollback drops the denial records themselves, so any access an
-- owner denied while 876 was live comes back with the grants and defaults that
-- were always there. That is what removing the feature means - there is no table
-- left to hold a denial - but it is a decision, not a side effect: if a denial has
-- to outlive 876, record it where the pre-876 tree can express it before the
-- cutover - and only a hand-granted code can be expressed that way, by revoking
-- that grant. A code the admin holds from his level role has no grant row to
-- revoke: the pre-876 tree would need the role or the level default changed, so
-- that case is a decision about the role, not a line in this file.
--
-- What this does NOT undo: any row already written to admin_permission_grants
-- by a future functional role stays as a plain grant once role_key is dropped.
-- Level roles write no grants, so nothing of 876's own doing is left behind.

-- has_permission: remove the denial block and the role arm.
DO $r876_has_permission$
DECLARE
  v_def text;
  v_deny constant text := $D$  -- 876: an explicit denial takes the code away, whatever would have given it.
  -- Checked before the grant so a broken invariant fails closed, and asked of
  -- public._admin_denied so this predicate and the three other grant-path
  -- predicates read the denial the same way. /* 876 */
  IF public._admin_denied(v_actor, p_permission) THEN
    RETURN false;
  END IF;

  -- Explicit grant check$D$;
  v_arm constant text := $R$  -- 876: his level's set, plus the set of every level role he holds. /* 876r */
  v_default_in_scope := p_permission = ANY (public._default_admin_permissions_for(v_actor))
                        OR p_permission = ANY (public._admin_role_permissions_for(v_actor));$R$;
  v_arm_orig constant text := $O$  v_default_in_scope := p_permission = ANY (public._default_admin_permissions_for(v_actor));$O$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.has_permission(text,uuid,uuid)'));
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876 rollback: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  v_def := replace(v_def, v_deny, '  -- Explicit grant check');
  v_def := replace(v_def, v_arm, v_arm_orig);
  EXECUTE v_def;
  -- A restore that did not match would leave this live body calling helpers the
  -- tail of this file drops. Re-read and refuse instead of printing success.
  v_def := pg_get_functiondef(to_regprocedure('public.has_permission(text,uuid,uuid)'));
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876 rollback: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF position('876' in v_def) > 0
     OR position('_admin_role_permissions_for' in v_def) > 0
     OR position('admin_permission_denials' in v_def) > 0
     OR position('_admin_denied' in v_def) > 0 THEN
    RAISE EXCEPTION '876 rollback refused: has_permission still carries the 876 body after the restore, so nothing was dropped';
  END IF;
END $r876_has_permission$;

-- get_admin_permissions: remove the three insertions.
DO $r876_get_admin_permissions$
DECLARE
  v_def text;
  v_set constant text := $R$  -- 876: his level's set plus every level role he holds. /* 876r */
  v_default_set text[] := public._default_admin_permissions_for(p_admin_id)
                          || public._admin_role_permissions_for(p_admin_id);$R$;
  v_set_orig constant text := $O$  v_default_set text[] := public._default_admin_permissions_for(p_admin_id);$O$;
  v_sub constant text := $S$  -- 876: an explicit denial takes a code away from this admin, whatever gave it. /* 876 */
  v_effective := ARRAY(
    SELECT e FROM unnest(COALESCE(v_effective, ARRAY[]::text[])) e
     WHERE e <> ALL (SELECT d.permission FROM public.admin_permission_denials d
                      WHERE d.admin_id = p_admin_id));$S$;
  v_denied constant text := $N$,
    'denied', to_jsonb(ARRAY(
      SELECT d.permission FROM public.admin_permission_denials d
       WHERE d.admin_id = p_admin_id ORDER BY d.permission))$N$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'));
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876 rollback: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  v_def := replace(v_def, v_set, v_set_orig);
  v_def := replace(v_def, v_sub, '');
  v_def := replace(v_def, v_denied, '');
  EXECUTE v_def;
  v_def := pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'));
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876 rollback: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF position('876' in v_def) > 0
     OR position('_admin_role_permissions_for' in v_def) > 0
     OR position('admin_permission_denials' in v_def) > 0 THEN
    RAISE EXCEPTION '876 rollback refused: get_admin_permissions still carries the 876 body after the restore, so nothing was dropped';
  END IF;
END $r876_get_admin_permissions$;

-- _default_admin_permissions_for: back to holding its own arrays (the 875 body).
CREATE OR REPLACE FUNCTION public._default_admin_permissions_for(p_uid uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT CASE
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

-- grant_admin_permission: remove the owner-only lift and the two refusals.
-- The lift used to be an AFTER INSERT trigger; this file restores the writer
-- that predates both, so the trigger function is not recreated.
DO $r876_grant$
DECLARE
  v_def text;
  v_oid oid := to_regprocedure('public.grant_admin_permission(uuid,text,uuid)');
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '876 rollback: grant_admin_permission(uuid,text,uuid) missing, so nothing was dropped';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, $q1$  -- 876 R1: the lifted denial, for the audit payload. /* 876 R1 */
  v_denial_reason text;
  v_denial_by uuid;
  v_denial_at timestamptz;
$q1$, '');
  v_def := replace(v_def, $q2$
    -- 876 M1: the check above proves a grant row exists, not that the code is
    -- his to hand on. A denial of the actor's own code is as good as not
    -- holding it, or a denied supervisor keeps conferring it. /* 876 M1 */
    IF EXISTS (SELECT 1 FROM public.admin_permission_denials d
                WHERE d.admin_id = v_actor AND d.permission = p_permission) THEN
      RAISE EXCEPTION 'You do not hold this permission' USING ERRCODE = '42501';
    END IF;

    -- 876 R6: the target's denial is the owner saying no. Nobody clears it by
    -- granting, the owner included - the owner lifts it explicitly. Refuse here
    -- instead of writing a grant that has_permission would ignore. /* 876 R6 */
    IF EXISTS (SELECT 1 FROM public.admin_permission_denials d
                WHERE d.admin_id = p_admin_id AND d.permission = p_permission) THEN
      RAISE EXCEPTION 'The owner has denied this permission for this admin; lift the denial first'
        USING ERRCODE = '42501';
    END IF;
$q2$, '');
  v_def := replace(v_def, $q3$

  -- 876: a grant never clears a denial. The owner's denial outlives any grant -
  -- scoped, unscoped, first or repeated - and is lifted only by
  -- owner_lift_admin_permission_denial, which is the one act that means "I take
  -- that back". The old rule here let a landed grant delete the denial, so a
  -- region-scoped grant cleared a global denial and a retry of an earlier grant
  -- cleared a newer one: the last writer won, which is exactly what an owner's
  -- denial must not be subject to. The insert above is rolled back by this raise,
  -- so no grant is written that the denial would nullify. /* 876 R1 */
  IF EXISTS (SELECT 1 FROM public.admin_permission_denials d
              WHERE d.admin_id = p_admin_id AND d.permission = p_permission) THEN
    RAISE EXCEPTION 'The owner has denied this permission for this admin; lift the denial first'
      USING ERRCODE = '42501';
  END IF;
$q3$, '');
  v_def := replace(v_def, $q4$      -- 876: a retry is not a decision. The exact grant already exists, so this
      -- call inserts nothing and changes nothing - and in particular it does not
      -- lift a denial made after that grant. Lifting is the owner's explicit act,
      -- not a side effect of repeating an earlier one. /* 876 R1 */
$q4$, '');
  EXECUTE v_def;
  v_def := pg_get_functiondef(v_oid);
  IF position('876' in v_def) > 0 THEN
    RAISE EXCEPTION '876 rollback refused: grant_admin_permission still carries the 876 body after the restore, so nothing was dropped';
  END IF;
END $r876_grant$;

-- _admin_exec_role: stop clearing role assignments on a role change.
DO $r876_exec_role$
DECLARE
  v_def text;
  v_oid oid := to_regprocedure('public._admin_exec_role(uuid,uuid,text,text)');
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '876 rollback: _admin_exec_role(uuid,uuid,text,text) missing, so nothing was dropped';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, $q1$  v_removed_roles text[]; -- 876 R4
$q1$, '');
  v_def := replace(v_def, $q2$
    -- 876 R4: the role assignments go with the grants. A role that survives a
    -- demotion hands its level's codes back on the next promotion, and one that
    -- survives deactivation hands them back on reactivation - the same
    -- resurrection 553 cleared the grants to stop. /* 876 R4 */
    WITH removed_roles AS (
      DELETE FROM public.admin_role_assignments
       WHERE admin_id = p_admin_id
       RETURNING role_key
    )
    SELECT array_agg(role_key ORDER BY role_key) INTO v_removed_roles FROM removed_roles;

    IF array_length(v_removed_roles, 1) IS NOT NULL THEN
      PERFORM public.write_audit(
        'ADMIN_ROLE_ASSIGNMENTS_CLEARED', 'admin_role_assignments', p_admin_id::text,
        jsonb_build_object('actor', p_actor::text,
                           'roles', to_jsonb(v_removed_roles),
                           'reason', p_reason));
    END IF;
$q2$, '');
  EXECUTE v_def;
  v_def := pg_get_functiondef(v_oid);
  IF position('876' in v_def) > 0 THEN
    RAISE EXCEPTION '876 rollback refused: _admin_exec_role still carries the 876 body after the restore, so nothing was dropped';
  END IF;
END $r876_exec_role$;

-- _admin_exec_deactivate: same, for deactivation.
DO $r876_exec_deactivate$
DECLARE
  v_def text;
  v_oid oid := to_regprocedure('public._admin_exec_deactivate(uuid,uuid,text)');
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '876 rollback: _admin_exec_deactivate(uuid,uuid,text) missing, so nothing was dropped';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, $q1$  v_removed_roles text[]; -- 876 R4
$q1$, '');
  v_def := replace(v_def, $q2$
  -- 876 R4: the role assignments go with the grants. A role that survives a
  -- demotion hands its level's codes back on the next promotion, and one that
  -- survives deactivation hands them back on reactivation - the same
  -- resurrection 553 cleared the grants to stop. /* 876 R4 */
  WITH removed_roles AS (
    DELETE FROM public.admin_role_assignments
     WHERE admin_id = p_admin_id
     RETURNING role_key
  )
  SELECT array_agg(role_key ORDER BY role_key) INTO v_removed_roles FROM removed_roles;

  IF array_length(v_removed_roles, 1) IS NOT NULL THEN
    PERFORM public.write_audit(
      'ADMIN_ROLE_ASSIGNMENTS_CLEARED', 'admin_role_assignments', p_admin_id::text,
      jsonb_build_object('actor', p_actor::text,
                         'roles', to_jsonb(v_removed_roles),
                         'reason', p_reason));
  END IF;
$q2$, '');
  EXECUTE v_def;
  v_def := pg_get_functiondef(v_oid);
  IF position('876' in v_def) > 0 THEN
    RAISE EXCEPTION '876 rollback refused: _admin_exec_deactivate still carries the 876 body after the restore, so nothing was dropped';
  END IF;
END $r876_exec_deactivate$;

-- The four grant-path predicates: remove the denial arm added by the migration,
-- then refuse if the body still carries it. Same shape as the restores above.
DO $r876_grant_predicates$
DECLARE
  v_def text;
  v_oid oid;
  v_pairs text[][] := ARRAY[
    ['_has_explicit_grant', $D$  -- 876: an owner denial takes the code away here too. /* 876 */
  IF public._admin_denied(p_actor, p_permission) THEN
    RETURN false;
  END IF;

$D$],
    ['_exec_requires_grant', $D$  -- 876: an owner denial is refused before the grant is read. /* 876 */
  IF public._admin_denied(p_actor, p_permission) THEN
    RAISE EXCEPTION 'Not authorized: % has been denied to you', p_permission
      USING ERRCODE = '42501';
  END IF;

$D$],
    ['_can_grant_verified_badge', $D$    OR (NOT public._admin_denied(p_uid, 'VERIFICATION_GRANT') /* 876 */
        AND public._is_active_admin_uid(p_uid)$D$],
    ['_can_review_applications', $D$     AND NOT public._admin_denied(auth.uid(), 'MEMBER_MODERATE') /* 876 */
     AND (public._is_owner_uid(auth.uid())$D$],
    ['admin_has_row_permission', $D$  -- 876: an owner denial refuses the unresolved row too. This branch reads
  -- the grant table directly, so it is the one authorizer has_permission cannot
  -- cover (PR 739 review). /* 876 */
  IF public._admin_denied(v_actor, p_permission) THEN
    RETURN false;
  END IF;

$D$]
  ];
  v_orig text[];
  i integer;
BEGIN
  -- The first two inserts sit BEFORE their anchor, which is still in the body,
  -- so removing the insert is the whole restore. The last two replaced their
  -- anchor in place and have to be put back.
  v_orig := ARRAY[
    '',
    '',
    '    OR (public._is_active_admin_uid(p_uid)',
    '     AND (public._is_owner_uid(auth.uid())',
    ''
  ];
  FOR i IN 1..array_length(v_pairs, 1) LOOP
    v_oid := to_regprocedure('public.' || v_pairs[i][1] || CASE v_pairs[i][1]
               WHEN '_has_explicit_grant' THEN '(uuid,text,uuid)'
               WHEN '_exec_requires_grant' THEN '(uuid,text,uuid)'
               WHEN 'admin_has_row_permission' THEN '(text,uuid,uuid)'
               ELSE '(uuid)' END);
    IF v_oid IS NULL THEN
      CONTINUE;
    END IF;
    v_def := pg_get_functiondef(v_oid);
    IF position(v_pairs[i][2] in v_def) = 0 THEN
      CONTINUE;
    END IF;
    v_def := replace(v_def, v_pairs[i][2], v_orig[i]);
    EXECUTE v_def;
    v_def := pg_get_functiondef(v_oid);
    IF position('_admin_denied' in v_def) > 0 THEN
      RAISE EXCEPTION '876 rollback refused: % still carries the denial arm after the restore, so nothing was dropped', v_pairs[i][1];
    END IF;
  END LOOP;
END $r876_grant_predicates$;

-- The drops run inside one block, after the checks, for the reason in the
-- header: a raise does not stop the next statement when this file runs without
-- ON_ERROR_STOP, so a check that only raises would still let the DROP lines
-- execute and break whatever it complained about.
DO $r876_tail$
DECLARE
  v_left text;
  -- OIDs, not text: regprocedure::text drops the schema prefix whenever the
  -- function is visible on the search_path, so a text comparison silently fails
  -- to exclude the very functions this block drops.
  v_doomed constant oid[] := ARRAY[
    to_regprocedure('public.owner_lift_admin_permission_denial(uuid,text,text,timestamptz)'),
    to_regprocedure('public.owner_deny_admin_permission(uuid,text,text)'),
    to_regprocedure('public.owner_revoke_admin_role(uuid,text,text)'),
    to_regprocedure('public.owner_assign_admin_role(uuid,text,text)'),
    to_regprocedure('public._admin_role_permissions_for(uuid)'),
    to_regprocedure('public._admin_record_readable(uuid)'),
    to_regprocedure('public._admin_denied(uuid,text)'),
    to_regprocedure('public._admin_role_level(text)'),
    to_regprocedure('public._level_default_permissions(text)')];
BEGIN
  -- Anything still calling a helper this block drops, or still naming a table
  -- it drops, blocks the whole teardown. The functions being dropped are
  -- excluded by name because they are the ones that legitimately mention them.
  SELECT string_agg(p.oid::regprocedure::text, ', ' ORDER BY p.oid::regprocedure::text)
    INTO v_left
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.prokind = 'f'
     -- array_remove: a doomed function that is already gone makes its OID NULL,
     -- and oid <> ALL with a NULL in the array is NULL, which would drop the row
     -- from this check instead of keeping it. A re-run rollback must still guard.
     AND p.oid <> ALL (array_remove(v_doomed, NULL))
     AND (
       pg_get_functiondef(p.oid) ~ '(_level_default_permissions|_admin_role_level|_admin_role_permissions_for)[[:space:]]*\('
       OR pg_get_functiondef(p.oid) ~ '(_admin_denied)[[:space:]]*\('
       OR pg_get_functiondef(p.oid) ~ '\madmin_permission_denials\M'
       OR pg_get_functiondef(p.oid) ~ '\madmin_role_assignments\M'
     );
  IF v_left IS NOT NULL THEN
    RAISE EXCEPTION '876 rollback refused: these functions still call the role helpers or read the tables this file drops, so nothing was dropped: %', v_left;
  END IF;

  EXECUTE 'DROP FUNCTION IF EXISTS public.owner_lift_admin_permission_denial(uuid, text, text, timestamptz)';
  EXECUTE 'DROP FUNCTION IF EXISTS public.owner_deny_admin_permission(uuid, text, text)';
  EXECUTE 'DROP FUNCTION IF EXISTS public.owner_revoke_admin_role(uuid, text, text)';
  EXECUTE 'DROP FUNCTION IF EXISTS public.owner_assign_admin_role(uuid, text, text)';
  EXECUTE 'DROP FUNCTION IF EXISTS public._admin_role_permissions_for(uuid)';
  EXECUTE 'DROP FUNCTION IF EXISTS public._admin_role_level(text)';
  -- before the table: its body is LANGUAGE sql, so PostgreSQL recorded a
  -- dependency on admin_permission_denials at creation and would refuse the drop.
  EXECUTE 'DROP FUNCTION IF EXISTS public._admin_denied(uuid, text)';
  EXECUTE 'DROP TABLE IF EXISTS public.admin_permission_denials';
  EXECUTE 'DROP TABLE IF EXISTS public.admin_role_assignments';
  -- after both tables, so the policies that call it are gone with them
  EXECUTE 'DROP FUNCTION IF EXISTS public._admin_record_readable(uuid)';
  EXECUTE $q$DELETE FROM public.admin_roles
             WHERE role_key IN ('governorate_admin', 'center_admin', 'village_admin', 'general_admin')$q$;
  EXECUTE 'ALTER TABLE public.admin_permission_grants DROP COLUMN IF EXISTS role_key';
  EXECUTE 'DROP FUNCTION IF EXISTS public._level_default_permissions(text)';
END $r876_tail$;
