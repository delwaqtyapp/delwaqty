-- Run after 1276. Synthetic, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1276: the assert that a default ACL cannot give anon table writes. Proves:
--   A. with a default ACL that grants anon INSERT on tables, the assert raises, and the message
--      names anon, current_user and the supabase_admin membership - the three things that tell a
--      reader which role applied the migration and whether it could have revoked anything;
--   B. with the same grant given to PUBLIC instead, it raises too: PUBLIC includes anon, so a
--      PUBLIC grant is the same hole wearing a different name;
--   C. with the grant removed, it passes and says what it examined, so "clean" carries a
--      denominator rather than being an absence;
--   D. the function is executable by nobody in the client roles: an assert that a client can call
--      is an oracle for the server's ACL state.
--
-- ALTER DEFAULT PRIVILEGES is transactional, so the permissive grants below exist only inside this
-- transaction and the ROLLBACK at the end leaves the database as it was.

BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  v_caught boolean;
  v_msg text;
BEGIN
  -- baseline: whatever this target has, the call itself must not raise here, because the
  -- migration already ran its own assert on the way in. If this line fires, the target's default
  -- ACL changed between the migration and the test, which is itself worth failing on.
  PERFORM public.assert_no_anon_default_acl_writes();

  -- A. anon keeps a table write bit in a default ACL
  ALTER DEFAULT PRIVILEGES FOR ROLE current_user IN SCHEMA public GRANT INSERT ON TABLES TO anon;
  v_caught := false;
  BEGIN
    PERFORM public.assert_no_anon_default_acl_writes();
  EXCEPTION WHEN raise_exception THEN
    v_caught := true;
    v_msg := SQLERRM;
  END;
  ASSERT v_caught, '1276: the assert did not fire on a default ACL granting anon INSERT on tables';
  ASSERT position('anon' in v_msg) > 0, format('1276: the refusal does not name anon: %s', v_msg);
  ASSERT position('current_user=' in v_msg) > 0, format('1276: the refusal does not name current_user: %s', v_msg);
  ASSERT position('supabase_admin_member=' in v_msg) > 0, format('1276: the refusal does not say whether the migration role is a member of supabase_admin: %s', v_msg);
  ALTER DEFAULT PRIVILEGES FOR ROLE current_user IN SCHEMA public REVOKE INSERT ON TABLES FROM anon;

  -- C. the same grant gone: the assert passes again, so A was about the grant and not about a
  -- target that refuses for some other reason
  PERFORM public.assert_no_anon_default_acl_writes();

  -- B. the same hole through PUBLIC
  ALTER DEFAULT PRIVILEGES FOR ROLE current_user IN SCHEMA public GRANT UPDATE ON TABLES TO PUBLIC;
  v_caught := false;
  BEGIN
    PERFORM public.assert_no_anon_default_acl_writes();
  EXCEPTION WHEN raise_exception THEN
    v_caught := true;
    v_msg := SQLERRM;
  END;
  ASSERT v_caught, '1276: the assert did not fire on a default ACL granting PUBLIC UPDATE on tables';
  ASSERT position('PUBLIC' in v_msg) > 0, format('1276: the refusal does not name PUBLIC: %s', v_msg);
  ALTER DEFAULT PRIVILEGES FOR ROLE current_user IN SCHEMA public REVOKE UPDATE ON TABLES FROM PUBLIC;

  PERFORM public.assert_no_anon_default_acl_writes();

  -- D. not callable by the client roles
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    ASSERT NOT has_function_privilege('anon', 'public.assert_no_anon_default_acl_writes()', 'EXECUTE'),
      '1276: anon can execute the assert';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    ASSERT NOT has_function_privilege('authenticated', 'public.assert_no_anon_default_acl_writes()', 'EXECUTE'),
      '1276: authenticated can execute the assert';
  END IF;
END $$;
ROLLBACK;
