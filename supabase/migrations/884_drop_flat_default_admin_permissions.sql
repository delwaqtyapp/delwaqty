-- 884: drop _default_admin_permissions(), the flat 22-code list 651 wrote.
--
-- WHY. 651 put one list of 22 codes in a function and has_permission answered
-- yes for every active admin in scope, so a village admin held ADMIN_ASSIGN and
-- MEMBER_SUSPEND without anyone granting them. 875 replaced that with a ladder
-- by level and moved all three call sites onto _default_admin_permissions_for();
-- 876 made _level_default_permissions the one place a level's codes live, with
-- the per-admin function a wrapper over it.
--
-- Nothing calls this function any more. It is worse than dead code, because it
-- looks authoritative: the next person who wants "the default permissions"
-- finds a function with that exact name that still returns the old flat 22, and
-- wiring it back in would re-open the hole 875 closed without any test noticing
-- until someone could suspend a member again.
--
-- Nothing calls this; it is removed so nobody reaches for it.
--
-- WHO CAN REACH IT, BEFORE AND AFTER. Nobody, either way. It was executable by
-- authenticated and service_role (651) and it answered a constant array; no RPC
-- and no policy reads it after 875. This migration removes a function, not a
-- right: no caller gains or loses any permission.
--
-- Rollback: supabase/rollback/884_drop_flat_default_admin_permissions_rollback.sql
--
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

-- Everything that can refuse runs inside the one block that drops: the ladder
-- prerequisite, the scan for remaining callers, the drop and the re-read. A
-- raise in one statement does not stop the next one when a runner continues
-- after statement errors outside a transaction, so a prerequisite in a block of
-- its own could reject the run and still let the drop happen. On a database
-- where 876 was already rolled back that leaves neither the flat list nor the
-- ladder, and 884's own rollback then refuses to restore what it removed.
DO $a1$
DECLARE
  v_left text;
BEGIN
  IF to_regprocedure('public._level_default_permissions(text)') IS NULL
     OR to_regprocedure('public._default_admin_permissions_for(uuid)') IS NULL THEN
    RAISE EXCEPTION '884 aborted: the ladder is missing, so the flat list is still the only source';
  END IF;
  SELECT string_agg(p.oid::regprocedure::text, ', ' ORDER BY p.oid::regprocedure::text)
    INTO v_left
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.prokind = 'f'
     AND p.proname <> '_default_admin_permissions'
     AND pg_get_functiondef(p.oid) ~ '_default_admin_permissions[[:space:]]*\([[:space:]]*\)';
  IF v_left IS NOT NULL THEN
    RAISE EXCEPTION '884 refused: these functions still call the flat default list, so nothing was dropped: %', v_left;
  END IF;
  EXECUTE 'DROP FUNCTION IF EXISTS public._default_admin_permissions()';
  IF to_regprocedure('public._default_admin_permissions()') IS NOT NULL THEN
    RAISE EXCEPTION '884 postcheck: the flat default list is still present';
  END IF;
END $a1$;
