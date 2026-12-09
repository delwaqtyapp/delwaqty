-- A mutant for supabase/tests/864_postgis_view_grants_test.sql, used to prove the mutation runner
-- in ci.yml catches one. It turns RLS off on the table 864's third assertion requires to have it
-- on, so the test must go red at that assertion. Applied to a throwaway CI database only.
ALTER TABLE public._864_grants_audit DISABLE ROW LEVEL SECURITY;
