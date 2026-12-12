-- Rollback for 1356 (admin pharmacy-license queue).
-- Drops only what 1356 added: the list function. The gate, its
-- doors and every license row belong to 1355 and stay untouched.
-- No top-level BEGIN/COMMIT (applier wraps).

DROP FUNCTION IF EXISTS public.admin_list_pharmacy_licenses(text, integer);
