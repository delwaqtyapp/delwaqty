-- Rollback for migration 920: the captain's charge dispute.
--
-- What this removes: the four RPCs, the two guard functions, the triggers, the
-- policy and the table. What it restores: 853's admin_insurance_queue, byte for
-- byte, because 920 replaced it to add the disputes section.
--
-- What it deliberately leaves: the money, and the record that says which charges
-- that money already paid back (public.insurance_charge_refunds). A disputed charge is a
-- driver_insurance_ledger row from 749 that this feature only read; a refund an
-- owner already posted is an insurance_adjustments row and an 'adjust' ledger row
-- from 855. Uninstalling the dispute does not un-post a refund the owner decided
-- to pay, and this rollback touches neither table.
--
-- The cost, said plainly: a dispute row is a captain's complaint, and dropping
-- the table loses the complaints. That is what uninstalling the feature means
-- here; the ledger row survives, so the same charge can be disputed again if the
-- feature comes back. Nothing that records money is lost.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

DROP FUNCTION IF EXISTS public.captain_insurance_charges(integer);
DROP FUNCTION IF EXISTS public.captain_withdraw_insurance_charge_dispute(bigint);
DROP FUNCTION IF EXISTS public.owner_resolve_insurance_charge_dispute(bigint, boolean, text, text);
DROP FUNCTION IF EXISTS public.captain_dispute_insurance_charge(bigint, text);

-- The table's own triggers and policy go with it. What does NOT go is
-- insurance_charge_refunds: one row per charge a dispute has refunded. Dropping
-- it would forget which charges were already paid back, and after a reinstall
-- the captain could file the same charge again and collect a second full refund
-- through 855's owner correction. The complaints are the argument and they go
-- with the feature; the payment record stays, because a rollback has to restore
-- the state that stops the next bad thing, not only the state that looks like
-- the original. It carries no foreign key into this table for that reason.
DROP TABLE IF EXISTS public.insurance_charge_disputes;

-- The notifications this feature created go too. Their idempotency keys carry
-- the dispute id, and dropping the table restarts the identity sequence: leave
-- them behind and a reinstall reuses an id whose notification already exists, so
-- ON CONFLICT (idempotency_key) DO NOTHING swallows a real filing for a
-- different captain's charge. A notification nobody receives is worse than a
-- notification with no dispute behind it.
DELETE FROM public.notifications WHERE idempotency_key LIKE 'insurance-dispute%';

DROP FUNCTION IF EXISTS public._trg_insurance_charge_disputes_guard();
DROP FUNCTION IF EXISTS public._trg_insurance_charge_disputes_no_truncate();

-- ─── 853's queue, restored ────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_insurance_queue()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_top jsonb; v_set jsonb; v_wd jsonb; v_short jsonb; v_tot jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at'), '[]'::jsonb) INTO v_top FROM (
    SELECT jsonb_build_object('id', t.id, 'party', 'driver', 'name', d.full_name, 'amount', t.amount,
      'reference', t.reference, 'proof_path', t.proof_path, 'created_at', t.created_at) AS x
      FROM public.driver_insurance_topups t JOIN public.drivers d ON d.id = t.driver_id WHERE t.status = 'pending'
    UNION ALL
    SELECT jsonb_build_object('id', t.id, 'party', 'merchant', 'name', m.name, 'amount', t.amount,
      'reference', t.reference, 'proof_path', t.proof_path, 'created_at', t.created_at)
      FROM public.merchant_insurance_topups t JOIN public.merchants m ON m.id = t.merchant_id WHERE t.status = 'pending') s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at'), '[]'::jsonb) INTO v_set FROM (
    SELECT jsonb_build_object('id', r.id, 'party', r.requester_type,
      'name', CASE WHEN r.requester_type = 'driver' THEN (SELECT full_name FROM public.drivers WHERE id = r.requester_id)
                   ELSE (SELECT name FROM public.merchants WHERE id = r.requester_id) END,
      'amount', r.amount, 'requested_at', r.requested_at, 'requested_time', r.requested_time,
      'payout_account_number', r.payout_account_number, 'created_at', r.created_at) AS x
      FROM public.settlement_requests r WHERE r.status = 'pending') s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at'), '[]'::jsonb) INTO v_wd FROM (
    SELECT jsonb_build_object('id', w.id, 'party', 'driver', 'name', d.full_name, 'amount', w.amount,
      'promised', sr.promised_transfer_window, 'payout_account_number', sr.payout_account_number,
      'created_at', w.created_at) AS x
      FROM public.driver_insurance_withdrawals w JOIN public.drivers d ON d.id = w.driver_id
      LEFT JOIN public.settlement_requests sr ON sr.id = w.settlement_request_id WHERE w.status = 'pending'
    UNION ALL
    SELECT jsonb_build_object('id', w.id, 'party', 'merchant', 'name', m.name, 'amount', w.amount,
      'promised', sr.promised_transfer_window, 'payout_account_number', sr.payout_account_number,
      'created_at', w.created_at)
      FROM public.merchant_insurance_withdrawals w JOIN public.merchants m ON m.id = w.merchant_id
      LEFT JOIN public.settlement_requests sr ON sr.id = w.settlement_request_id WHERE w.status = 'pending') s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'day' DESC), '[]'::jsonb) INTO v_short FROM (
    SELECT jsonb_build_object('day', day, 'assignments', sum(assignments), 'uncovered_amount', sum(uncovered_amount)) AS x
      FROM public.driver_insurance_shortfall_daily WHERE day >= now() - interval '14 days' GROUP BY day) s;
  v_tot := public._platform_feature_holdings('insurance');
  RETURN jsonb_build_object('ok', true, 'enabled', public._insurance_enabled(),
    'is_owner', public._is_owner_uid(auth.uid()),
    'topups', v_top, 'settlement_requests', v_set, 'withdrawals', v_wd,
    'uncovered_daily', v_short, 'holdings', v_tot);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_insurance_queue() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_insurance_queue() TO authenticated;
