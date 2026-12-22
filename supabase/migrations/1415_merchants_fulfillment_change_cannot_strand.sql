-- 1415: the third door - a direct admin PATCH cannot flip fulfillment_type and strand a basket.
--
-- THE DEFECT. 1408 guards two doors and its header says "WHERE THE DOORS ARE, measured rather than
-- assumed". There is a third, found by the security reviewer at a0c1ef9f, and 1408's enumeration
-- misses it. An authenticated admin can flip fulfillment_type through the table itself:
--   * GRANT UPDATE ON TABLE public.merchants TO authenticated (000_baseline.sql:21877), which 449
--     keeps on purpose: "the only direct writer is the admin status UPDATE. Keep UPDATE."
--   * policy "merchants admin update" (356:243) allows MERCHANT_EDIT plus write scope to update a
--     merchant row directly.
--   * 673's merchants_guard_sensitive_fields refuses a direct fulfillment_type change only for a
--     caller that is not an admin - the block sits under `current_user in ('authenticated','anon')
--     and not public.is_admin()` (673:116), and the fulfillment_type refusal is inside it (:162).
-- So PATCH /rest/v1/merchants with fulfillment_type=shipping from an admin account strands exactly
-- the basket 1408 exists to protect. 1408 was a strict improvement - the reported path is guarded -
-- but its title is not yet true of the table.
--
-- WHY THE GUARD GOES IN A TRIGGER. A rule enforced in two RPCs and one trigger is the arrangement
-- that produced three doors. The trigger is the one place every write passes through: the combined
-- save, the type setter, and any future caller including a direct PATCH. The two RPCs keep their
-- jsonb refusal because a screen reads it; this file does not touch them.
--
-- WHY THIS IS NOT A CHECK-THEN-ACT, AND WHAT IT TOOK TO MAKE THAT TRUE. A guard that reads baskets and
-- then writes can be defeated by a basket created between the two statements. The first version of this
-- file claimed it could not be, and the claim was wrong in two ways. orders.merchant_id has a real foreign
-- key (000_baseline.sql:585), so an order insert takes FOR KEY SHARE on the merchant row - but an UPDATE
-- that touches only fulfillment_type is not a key-column update, so it takes FOR NO KEY UPDATE, and FOR NO
-- KEY UPDATE does NOT conflict with FOR KEY SHARE. That compatibility is exactly why foreign keys do not
-- block ordinary parent updates. The conflicting pair is FOR KEY SHARE against FOR UPDATE. So on the direct
-- PATCH path - the only path this file adds - a create_order could insert an order for this merchant while
-- the flip was in flight, and the basket would land between the helper's read and the commit: the stranding
-- this trigger exists to prevent.
--
-- 1408's two RPCs never had that problem, which is why nobody noticed: their bodies take
-- SELECT ... INTO v_old FROM public.merchants WHERE id = p_merchant_id FOR UPDATE before the guard runs
-- (1408:243 and 1408:337), and FOR UPDATE does conflict with the insert's FOR KEY SHARE. The RPC path is
-- serialised and the direct-PATCH path was not. So the trigger takes the same lock itself, as its first
-- statement: PERFORM 1 FROM public.merchants WHERE id = NEW.id FOR UPDATE. The row is already locked by the
-- UPDATE that fired the trigger; this upgrades that lock to the one that blocks a concurrent insert until
-- commit, so the direct PATCH is serialised exactly the way the RPCs already were. The trigger fires only on
-- UPDATE OF fulfillment_type, so the lock is taken only on updates that name the column.
--
-- THE RULE IS 1408'S, CALLED RATHER THAN COPIED. public._fulfillment_open_baskets(uuid) is the one
-- definition of "a basket this store is in that can still take another store": a checkout group
-- with at least one order from this merchant, still inside create_order's 30-minute window. The
-- trigger calls it, so the rule cannot drift between the doors and the table. Only delivery ->
-- shipping is refused, because only that direction can invalidate a group; shipping -> delivery
-- only ever makes one valid.
--
-- SECURITY DEFINER, AND WHY. The helper is executable by service_role alone (1408 revokes it from
-- PUBLIC, anon and authenticated). A trigger function runs as its caller, so a direct PATCH by an
-- authenticated admin would fail on the helper's EXECUTE check rather than on the rule. This
-- function runs as its owner instead, which is the only way the same rule can be applied to a
-- caller the helper is not granted to.
--
-- WHAT THIS DOES NOT DO. It does not revoke the UPDATE grant, does not narrow the policy, and does
-- not touch 673's block list: the admin status update 449 protects still works, and every other
-- sensitive-field rule 673 enforces is unchanged. It adds one refusal on one column change.

-- WHY THE REFUSAL CARRIES NO STORE NAMES. The helper's payload is not the trigger's alone: 1408's two RPCs
-- return it whole to the client, and this trigger's RAISE goes to the client AND to the Postgres log, which is
-- read by more people than the screen is. Until this file, the payload named every store in the basket -
-- merchant_id and merchant_name - so an admin scoped to one store learned which other merchants shared a
-- basket, for a refusal that has nothing to do with it. That is not new with the trigger; 1408 has done it
-- since it landed. It is fixed here, in the one place that produces the payload, so both doors and the trigger
-- change together and a reader cannot find a redacted refusal beside a leaking RPC and conclude the payload was
-- reviewed. What is left is the group, its start, and how many OTHER stores are in it: enough to act on, and
-- nothing about who they are. Identity inside the caller's scope would be better still, but the helper is
-- SECURITY DEFINER and takes a merchant id rather than a caller, so that scope would have to be passed in -
-- more than this patch should carry.
--
-- THIS FILE CHANGES A SHAPE THAT 1408 DOCUMENTS, AND 1408 CANNOT BE CORRECTED. 1408 is applied, so its
-- header keeps a sentence that is now false:
--   1408:47  "EACH BLOCKED BASKET CARRIES THE STORE NAMES, not only ids: the dialog shows this list before
--             the admin gives up, and a refusal with a list of uuids is a refusal nobody can act on. One
--             entry per basket: checkout_group_id, started_at, stores[{merchant_id, merchant_name}]."
-- Every word of that was true when it was written and none of it is true after this file: a blocked basket
-- carries checkout_group_id, started_at and other_stores, and no stores array at all. The reason is not
-- recorded there either - 1408:22-30 describes the refusal envelope without describing what a basket holds,
-- which is why the stale sentence is the only place a reader would look. A reader who opens 1408 for the
-- payload shape will get it from the file that used to produce it, so the correction lives here, in the
-- migration that moved it, and the ledger carries it too. The rule is the repo's own: a delivered version is
-- superseded, never swapped, and an applied migration is not edited, not even a comment.
--
-- AND THE CLIENT HALF LANDED FIRST, WHICH IS A GAP THIS FILE NAMES RATHER THAN PRETENDS AWAY. e7f66417c on
-- 22 December 2026 is #2087: the admin dialog and its Dart tests, merged before this migration. It renders the
-- count from other_stores, and until this file lands it falls back to the 1408 payload that is still on master -
-- reading merchant_id only and NEVER merchant_name, and counting distinct merchants other than the refused one
-- so both shapes produce the same number for the same basket. That last clause is the one that decides what this
-- gap is: a fallback that read the names would have kept the disclosure alive on the client after the server
-- stopped sending it, and this one cannot, because it never looks at the field. So between e7f66417c and this
-- migration an admin who hits the refusal reads ids and a count instead of names: a display problem, bounded,
-- not a disclosure.
--
-- The gap closes when this migration lands, and this paragraph is to be removed in the same change that removes
-- it. A note that stays after the thing it describes is fixed is how a file accumulates lies. The database change
-- and the screen that reads it are still one change - the merge order split them, and the honest record of a
-- split is a sentence naming both commits, not a claim that the pair moved together when it did not.
--
-- AND THE BOUNDARY, WHICH IS THE SAME FUNCTION. Two predicates answer "is this group still open", written a
-- month apart in different files: create_order raises CHECKOUT_GROUP_EXPIRED on `v_group_oldest < now() - 30
-- minutes` (673:228-231), so a group exactly thirty minutes old is still joinable, and 1408's helper kept a
-- group on `min(o.created_at) > now() - 30 minutes`, so that same group was not a basket here. At that instant
-- the guard missed a basket the door still accepts - the stranding 1408 exists to prevent, one instant wide.
-- The two predicates are one rule read from opposite sides, so they are pinned as a pair in this file's test:
-- a test of the guard alone passes on a guard that is wrong. `>` becomes `>=` here, in the same replacement
-- that redacts the payload, because two migrations replacing one function means whichever lands second silently
-- undoes the other.

CREATE OR REPLACE FUNCTION public._fulfillment_open_baskets(
  p_merchant_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT coalesce(jsonb_agg(basket ORDER BY started_at), '[]'::jsonb)
    FROM (
      SELECT min(o.created_at) AS started_at,
             jsonb_build_object(
               'checkout_group_id', o.checkout_group_id,
               'started_at', min(o.created_at),
               -- 1415: a COUNT, not a list. Identity of the other stores is not this refusal's business.
               'other_stores', count(DISTINCT o.merchant_id) FILTER (WHERE o.merchant_id IS DISTINCT FROM p_merchant_id)
             ) AS basket
        FROM public.orders o
       WHERE o.checkout_group_id IN (
               SELECT s.checkout_group_id
                 FROM public.orders s
                WHERE s.merchant_id = p_merchant_id
                  AND s.checkout_group_id IS NOT NULL)
       GROUP BY o.checkout_group_id
      -- 1415: >= rather than >, so a group exactly thirty minutes old is still a basket here, because
      -- create_order still lets a store join it.
      HAVING min(o.created_at) >= now() - interval '30 minutes'
    ) open_baskets;
$function$;

REVOKE ALL ON FUNCTION public._fulfillment_open_baskets(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._fulfillment_open_baskets(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.merchants_fulfillment_change_cannot_strand()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_blocked jsonb;
BEGIN
  -- The lock that makes this guard not a check-then-act. A non-key UPDATE holds FOR NO KEY UPDATE, which
  -- does not conflict with the FOR KEY SHARE an order insert takes; FOR UPDATE does. Taking it here blocks
  -- a concurrent order insert until this transaction commits, so nothing can join the group underneath the
  -- read below. 1408's RPCs do the same thing before their guard; this is the direct-PATCH path catching up.
  PERFORM 1 FROM public.merchants WHERE id = NEW.id FOR UPDATE;

  IF NEW.fulfillment_type IS NOT DISTINCT FROM OLD.fulfillment_type THEN
    RETURN NEW;
  END IF;
  IF NOT (OLD.fulfillment_type = 'delivery' AND NEW.fulfillment_type = 'shipping') THEN
    RETURN NEW;
  END IF;

  v_blocked := public._fulfillment_open_baskets(NEW.id);
  IF jsonb_array_length(v_blocked) > 0 THEN
    RAISE EXCEPTION 'FULFILLMENT_CHANGE_BLOCKED: % has a basket mid-checkout, so it cannot move to shipping. Blocked: %',
      NEW.id, v_blocked
      USING ERRCODE = '23514',
            HINT = 'Retry once the basket has committed or expired; a committed order cannot be invalidated by a configuration change.';
  END IF;
  RETURN NEW;
END
$function$;

REVOKE ALL ON FUNCTION public.merchants_fulfillment_change_cannot_strand() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_merchants_fulfillment_change_cannot_strand ON public.merchants;
CREATE TRIGGER trg_merchants_fulfillment_change_cannot_strand
  BEFORE UPDATE OF fulfillment_type ON public.merchants
  FOR EACH ROW
  EXECUTE FUNCTION public.merchants_fulfillment_change_cannot_strand();

COMMENT ON FUNCTION public.merchants_fulfillment_change_cannot_strand() IS
  '1415: refuses delivery -> shipping on a merchant that has a basket mid-checkout, on every write path including a direct PATCH. The rule is 1408''s helper, called rather than copied.';
