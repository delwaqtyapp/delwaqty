-- Rollback of 1026_commission_adjustment_settlement_link.
--
-- Drops the index, the foreign key and the column, in that order, and the column is what carries
-- the link, so dropping it destroys every "what changed after this settlement" record there is.
-- Nothing else in the database holds those links, which is why the count is raised as a warning
-- rather than passed over in silence.
--
-- It does not refuse when the count is above zero. A rollback that cannot run is worse than a
-- noisy one: the operator is already trying to get out, and a wall there is discovered at the
-- worst possible moment. The warning is what tells them whether this was a quiet drop or an audit
-- trail going with it, and it names the number so the decision is theirs and not a surprise.
--
-- Because it does not refuse, it has to hand the operator the thing they would otherwise lose: the
-- links themselves are printed as NOTICE lines before the column goes, up to a hundred of them, so
-- the session log holds what the database will not. A warning that only says a number leaves the
-- operator to reconstruct an audit trail from a count.
--
-- The count is taken under SHARE ROW EXCLUSIVE and the lock is held until the transaction ends, so
-- nothing can commit a link between the count and the drop. Without the lock the count would be
-- true only at the instant it was read, and the DROP below escalates to ACCESS EXCLUSIVE inside
-- this same transaction, which does not release a lock that is held to commit.
DO $rollback$
DECLARE
  v_links bigint := 0;
  v_settlements bigint := 0;
  v_row record;
BEGIN
  IF to_regclass('public.platform_commissions') IS NULL THEN
    RAISE NOTICE '1026 rolled back: platform_commissions is absent, nothing to do';
    RETURN;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_attribute
              WHERE attrelid = 'public.platform_commissions'::regclass
                AND attname = 'adjusts_settlement_id'
                AND attnum > 0 AND NOT attisdropped) THEN
    LOCK TABLE public.platform_commissions IN SHARE ROW EXCLUSIVE MODE;
    EXECUTE 'SELECT count(*), count(DISTINCT adjusts_settlement_id) FROM public.platform_commissions WHERE adjusts_settlement_id IS NOT NULL'
      INTO v_links, v_settlements;
    IF v_links > 0 THEN
      RAISE WARNING '1026 rollback: % commission row(s) name the settlement they adjust, across % settlement(s). Dropping the column destroys those links and nothing else in the database records them, so they are printed here before they go: keep this output if you need them.', v_links, v_settlements;
      FOR v_row IN EXECUTE 'SELECT id, member_id, reference_type, reference_id, adjusts_settlement_id FROM public.platform_commissions WHERE adjusts_settlement_id IS NOT NULL ORDER BY adjusts_settlement_id, id LIMIT 100'
      LOOP
        RAISE NOTICE '1026 rollback link (this line is the last copy of this link; the column is dropped after it): commission % (member %, % %) adjusts settlement %',
          v_row.id, v_row.member_id, v_row.reference_type, v_row.reference_id, v_row.adjusts_settlement_id;
      END LOOP;
      IF v_links > 100 THEN
        RAISE NOTICE '1026 rollback: % further link(s) are not printed; this rollback prints the first 100', v_links - 100;
      END IF;
    END IF;
  END IF;

  DROP INDEX IF EXISTS public.platform_commissions_adjusts_settlement_idx;
  ALTER TABLE public.platform_commissions
    DROP CONSTRAINT IF EXISTS platform_commissions_adjusts_settlement_fkey;
  ALTER TABLE public.platform_commissions
    DROP COLUMN IF EXISTS adjusts_settlement_id;

  IF v_links = 0 THEN
    RAISE NOTICE '1026 rolled back: column, foreign key and index removed, no link was lost';
  ELSE
    RAISE NOTICE '1026 rolled back: column, foreign key and index removed, % link(s) gone from the database and printed above', v_links;
  END IF;
END
$rollback$;
