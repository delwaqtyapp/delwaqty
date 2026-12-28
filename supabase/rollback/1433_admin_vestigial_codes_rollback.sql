-- Rollback for 1433: the ADMIN_* family goes back to being handed out and
-- grantable. This is a restore, not a fix - the reason 1433 exists is in its
-- header, and re-applying it is the way back.
--
-- 1433 did three things and this undoes all three, in reverse order:
--   1. added admin_caller_authority() - dropped here;
--   2. removed the five ADMIN_* codes from _default_admin_permissions() -
--      the 651 body is restored verbatim below;
--   3. patched grant_admin_permission to refuse the ADMIN_ prefix - the patch
--      is removed from the INSTALLED body, the same way it was added, so the
--      744, 1353 and 876 patches around it survive. Re-emitting a base text
--      here would undo them, which is the mistake 1433's own header records.
--
-- Note for whoever runs this: the authority fields the web nav reads come from
-- admin_caller_authority(), which this drops. Revert the client half in the
-- same change or not at all, or the nav reads a function that is gone.

-- 3. the prefix refusal comes out of the installed body
DO $unpatch$
DECLARE
  v_def text;
  v_insert constant text := $A$  -- 1433: recognised, never granted. The ADMIN_ prefix names a kind of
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
    RETURN; -- nothing to unpatch on this database
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 1433 ADMIN_PREFIX */' in v_def) = 0 THEN
    RETURN; -- already absent
  END IF;
  IF (length(v_def) - length(replace(v_def, v_insert, ''))) / length(v_insert) <> 1 THEN
    RAISE EXCEPTION '1433 rollback aborted: the 1433 block was not found exactly once in grant_admin_permission - reconcile by hand';
  END IF;
  EXECUTE replace(v_def, v_insert, '');
  IF position('/* 1433 ADMIN_PREFIX */' in pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'))) > 0 THEN
    RAISE EXCEPTION '1433 rollback postcheck failed: the prefix refusal is still installed';
  END IF;
END $unpatch$;

-- 2. the default set goes back to 651's list
DO $restore$
BEGIN
  EXECUTE $sql$
CREATE OR REPLACE FUNCTION public._default_admin_permissions()
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT ARRAY[
    'ADMIN_ASSIGN', 'ADMIN_ROLE_ASSIGN',
    'ADMIN_REGION_ASSIGN', 'ADMIN_SUPERVISOR_ASSIGN', 'ADMIN_SUSPEND',
    'MEMBER_VIEW', 'MEMBER_VIEW_LOCATION', 'MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_MODERATE',
    'MEMBER_WARN', 'MEMBER_RESTRICT', 'MEMBER_SUSPEND',
    'EMERGENCY_VIEW', 'OFFER_CREATE', 'OFFER_REVIEW',
    'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW',
    'ANALYTICS_VIEW', 'AUDIT_LOG_VIEW'
  ]::text[];
$function$;
$sql$;
END $restore$;

-- 1. the authority function goes away
DROP FUNCTION IF EXISTS public.admin_caller_authority();

-- ------------------------------------------------------------------- record
-- The registry row for 1433 stays after this rollback, so this table is the
-- only place that says the revocation is gone.
--
-- Two things about this block are load-bearing rather than boilerplate:
--   * the to_regclass guard, because a database older than 1038 has no table
--     and this rollback must still undo the permission changes there instead
--     of refusing over a missing table;
--   * the ON CONFLICT, because a bare INSERT is the one statement in this file
--     that cannot survive a second run - the second run hits the primary key
--     and the rollback is refused by its own record.
--
-- The guard carries a second condition: the record is written only when the
-- restore actually landed, tested against the restored body itself. If
-- something above raised and continued, the record stays absent, which is the
-- true statement - the revocation is still installed.
DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL
     AND public._default_admin_permissions() @> ARRAY['ADMIN_ASSIGN']::text[]
  THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1433', 'rolled back 1433: the ADMIN_* family is back in _default_admin_permissions, grant_admin_permission no longer refuses the prefix, and admin_caller_authority() is dropped. The 744, 1353 and 876 patches to grant_admin_permission survive because the refusal was removed from the installed body rather than replaced by a base text')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
