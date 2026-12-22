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
-- WHY THIS IS NOT A CHECK-THEN-ACT. A guard that reads baskets and then writes can be defeated by a
-- basket created between the two statements. It cannot here: orders.merchant_id has a real foreign
-- key (000_baseline.sql:585), so inserting an order takes FOR KEY SHARE on the merchant row, and an
-- UPDATE that would change a key column takes FOR NO KEY UPDATE - the two conflict. Both existing
-- doors also take FOR UPDATE on the merchant row before the guard runs (1408's bodies), so the row
-- is held for the length of the transaction and no order can join the group underneath the check.
-- The trigger therefore runs while the merchant row is locked against the insert that would make it
-- wrong.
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

CREATE OR REPLACE FUNCTION public.merchants_fulfillment_change_cannot_strand()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_blocked jsonb;
BEGIN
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
