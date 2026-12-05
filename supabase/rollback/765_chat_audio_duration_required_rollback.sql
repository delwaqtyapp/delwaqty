-- Rollback for 765: the audio-duration guard trigger and function are dropped,
-- so a voice message without a duration is accepted again (the pre-765
-- behaviour, restored deliberately). Existing rows are untouched in both
-- directions. Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback$
DECLARE
  v_src text;
BEGIN
  IF to_regprocedure('public.chat_messages_guard_audio_duration()') IS NULL THEN
    RAISE NOTICE '765 rollback: guard function is missing; nothing to do';
  ELSE
    v_src := (SELECT prosrc FROM pg_proc
               WHERE oid = 'public.chat_messages_guard_audio_duration()'::regprocedure);
    IF position('765:' in v_src) = 0 THEN
      RAISE EXCEPTION '765 rollback: the installed body is not the 765 body; review by hand';
    END IF;
    DROP TRIGGER IF EXISTS trg_chat_messages_guard_audio_duration ON public.chat_messages;
    DROP FUNCTION public.chat_messages_guard_audio_duration();
  END IF;
  IF to_regprocedure('public.chat_messages_guard_audio_duration()') IS NOT NULL THEN
    RAISE EXCEPTION '765 rollback: guard function was not dropped';
  END IF;
END
$rollback$;
