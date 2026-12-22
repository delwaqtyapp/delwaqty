-- 1314_revoke_driver_application_documents_ready.sql
--
-- WHY THIS FILE EXISTS, ON ITS OWN, WITH NOTHING ELSE IN IT.
--   public.driver_application_documents_ready(uuid) is SECURITY DEFINER, takes any driver id, and
--   answers whether that captain has documents on file today. It has no ownership check and no admin
--   check of any kind: the caller supplies an id and gets a boolean about somebody else's paperwork.
--   000_baseline.sql:24153 granted EXECUTE on it to authenticated, so any logged-in account on the
--   platform can probe any captain by id. That is a live disclosure, not a hardening preference, and
--   it is the one thing in this area that should not wait behind a design decision.
--
-- WHAT IT DOES.
--   One statement: revoke EXECUTE from PUBLIC, anon and authenticated. Nothing else is touched - not
--   the function body, not the document rule, not approval, not the vehicle-paper switch, not any
--   grant to postgres or service_role, which keep it because the RPCs and the background jobs run as
--   those. Every caller in the tree reaches it from inside a SECURITY DEFINER function (signup,
--   approval, the document-gap report), so no caller loses anything: they run as the owner and the
--   revoke is against the client roles only.
--
-- WHO CALLS IT, MEASURED, BECAUSE THE ANSWER IS WHAT JUSTIFIES THE REVOKE.
--   `git grep -c driver_application_documents_ready` over origin/master (30817523f, read 2026-12-10
--   13:04 EET) returns 14 files. NONE is under lib/, at any depth: zero. Twelve are SQL, one is a
--   security-advisor JSON export, and the only app-side mention in the repository is
--   test/contract/database_contract_test.dart:271, which asserts the function's NAME appears in the
--   schema listing and says nothing about a grant - so revoking EXECUTE does not break it. No
--   application code calls this predicate as authenticated, and no re-grant to authenticated has a
--   caller to justify it. A comment elsewhere claiming "the app calls this predicate directly as
--   authenticated" is false on this tree; check any such claim against this count before believing it.
--   Limit: a dynamically composed RPC name would not appear in a literal search, and nothing in the
--   tree suggests one.
--
-- AND THE SAME REVOKE ALREADY EXISTS IN THE REPO, AS DEAD CODE.
--   supabase/migrations_archive/139_driver_verification_document_custody.sql:240 carries
--   REVOKE ALL ON FUNCTION public.driver_application_documents_ready(uuid) FROM PUBLIC,anon,authenticated
--   - this file's statement, word for word. It sits in migrations_archive/, which is not the chain,
--   and the baseline shows no trace of it: 000_baseline.sql:24153 still grants to authenticated, and
--   the only later revoke, at 25090, names PUBLIC and not authenticated. A fix that exists as an
--   archived migration is not a fix, and the archive is not a state.
--
-- WHAT IT DOES NOT DO, AND SAYING SO IS PART OF THE FILE.
--   It does not make a captain with only his national ID approvable. Approval still runs 791's body,
--   which demands a licence, a vehicle registration and an admin-confirmed expiry for both, whatever
--   any switch says. It does not add the vehicle-paper switch. It does not touch
--   driver_missing_documents_790 or driver_application_documents_ready's body. Anyone reading this
--   file looking for the identity-only rule is in the wrong file, and this paragraph is here so that
--   is obvious before they start.
--
-- NO ROLLBACK FILE, DELIBERATELY.
--   The inverse of this statement is "grant EXECUTE back to authenticated", which reopens the
--   disclosure. A rollback whose only effect is to reopen a door the migration closed is worse than no
--   rollback, so the inverse is written here, once, and not shipped as a file:
--       GRANT EXECUTE ON FUNCTION public.driver_application_documents_ready(uuid) TO authenticated;
--   If that is ever wanted, it is a decision, not a rollback.

REVOKE ALL ON FUNCTION public.driver_application_documents_ready(uuid) FROM PUBLIC, anon, authenticated;

-- POSTCHECK: the three client roles must not be able to execute it, and the server-side roles must.
DO $postcheck$
DECLARE
  v_role text;
BEGIN
  IF to_regprocedure('public.driver_application_documents_ready(uuid)') IS NULL THEN
    RAISE EXCEPTION '1314 revoke: the function is not installed, so this file is being applied to a database it was not written against';
  END IF;
  FOREACH v_role IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    IF has_function_privilege(v_role, 'public.driver_application_documents_ready(uuid)'::regprocedure, 'EXECUTE') THEN
      RAISE EXCEPTION '1314 revoke: % can still execute driver_application_documents_ready, so the disclosure is still open', v_role;
    END IF;
  END LOOP;
  IF NOT has_function_privilege('service_role', 'public.driver_application_documents_ready(uuid)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '1314 revoke: service_role lost EXECUTE, which this file does not intend and no server-side caller can work without';
  END IF;
  RAISE NOTICE '1314 revoke: anon and authenticated can no longer execute driver_application_documents_ready; service_role and postgres still can';
END
$postcheck$;
