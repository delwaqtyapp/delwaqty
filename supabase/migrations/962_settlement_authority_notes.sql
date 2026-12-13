-- 962: the settlement authority gaps, written where the next person will meet them.
--
-- WHY
--   A review of who can settle a captain's money by hand (2026-12-06) found three
--   things that are not bugs to fix today but are traps to walk into tomorrow:
--   a permission check that cannot pass, a single point of failure on approval,
--   and a table that records that someone approved a payment without recording
--   the payment. None of them changes behaviour. Each one is now a comment on
--   the object it belongs to, so it is read at the moment someone edits that
--   object rather than in a report nobody reopens.
--
--   These are comments, not rules. Nothing here alters a function body, a
--   privilege, a policy or a row.
--
-- WHAT IT DOES NOT DO
--   * It does not add 'SETTLE' to the permission vocabulary. The check in
--     finalize_driver_earnings is decorative; making it live is a product
--     decision about who may settle, not a schema change.
--   * It does not grant a second approval permission, change the self-approval
--     rule, or add a payment reference anywhere.
--   * It does not touch the anon SELECT grant on platform_settlements, which
--     stays on the cleanup list.
--
-- ROLLBACK: supabase/rollback/962_settlement_authority_notes_rollback.sql
--   clears the same comments and asserts they are gone.
--
-- Idempotent. COMMENT ON replaces, so a second run is a no-op. No top-level
-- BEGIN/COMMIT. Fails loudly if an object it names is missing or its signature
-- has moved, because COMMENT ON raises on an unknown object.

COMMENT ON FUNCTION public.has_permission(text, uuid, uuid) IS
  'Permission gate. p_permission must be a member of the permission vocabulary '
  '(_valid_permission); a name the vocabulary does not carry returns false '
  'before any grant is consulted, so a caller that tests a permission nobody '
  'can hold is owner-only in effect while reading as if it were not. Known '
  'instance, 2026-12-06: finalize_driver_earnings tests SETTLE, which is not in '
  'the vocabulary, so its "owner or SETTLE holder" gate means "owner". When a '
  'caller tests a permission here, check the name is one the vocabulary carries '
  'rather than adding the name to the vocabulary to satisfy the caller.';

COMMENT ON FUNCTION public.finalize_driver_earnings(timestamp with time zone) IS
  'Driver earnings payout. Creates one pending platform_settlements row per '
  'captain holding unlinked computed commissions, and stamps each with the '
  'caller as admin_id. Gate: owner, or has_permission(SETTLE), which cannot '
  'pass because SETTLE is not in the permission vocabulary, so in practice the '
  'owner only. The NULL-uid branch is documented as the trusted service_role / '
  'pg_cron path and cannot work: it inserts admin_id = auth.uid() into a NOT '
  'NULL column with no default, so a system call raises 23502 on the first '
  'captain with a payout, while an empty period returns ok with reason '
  'NO_PENDING and looks healthy. No pg_cron job calls this function today. It '
  'writes no audit row, and every row it creates carries reference = '
  'driver-settlement, a constant, so nothing links the row to the transfer that '
  'pays it. Its rows can only be approved by someone other than their creator: '
  'approve_settlement_request refuses when admin_id = auth.uid().';

COMMENT ON FUNCTION public.approve_settlement_request(uuid) IS
  'Settlement approval. Owner, or a holder of FINANCIAL_SETTLEMENT_APPROVE '
  'scoped to the settlement region. Refuses when admin_id = auth.uid(), so the '
  'person who created a settlement can never approve it; because '
  'finalize_driver_earnings stamps its rows with the owner, every driver payout '
  'needs a second human who holds that grant. On prod at 2026-12-06 exactly one '
  'active admin held it, scoped to one region: lose that grant or that person '
  'and driver payouts sit in pending with no second approver. Writes '
  'SETTLEMENT_APPROVED to activity_logs and audit_log with the actor and amount.';

COMMENT ON FUNCTION public.reject_settlement_request(uuid, text) IS
  'Settlement rejection. Owner only, which makes the owner the single person '
  'who can reject a settlement, including one they created. Writes '
  'SETTLEMENT_REJECTED to activity_logs and audit_log with the actor, amount '
  'and reason.';

COMMENT ON FUNCTION public.submit_settlement_request(numeric, text, text, text, text) IS
  'Admin settlement request. The gate is is_admin() only, and the region is '
  'taken from the admin''s admin_region_assignments row. Amount, reference and '
  'proof_path are caller-supplied and unvalidated here. A request whose region '
  'is outside the region an approver''s FINANCIAL_SETTLEMENT_APPROVE grant '
  'covers cannot be approved by that delegate, because approve_settlement_request '
  'scopes the grant to the settlement region; only the owner can approve it. '
  'That is a dead end that looks like a queue, and it is worth checking the '
  'region before an admin files a request.';

COMMENT ON TABLE public.platform_settlements IS
  'Settlement rows. A row records who created it (admin_id), who reviewed it '
  '(reviewed_by, reviewed_at, rejection_reason) and what it is for (amount, '
  'currency, payment_method, message). It does not record the payment: '
  'reference is a caller-supplied or constant string (driver payouts use '
  'driver-settlement), proof_path is normally NULL, and no function ever '
  'updates reference after insert. approve_settlement_request and '
  'reject_settlement_request write audit rows; finalize_driver_earnings writes '
  'none, so creating a payout leaves only the row itself. Read together: this '
  'table can show that someone was owed and that someone approved, and cannot '
  'show that anyone was paid. anon holds SELECT here with no policy that can '
  'pass (both branches need an admin uid), so it reads nothing today; that is a '
  'deny by policy, not by grant, and should not be relied on.';

-- ───────────────────── postcheck ─────────────────────────────────────────
DO $post$
DECLARE
  v_hp text := obj_description('public.has_permission(text,uuid,uuid)'::regprocedure, 'pg_proc');
  v_fd text := obj_description('public.finalize_driver_earnings(timestamp with time zone)'::regprocedure, 'pg_proc');
  v_ap text := obj_description('public.approve_settlement_request(uuid)'::regprocedure, 'pg_proc');
  v_rj text := obj_description('public.reject_settlement_request(uuid,text)'::regprocedure, 'pg_proc');
  v_sb text := obj_description('public.submit_settlement_request(numeric,text,text,text,text)'::regprocedure, 'pg_proc');
  v_tb text := obj_description('public.platform_settlements'::regclass, 'pg_class');
BEGIN
  IF v_hp IS NULL OR position('vocabulary' IN v_hp) = 0 THEN
    RAISE EXCEPTION '962 postcheck: has_permission did not take its comment';
  END IF;
  IF v_fd IS NULL OR position('driver-settlement' IN v_fd) = 0 THEN
    RAISE EXCEPTION '962 postcheck: finalize_driver_earnings did not take its comment';
  END IF;
  IF v_ap IS NULL OR position('FINANCIAL_SETTLEMENT_APPROVE' IN v_ap) = 0 THEN
    RAISE EXCEPTION '962 postcheck: approve_settlement_request did not take its comment';
  END IF;
  IF v_rj IS NULL OR position('Owner only' IN v_rj) = 0 THEN
    RAISE EXCEPTION '962 postcheck: reject_settlement_request did not take its comment';
  END IF;
  IF v_sb IS NULL OR position('dead end' IN v_sb) = 0 THEN
    RAISE EXCEPTION '962 postcheck: submit_settlement_request did not take its comment';
  END IF;
  IF v_tb IS NULL OR position('cannot show that anyone was paid' IN v_tb) = 0 THEN
    RAISE EXCEPTION '962 postcheck: platform_settlements did not take its comment';
  END IF;
  RAISE NOTICE '962 postcheck: OK';
END
$post$;
