-- Rollback for 879. Restores the old read and the table-level SELECT.
-- That puts settlement_code back in a captain's reach. DISPOSABLE-DATABASE-ONLY: use it to
-- undo 879 on the database it was applied to, not as a prod remedy.
-- The reminder sweep function is dropped; it had no schedule.
DROP FUNCTION IF EXISTS public._obligation_reminder_sweep();
DROP FUNCTION IF EXISTS public.get_my_obligations();
CREATE OR REPLACE FUNCTION public.get_my_obligations()
 RETURNS SETOF driver_obligations
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_driver_id uuid;
  v_driver_uid uuid := auth.uid();
  ob RECORD;
BEGIN
  IF v_driver_uid IS NULL THEN
    RETURN;
  END IF;
  PERFORM public._settlement_escalation_sweep();
  SELECT id INTO v_driver_id FROM public.drivers WHERE user_id = v_driver_uid;
  IF v_driver_id IS NULL THEN
    RETURN;
  END IF;

  -- Reminder ladder: 4h before due, then once when overdue.
  FOR ob IN
    SELECT * FROM public.driver_obligations
     WHERE driver_id = v_driver_id AND status = 'open'
       AND due_at - interval '4 hours' < now() AND reminded_due_soon_at IS NULL
       AND due_at > now()
  LOOP
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_driver_uid, 'تذكير بتسوية كاش',
            'فاضل أقل من ٤ ساعات على استحقاق توريد ' || ob.amount::text || ' ' || ob.currency || '.',
            'settlement', jsonb_build_object('obligation_id', ob.id), true);
    UPDATE public.driver_obligations SET reminded_due_soon_at = now() WHERE id = ob.id;
  END LOOP;

  FOR ob IN
    SELECT * FROM public.driver_obligations
     WHERE driver_id = v_driver_id AND status = 'open'
       AND due_at < now() AND reminded_overdue_at IS NULL
  LOOP
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push, priority)
    VALUES (v_driver_uid, 'مديونية متأخرة',
            'عدّى ميعاد توريد ' || ob.amount::text || ' ' || ob.currency ||
              '. سددها عشان تفضل قادر تاخد طلبات كاش.',
            'settlement', jsonb_build_object('obligation_id', ob.id), true, 'high');
    UPDATE public.driver_obligations SET reminded_overdue_at = now() WHERE id = ob.id;
  END LOOP;

  RETURN QUERY
    SELECT * FROM public.driver_obligations
     WHERE driver_id = v_driver_id
     ORDER BY created_at DESC;
END;
$function$
;
REVOKE ALL ON FUNCTION public.get_my_obligations() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_obligations() TO authenticated, postgres, service_role;
GRANT SELECT ON TABLE public.driver_obligations TO authenticated, anon;
