-- Rollback for 764: the empty-text guard trigger and function are dropped, so
-- an empty text message is accepted again (the pre-764 behaviour, restored
-- deliberately). Existing rows are untouched in both directions.
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback$
DECLARE
  v_src text;
BEGIN
  IF to_regprocedure('public.chat_messages_guard_empty_text()') IS NULL THEN
    RAISE NOTICE '764 rollback: guard function is missing; nothing to do';
  ELSE
    v_src := (SELECT prosrc FROM pg_proc
               WHERE oid = 'public.chat_messages_guard_empty_text()'::regprocedure);
    IF position('764:' in v_src) = 0 THEN
      RAISE EXCEPTION '764 rollback: the installed body is not the 764 body; review by hand';
    END IF;
    DROP TRIGGER IF EXISTS trg_chat_messages_guard_empty_text ON public.chat_messages;
    DROP FUNCTION public.chat_messages_guard_empty_text();
  END IF;
  IF to_regprocedure('public.chat_messages_guard_empty_text()') IS NOT NULL THEN
    RAISE EXCEPTION '764 rollback: guard function was not dropped';
  END IF;
END
$rollback$;
