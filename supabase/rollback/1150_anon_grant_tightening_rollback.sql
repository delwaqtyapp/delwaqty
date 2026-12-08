-- 1150_anon_grant_tightening_rollback.sql
--
-- Restores the pre-1150 state, and only where 1150 changed something.
--
-- THE DISCRIMINATOR. 588_sweep_grants_destructive.sql revokes anon's SELECT on
-- public.restaurant_settings (and on order_items and service_reviews, and drops both public
-- policies on restaurant_settings). It is in the chain but has never been applied to
-- production, because it is gated on the combined build being adopted and on the owner's word.
-- So there are two shapes of target:
--
--   * anon still holds SELECT on public.restaurant_settings - production-shaped, 1150 did the
--     tightening, and this file puts it back;
--   * anon does not hold it - 588 ran before 1150, 1150 was a no-op, and undoing it must not
--     undo 588. Re-granting here would re-open guest reads that 588 closed on purpose and
--     re-create public-true policies over tables whose grants 588 removed, which is the
--     direction that becomes live access the moment a baseline replay re-grants the table.
--
-- That single question decides the whole file, because 588 removed exactly the four things
-- 1150 removes. On the second shape this file says so and returns.
--
-- The PostGIS relations are not restored here because 1150 does not change them: they are
-- owned by supabase_admin, the applier is postgres, and the revoke the migration used to
-- attempt was a silent no-op. Re-granting them would have this file perform a change the
-- migration never made. That residue is owed to a supabase_admin run (864) and is recorded,
-- not restored.
--
-- Re-runnable: the policy work is drop-then-create and GRANT/REVOKE twice is a no-op.
--
-- The ledger is not this file's to touch: if the 1150 row stays in
-- supabase_migrations.schema_migrations, a pending-only deployment will not re-apply 1150, so
-- rolling back does not make the file applicable again. A rolled-back tightening comes back as
-- a new migration number, reviewed against the state it finds, not by re-selecting this file.

DO $rb1150$
BEGIN
  IF NOT has_table_privilege('anon', 'public.restaurant_settings', 'select') THEN
    RAISE NOTICE '1150 rollback: anon SELECT on public.restaurant_settings = %. On a database built from this tree 588 has already removed it, so 1150 changed nothing here and this file restores nothing: no grant is re-created and no public-true policy is put back.',
      has_table_privilege('anon', 'public.restaurant_settings', 'select');
    RETURN;
  END IF;

  DROP POLICY IF EXISTS service_reviews_select_public ON public.service_reviews;
  CREATE POLICY service_reviews_select_public ON public.service_reviews
    FOR SELECT TO public USING (true);

  IF to_regclass('public.order_items') IS NOT NULL THEN
    GRANT SELECT ON TABLE public.order_items TO anon;
  END IF;

  DROP POLICY IF EXISTS rs_view ON public.restaurant_settings;
  CREATE POLICY rs_view ON public.restaurant_settings
    FOR SELECT TO public USING (true);

  -- Measured after the restore, not a claim about it: what this file did is the statements
  -- above, and what it left is these four values.
  RAISE NOTICE '1150 rollback, measured after the statements above: anon SELECT on service_reviews = %, on order_items = %, on restaurant_settings = %; public-true policies on service_reviews = %, on restaurant_settings = %.',
    has_table_privilege('anon', 'public.service_reviews', 'select'),
    has_table_privilege('anon', 'public.order_items', 'select'),
    has_table_privilege('anon', 'public.restaurant_settings', 'select'),
    (SELECT count(*) FROM pg_policy p WHERE p.polrelid = 'public.service_reviews'::regclass
        AND 0 = ANY (p.polroles) AND coalesce(pg_get_expr(p.polqual, p.polrelid), '') = 'true'),
    (SELECT count(*) FROM pg_policy p WHERE p.polrelid = 'public.restaurant_settings'::regclass
        AND 0 = ANY (p.polroles) AND coalesce(pg_get_expr(p.polqual, p.polrelid), '') = 'true');
  RAISE NOTICE '1150 rollback did not touch supabase_migrations.schema_migrations. The 1150 row stays: deleting it does not make 1150 applicable again, because the applier refuses any version at or below its high-water mark, and the delete destroys the only record of what ran.';
END
$rb1150$;
