-- 1449: a shop's authority region is the shop's, not its owner's home.
--
-- THE DEFECT, at master 1a893537ce. Two helpers answer "what region does this shop belong to" and they answer
-- different questions under names that differ by a suffix:
--
--   _merchant_region(uuid)     (749_settlement_fix.sql:291)  -> the OWNER's stored users.region_id
--   _merchant_region_id(uuid)  (356_admin_region_scope_enforcement.sql:23) -> the SHOP's own coordinates through
--                                                              _point_region_id -> geo_region_for_point
--
-- 356's header states the merchant region is resolved geospatially and 356's own admin_upsert_product gates with
-- the geospatial one, so that is the canonical answer. The owner-based one is a different question wearing the
-- same name: where the owner lives, not where the shop is. For a merchant who lives in one governorate and opens
-- a shop in another - ordinary in Egypt and ordinary for this platform's village-first market - the two disagree,
-- and every door using the owner-based one authorises the wrong admin.
--
-- Measured on this tree, not estimated: 21 live functions resolve a shop region through _merchant_region(, one call
-- each. Nineteen are written by a CREATE OR REPLACE definition - the seven _749_* region resolvers the money gates
-- are built on (_749_obligation_region, _749_order_debit_region, _749_order_merchant_region,
-- _749_merchant_withdrawal_region, _749_settlement_request_region, _749_post_remittance_commissions,
-- _749_obligation_payer_region) and the twelve doors and readers that gate on them: admin_resolve_cash_dispute,
-- admin_list_cash_settlement_queue, admin_settle_for_shop, admin_settle_merchant_penalty, admin_decide_merchant_penalty,
-- admin_waive_merchant_penalty, admin_uphold_merchant_penalty_appeal, admin_list_merchant_penalties,
-- owner_decide_settlement_request, admin_review_merchant_insurance_withdraw, merchant_insurance_status,
-- merchant_insurance_overview. The other two - _direct_commission_post and _mwallet_post - have no CREATE OR REPLACE
-- in the tree at all: their live bodies are the bodies 749 splices into them, and the splice text carries the call.
-- That is why a scan of written definitions reports 19 and the database reports 21, and it is why the postcheck
-- below derives its census from pg_proc instead of naming one.
--
-- One more money door gates on the shop's region without naming the helper: admin_settle_customer_refund_from_merchant_insurance
-- calls _749_order_merchant_region, which resolves the shop. It is in the postcheck by name for that reason.
--
-- WHY THIS MIGRATION IS THREE DEFINITIONS AND NOT NINETEEN BODY EDITS.
--
-- The same measurement says why. Most of the live bodies are not the CREATE OR REPLACE a lane wrote: they are
-- a written body with later DO-block text splices applied (1174 + 1289 + 1324 + 1405 for admin_settle_for_shop,
-- 1339 + 1384 + 1404 for admin_list_merchant_penalties, and so on). Re-issuing those bodies by hand to change one
-- identifier means re-issuing every splice with it, in a money door, from a reading of the chain rather than from
-- the body the database holds. The fix does not need that risk: the call sites all ask the same question, and the
-- question is answered in one place.
--
-- So the durable fix is the one the audit asked for - one of the two helpers stops existing under a name that reads
-- like the other - done by making the authority question have exactly one name:
--
--   _shop_region_id(uuid)        NEW. The region a shop's money belongs to: the shop's own coordinates. This is
--                                the only answer an authority gate may use, and it never hands a bare NULL to
--                                has_permission (see THE NULL DECISION below).
--   _merchant_region(uuid)       KEPT, REDEFINED to delegate to _shop_region_id. Every one of the 21 live call
--                                sites keeps its text and gets the shop's region; a call site this audit missed,
--                                or one written next month against the old name, gets the shop's region too. A
--                                reader can no longer pick the wrong helper by accident, because the wrong answer
--                                is no longer reachable through either name.
--   _merchant_owner_region(uuid) NEW. The owner's stored region, which is what _merchant_region used to answer.
--                                It is called by nothing. It exists so the question "where does the owner live" has
--                                a name that says so, instead of borrowing the shop's.
--   _merchant_region_id(uuid)    UNCHANGED, and now carries a COMMENT saying what it is: the raw geospatial
--                                lookup, which answers NULL for a shop with no coordinates and is therefore not
--                                safe as an authority gate on its own. Its call sites are untouched.
--
-- No call site in the 21 asks about the owner. Every one of them asks about the shop's money, its penalties, its
-- insurance, its disputes or its commission account, so none is left behind with a comment explaining that it
-- means the owner. If a later door needs the owner's region it has a name for it.
--
-- THE NULL DECISION, STATED RATHER THAN INHERITED.
--
-- A shop with no coordinates resolves no region, and a shop whose OWNER has no stored region resolves none either.
-- WHAT PRODUCTION ACTUALLY HOLDS, measured rather than assumed: the 09:00 read on 2026-01-02 (reported 09:14)
-- found 7 merchants, all active and open, 6 with coordinates and 1 without - the merchant named "owner", owned by
-- the users row whose role is owner. The premise 749:335-338 was written on ("no region on any merchant or
-- captain") is therefore no longer the shape of production, and this header does not repeat it: the consequences
-- below land on ONE live shop today, and that shop is the platform owner's own.
-- The caveat that belongs with the number, because the number is one read: the run log recorded the result line and
-- not the SQL behind it, so the predicate is not preserved and is being re-measured with null latitude/longitude,
-- null-or-empty, total, live-and-open, and any geometry column. "1 of 7" is what was measured today; it is not a
-- standing fact about production, and this file does not freeze a single read into a premise.
-- (Nothing in the repo writes users.region_id for a MERCHANT account: the admin appointment path does write it, at
-- 000_baseline.sql:3884 and 1414:448, and no merchant path does.)
--
-- So a shop with no pin resolves NULL today and the country root after this file. That is a change on live shops,
-- today, and it runs in two directions at once, because the two things a call site does with the answer treat a
-- NULL differently:
--
--   * has_permission(perm, region) at 651:77 SKIPS the geographic gate when the region is NULL
--     ("IF p_region_id IS NOT NULL AND NOT _region_in_scope(...)") and then matches any grant row. A NULL is
--     therefore PERMISSIVE: an admin holding the permission anywhere could act on a shop nobody can place. After
--     this file the same call is made with the root region, which only a grant covering the root satisfies - a
--     country-level or unscoped grant still acts, and a grant scoped to one governorate no longer does.
--   * _region_in_scope(uid, region) at 358:29-31 returns FALSE for a NULL region, so the read predicates that use
--     it - the penalty list at 1404:561, the cash-settlement queue at 1174:513, the penalty list at 1339:344 and
--     the one at 1384:846 - DENY today for every shop with no pin. After this file they are called with the root
--     region, and an admin covering the root sees those rows.
--   * The doors in this change also require _admin_write_scope(region), which at 356:81-83 answers false for a NULL
--     region to everyone but the owner and a country admin. So those doors already refused a governorate admin
--     under NULL, and under the root they keep refusing him while admitting the country-level grant.
--
-- WHICH SHAPE EACH CONSEQUENCE BELONGS TO, because they are not the same change:
--
--   * SIX OF THE SEVEN _749_* RESOLVERS already end in RETURN public._ops_scope_region(v), so for the doors that
--     gate through them a NULL was ALREADY the root and this file changes nothing. Nothing switches on there. The
--     seventh, _749_post_remittance_commissions (749:2021), is not a region resolver at all: it returns jsonb and
--     passes _merchant_region(p_merchant) into _resolve_commission_rate, so its value moves with the shop's
--     coordinates like the direct call sites below - it is one of the five in the commission paragraph, not an
--     exception to it.
--   * THE DIRECT AUTHORITY CALL SITES pass the answer straight into has_permission, _admin_write_scope or
--     _region_in_scope. These are the ones that change, and they change today. The written bodies are 1174:387,
--     1174:513, 1324:91, 1339:207, 1339:344, 1384:672, 1384:846, 1404:385, 1404:485 and 1404:561; the LIVE bodies
--     of admin_settle_for_shop and admin_resolve_cash_dispute are 1174's with 1324's and 1405's splices applied, so
--     the call sites that exist in the database are the ones in those splice texts - 1405:86, 1405:111, 1405:142
--     and 1405:164 - and 1174:229 and 1339:404 are the superseded bodies those splices replace. All of them move.
--   * FOUR MORE CALL SITES ARE NOT AUTHORITY AT ALL and are counted in the commission paragraph below rather than
--     here: 749:2542, 749:2817, 749:2713 and 1227:282 pass the value into _resolve_grace_hours, so they belong to
--     the rate-and-grace consequence, not to this list.
--
-- In plain words: today an unknown shop is "any grant anywhere" to a door that gates on has_permission, and
-- "nobody" to a read that gates on _region_in_scope; after this file it is the country root to both.
--
--   * NARROWED: an admin whose grant is scoped to one governorate loses the authority he had on such a shop through
--     the NULL shortcut in has_permission. That was the defect: he could waive a penalty, settle a cash queue,
--     resolve a dispute or decide a settlement request on a shop nobody can place.
--   * WIDENED, and this is a disclosure change that must be read as one: the four read predicates that call
--     _region_in_scope - the cash settlement queue at 1174:513, the penalty lists at 1339:344, 1384:846 and
--     1404:561 - returned false for EVERYONE but the owner when the region was NULL, so today only the owner sees a
--     row of those lists for a coordinate-less shop. After this file every country-level admin sees them. That is
--     the right answer - a country admin should see every shop in his country, and today he cannot see one whose
--     pin is missing - but it is a widening in money operations on live shops and it is stated here rather than
--     left to be discovered.
-- The direction is right: if we cannot say where a shop is, only a country-level admin should govern its money. The
-- change that removes the case altogether is the one that gives every shop a pin.
--
-- ONE LIMIT IN THE FALLBACK, named because the header says "country" and the code says "oldest": _ops_scope_region
-- (361) picks ORDER BY created_at LIMIT 1 over the regions whose parent is NULL, so it answers the FIRST root, not
-- "the root of the shop's country". With one root - Egypt, today - those are the same thing. With two roots in one
-- database a coordinate-less shop in the second country would resolve the first country's root, and its own country
-- admins would be refused. Nothing breaks now; the divergence arrives with the second country, and it belongs to
-- _ops_scope_region rather than to this file.
--
-- It does NOT refuse, and that is deliberate. A refusal would switch settlement, penalties, insurance withdrawal and
-- cash disputes off for every live shop at once, which is the trade 749 already refused for the same reason. The
-- country root is this tree's existing meaning for an unknown region (361's _ops_scope_region), and the fallback
-- lives in one place - _shop_region_id's body, with the reason beside it - rather than in eight resolvers and
-- twelve doors where the next reader would have to reconstruct it.
--
-- WHAT THIS MIGRATION DOES NOT DO.
--   * It does not touch any door, resolver or splice. No body is re-issued, so no spliced body can be lost.
--   * It does not change _merchant_region_id, and therefore changes nothing for the functions that call it.
--   * It does not backfill merchants.latitude/longitude. A shop without coordinates stays country-level until
--     someone records where it is; inventing a point from the owner's address is the defect this file removes.
--   * It does not change has_permission, _admin_write_scope, _ops_scope_region or the root region.
--
-- THE COMMISSION-RATE AND GRACE CONSEQUENCE, NAMED RATHER THAN LEFT TO BE DERIVED.
--
-- Five of the 21 call sites pass the resolved region into a rate or a grace lookup rather than into an authority
-- check: _749_post_remittance_commissions (749:2021) into _resolve_commission_rate, and owner_decide_settlement_request
-- (749:2542), merchant_insurance_status (749:2713), admin_review_merchant_insurance_withdraw (749:2817) and
-- merchant_insurance_overview (1227:282) into _resolve_grace_hours. For a shop with no coordinates the value those
-- functions receive changes from NULL to the root region.
--
-- That matters because _resolve_commission_rate (749:545) treats a non-NULL region as a governorate override: it
-- normalises the region through _region_governorate_id and looks for commission_rates WHERE scope = 'governorate'
-- AND entity_id = that governorate. NULL skipped the lookup entirely; the root region does not, so a governorate
-- row keyed to the ROOT region would now match where none matched before, and a shop's commission could change
-- without any door being edited. _resolve_grace_hours takes p_region_id the same way, so a grace window can move
-- the same way.
--
-- WHAT I COULD NOT CHECK: no root-scoped governorate row exists in the CI seed (commission rules are seeded as
-- entity_type = 'account_type' with no region, .github/workflows/ci.yml), and that is not the same as none existing
-- in production. I could not read a production database from here. The question to settle before this lands is one
-- query, run by whoever holds the database:
--   SELECT scope, entity_type, entity_id FROM public.commission_rates
--    WHERE scope = 'governorate'
--      AND entity_id IN (SELECT r.id FROM public.regions r WHERE r.parent_region_id IS NULL);
-- and the same shape over the table _resolve_grace_hours reads. If both are empty the consequence is nil and this
-- note is the record of it; if either returns a row, that row is a rate or a grace window that starts applying to
-- every coordinate-less shop and needs a decision of its own.
--
-- BLAST RADIUS ON THE EXISTING TESTS, measured and not fixed here. supabase/tests/1339_admin_region_authority_test.sql
-- creates its shop at (30.00000000, 31.00000000) - a real Cairo point - and puts the shop in its fixture region by
-- setting the OWNER's users.region_id to rgA, a region with no polygon. Under this change that shop resolves the
-- real governorate containing (30, 31), not rgA, so that fixture's grants and assignments no longer cover it. The
-- same shape recurs wherever a fixture names a region through the owner. Those fixtures move to the shop's
-- coordinates (or to a NULL coordinate and the country rule) in the same change that lands this one; see the pull
-- request for the list and for what was run.
--
-- Number: 1449, printed by `python3 tool/check_migration_numbers.py --next-free origin/master` at this base
-- ("next free: 1449", highest on origin/master 1448). The tool does not count production's high-water, which git
-- does not hold, so the number is confirmed against the tree and the refs and not against the database.
--
-- No top-level BEGIN/COMMIT (the applier wraps the batch).
-- Rollback: supabase/rollback/1449_shop_region_authority_rollback.sql

-- ─── 1. the one name for the shop's authority region ────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._shop_region_id(p_merchant uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_region uuid;
BEGIN
  -- The shop's own coordinates, through the same resolver 356's admin_upsert_product gates with.
  SELECT public._point_region_id(m.latitude, m.longitude)
    INTO v_region
    FROM public.merchants m
   WHERE m.id = p_merchant;

  IF v_region IS NOT NULL THEN
    RETURN v_region;
  END IF;

  -- 1449: NO COORDINATES, OR A POINT OUTSIDE EVERY BOUNDARY. Deliberately COUNTRY-LEVEL, not a refusal and not
  -- the owner's stored region.
  --   * A refusal would switch every money door off for every shop with no pin, at once: one live shop today (the
  --     09:00 read found 6 of 7 merchants with coordinates) and every shop that goes live without one tomorrow,
  --     which is what the row requiring an address and a pin exists to stop.
  --   * The owner's region would answer "where the owner lives" again, which is the defect this file removes.
  --   * The root region is what this tree already calls an unknown region (361's _ops_scope_region), and it is
  --     covered only by the owner and by admins assigned to a root region with descendants scope - narrower than
  --     the "any grant row" a NULL would produce if it reached has_permission.
  -- When a shop does have coordinates this branch is never reached, which is the whole point of the change.
  RETURN public._ops_scope_region(NULL);
END;
$function$;
REVOKE ALL ON FUNCTION public._shop_region_id(uuid) FROM PUBLIC, anon, authenticated;

-- ─── 2. the old name answers the new question, so no call site can pick the owner by accident ────────────────────
CREATE OR REPLACE FUNCTION public._merchant_region(p_merchant uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 1449: this used to answer the OWNER's stored users.region_id (749:291). It now answers the SHOP's region, the
  -- same answer _merchant_region_id gives, through the one resolver that decides what happens when the shop has no
  -- coordinates. Kept under its old name on purpose: 21 live money and authority call sites read it, and a name
  -- that answers the right question is better than a rename that a later door can get wrong again.
  SELECT public._shop_region_id(p_merchant);
$function$;
REVOKE ALL ON FUNCTION public._merchant_region(uuid) FROM PUBLIC, anon, authenticated;

-- ─── 3. the owner's region, under a name that says so, called by nothing ────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._merchant_owner_region(p_merchant uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 1449: where the OWNER lives, not where the shop is. This is the body _merchant_region carried until this
  -- migration, kept because a future question may genuinely be about the owner - and named so that a reader who
  -- needs the shop does not land here. It is not an authority answer: no money door may gate on it.
  SELECT u.region_id
    FROM public.merchants m
    JOIN public.users u ON u.id = m.owner_user_id
   WHERE m.id = p_merchant;
$function$;
REVOKE ALL ON FUNCTION public._merchant_owner_region(uuid) FROM PUBLIC, anon, authenticated;

-- ─── 4. say which question each of the remaining names answers, where a reader will look ────────────────────────
COMMENT ON FUNCTION public._shop_region_id(uuid) IS
  '1449: the region a shop''s money belongs to, from the shop''s own coordinates. Country-level when the shop has no coordinates. The only answer an authority gate may use.';
COMMENT ON FUNCTION public._merchant_region(uuid) IS
  '1449: alias of _shop_region_id - the SHOP''s region, not the owner''s. Kept for the call sites written against it.';
COMMENT ON FUNCTION public._merchant_region_id(uuid) IS
  'The raw geospatial lookup (356): _point_region_id of the shop''s coordinates, NULL when the shop has none. Not an authority answer on its own - NULL reaching has_permission reads as any grant row. Use _shop_region_id to gate.';
COMMENT ON FUNCTION public._merchant_owner_region(uuid) IS
  '1449: where the shop''s OWNER lives (users.region_id). Not where the shop is, and not an authority answer.';

-- ─── 5. postcheck: the delegation, the refusal to read the owner, and the census ────────────────────────────────
--
-- THE CENSUS IS DERIVED, NOT NAMED. A named list in a postcheck is a second copy of a measurement, and this file's
-- first draft proved the cost: it named 16 functions and the tree holds 21 that resolve a shop region through
-- _merchant_region(. The two it missed were _direct_commission_post and _mwallet_post, whose live bodies are 749's
-- DO-block splices rather than CREATE OR REPLACE definitions, so a scan of written bodies does not see them. The
-- count below is read from pg_proc at apply time and printed, and the named array is only the set whose membership
-- matters: a door that loses the call fails, and the total cannot undercount what the database holds.
DO $post$
DECLARE
  v_src text;
  v_census integer;
  v_callers oid[];
  v_door text;
  v_doors text[] := ARRAY[
    'public.admin_waive_merchant_penalty(uuid,text)',
    'public.admin_uphold_merchant_penalty_appeal(uuid,text)',
    'public.admin_settle_for_shop(uuid,text)',
    'public.admin_settle_merchant_penalty(uuid,text)',
    'public.admin_decide_merchant_penalty(uuid,text,text)',
    'public.admin_list_merchant_penalties(text,integer)',
    'public.admin_resolve_cash_dispute(uuid,boolean,text)',
    'public.admin_list_cash_settlement_queue(text)',
    'public.owner_decide_settlement_request(uuid,text,text,text)',
    'public.admin_review_merchant_insurance_withdraw(uuid,boolean,text)',
    'public._749_obligation_region(uuid)',
    'public._749_order_debit_region(uuid)',
    'public._749_order_merchant_region(uuid)',
    'public._749_merchant_withdrawal_region(uuid)',
    'public._749_settlement_request_region(uuid)',
    'public._749_obligation_payer_region(uuid)',
    'public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)',
    'public.merchant_insurance_status(uuid)',
    'public.merchant_insurance_overview(uuid)',
    'public._direct_commission_post(uuid)',
    'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'
  ];
BEGIN
  IF to_regprocedure('public._shop_region_id(uuid)') IS NULL
     OR to_regprocedure('public._merchant_owner_region(uuid)') IS NULL THEN
    RAISE EXCEPTION '1449 postcheck: a resolver is missing';
  END IF;

  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public._shop_region_id(uuid)'::regprocedure) THEN
    RAISE EXCEPTION '1449 postcheck: _shop_region_id is not SECURITY DEFINER';
  END IF;
  IF has_function_privilege('anon', 'public._shop_region_id(uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public._shop_region_id(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1449 postcheck: a client role can execute the region resolver';
  END IF;

  -- _merchant_region delegates, and no longer reads the owner. Both halves are checked, because a body that
  -- delegates while keeping the users join would answer the shop only by accident of COALESCE order.
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public._merchant_region(uuid)'::regprocedure;
  IF position('_shop_region_id' IN v_src) = 0 THEN
    RAISE EXCEPTION '1449 postcheck: _merchant_region does not delegate to _shop_region_id';
  END IF;
  -- The read itself, not the word: this body's own comment says "users.region_id" to explain what it stopped
  -- doing, so a bare 'users' match would fire on the explanation rather than on the defect.
  IF position('owner_user_id' IN v_src) > 0 OR position('JOIN public.users' IN v_src) > 0 THEN
    RAISE EXCEPTION '1449 postcheck: _merchant_region still reads the owner';
  END IF;

  -- The fallback decision lives in the resolver's body, not only in this header.
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public._shop_region_id(uuid)'::regprocedure;
  IF position('_ops_scope_region' IN v_src) = 0 THEN
    RAISE EXCEPTION '1449 postcheck: _shop_region_id carries no decision for a shop without coordinates';
  END IF;
  IF position('_point_region_id' IN v_src) = 0 THEN
    RAISE EXCEPTION '1449 postcheck: _shop_region_id does not resolve the shop''s coordinates';
  END IF;

  -- THE CENSUS, derived. A body counts as a caller when it names _merchant_region( with no identifier character
  -- before it, so _749_order_merchant_region( - a different function that gates through the resolver - is not
  -- counted as a call to this one.
  SELECT count(*), coalesce(array_agg(p.oid), '{}'::oid[])
    INTO v_census, v_callers
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.prosrc ~ '(^|[^A-Za-z0-9_])_merchant_region\(';
  RAISE NOTICE '1449 postcheck: % public function(s) resolve a shop region through _merchant_region()', v_census;
  IF v_census < 21 THEN
    RAISE EXCEPTION '1449 postcheck: % functions call _merchant_region(, fewer than the 21 measured at this base - a door lost its region call, or this migration is applying to a chain older than its own', v_census;
  END IF;

  -- Every door and resolver whose authority this change moves must be inside the derived set. Membership is the
  -- assertion; the count above is the census, and neither is a restatement of the other.
  FOREACH v_door IN ARRAY v_doors LOOP
    IF to_regprocedure(v_door) IS NULL THEN
      RAISE EXCEPTION '1449 postcheck: % is missing - this migration does not drop functions', v_door;
    END IF;
    IF NOT (to_regprocedure(v_door) = ANY (v_callers)) THEN
      RAISE EXCEPTION '1449 postcheck: % no longer resolves a shop region through _merchant_region(', v_door;
    END IF;
  END LOOP;

  -- The one money door that gates through a resolver rather than calling the helper itself:
  -- admin_settle_customer_refund_from_merchant_insurance (1234:117) asks _749_order_merchant_region and then
  -- has_permission against the answer. IT HAS NO TEXTUAL ASSERTION HERE ON PURPOSE. Its body already carried
  -- that token before this migration, so a postcheck for it would be green on a tree without 1449 - an
  -- assertion that cannot fail, which is worse than none because it reads as coverage. What this change does to
  -- that door is behavioural: the resolver now answers the shop's region instead of the owner's. That is
  -- asserted where it can actually fail - the delegation line above, which is red without this file - and in
  -- supabase/tests/1449_shop_region_authority_test.sql section 8, which calls the door as a country admin whose
  -- grant is scoped to the shop's region and then to the other one.

  -- NOBODY READS THE OWNER. This is the derived form of "the owner's region is not an authority answer": the only
  -- place the owner resolver may appear in the database is its own definition, which does not name itself. A later
  -- migration that reaches for it from a door turns this red at apply time.
  IF EXISTS (SELECT 1
               FROM pg_proc p
               JOIN pg_namespace n ON n.oid = p.pronamespace
              WHERE n.nspname = 'public'
                AND p.prosrc ~ '(^|[^A-Za-z0-9_])_merchant_owner_region\(') THEN
    RAISE EXCEPTION '1449 postcheck: something calls _merchant_owner_region - the owner''s region is not an authority answer';
  END IF;
END $post$;
