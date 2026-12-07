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
DO $rollback$
DECLARE
  v_links bigint := 0;
BEGIN
  IF to_regclass('public.platform_commissions') IS NULL THEN
    RAISE NOTICE '1026 rolled back: platform_commissions is absent, nothing to do';
    RETURN;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_attribute
              WHERE attrelid = 'public.platform_commissions'::regclass
                AND attname = 'adjusts_settlement_id'
                AND attnum > 0 AND NOT attisdropped) THEN
    EXECUTE 'SELECT count(*) FROM public.platform_commissions WHERE adjusts_settlement_id IS NOT NULL'
      INTO v_links;
    IF v_links > 0 THEN
      RAISE WARNING '1026 rolled back: % commission row(s) named the settlement they adjust; those links are being destroyed and nothing else records them', v_links;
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
    RAISE NOTICE '1026 rolled back: column, foreign key and index removed, % link(s) lost', v_links;
  END IF;
END
$rollback$;
