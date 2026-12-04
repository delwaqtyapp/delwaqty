-- 710: fix the pending top-up list crash (ADM-003).
--
-- list_region_topup_requests aggregates with jsonb_agg and puts
-- ORDER BY t.created_at DESC OUTSIDE the aggregate — a column that is
-- neither grouped nor aggregated. PostgreSQL refuses the query at
-- analysis time (42803), so the screen is broken for EVERY caller,
-- even with zero rows. The two sibling functions
-- (list_all_topup_requests, list_wallet_funding_requests) and the
-- neighbouring provider-profile list all put the ORDER BY INSIDE the
-- jsonb_agg call; this patch does the same here. Nothing else changes:
-- the admin gate (non-admins still get NULL) and the region filter are
-- untouched.
--
-- Anchor-patched in the 658/652 style: each anchor must occur exactly
-- once in the live body, else the migration aborts (reconcile drift
-- first). No BEGIN/COMMIT (from 470).

DO $m710$
DECLARE
  v_sig text := 'public.list_region_topup_requests(text)';
  v_def text;
BEGIN
  v_def := pg_get_functiondef(v_sig::regprocedure);

  -- 1. Move the ORDER BY inside jsonb_agg (after the last built field).
  IF (length(v_def) - length(replace(v_def,
        $a$'rejection_reason', t.rejection_reason))$a$, '')))
      / length($a$'rejection_reason', t.rejection_reason))$a$) <> 1 THEN
    RAISE EXCEPTION '710 aborted: anchor 1 not found exactly once in %', v_sig;
  END IF;
  v_def := replace(v_def,
    $a$'rejection_reason', t.rejection_reason))$a$,
    $b$'rejection_reason', t.rejection_reason)
      ORDER BY t.created_at DESC)$b$);

  -- 2. Drop the outer ORDER BY (it is the 42803).
  IF (length(v_def) - length(replace(v_def,
        $a$    ORDER BY t.created_at DESC
  ), '[]'::jsonb));$a$, '')))
      / length($a$    ORDER BY t.created_at DESC
  ), '[]'::jsonb));$a$) <> 1 THEN
    RAISE EXCEPTION '710 aborted: anchor 2 not found exactly once in %', v_sig;
  END IF;
  v_def := replace(v_def,
    $a$    ORDER BY t.created_at DESC
  ), '[]'::jsonb));$a$,
    $b$  ), '[]'::jsonb));$b$);

  EXECUTE v_def;
END $m710$;
