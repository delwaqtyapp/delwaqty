-- Rollback for 1037: drops the close override record and its writer.
--
-- DROPPING THE COLUMN LOSES ANY RECORDED OVERRIDE. Each one is the record of a
-- cashier closing a shift with operations the server never received, and nothing
-- else holds a copy. Read them out before running this if the shift matters:
--   SELECT id, closed_at, close_override FROM public.pos_shifts
--    WHERE close_override IS NOT NULL;
DO $r$
BEGIN
  IF to_regprocedure('public.cashier_record_close_override(uuid,uuid,jsonb,uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1037 rollback: 1037 not applied';
  END IF;
END $r$;

DROP FUNCTION IF EXISTS public.cashier_record_close_override(uuid, uuid, jsonb, uuid, text);
ALTER TABLE public.pos_shifts DROP COLUMN IF EXISTS close_override;
