-- 685: an empty text message is rejected (R4-10).
--
-- R4-10 (low, live 2026-12-04): sending a message with only whitespace
-- returned 201 and stored the row, which then rendered as a blank bubble
-- in the chat. The app itself does not expose a way to send a blank
-- message — support_chat_room_page guards the send button with
-- _messageController.text.trim().isNotEmpty — but the server accepted
-- whatever the sender claimed, including nothing validated the text.
--
-- Fix: a BEFORE INSERT OR UPDATE trigger raises EMPTY_MESSAGE when a text
-- message has no non-blank content. Media messages are out of scope on
-- purpose: their content is the attachment, and the caption may legitimately
-- be empty. A trigger, not a CHECK constraint, because prod already holds at
-- least one empty text row (the R4 test message itself, in a closed test
-- room): a CHECK would fail the apply on existing data, while the trigger
-- governs new writes only, like the 620 sender-role clamp. The scan below
-- reports the existing rows; it never rewrites them.
--
-- Server-origin paths (auth.uid() NULL: cron / service role) bypass the guard,
-- as in 620: those are the paths that author system notices.
-- Re-runnable. No top-level BEGIN/COMMIT.
DO $scan685$
DECLARE
  v_bad bigint;
BEGIN
  SELECT count(*) INTO v_bad
    FROM public.chat_messages
   WHERE COALESCE(message_type, 'text') = 'text' AND btrim(COALESCE(message, '')) = '';
  RAISE NOTICE '685: % existing text messages are empty (left untouched)', v_bad;
END
$scan685$;

CREATE OR REPLACE FUNCTION public.chat_messages_guard_empty_text()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 685: a text message with no non-blank content is rejected. Server /
  -- definer paths (no JWT user) bypass, like the 620 clamp.
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;
  IF COALESCE(NEW.message_type, 'text') = 'text' AND btrim(COALESCE(NEW.message, '')) = '' THEN
    RAISE EXCEPTION 'EMPTY_MESSAGE';
  END IF;
  RETURN NEW;
END;
$function$;


REVOKE ALL ON FUNCTION public.chat_messages_guard_empty_text() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_chat_messages_guard_empty_text ON public.chat_messages;
CREATE TRIGGER trg_chat_messages_guard_empty_text
  BEFORE INSERT OR UPDATE ON public.chat_messages
  FOR EACH ROW EXECUTE FUNCTION public.chat_messages_guard_empty_text();

DO $post685$
BEGIN
  ASSERT position('685:' in (
    SELECT prosrc FROM pg_proc WHERE oid = 'public.chat_messages_guard_empty_text()'::regprocedure
  )) > 0, '685: chat_messages_guard_empty_text is not the 685 body';
  ASSERT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'trg_chat_messages_guard_empty_text'
    AND tgrelid = 'public.chat_messages'::regclass
    AND NOT tgisinternal
  ), '685: trg_chat_messages_guard_empty_text was not created';
END
$post685$;
