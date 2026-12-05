-- 765: a voice message without a duration is rejected (R4-11).
--
-- R4-11 (low, live 2026-12-04): sending a voice message with no duration_ms
-- in meta_data returned 201 and stored the row with no duration key at all,
-- so the bubble shows no length. The app itself always stamps the duration
-- (support_chat_room_page _stopRecordingSend measures from _recordStartedAt,
-- which is set whenever a recording starts), but the server trusted whatever
-- the sender claimed — including nothing.
--
-- Fix: a BEFORE INSERT OR UPDATE trigger raises AUDIO_DURATION_REQUIRED when
-- a row that will render as a voice bubble carries no positive
-- whole-millisecond duration_ms in meta_data. A row renders as voice when
-- its message_type is 'audio' OR its audio_url is set (the client renders
-- a voice bubble on either condition), so the guard fires on both — a NULL
-- type (which fromJson defaults to 'text') with an audio_url, and a 'text'
-- type with an audio_url, are voice rows too, not plain text. The duration is still sender-measured (the server cannot know
-- the true length of an uploaded file); the trigger only guarantees the field
-- exists and is sane, so no duration-less bubble can be stored again. A
-- server-side max length is deliberately NOT added here: R4-02 (no voice
-- max) is the quick-fixes team's voice item, not this one.
--
-- A trigger, not a CHECK, because prod already holds at least one
-- duration-less audio row (the R4 test message itself): a CHECK would fail
-- the apply on existing data, while the trigger governs new writes only,
-- like the 620 sender-role clamp. The scan below reports the existing rows;
-- it never rewrites them. Old rows keep rendering with no duration label
-- (chat_media_bubbles ChatAudioMessage), which is the pre-existing display
-- for legacy voice notes.
--
-- Server-origin paths (auth.uid() NULL: cron / service role) bypass the guard,
-- as in 620.
-- Re-runnable. No top-level BEGIN/COMMIT.

DO $scan765$
DECLARE
  v_bad bigint;
BEGIN
  SELECT count(*) INTO v_bad
    FROM public.chat_messages
   WHERE (COALESCE(message_type, 'text') = 'audio' OR audio_url IS NOT NULL)
     AND (meta_data IS NULL
          OR NOT (meta_data ? 'duration_ms')
          OR (meta_data ->> 'duration_ms') IS NULL
          OR (meta_data ->> 'duration_ms') !~ '^[0-9]+$'
          OR (CASE WHEN (meta_data ->> 'duration_ms') ~ '^[0-9]+$'
                   THEN (meta_data ->> 'duration_ms')::bigint
                   ELSE 0 END) <= 0);
  RAISE NOTICE '765: % existing voice-rendering messages carry no positive duration (left untouched)', v_bad;
END
$scan765$;

CREATE OR REPLACE FUNCTION public.chat_messages_guard_audio_duration()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 765: a row that renders as voice (type 'audio', or any audio_url set)
  -- must carry a positive whole-millisecond duration.
  -- Server / definer paths (no JWT user) bypass, like the 620 clamp.
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;
  IF (COALESCE(NEW.message_type, 'text') = 'audio' OR NEW.audio_url IS NOT NULL)
   AND (NEW.meta_data IS NULL
        OR NOT (NEW.meta_data ? 'duration_ms')
        OR (NEW.meta_data ->> 'duration_ms') IS NULL
        OR (NEW.meta_data ->> 'duration_ms') !~ '^[0-9]+$'
        OR (CASE WHEN (NEW.meta_data ->> 'duration_ms') ~ '^[0-9]+$'
                 THEN (NEW.meta_data ->> 'duration_ms')::bigint
                 ELSE 0 END) <= 0) THEN
    RAISE EXCEPTION 'AUDIO_DURATION_REQUIRED';
  END IF;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.chat_messages_guard_audio_duration() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_chat_messages_guard_audio_duration ON public.chat_messages;
CREATE TRIGGER trg_chat_messages_guard_audio_duration
  BEFORE INSERT OR UPDATE ON public.chat_messages
  FOR EACH ROW EXECUTE FUNCTION public.chat_messages_guard_audio_duration();

DO $post765$
BEGIN
  ASSERT position('765:' in (
    SELECT prosrc FROM pg_proc WHERE oid = 'public.chat_messages_guard_audio_duration()'::regprocedure
  )) > 0, '765: chat_messages_guard_audio_duration is not the 765 body';
  ASSERT EXISTS (
    SELECT 1 FROM pg_trigger
     WHERE tgname = 'trg_chat_messages_guard_audio_duration'
       AND tgrelid = 'public.chat_messages'::regclass
       AND NOT tgisinternal
  ), '765: trg_chat_messages_guard_audio_duration was not created';
END
$post765$;
