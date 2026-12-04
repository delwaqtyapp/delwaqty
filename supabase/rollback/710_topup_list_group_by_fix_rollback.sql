-- Rollback for 710: the pending top-up list goes back to crashing with
-- 42803 (ADM-003 returns). Reverses the two 710 anchors. No BEGIN/COMMIT.

DO $rollback710$
DECLARE
  v_sig text := 'public.list_region_topup_requests(text)';
  v_def text;
BEGIN
  v_def := pg_get_functiondef(v_sig::regprocedure);

  -- 1. Restore the outer ORDER BY.
  IF (length(v_def) - length(replace(v_def,
        $a$  ), '[]'::jsonb));$a$, '')))
      / length($a$  ), '[]'::jsonb));$a$) <> 1 THEN
    RAISE EXCEPTION '710 rollback aborted: anchor 1 not found exactly once in %', v_sig;
  END IF;
  v_def := replace(v_def,
    $a$  ), '[]'::jsonb));$a$,
    $b$    ORDER BY t.created_at DESC
  ), '[]'::jsonb));$b$);

  -- 2. Move the ORDER BY back outside jsonb_agg.
  IF (length(v_def) - length(replace(v_def,
        $a$'rejection_reason', t.rejection_reason)
      ORDER BY t.created_at DESC)$a$, '')))
      / length($a$'rejection_reason', t.rejection_reason)
      ORDER BY t.created_at DESC)$a$) <> 1 THEN
    RAISE EXCEPTION '710 rollback aborted: anchor 2 not found exactly once in %', v_sig;
  END IF;
  v_def := replace(v_def,
    $a$'rejection_reason', t.rejection_reason)
      ORDER BY t.created_at DESC)$a$,
    $b$'rejection_reason', t.rejection_reason))$b$);

  EXECUTE v_def;
END $rollback710$;
