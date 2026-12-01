-- 591: close two money write surfaces nothing in the app uses.
--  1. complete_delivery(uuid) is the legacy order-level completion (pays like settlement but outside the
--     driver/code flow). The app calls the ride overload complete_delivery(uuid,uuid,text,numeric,text) and
--     complete_delivery_no_code only. Authenticated loses EXECUTE; service_role keeps it.
--  2. driver_earnings: authenticated could hold INSERT/UPDATE/DELETE grants (RLS only has a read policy, so
--     they were already denied; the grants go too). Rows are written only by definer functions.
-- No top-level BEGIN/COMMIT (applier wraps).
DO $a0$
BEGIN
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.complete_delivery(uuid)'::regprocedure) <> 'd8d44ba0ef4e357cedfdf647a7ed8bea' THEN
    RAISE EXCEPTION '591 A0: complete_delivery(uuid) changed since review';
  END IF;
END $a0$;

REVOKE ALL ON FUNCTION public.complete_delivery(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.complete_delivery(uuid) TO service_role;

REVOKE INSERT, UPDATE, DELETE, TRUNCATE, TRIGGER ON public.driver_earnings FROM anon, authenticated;
