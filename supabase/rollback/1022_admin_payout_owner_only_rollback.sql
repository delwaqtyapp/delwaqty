-- Rollback of 1022: put the admin gate back on the four payout RPCs.
--
-- This reverses the predicate and nothing else. The four bodies are NOT
-- restored from a saved copy: a saved copy would be the 610 body and would
-- undo 971's approval-region recording and ledger reconciliation on the way
-- back, which is the same defect the forward migration had.
--
-- After this runs, a delegated country admin can reach the payout RPCs again.
-- That is the pre-1022 state, including for any request the owner has left
-- pending.
--
-- Run it through scripts/run_rollback.sh, which applies the file in one
-- transaction, and not with psql -f. The file does not open its own transaction:
-- tool/check_rollback_file.py refuses a rollback that does, because a file that
-- commits its own transaction is not atomic under the runner.
--
-- It refuses when a later file has built on this one. 1023 inserts its caps into
-- admin_review_payout on top of the gate this file would reverse, and reversing it
-- would put country-admin reach back on a function that still enforces 1023 - a
-- state 1023's own preflight refuses to build (1023:117 requires this file's
-- marker). A rollback must restore the state immediately before its own file, and
-- that state no longer exists once a later file is installed, so the answer is to
-- refuse and name the order rather than to produce a shape no file describes.

DO $m1022_rollback$
DECLARE
  v_fns text[] := ARRAY[
    'public.admin_review_payout(uuid,boolean,text)',
    'public.admin_list_payout_requests(text,integer)',
    'public.admin_mark_payout_paid(uuid,text)',
    'public.admin_reverse_payout(uuid,text)'
  ];
  v_fn text;
  v_oid oid;
  v_def text;
  v_cnt integer;
  v_patched text := E'  -- 1022: owner only. Delegation cannot reach a payout.\n  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN';
  v_original text := E'  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN';
BEGIN
  FOREACH v_fn IN ARRAY v_fns LOOP
    v_oid := to_regprocedure(v_fn);
    IF v_oid IS NULL THEN
      RAISE NOTICE '1022 rollback: % is absent, nothing to reverse', v_fn;
      CONTINUE;
    END IF;
    v_def := pg_get_functiondef(v_oid);

    -- 1023 sits on top of this gate. Refuse before anything is reversed: the caps it
    -- inserts stay in the body while the gate goes back to _is_country_admin_uid, so a
    -- delegated country admin would reach a payout door again with 1023 still installed.
    IF position('1023: the caps apply at approval' in v_def) > 0 THEN
      RAISE EXCEPTION E'1022 rollback: % carries 1023''s caps.\n  Reversing this file''s gate now would restore country-admin reach to a function that still enforces 1023, and 1023''s own preflight (1023:117) refuses to build that state - so the database would carry a shape no migration file describes.\n  Roll back 1023 first, then run this file.',
        v_fn;
    END IF;

    IF position('-- 1022: owner only' in v_def) = 0 THEN
      -- An absent marker only means "never patched" if the gate this file
      -- would restore is actually there. Anything else is a body it does not
      -- recognise, and reporting success on that would be a rollback claiming
      -- a state it never reached.
      IF position(v_original in v_def) = 0 THEN
        -- Name both halves of the mismatch. An operator who is told what the
        -- file looked for and what it found can compare in five minutes; one
        -- who is told the body is unrecognised opens a ticket.
        RAISE EXCEPTION E'1022 rollback: % carries neither the 1022 gate nor the 610 gate it would restore.\n  looking for: %\n  found md5(prosrc) = %\nCompare that hash with the body in supabase/migrations/610_admin_sweep_leftovers.sql before choosing a fix.', v_fn, v_original, md5(v_def);
      END IF;
      RAISE NOTICE '1022 rollback: % was never patched', v_fn;
      CONTINUE;
    END IF;

    v_cnt := (length(v_def) - length(replace(v_def, v_patched, ''))) / length(v_patched);
    IF v_cnt <> 1 THEN
      RAISE EXCEPTION E'1022 rollback: the owner gate in % matched % times, expected exactly 1.\n  looking for: %\n  found md5(prosrc) = %\nCompare that hash with the body in supabase/migrations/610_admin_sweep_leftovers.sql before choosing a fix.',
        v_fn, v_cnt, v_patched, md5(v_def);
    END IF;

    EXECUTE replace(v_def, v_patched, v_original);

    v_def := pg_get_functiondef(v_oid);
    IF position('-- 1022: owner only' in v_def) > 0
       OR position('_is_country_admin_uid(auth.uid()) THEN' in v_def) = 0 THEN
      RAISE EXCEPTION '1022 rollback: could not restore the admin gate on %', v_fn;
    END IF;
    -- The 971 work must have survived the round trip.
    IF v_fn IN ('public.admin_mark_payout_paid(uuid,text)', 'public.admin_reverse_payout(uuid,text)')
       AND (position('region_authority_id' in v_def) = 0
            OR position('LEDGER_NOT_RECONCILED' in v_def) = 0) THEN
      RAISE EXCEPTION '1022 rollback: % lost 971''s region read or ledger reconciliation', v_fn;
    END IF;
    RAISE NOTICE '1022 rollback: % is back to the 610 gate', v_fn;
  END LOOP;
END $m1022_rollback$;
