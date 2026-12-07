-- Rollback of 1012_checkout_expected_total.
--
-- Reverse of the forward file: rebuild the 11-argument create_order from the 12-argument one by
-- the exact inverse surgery (drop the check block, drop the parameter), then replace the function.
-- No DROP of the 11-argument form is needed on the way back, because CREATE OR REPLACE with a
-- shorter signature creates a second overload - so the 12-argument form is dropped after the
-- 11-argument one exists, never before, and no window exists where create_order is missing.
--
-- The check block is matched by its exact text, counted, and refused unless it appears once: a
-- pattern that says "from the comment to the next end if" would also match other blocks.
DO $rollback$
DECLARE
  v_def text;
  v_new text;
  v_hits integer;
  v_guard constant text :=
$g$  -- 1012: the total the customer was shown. The server still prices the order; this only
  -- makes the two numbers agree before anything is charged. A disagreement means the button's
  -- price was stale, and the order must not be created at a number the customer never saw.
  if p_expected_total is not null
     and round(coalesce(v_total, 0), 2) is distinct from round(p_expected_total, 2) then
    raise exception 'TOTAL_MISMATCH: this order totals % but the customer was shown %',
      round(coalesce(v_total, 0), 2), round(p_expected_total, 2);
  end if;
$g$;
  v_sig_new constant text := 'p_recipient_phone text DEFAULT NULL::text, p_expected_total numeric DEFAULT NULL::numeric)';
  v_sig_old constant text := 'p_recipient_phone text DEFAULT NULL::text)';
BEGIN
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric)') IS NULL THEN
    RAISE EXCEPTION '1012 rollback aborted: the 12-argument create_order is not installed, so this rollback does not apply';
  END IF;
  v_def := pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric)'::regprocedure);

  v_hits := (length(v_def) - length(replace(v_def, v_guard, ''))) / length(v_guard);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1012 rollback aborted: the expected-total check matched % times in the installed body, expected exactly 1', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_sig_new, ''))) / length(v_sig_new);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1012 rollback aborted: the signature tail matched % times, expected exactly 1', v_hits;
  END IF;

  v_new := replace(v_def, v_guard, '');
  v_new := replace(v_new, v_sig_new, v_sig_old);
  IF position('TOTAL_MISMATCH' IN v_new) > 0 OR position('p_expected_total' IN v_new) > 0 THEN
    RAISE EXCEPTION '1012 rollback aborted: the rebuilt 11-argument body still carries the check or the parameter';
  END IF;
  EXECUTE v_new;

  EXECUTE 'DROP FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric)';
  REVOKE ALL ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text) TO authenticated;

  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric)') IS NOT NULL THEN
    RAISE EXCEPTION '1012 rollback: the 12-argument create_order survived';
  END IF;
END
$rollback$;
