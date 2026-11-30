DROP TRIGGER IF EXISTS zz_stamp_verified_dropoff_code ON public.rides;
DROP FUNCTION IF EXISTS public._stamp_verified_dropoff_code();
-- Keep the private bucket and objects: evidence must never be deleted by rollback.
DROP POLICY IF EXISTS delivery_proofs_select ON storage.objects;
DROP POLICY IF EXISTS delivery_proofs_insert_driver ON storage.objects;
DROP FUNCTION IF EXISTS public._delivery_proof_read_allowed(text);
DROP FUNCTION IF EXISTS public.admin_get_delivery_proof(uuid);
DROP FUNCTION IF EXISTS public.complete_delivery_no_code(uuid,uuid,text,text,numeric);
DROP TRIGGER IF EXISTS trg_stamp_proof_method_code ON public.rides;
DROP FUNCTION IF EXISTS public._stamp_proof_method_code();
ALTER TABLE public.rides DROP CONSTRAINT IF EXISTS rides_proof_method_check;
ALTER TABLE public.rides DROP CONSTRAINT IF EXISTS rides_no_code_reason_check;
-- Preserve the columns and recorded provenance even when the feature is rolled back.
