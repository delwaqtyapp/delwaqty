-- 854 rollback: remove the two read RPCs and the state helper.
--
-- On staging these names existed as stubs before 854, so rolling back leaves
-- staging without them until the stub migration is re-applied; the stubs' bodies
-- are not in this repo (they were placeholders, never a contract). In production
-- they never existed before 854, so the rollback simply returns production to
-- having no such function.
--
-- Dropping is safe for callers: PR #708 already treats a missing function as a
-- failure (a non-list reply raises INVALID_RESPONSE) rather than as "nothing
-- owed", so a rollback shows the retry line and never a clean empty list.
DROP FUNCTION IF EXISTS public.captain_open_obligations();
DROP FUNCTION IF EXISTS public.merchant_list_open_obligations(uuid);
DROP FUNCTION IF EXISTS public._open_obligation_state(text,text,timestamptz,text,timestamptz,timestamptz);
