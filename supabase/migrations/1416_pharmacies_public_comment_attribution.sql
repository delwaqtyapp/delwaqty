-- 1416: the view's comment stops citing a decision nobody recorded.
--
-- 1407 shipped a COMMENT ON VIEW whose last sentence reads "No products, prices
-- or order fields, by founder decision 2026-12-19." There is no such decision
-- on record. No message from the founder on or around 19 December carries this
-- scope, and the commit that wrote the sentence (39246ddb56, 2026-12-19) cited
-- nothing for it. It was written by a lane of this team, not by him. A header
-- that says "founder decision" without the message that carries it cannot be
-- told apart from one that was invented, which is why this is corrected rather
-- than left to read as authority.
--
-- R17 is why this is a new migration and not an edit to 1407. An applied file is
-- never edited, and a comment that reads wrongly is not one of the exception's
-- grounds - the exception is for a credential or a personal identifier. Its own
-- first condition fails here anyway: every changed line must be a comment, and
-- the sentence in 1407 is inside a string literal, not a comment. So 1407 keeps
-- its bytes and this migration corrects the record where the false claim
-- actually lives, in the database's own comment on the view.
--
-- The scope, stated without an authority it does not have: in Services the
-- customer sees a pharmacy as an address, a map pin and a phone number that
-- places a call. Prices and ordering stay outside our code, so the view carries
-- no catalogue, no products and no order entry point.
--
-- The decision this narrows is 1355's exclusion
-- (supabase/migrations/1355_pharmacy_license_gate.sql: merchants_public and
-- products_public filter `type <> 'pharmacy'` and `NOT is_medicine`), and this
-- one read path is the exception to it. No message from the founder carries
-- this scope; if one surfaces, it belongs in this comment and in 1407's header.
--
-- 1407's header comment still carries the old sentence, and this migration
-- cannot change a file. A reader who opens 1407 sees the claim and then, one
-- number later, sees this.
--
-- Two false statements about production are corrected here for the same reason:
-- both are documents asserting a state nobody measured. The first is 1407's
-- claim of authority, above. The second is 1382:48 and :57, which say 1366's six
-- server closures are unapplied on production: PM-20261222-01 measured otherwise
-- on 2026-12-22 - R1 the view predicate with the owner arm, R2 the two
-- restrictive policies by name, R3 _product_is_medicine carrying the category
-- arm, R4 pos_sales_medicine_guard plus PHARMACY_LICENSE in
-- staff_create_walk_in_sale, R5 cashier_sync_push carrying both, R6
-- PHARMACY_LICENSE_APPROVE in all three vocabularies - and the registry carries
-- the row 1366 1366_pharmacy_license_gaps. That measurement is PM-20261222-01 in
-- docs/FOUNDER_DECISIONS.md, and it says what it did not cover: presence and
-- shape, not that no later file undid them. 1382 is applied, so R17 keeps its
-- bytes; a reader who opens it still sees the claim, and this is where the
-- correction lives.
--
-- Number: 1416. The tree's top on master is 1413; 1414 is claimed by #1655 and
-- 1415 by #2082, so this is the next free number - provisional until the merge
-- allocator settles it, as CONTRIBUTING "Migration numbers" states. No body here
-- reads its own number.
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch.
-- Rollback: supabase/rollback/1416_pharmacies_public_comment_attribution_rollback.sql,
-- which restores 1407's text exactly, false attribution included - a rollback
-- restores what was there.
--
-- THE VIEW MAY NOT EXIST, and this file must not assume it does. Production has
-- never run 1407 - it is above production's high-water - and the "returns chain
-- against the gap" job builds a chain that deliberately holds out the migrations
-- production never ran. The first version of this file was a bare COMMENT ON
-- VIEW and that job refused it, correctly: "relation public.pharmacies_public
-- does not exist". So the comment is issued only where the view is there, and a
-- database without it gets a NOTICE saying so rather than a red that looks like
-- a defect in the chain. On production, where 1407 will have run before this,
-- the branch that issues the comment is the one taken.

DO $comment$
BEGIN
  IF to_regclass('public.pharmacies_public') IS NULL THEN
    RAISE NOTICE '1416: public.pharmacies_public does not exist on this database, so 1407 has not run here and there is no comment to correct. Nothing was changed.';
    RETURN;
  END IF;
  EXECUTE $sql$
COMMENT ON VIEW public.pharmacies_public IS
  '1416: the customer Services directory shape for a pharmacy - address, map '
  'point and a phone to call, nothing else. Active, licensed (approved and '
  'unexpired, proof still matching) pharmacies only; is_open is the effective '
  'open state (526 busy_until applied). No products, prices or order fields: '
  'that is the scope decision of 2026-12-19 this view was built to, which '
  'narrows 1355''s exclusion of pharmacies from the commerce surfaces. No '
  'message from the founder carries this scope.'
$sql$;
END $comment$;
