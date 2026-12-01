-- Rollback for 578.
DROP FUNCTION IF EXISTS public.decide_id_verification(uuid, text, text);
DROP FUNCTION IF EXISTS public.get_id_verification_detail(uuid);
DROP FUNCTION IF EXISTS public.list_id_verifications(text);
DROP FUNCTION IF EXISTS public.my_id_verification();
DROP FUNCTION IF EXISTS public.submit_customer_id_verification(text);
-- restore the 481 shape of _identity_doc_locked
CREATE OR REPLACE FUNCTION public._identity_doc_locked(p_name text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT EXISTS (
    SELECT 1 FROM public.work_requests w
     WHERE w.user_id = auth.uid()
       AND w.status IN ('pending', 'approved', 'rejected')
       AND p_name IN (w.id_card_path, w.driving_license_path, w.trade_license_path, w.commercial_register_path));
$f$;
REVOKE ALL ON FUNCTION public._identity_doc_locked(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._identity_doc_locked(text) TO authenticated, service_role;
DROP TABLE IF EXISTS public.customer_id_verifications;
