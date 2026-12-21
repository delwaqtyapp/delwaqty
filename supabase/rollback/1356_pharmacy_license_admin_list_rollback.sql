-- Rollback for 1356 (admin pharmacy-license queue + proof bucket
-- limits).
-- Drops the list function 1356 added and unsets the bucket limits it
-- set. The bucket itself, its policies, the gate, its doors and
-- every license row belong to 1355 and stay untouched.
-- No top-level BEGIN/COMMIT (applier wraps).

DROP FUNCTION IF EXISTS public.admin_list_pharmacy_licenses(text, integer);

UPDATE storage.buckets
   SET file_size_limit = NULL,
       allowed_mime_types = NULL
 WHERE id = 'pharmacy-licenses';
