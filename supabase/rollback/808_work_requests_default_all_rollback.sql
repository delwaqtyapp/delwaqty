-- 808 rollback: restore the 'pending' default on list_work_requests
-- (R4-07). No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  IF to_regprocedure('public.list_work_requests(text)') IS NULL THEN
    RAISE EXCEPTION 'A0: list_work_requests missing';
  END IF;
  IF position('DEFAULT ''all''' in pg_get_functiondef('public.list_work_requests(text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '808 rollback: the all default is not applied - nothing to roll back';
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public.list_work_requests(p_status text DEFAULT 'pending')
 RETURNS TABLE(id uuid, user_id uuid, full_name text, email text, account_type text, service text,
               display_name text, contact_phone text, has_id_card boolean, has_driving_license boolean,
               has_trade_license boolean, has_commercial_register boolean, id_card_path text,
               status text, rejection_reason text, created_at timestamptz)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT r.id, r.user_id, u.full_name, u.email, r.account_type, r.service, r.display_name,
         r.contact_phone, r.id_card_path IS NOT NULL, r.driving_license_path IS NOT NULL,
         r.trade_license_path IS NOT NULL, r.commercial_register_path IS NOT NULL,
         r.id_card_path, r.status, r.rejection_reason, r.created_at
    FROM public.work_requests r
    JOIN public.users u ON u.id = r.user_id
   WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
     AND auth.uid() IS NOT NULL AND public._can_review_applications(r.region_id)
   ORDER BY r.created_at DESC
   LIMIT 200;
$f$;

DO $post$
BEGIN
  IF position('DEFAULT ''pending''' in pg_get_functiondef('public.list_work_requests(text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '808 rollback: the pending default was not restored';
  END IF;
END $post$;
