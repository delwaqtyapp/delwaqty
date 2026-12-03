-- Rollback for 620: drops the sender-role guard trigger and its function.
-- Guarded: the function is dropped only while it is still the 620 body.
-- No BEGIN/COMMIT: the applier owns the transaction.
DO $rb$
BEGIN
  IF to_regprocedure('public.chat_messages_guard_sender_role()') IS NOT NULL
     AND position('620:' in (SELECT prosrc FROM pg_proc
                              WHERE oid = 'public.chat_messages_guard_sender_role()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '620 rollback: chat_messages_guard_sender_role is not the 620 body; review by hand';
  END IF;
  DROP TRIGGER IF EXISTS trg_chat_messages_guard_sender_role ON public.chat_messages;
  DROP FUNCTION IF EXISTS public.chat_messages_guard_sender_role();
END
$rb$;
