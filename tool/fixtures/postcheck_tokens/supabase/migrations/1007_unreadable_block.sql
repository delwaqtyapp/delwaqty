-- A postcheck block that asserts without a token comparison: the check can read
-- the block but not the assertion, so it must report out of reach, never silence.
DO $postcheck$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'f_demo') THEN
    RAISE EXCEPTION 'postcheck: f_demo missing';
  END IF;
END $postcheck$;
