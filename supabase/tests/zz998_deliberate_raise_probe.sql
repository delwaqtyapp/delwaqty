-- Throwaway probe. Proves a failing non-quarantined file is named in the log
-- rather than only turning the run red. Delete with the branch.
DO $$ BEGIN RAISE EXCEPTION 'deliberate probe failure'; END $$;
