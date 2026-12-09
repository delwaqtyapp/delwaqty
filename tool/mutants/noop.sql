-- A mutant that mutates nothing, used to prove the mutation runner refuses to call this a pass.
-- supabase/tests/864_postgis_view_grants_test.sql still passes under it, so the run must go RED.
SELECT 1;
