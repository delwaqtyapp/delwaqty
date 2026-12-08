-- 1150_anon_grant_tightening.sql
--
-- THE RULE THIS FILE LEARNED THE HARD WAY, and the reason it reads the way it does: a file
-- may only assert what it changes. A preflight may assert only what the file controls, a
-- postcheck only what it performed, and where it can do neither it records. Three revisions
-- of this file broke that rule in three places - a preflight that required a grant 588
-- destroys on every tree-built database, a section that performed a revoke the applier
-- cannot perform, and a postcheck that then asserted the revoke had happened.
--
-- WHY THIS EXISTS. Production grants anon more than staging does, on six relations, and
-- the extra reaches past what the product needs. Measured on production at 2026-12-08
-- (bttnlkmwhorjamzemwda): anon holds SELECT on public.order_items, public.restaurant_settings
-- and public.service_reviews, and ALL on public.spatial_ref_sys, public.geometry_columns and
-- public.geography_columns. Staging holds SELECT on the three app tables only where it needs
-- it and never the ALL. This file removes two parts of that which nothing needs, records the
-- other two as conditions it cannot satisfy here (the review table's policy in section 1, the
-- PostGIS grants in section 3), and keeps the one part the product does.
--
--   1. public.service_reviews: NOT DROPPED BY THIS FILE, and this is the decision the header
--      exists to record. The public surface is public.service_reviews_public, a view that
--      selects id, category_type, provider_id, user_name, rating, comment, created_at,
--      updated_at and deliberately omits user_id and booking_id; the app's public read path
--      already uses it (supabase_service_review_data_source.dart: getServiceReviews reads
--      service_reviews_public). So the table-level policy service_reviews_select_public adds
--      nothing the product uses, and what it does add is the two identifiers the view was
--      built to leave out.
--
--      THE PRECONDITION IT FAILS. Dropping it is conditional on something this database
--      cannot see. This file does not revoke anon's SELECT on public.service_reviews
--      (measured on production 2026-12-08: anon holds it), so the policy is the only thing
--      denying anon the read. A build that predates the view reads the base table directly,
--      and 588 - the file that does drop this policy - gates that drop on "the combined build
--      ... is published and adopted, and on the owner's word" for exactly that reason.
--      Nothing in this database records how many older builds are installed, and the answer
--      is not zero: the owner has a closed family trial and the apps update from GitHub, so
--      there are almost certainly phones running a build that reads the base table. Dropping
--      the policy here takes the public review surface to zero rows for each of them, with
--      nothing to say it happened.
--
--      So the drop waits for the condition that justifies it, and it waits in 588, which
--      states that condition. The residue is real and it is recorded rather than hidden: until
--      588 runs, anon can still read user_id and booking_id through the base table. A reader
--      who wants that gone has one honest route - publish the combined build, get the owner's
--      word, apply 588 - and not a switch here. A GUC an automated applier never sets would be
--      a guard that cannot fire, which is the failure shape this chain keeps finding; a second
--      copy of 588's DROP in an ungated file is the thing this paragraph replaces.
--
--   2. public.order_items: revoke anon SELECT. No policy on the table admits anon - the only
--      public-role arm is `order_id in (select id from orders where orders.user_id =
--      auth.uid())`, which is never true for an anon reader - so the grant buys nothing and
--      waits for someone to add a permissive policy under it.
--
--   3. public.spatial_ref_sys, public.geometry_columns, public.geography_columns: recorded,
--      NOT revoked, and this is the one place the file declines to change what it found.
--      All three are owned by supabase_admin on this platform and the applier runs as
--      postgres, so a REVOKE here is a silent no-op - postgres holds no grant option on
--      them. 470's header says exactly that about these relations, and 864 calls the
--      production end state "three REVOKEs, run as supabase_admin". A statement whose only
--      effect is to look like it did something is worse than no statement, so this file
--      carries none. What anon actually holds is measured and raised as a notice, so the
--      residue is a fact in the log and owed to the supabase_admin run 864 describes,
--      rather than an assumption that the revoke worked.
--
--      What still stops an anon write on production is a BEFORE row trigger
--      (spatial_ref_sys_block_row, and spatial_ref_sys_block_trunc for truncation) that
--      raises 42501 for current_user in ('anon','authenticated'). A trigger that tests a
--      role name is a weaker control than a privilege that does not exist - which is why
--      the revoke is still owed - but it is the control in force today, and the test
--      probes it as anon so that the file states what the remaining grant allows.
--
--   4. public.restaurant_settings: drop the duplicate policy rs_view. It is the same role and
--      the same predicate as restaurant_settings_select_public, so one predicate was written
--      twice under two names.
--
-- DELIBERATELY KEPT, and this is the judgement the allocation asked to have written down
-- rather than remembered: anon keeps SELECT on public.restaurant_settings, and
-- restaurant_settings_select_public stays. Guest browsing is a designed feature - the app's
-- router carries an AuthGuest state, and the customer restaurant path reads this table with
-- no session (supabase_restaurant_settings_data_source.dart: getSettings). The table's
-- columns are id, merchant_id, accepts_reservations, has_dine_in, has_takeaway, has_delivery,
-- average_prep_time, max_orders_per_hour, auto_accept_orders, printer_enabled, created_at,
-- updated_at. There is no contact detail, no pricing, no payment configuration, no staff
-- identity and no credential in that list. The two columns that could be argued about are
-- auto_accept_orders and printer_enabled, and neither is a problem: they describe how the
-- merchant runs their own counter, not anything about their customers or their money. So the
-- grant is the product working as designed, and the next reader should not have to re-derive
-- that from the schema.
--
-- WHAT THIS FILE CANNOT DO. Production's baseline (000_baseline.sql) re-grants these
-- relations to anon inside DO blocks that swallow insufficient_privilege and undefined_object.
-- A revoke applied only to the target is therefore undone by the next baseline replay, which
-- is why the revokes live here, in the chain, after the baseline, rather than in a console.
--
-- WHY IT STILL EARNS ITS NUMBER WHEN 588 EXISTS. 588_sweep_grants_destructive.sql does more:
-- it drops both public policies on restaurant_settings and creates
-- restaurant_settings_select_authenticated, drops service_reviews_select_public, and revokes
-- anon on service_reviews and on order_items. This file does two of those and deliberately not
-- the rest: it revokes anon on order_items and drops the duplicate rs_view, and it leaves the
-- review table's policy, anon's SELECT on that table, and restaurant_settings' public policy to
-- 588, because each of those is conditional on adoption or breaks a path the product still
-- uses. So on a database built from this tree 1150 is a no-op, and on production - which has
-- never run 588, because 588 is gated on the combined build being adopted and on the owner's
-- word - 1150 is the change. That is the point of the file: it is the part of the tightening
-- that can land before 588's gate opens without breaking a build that has not updated, and
-- without breaking guest browsing, which reads restaurant_settings with no session. 1150 is
-- therefore not a smaller 588.
--
-- The consequence for anyone reading a green chain: the chain no longer reproduces production's
-- grant state on these six relations, so a chain run says nothing about production here. The
-- only production-shaped surface for this file is a restore.
--
-- SCOPED TO WHAT EXISTS. The public-true policies this file looks at -
-- service_reviews_select_public, restaurant_settings_select_public and rs_view - exist on
-- production and not on a database built from this tree, and the two grants differ the same
-- way, so every statement that changes anything is conditional. Of the three, this file drops
-- one (rs_view, the duplicate of restaurant_settings_select_public), records one without
-- touching it (service_reviews_select_public, section 1) and leaves one alone on purpose
-- (restaurant_settings_select_public, which guest browsing reads). The file is a no-op where
-- there is nothing to tighten and a tightening where there is.

-- THE SNAPSHOT THE ROLLBACK READS. 1150 removes objects that may already have been absent,
-- and after it runs the two states are identical: a policy it dropped and a policy that was
-- never there both read as "not there". So the migration records what it found, per object,
-- before it touches anything, and the rollback restores only what this row says was present.
-- Without it the rollback has to infer, and the only inferences available are "assume absent"
-- (restores nothing, silently incomplete) or "assume present" (grants access the migration
-- never granted). Neither is a rollback.
CREATE TABLE IF NOT EXISTS supabase_migrations.object_snapshot (
  version     text        NOT NULL,
  object_kind text        NOT NULL,   -- 'policy' or 'grant'
  relname     text        NOT NULL,   -- the relation, schema-qualified
  object_name text        NOT NULL DEFAULT '',  -- policy name, or the grantee for a grant
  present     boolean     NOT NULL,
  definition  text,                   -- the reconstruction, for a policy; NULL for a grant
  recorded_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (version, object_kind, relname, object_name)
);

DO $pre1150$
DECLARE
  c_view_ok boolean;
BEGIN
  -- Recorded, not asserted. This file no longer removes anything from the review table, so it
  -- has no business refusing on the state of the view that replaces it - a preflight may
  -- assert only what the file controls. It is kept as a measurement because the next reader
  -- will ask whether the replacement surface was there when this ran, and the answer belongs
  -- in the log rather than in someone's memory. Read through pg_class so that a missing view
  -- reads as false rather than depending on evaluation order. has_table_privilege(text, ...)
  -- raises 42P01 on a name that is not there (measured: the unguarded call in the rollback's
  -- closing measurement raised it twice on staging with the relation renamed away), and while
  -- the AND form here happened to short-circuit when it was tested on 16.2, SQL does not
  -- promise that, so the guard is structural rather than a claim about this server.
  SELECT coalesce((SELECT has_table_privilege('anon', 'public.service_reviews_public', 'select')
                     FROM pg_class WHERE oid = to_regclass('public.service_reviews_public')), false)
    INTO c_view_ok;
  RAISE NOTICE '1150: public.service_reviews_public present and anon-readable = %. This file records that and does not depend on it: it does not touch the review table''s policy (section 1 of the header).', c_view_ok;

  -- A record, not an assertion. On a database built from this tree 588 has already revoked
  -- anon's SELECT here, so requiring it would make this file refuse on every database that
  -- can be built and run only on the one it was never tested against. What this file
  -- guarantees is that it does not change this answer, so the postcheck compares against it.
  PERFORM set_config('delwaqty.anon_rs_select_before',
                     coalesce((SELECT has_table_privilege('anon', 'public.restaurant_settings', 'select')::text
                                 FROM pg_class WHERE oid = to_regclass('public.restaurant_settings')), 'absent'),
                     true);

  -- What this file is about to change, recorded before it changes it, plus one row it does not
  -- change: 'policy_unchanged' for the review table's public policy, which section 1 of the
  -- header leaves to 588. The rollback restores 'policy' and 'grant' rows only, so that row is
  -- context for a reader and never something this file puts back - the same rule the
  -- 'grant_unchanged' rows already follow. Every row is a measurement of this target, not a
  -- statement about what production looks like: on a database built from this tree the two
  -- policies are already absent and the order_items grant is already gone, and the rows say
  -- so.
  INSERT INTO supabase_migrations.object_snapshot AS snap
        (version, object_kind, relname, object_name, present, definition)
  SELECT '1150', t.kind, t.relname, t.polname,
         p.oid IS NOT NULL,
         CASE WHEN p.oid IS NULL THEN NULL ELSE
           format('for %s to %s using (%s)',
                  CASE p.polcmd WHEN 'r' THEN 'select' WHEN 'a' THEN 'insert'
                                WHEN 'w' THEN 'update' WHEN 'd' THEN 'delete' ELSE 'all' END,
                  CASE WHEN 0 = ANY (p.polroles) THEN 'public'
                       ELSE (SELECT string_agg(quote_ident(r.rolname), ', ')
                               FROM pg_roles r WHERE r.oid = ANY (p.polroles)) END,
                  coalesce(pg_get_expr(p.polqual, p.polrelid), 'true'))
         END
    FROM (VALUES ('policy_unchanged', 'public.service_reviews', 'service_reviews_select_public'),
                 ('policy', 'public.restaurant_settings', 'rs_view')) AS t(kind, relname, polname)
    LEFT JOIN pg_policy p
      ON p.polrelid = to_regclass(t.relname)
     AND p.polname = t.polname
  ON CONFLICT (version, object_kind, relname, object_name) DO UPDATE
     SET present = excluded.present, definition = excluded.definition, recorded_at = now();

  -- The grant this file changes ('grant') and the two it deliberately leaves alone
  -- ('grant_unchanged'). The second kind is context for a reader and for the rollback's log; the
  -- rollback restores only the first, because a grant this file did not remove is not its to put
  -- back - something else may have removed it after 1150, and restoring it would undo that.
  INSERT INTO supabase_migrations.object_snapshot AS snap
        (version, object_kind, relname, object_name, present, definition)
  VALUES ('1150', 'grant', 'public.order_items', 'anon_select',
          coalesce((SELECT has_table_privilege('anon', 'public.order_items', 'select')
                      FROM pg_class WHERE oid = to_regclass('public.order_items')), false), NULL),
         ('1150', 'grant_unchanged', 'public.service_reviews', 'anon_select',
          coalesce((SELECT has_table_privilege('anon', 'public.service_reviews', 'select')
                      FROM pg_class WHERE oid = to_regclass('public.service_reviews')), false), NULL),
         ('1150', 'grant_unchanged', 'public.restaurant_settings', 'anon_select',
          coalesce((SELECT has_table_privilege('anon', 'public.restaurant_settings', 'select')
                      FROM pg_class WHERE oid = to_regclass('public.restaurant_settings')), false), NULL)
  ON CONFLICT (version, object_kind, relname, object_name) DO UPDATE
     SET present = excluded.present, definition = excluded.definition, recorded_at = now();
END
$pre1150$;

-- 1. the review table: nothing is dropped here. The policy is the only thing denying anon the
--    read (this file does not revoke that grant), a build that predates the view reads the base
--    table, and the drop belongs to 588, which carries the adoption condition that makes it
--    safe. Recorded in the snapshot as 'policy_unchanged' rather than restored by the rollback.

-- 2. order_items: the grant nobody's policy uses
DO $ord1150$
BEGIN
  IF to_regclass('public.order_items') IS NOT NULL THEN
    REVOKE SELECT ON TABLE public.order_items FROM anon;
  END IF;
END
$ord1150$;

-- 3. the PostGIS relations: recorded, not swept (see the header, and 470/864 for the why)
DO $postgis1150$
DECLARE
  v_rel text;
  v_owner text;
BEGIN
  FOREACH v_rel IN ARRAY ARRAY['spatial_ref_sys', 'geometry_columns', 'geography_columns'] LOOP
    IF to_regclass('public.' || v_rel) IS NOT NULL THEN
      SELECT pg_get_userbyid(c.relowner) INTO v_owner
        FROM pg_class c WHERE c.oid = to_regclass('public.' || v_rel);
      RAISE NOTICE '1150 residue: public.% is owned by %; anon holds select=% insert=% update=% delete=%. postgres cannot revoke these, so they are owed to a supabase_admin run (864), not to this file.',
        v_rel, v_owner,
        has_table_privilege('anon', 'public.' || v_rel, 'select'),
        has_table_privilege('anon', 'public.' || v_rel, 'insert'),
        has_table_privilege('anon', 'public.' || v_rel, 'update'),
        has_table_privilege('anon', 'public.' || v_rel, 'delete');
    END IF;
  END LOOP;
END
$postgis1150$;

-- 4. one predicate, one name, where the table is there to carry it. The guard is not
--    cosmetic and the version is the reason: on the platform's servers (production 17.11,
--    staging 17.12) a `drop policy if exists ... on <absent table>` raises 42P01 rather than
--    skipping - measured on both, against a name that never existed and against one renamed
--    away inside the transaction - while on 16.2 the same statement emits "relation ... does
--    not exist, skipping" and continues. IF EXISTS covers the policy, not the table. The
--    guard is also what makes this statement a no-op on a target without the table, which is
--    what the header claims for the file.
DO $rs1150$
BEGIN
  IF to_regclass('public.restaurant_settings') IS NOT NULL THEN
    DROP POLICY IF EXISTS rs_view ON public.restaurant_settings;
  END IF;
END
$rs1150$;

-- Postcheck: the state this file claims, asserted in the same transaction that created it.
DO $post1150$
DECLARE
  v_bad text;
  v_rs_now text;
BEGIN
  -- Guarded like the revoke above it: where the table is not there, nothing was revoked and
  -- there is no grant to assert about. has_table_privilege(text, ...) resolves the name and
  -- raises 42P01 on a relation that is absent.
  IF coalesce((SELECT has_table_privilege('anon', 'public.order_items', 'select')
                 FROM pg_class WHERE oid = to_regclass('public.order_items')), false) THEN
    RAISE EXCEPTION '1150 postcheck: anon still holds SELECT on public.order_items';
  END IF;

  -- The PostGIS relations are deliberately not asserted here: this file does not change
  -- them (it cannot), so a postcheck over them would be asserting a state it did not
  -- perform. Their residue is the notice section 3 raises.

  -- Recorded, not asserted: this file does not touch the review table's policy (section 1 of
  -- the header), so there is no delta here to assert, and a postcheck over a state it did not
  -- perform would be a claim about someone else's change. What is recorded is the residue 588
  -- owes, with the numbers that make it checkable later.
  SELECT coalesce(string_agg(p.polname, ', ' ORDER BY p.polname), '<none>') INTO v_bad
    FROM pg_policy p
   WHERE p.polrelid = to_regclass('public.service_reviews')
     AND 0 = ANY (p.polroles)
     AND coalesce(pg_get_expr(p.polqual, p.polrelid), '') = 'true';
  RAISE NOTICE '1150 residue: public-true policies on public.service_reviews = %; anon SELECT on it = %. Neither is changed by this file. 588 drops the policy and revokes the grant, on the owner''s word after the combined build is adopted.',
    v_bad,
    coalesce((SELECT has_table_privilege('anon', 'public.service_reviews', 'select')::text
                FROM pg_class WHERE oid = to_regclass('public.service_reviews')), 'relation absent');

  SELECT string_agg(p.polname, ', ' ORDER BY p.polname) INTO v_bad
    FROM pg_policy p
   WHERE p.polrelid = to_regclass('public.restaurant_settings')
     AND 0 = ANY (p.polroles);
  -- Not "exactly the deliberate one": this file is a no-op on a target that never carried it,
  -- and staging does not. What is asserted is the delta - rs_view is gone, and whatever public
  -- policy remains is the deliberate one rather than some other predicate wearing its place.
  IF v_bad IS NOT NULL AND v_bad IS DISTINCT FROM 'restaurant_settings_select_public' THEN
    RAISE EXCEPTION '1150 postcheck: restaurant_settings public policies should be at most restaurant_settings_select_public, found: %', v_bad;
  END IF;

  -- Preserved, not asserted: the same answer before and after. Guest browsing needs it true;
  -- a chain-built database has it false because 588 ran; either way this file does not move it.
  IF current_setting('delwaqty.anon_rs_select_before', true) IS NULL THEN
    RAISE EXCEPTION '1150 postcheck: the pre-state the preflight recorded is not visible in this transaction, so this file is not running inside one transaction and its postcheck cannot prove anything. Apply it in a single transaction.';
  END IF;
  v_rs_now := coalesce((SELECT has_table_privilege('anon', 'public.restaurant_settings', 'select')::text
                          FROM pg_class WHERE oid = to_regclass('public.restaurant_settings')), 'absent');
  IF v_rs_now IS DISTINCT FROM current_setting('delwaqty.anon_rs_select_before') THEN
    RAISE EXCEPTION '1150 postcheck: anon SELECT on public.restaurant_settings changed (was %, now %). This file keeps that answer; it does not set it.',
      current_setting('delwaqty.anon_rs_select_before'), v_rs_now;
  END IF;
END
$post1150$;
