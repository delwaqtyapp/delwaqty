-- 1449 rollback: the shop's authority region goes back to the owner's home, and the two new resolvers go away.
--
-- Rolling this back restores the defect as well: every money and authority door resolves the OWNER's stored
-- users.region_id again, so an admin inside the shop's region but outside the owner's cannot act, and an admin
-- inside the owner's region but outside the shop's can. That is what a rollback of this file means, and it is
-- written here so nobody discovers it after the fact.
--
-- The pre-image of _merchant_region is copied verbatim from 749_settlement_fix.sql:291 (nothing has replaced it
-- since). _merchant_region_id is not touched by this rollback because 1449 does not change it; only its COMMENT
-- goes, and it goes back to having none.
--
-- No BEGIN;/COMMIT; (the applier wraps the batch).

CREATE OR REPLACE FUNCTION public._merchant_region(p_merchant uuid)
 RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT u.region_id FROM public.merchants m
   JOIN public.users u ON u.id = m.owner_user_id WHERE m.id = p_merchant;
$function$;
REVOKE ALL ON FUNCTION public._merchant_region(uuid) FROM PUBLIC, anon, authenticated;

COMMENT ON FUNCTION public._merchant_region(uuid) IS NULL;
COMMENT ON FUNCTION public._merchant_region_id(uuid) IS NULL;

DROP FUNCTION IF EXISTS public._shop_region_id(uuid);
DROP FUNCTION IF EXISTS public._merchant_owner_region(uuid);

-- The record, so the registry is not the only place that says this fix is gone: the registry row stays after a
-- rollback. Guarded for a database that predates the table, and an upsert because this file is written to
-- survive a second run.
DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1449', 'shop authority region back to the owner''s users.region_id - _shop_region_id and _merchant_owner_region dropped')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
