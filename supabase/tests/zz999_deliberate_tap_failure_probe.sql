-- Throwaway probe. Emits a TAP failure while psql still exits 0, which is the
-- case the "not ok" grep exists for. Delete with the branch.
SELECT '1..1' AS tap;
SELECT 'not ok 1 - deliberate probe failure' AS tap;
