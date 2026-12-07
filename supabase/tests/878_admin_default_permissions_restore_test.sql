-- Run after migration 878. Fixtures rolled back.
--   A. Both functions 875 creates exist: _admin_level_uid(uuid) and
--      _default_admin_permissions_for(uuid).
--   B. The three functions 875 patches carry the /* 875 */ marker - either because 878
--      patched them (production-shaped database: 875 and 876 never ran) or because 875
--      patched them and 876 re-emitted them without removing the marker line (chain-built
--      database). Both are "already done" and both must be true after 878.
--   C. 878 did not undo 876. If 876's _level_default_permissions(text) exists then 876 owns
--      the shape of _default_admin_permissions_for and it must still be the wrapper. This is
--      the assertion a byte copy of 875 fails, and the reason 878 guards that function
--      instead of copying it verbatim.
BEGIN;

DO $t$
DECLARE
  v_missing text[] := ARRAY[]::text[];
  v_body text;
  v_state text;
BEGIN
  -- A
  IF to_regprocedure('public._admin_level_uid(uuid)') IS NULL THEN
    v_missing := v_missing || 'public._admin_level_uid(uuid)';
  END IF;
  IF to_regprocedure('public._default_admin_permissions_for(uuid)') IS NULL THEN
    v_missing := v_missing || 'public._default_admin_permissions_for(uuid)';
  END IF;
  IF v_missing <> '{}' THEN
    RAISE EXCEPTION '878 A failed: missing %', v_missing;
  END IF;

  -- B
  IF position('/* 875 */' in pg_get_functiondef(to_regprocedure('public.has_permission(text,uuid,uuid)'))) = 0 THEN
    RAISE EXCEPTION '878 B failed: has_permission carries no /* 875 */ patch';
  END IF;
  IF position('/* 875 */' in pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'))) = 0 THEN
    RAISE EXCEPTION '878 B failed: get_admin_permissions carries no /* 875 */ patch';
  END IF;
  IF position('/* 875 */' in pg_get_functiondef(to_regprocedure('public.get_permission_matrix()'))) = 0 THEN
    RAISE EXCEPTION '878 B failed: get_permission_matrix carries no /* 875 */ patch';
  END IF;

  -- C: when 876 owns the shape, 878 must have left it alone
  IF to_regprocedure('public._level_default_permissions(text)') IS NOT NULL THEN
    v_body := pg_get_functiondef(to_regprocedure('public._default_admin_permissions_for(uuid)'));
    IF position('_level_default_permissions' in v_body) = 0 THEN
      RAISE EXCEPTION '878 C failed: 876 owns _default_admin_permissions_for but 878 left 875''s body in place - the one-source refactor was undone';
    END IF;
    v_state := 'chain-built: 876 wrapper preserved';
  ELSE
    v_state := 'production-shaped: 878 installed 875''s CASE body';
  END IF;

  RAISE NOTICE '878: A, B and C passed (%)', v_state;
END $t$;

ROLLBACK;
