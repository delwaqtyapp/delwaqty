-- Rollback for 866. Drops nothing, on purpose.
-- The bucket is deliberately LEFT IN PLACE: prod refuses DELETE on
-- storage.buckets (42501, storage.protect_delete), and it may hold real ID photos.
-- Re-applying 866 is idempotent. Flipping it public would expose ID documents, so
-- this file does not touch the private flag either. A no-op by design.
SELECT 1;
