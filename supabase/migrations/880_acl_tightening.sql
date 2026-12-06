-- 880_acl_tightening.sql
--
-- Four functions were executable by roles that never call them. Nothing here
-- changes behaviour: every function keeps the grants its real callers need.
--
-- Caller evidence, gathered from prod pg_proc, pg_policies and the client code
-- before narrowing anything:
--
--   _storage_doc_admin_scope(uuid, text)   PUBLIC execute. Callers: two
--     SECURITY DEFINER functions, list_id_verifications(text) and
--     get_id_verification_detail(uuid), which run it as the owner; and the
--     storage RLS policies that execute it as authenticated, all of them in
--     405, 411 and 412 - seventeen references across the three files (nine,
--     seven and one), including driver_documents_select_owner,
--     driver_documents_insert_owner, driver_documents_update_owner,
--     driver_documents_delete_owner and identity_documents_admin_scoped_read.
--     The policies are why authenticated MUST keep EXECUTE and why it does, and
--     the migration now asserts that grant rather than assuming it. No role
--     reaches this function through PUBLIC: every caller either runs as the
--     owner or is authenticated, so PUBLIC is revoked and nothing else moves.
--
--   is_admin(uuid)                         authenticated execute. No RLS policy
--     references it, no database function calls the one-argument form, and no
--     Dart or edge-function call site uses it. The no-argument is_admin() is a
--     different function and is untouched. Narrowed to service_role.
--
--   is_supervisor_of(uuid, uuid)           authenticated execute. Every caller
--     is SECURITY DEFINER (_admin_exec_*, _legacy_*, has_permission,
--     grant_admin_permission, revoke_admin_permission, admin_has_row_permission,
--     admin_remove_region_assignment, decide_approval_request,
--     explain_admin_access, get_admin_audit_history, get_admin_permissions,
--     submit_approval_request), no policy uses it and no client call site
--     exists. Narrowed to service_role.
--
--   _is_global_admin_uid(uuid)             authenticated execute. Zero policies,
--     zero client call sites, and one database caller: _point_region_id in 356,
--     which is SECURITY DEFINER and therefore runs as the owner, so it does not
--     need authenticated's grant and the revoke is still safe. It is a one-line
--     alias of _is_country_admin_uid. Narrowed to service_role.
--
--     History, because it is the one thing that could bite: 355:28 granted
--     authenticated on this function and 355:51-70 wrote five policies - offers,
--     catalog_categories, coupons, promo_codes, delivery_pricing - that called
--     _is_global_admin_uid(auth.uid()). 356 replaced all five with
--     _is_country_admin_uid, which is why the live policy count is zero. A
--     database older than 356 would break those five policies when this file
--     revokes authenticated, so it must not be applied out of order there.
--
-- NOT narrowed, deliberately: _is_country_admin_uid(uuid) keeps its grant to
-- authenticated. Forty-eight RLS policies call it in their USING and WITH CHECK
-- expressions, and the admin app calls it over RPC directly
-- (lib/features/admin/financial/presentation/pages/admin_delivery_pricing_page.dart:35).
-- Revoking authenticated there would break those policies and that page. It is
-- a predicate over a uid the caller already supplies, it reads no data, and the
-- exposure is the ability to ask whether a given uuid is an admin. The
-- assertion at the end of this file pins the grant so a later sweep does not
-- "fix" it.

SET lock_timeout = '5s';

-- PUBLIC is named on all four even where it holds nothing today: a function
-- created without a REVOKE carries the PUBLIC default, and a drop and recreate
-- resets its ACL to that default. Naming it makes the end state explicit
-- instead of inherited.

-- Pre-state capture, so the rollback restores what was here rather than what we
-- assume was here. A rollback that assumes is correct only on the databases that
-- match our expectation, and the one that needs it is the one that does not.
-- grantee is the ACL item's role oid as text; '0' is PUBLIC.
CREATE TABLE IF NOT EXISTS public._acl_tightening_880_prestate (
  function_name  text        NOT NULL,
  grantee        text        NOT NULL,
  privilege_type text        NOT NULL,
  captured_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (function_name, grantee, privilege_type)
);
REVOKE ALL ON TABLE public._acl_tightening_880_prestate FROM PUBLIC, anon, authenticated;

INSERT INTO public._acl_tightening_880_prestate(function_name, grantee, privilege_type)
SELECT p.oid::regprocedure::text, a.grantee::text, a.privilege_type
  FROM pg_proc p
  CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
 WHERE p.oid IN (
         'public._storage_doc_admin_scope(uuid,text)'::regprocedure,
         'public.is_admin(uuid)'::regprocedure,
         'public.is_supervisor_of(uuid,uuid)'::regprocedure,
         'public._is_global_admin_uid(uuid)'::regprocedure)
   AND a.privilege_type = 'EXECUTE'
ON CONFLICT DO NOTHING;

REVOKE ALL ON FUNCTION public._storage_doc_admin_scope(uuid, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_admin(uuid) FROM PUBLIC, authenticated;
REVOKE ALL ON FUNCTION public.is_supervisor_of(uuid, uuid) FROM PUBLIC, authenticated;
REVOKE ALL ON FUNCTION public._is_global_admin_uid(uuid) FROM PUBLIC, authenticated;

-- Assert the result, and pin the grant that must stay. If any of these is
-- wrong the migration fails rather than leaving a silent half-state.
DO $$
BEGIN
  IF has_function_privilege('anon', 'public._storage_doc_admin_scope(uuid, text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ASSERT FAILED: anon can still execute _storage_doc_admin_scope';
  END IF;
  -- The other half of that grant, and the half that was missing: on a database
  -- where 405's grant to authenticated is absent, the revoke above passes, the
  -- thirteen policies that call this function break, and nothing fails loudly.
  -- That is the silent half-state this file exists to prevent, so assert the
  -- grant that must survive as well as the one that must go.
  IF NOT has_function_privilege('authenticated', 'public._storage_doc_admin_scope(uuid, text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ASSERT FAILED: authenticated LOST _storage_doc_admin_scope, which the storage policies in 405, 411 and 412 call';
  END IF;
  IF has_function_privilege('authenticated', 'public.is_admin(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ASSERT FAILED: authenticated can still execute is_admin(uuid)';
  END IF;
  IF has_function_privilege('authenticated', 'public.is_supervisor_of(uuid, uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ASSERT FAILED: authenticated can still execute is_supervisor_of';
  END IF;
  IF has_function_privilege('authenticated', 'public._is_global_admin_uid(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ASSERT FAILED: authenticated can still execute _is_global_admin_uid';
  END IF;
  -- anon is the PUBLIC proxy: it holds no explicit grant on these three, so if
  -- anon can execute one of them, PUBLIC can.
  IF has_function_privilege('anon', 'public.is_admin(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ASSERT FAILED: PUBLIC can execute is_admin(uuid)';
  END IF;
  IF has_function_privilege('anon', 'public.is_supervisor_of(uuid, uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ASSERT FAILED: PUBLIC can execute is_supervisor_of';
  END IF;
  IF has_function_privilege('anon', 'public._is_global_admin_uid(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ASSERT FAILED: PUBLIC can execute _is_global_admin_uid';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public._is_country_admin_uid(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ASSERT FAILED: authenticated LOST _is_country_admin_uid, which 48 policies need';
  END IF;
  IF NOT has_function_privilege('service_role', 'public.is_admin(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ASSERT FAILED: service_role lost is_admin(uuid)';
  END IF;
END $$;
