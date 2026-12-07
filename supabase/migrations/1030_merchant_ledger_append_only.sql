-- 1030_merchant_ledger_append_only.sql
--
-- WHAT THIS IS
--   public.merchant_ledger is where a merchant's balance lives: every credit and debit that decides
--   what he is owed and what he has been paid. Nothing in the schema refused a delete on it. This file
--   makes an accident a decision: a BEFORE DELETE row trigger and a BEFORE TRUNCATE statement trigger
--   raise by name, DELETE and TRUNCATE are revoked from every role except the table's owner, and the
--   one place that deletes from the table on purpose - 726's demo-shop purge - announces itself in a
--   transaction-local setting that names the merchant, so the guard allows exactly that shop's rows and
--   takes no table lock to do it.
--
-- WHY THIS TABLE AND NOT ANOTHER
--   The asymmetry was backwards. platform_settlements, a remittance ledger the merchant payout path
--   never touches, got two guards in 1027 and 1028. merchant_ledger is the ledger a merchant would
--   care about, and until this file nothing refused anything on it: a deleted debit row silently
--   restores a balance, and a deleted credit row silently removes money he was owed, with no record
--   that either happened.
--
-- THE ONE DECIDED EXCEPTION
--   726's admin_purge_demo_merchant removes a demo shop completely on the owner's decision, and it
--   deletes that shop's ledger rows as part of it. It is the only delete path in the tree. This file
--   re-emits its body so the exception is announced in a transaction-local setting that names the
--   merchant, and the guard allows a delete only for rows of the merchant it names. The purge's own
--   guards are untouched: owner only, demo flag, exact confirm name, no live orders, no approved
--   payout, no wallet movement.
--
--   WHY A SETTING AND NOT ALTER TABLE ... DISABLE TRIGGER, which is what this file did first.
--   Disabling a trigger requires ACCESS EXCLUSIVE on merchant_ledger, and an ALTER TABLE lock is held
--   until the transaction commits - which for this purge is the whole purge, dozens of statements
--   across a dozen tables. For that entire window no other transaction could read, write or approve a
--   payout against the ledger, so one demo cleanup would stall every other merchant's money behind a
--   lock proportional to the table rather than to the rows being deleted. A transaction-local setting
--   takes no lock, names one merchant, cannot outlive the transaction that set it, and is cleared
--   immediately after the statement that uses it, so a later delete in the same transaction is
--   refused as usual. The trigger is never disabled, so there is no window in which it is off.
--
--   The proof that the exception still works is 726's own test, case D, which purges a demo shop
--   holding a ledger row and asserts the row is gone. It runs in the same harness as this file, so if
--   this re-emission ever loses the setting, that test goes red rather than the purge failing in
--   production. This file's own test proves the other half: the setting is scoped, so naming one
--   merchant does not let another merchant's rows go.
--
-- TWO SITUATIONS, TWO MESSAGES
--   A ledger row with an order_id records the money for a named order; a row without one is a payout
--   debit or a manual adjustment. The remedies differ, so the trigger reads the row it is refusing: an
--   order-linked entry says which order's record it changes, and a standalone entry says plainly that
--   nothing depends on it and that the refusal is a policy. Both give the deliberate statement, for
--   the reason 1028's header gives: disabling a trigger requires table ownership, an owner can
--   already drop it, and a guard that hides its own escape hatch only makes the honest path harder
--   than the dishonest one.
--
-- WHO OWNS admin_purge_demo_merchant FROM HERE ON
--   This file carries the authoritative body of public.admin_purge_demo_merchant. 726's copy is
--   historical: it is applied, its text is what it was, and it is left exactly as written - but anyone
--   reading it in six months is reading superseded text, because the function that runs is the one
--   below. The pin pair names the change: this file refuses to re-emit a body whose md5(prosrc) is not
--   37d0d6124089e4eb7805340521d4a167, and its postcheck asserts the body it installed is
--   3ca8e20b9e29817d279e4e6ddd2607a3. The difference between those two hashes is the guard's setting
--   check and the set_config pair around the ledger delete, and nothing else.
--
-- WHAT A PIN CANNOT SEE, WHICH IS WHY THIS FILE ALSO CHECKS THE CATALOG
--   A body hash answers one question: is this the body I reviewed. It cannot answer whether that body
--   can run in this database, because a reference inside a plpgsql body resolves when the branch
--   executes, not when the function is created. A column or a function that only one branch touches
--   can be missing here while the hash matches exactly, and the defect then waits for the second use
--   of the feature. That is the shape of the 1026/1015 pair in this batch: a rebuilt body that would
--   build green and raise undefined_column on the first undo of a netted return. So the pins above are
--   paired with checks that ask the catalog directly - to_regprocedure for the functions this file
--   calls, pg_attribute for the column the purge writes - and a file that only asks the first question
--   is blind to the whole class.
--
-- NOT IN THIS FILE
--   The 2dp scale of merchant_ledger.amount and merchant_payout_requests.amount. Measured as a defect
--   on a local harness - merchant_request_payout accepts 10.0055 and stores it at scale 4, while the
--   wallet top-up path in 533:467 rounds before writing - and now carried by 1032, which records
--   production's counts and refuses a fractional row rather than rounding one.
--
-- GRANT STATE THIS FILE LEAVES, AND WHY THE APPEND-ONLY CLAIM IS TRUE
--   DELETE and TRUNCATE are revoked from every role except the table's owner: PUBLIC, anon,
--   authenticated and service_role. The only path that deletes from this table is
--   726's admin_purge_demo_merchant, which is SECURITY DEFINER, so a caller needs EXECUTE on that
--   function and not DELETE on the table. That is what makes the setting in the trigger a scoped
--   exception rather than a second door: setting it is useless without DELETE, and the only role that
--   holds DELETE is the owner, which could disable the trigger anyway.
--
--   So the claim this file makes is exact: merchant_ledger is append-only against every role that
--   reaches it through the app or the API, and the single exception is one named function whose own
--   guards decide when it may run. The owner role is not constrained by a trigger it can drop, and
--   this header does not pretend otherwise.

--
--   THE TRIGGERS ARE ENABLE ALWAYS, SO REPLICA MODE DOES NOT BYPASS THEM
--   A trigger in the default state does not fire when the session sets
--   session_replication_role = replica, and that bypass leaves no catalog change and no WAL record:
--   the table would look guarded and accept a delete. All three triggers are therefore ENABLE ALWAYS,
--   which makes the guard a property of the table rather than of the session's role. The trade-off is
--   stated because it has a victim: a logical-replication subscriber applying a DELETE or an UPDATE to
--   this table is refused too, and its apply worker stops on it. That is the intent - a replicated
--   deletion of a merchant's money record is still a deletion - but a subscriber has to be told before
--   it is set up, not after it stops.

CREATE OR REPLACE FUNCTION public.merchant_ledger_refuse_delete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_desc text;
BEGIN
  IF TG_OP = 'TRUNCATE' THEN
    RAISE EXCEPTION 'merchant_ledger cannot be truncated: it is the record of what every merchant is owed and has been paid, and a truncate would remove all of it at once. If this is a deliberate reset of a database nobody depends on, disable the trigger first: ALTER TABLE public.merchant_ledger DISABLE TRIGGER merchant_ledger_no_truncate;'
      USING ERRCODE = 'restrict_violation';
  END IF;

  -- The demo purge is the one decided exception, and it announces itself in a transaction-local
  -- setting that names the merchant it is removing. This is what replaced an ALTER TABLE ... DISABLE
  -- TRIGGER around the purge's ledger delete: that statement takes ACCESS EXCLUSIVE on this table and
  -- holds it until the purge's transaction commits, so for the whole purge no other transaction could
  -- read, write or approve a payout against the ledger. A demo cleanup would stall every other
  -- merchant's money. The setting takes no lock, names one merchant, cannot outlive the transaction
  -- that set it, and is cleared immediately after the one statement that uses it.
  IF current_setting('delwaqty.merchant_ledger_purge', true) = OLD.merchant_id::text THEN
    RETURN OLD;
  END IF;

  v_desc := format('entry %s (merchant %s, %s %s)', OLD.id, OLD.merchant_id, OLD.amount, COALESCE(OLD.currency, 'EGP'));

  IF OLD.order_id IS NOT NULL THEN
    RAISE EXCEPTION '% cannot be deleted: it records the money for order %, and deleting it changes what that order paid the merchant. Correct it with a reversing entry. If it genuinely must go, disable the trigger deliberately first: ALTER TABLE public.merchant_ledger DISABLE TRIGGER merchant_ledger_no_delete;',
      v_desc, OLD.order_id
      USING ERRCODE = 'restrict_violation';
  END IF;

  RAISE EXCEPTION '% cannot be deleted. Nothing else depends on it: this refusal is a policy and not a constraint. merchant_ledger is a merchant''s balance, and a delete is never the right instrument for correcting a money record, even one nothing points at; the right instrument is a reversing entry. If you have decided this row should never have existed, disable the trigger deliberately first: ALTER TABLE public.merchant_ledger DISABLE TRIGGER merchant_ledger_no_delete;',
    v_desc
    USING ERRCODE = 'restrict_violation';
END;
$function$;

REVOKE ALL ON FUNCTION public.merchant_ledger_refuse_delete() FROM PUBLIC;

-- UPDATE is the third way to change a row, and until this arm existed the append-only claim covered
-- the other two. The gap was real even though nothing used it: UPDATE on this table was revoked from
-- nobody, and it was closed only because no role held the grant and no function in the tree issued the
-- statement. That is a property of the code at one moment, not a constraint on the table, and the next
-- session that holds the grant - including a migration pass, which runs as the owner - would have
-- found an editable ledger. So the table now refuses the operation itself.
CREATE OR REPLACE FUNCTION public.merchant_ledger_refuse_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_desc text;
BEGIN
  v_desc := format('entry %s (merchant %s, %s %s)', OLD.id, OLD.merchant_id, OLD.amount, COALESCE(OLD.currency, 'EGP'));

  IF NEW.amount IS DISTINCT FROM OLD.amount OR NEW.currency IS DISTINCT FROM OLD.currency THEN
    RAISE EXCEPTION '% cannot have its amount or currency changed: it is the record of what a merchant is owed and has been paid, and editing it in place changes the balance with no trace of the change. Correct it with a reversing entry. If this is a deliberate repair of a database nobody depends on, disable the trigger first: ALTER TABLE public.merchant_ledger DISABLE TRIGGER merchant_ledger_no_update;',
      v_desc
      USING ERRCODE = 'restrict_violation';
  END IF;

  RAISE EXCEPTION '% cannot be updated. Nothing else depends on it: this refusal is a policy and not a constraint. merchant_ledger is a merchant''s balance, and an in-place edit is never the right instrument for correcting a money record, even when it looks cosmetic; the right instrument is a reversing entry. If you have decided this row should never have existed, disable the trigger deliberately first: ALTER TABLE public.merchant_ledger DISABLE TRIGGER merchant_ledger_no_update;',
    v_desc
    USING ERRCODE = 'restrict_violation';
END;
$function$;

REVOKE ALL ON FUNCTION public.merchant_ledger_refuse_update() FROM PUBLIC;
DO $revoke_fn$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public.merchant_ledger_refuse_delete() FROM anon';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public.merchant_ledger_refuse_delete() FROM authenticated';
  END IF;
END
$revoke_fn$;

DO $triggers$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'merchant_ledger_no_delete'
                    AND tgrelid = 'public.merchant_ledger'::regclass) THEN
    CREATE TRIGGER merchant_ledger_no_delete
      BEFORE DELETE ON public.merchant_ledger
      FOR EACH ROW EXECUTE FUNCTION public.merchant_ledger_refuse_delete();
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'merchant_ledger_no_truncate'
                    AND tgrelid = 'public.merchant_ledger'::regclass) THEN
    CREATE TRIGGER merchant_ledger_no_truncate
      BEFORE TRUNCATE ON public.merchant_ledger
      FOR EACH STATEMENT EXECUTE FUNCTION public.merchant_ledger_refuse_delete();
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'merchant_ledger_no_update'
                    AND tgrelid = 'public.merchant_ledger'::regclass) THEN
    CREATE TRIGGER merchant_ledger_no_update
      BEFORE UPDATE ON public.merchant_ledger
      FOR EACH ROW EXECUTE FUNCTION public.merchant_ledger_refuse_update();
  END IF;

  -- Unconditional, so a re-run also upgrades a trigger an earlier apply left in the default state.
  -- ENABLE ALWAYS is what keeps these firing under session_replication_role = replica.
  ALTER TABLE public.merchant_ledger ENABLE ALWAYS TRIGGER merchant_ledger_no_delete;
  ALTER TABLE public.merchant_ledger ENABLE ALWAYS TRIGGER merchant_ledger_no_truncate;
  ALTER TABLE public.merchant_ledger ENABLE ALWAYS TRIGGER merchant_ledger_no_update;
END
$triggers$;

DO $snapshot$
BEGIN
  -- The grants are captured before they are changed, so the rollback restores the state it found
  -- rather than a state reconstructed from the baseline. Reconstructing can hand authenticated a
  -- privilege it never had here, and it would do that only on a rollback, which is the moment nobody
  -- is looking. Same table and same shape as 1028, which is why this file requires it.
  IF to_regclass('public.migration_grant_snapshots') IS NULL THEN
    RAISE EXCEPTION '1030 aborted: public.migration_grant_snapshots is absent, so this file cannot record the grants it is about to change. 1028 creates it.';
  END IF;
  IF to_regclass('public.migration_grant_snapshot_digests') IS NULL THEN
    RAISE EXCEPTION '1030 aborted: public.migration_grant_snapshot_digests is absent, so this file cannot record the digest the rollback checks its snapshot against. 1028 creates it.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.migration_grant_snapshots
                  WHERE migration = '1030' AND object_name = 'public.merchant_ledger') THEN
    INSERT INTO public.migration_grant_snapshots (object_name, migration, grantee, privilege, is_grantable)
    SELECT 'public.merchant_ledger', '1030',
           COALESCE((SELECT rolname FROM pg_roles WHERE oid = a.grantee), 'PUBLIC'),
           a.privilege_type, a.is_grantable
      FROM pg_class c, aclexplode(c.relacl) a
     WHERE c.oid = 'public.merchant_ledger'::regclass;
  END IF;
  -- The digest and the flag are the same shape 1028 uses: the digest covers the rows just captured, so
  -- the rollback can tell a captured snapshot from an edited one, and acl_was_null records that a table
  -- with no explicit ACL had none, so a rollback restores nothing instead of inventing a default ACL.
  -- It is written even when there are no rows: on a fresh chain merchant_ledger has no explicit ACL, and
  -- an empty snapshot with the flag set is a fact rather than a gap.
  IF NOT EXISTS (SELECT 1 FROM public.migration_grant_snapshot_digests
                  WHERE migration = '1030' AND object_name = 'public.merchant_ledger') THEN
    INSERT INTO public.migration_grant_snapshot_digests (object_name, migration, row_count, digest, acl_was_null)
    SELECT 'public.merchant_ledger', '1030', count(*),
           md5(COALESCE(string_agg(grantee || ':' || privilege || ':' || is_grantable::text, ','
                                   ORDER BY grantee, privilege, is_grantable), '')),
           (SELECT c.relacl IS NULL FROM pg_class c WHERE c.oid = 'public.merchant_ledger'::regclass)
      FROM public.migration_grant_snapshots
     WHERE migration = '1030' AND object_name = 'public.merchant_ledger';
  END IF;
END
$snapshot$;

DO $revoke_table$
BEGIN
  -- Every role except the owner. service_role included, deliberately: it is the key the server runs
  -- with, and leaving it DELETE or UPDATE here would mean the append-only claim holds only against
  -- callers who could not already rewrite the table. UPDATE is in this list because an in-place edit of
  -- amount is the same violation as a delete: it changes what the merchant is owed with no reversing
  -- entry to show for it. The purge reaches this table through its SECURITY DEFINER
  -- owner, so nothing that legitimately deletes needs the privilege.
  EXECUTE 'REVOKE UPDATE, DELETE, TRUNCATE ON TABLE public.merchant_ledger FROM PUBLIC';
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE UPDATE, DELETE, TRUNCATE ON TABLE public.merchant_ledger FROM anon';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'REVOKE UPDATE, DELETE, TRUNCATE ON TABLE public.merchant_ledger FROM authenticated';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
    EXECUTE 'REVOKE UPDATE, DELETE, TRUNCATE ON TABLE public.merchant_ledger FROM service_role';
  END IF;
END
$revoke_table$;

-- The decided exception, re-emitted whole with its drift guard. If 726's body is anything other than
-- the pinned text, this file refuses rather than replacing a body it has not read.
DO $guard$
DECLARE
  v_md5 text;
BEGIN
  IF to_regprocedure('public.admin_purge_demo_merchant(uuid, text)') IS NULL THEN
    RAISE EXCEPTION '1030 aborted: public.admin_purge_demo_merchant(uuid, text) is missing, so this file cannot add the disable to the one delete path it knows about';
  END IF;
  SELECT md5(prosrc) INTO v_md5
    FROM pg_proc WHERE oid = 'public.admin_purge_demo_merchant(uuid, text)'::regprocedure;
  IF v_md5 <> '37d0d6124089e4eb7805340521d4a167' THEN
    RAISE EXCEPTION '1030: admin_purge_demo_merchant body is % - neither the pinned body nor this migration''s. Re-pin against the current body before replacing it.', v_md5;
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.admin_purge_demo_merchant(
  p_merchant_id uuid, p_confirm_name text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant public.merchants%rowtype;
  v_n integer;
  v_counts jsonb := '{}'::jsonb;
BEGIN
  IF v_uid IS NULL OR NOT public._is_owner_uid(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF v_merchant.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF NOT coalesce(v_merchant.is_demo, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DEMO');
  END IF;
  IF p_confirm_name IS NULL OR btrim(p_confirm_name) IS DISTINCT FROM v_merchant.name THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CONFIRM_MISMATCH');
  END IF;
  IF EXISTS (SELECT 1 FROM public.orders
              WHERE merchant_id = p_merchant_id
                AND status IN ('pending','confirmed','preparing','ready','delivering')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'LIVE_ORDERS');
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_payout_requests
              WHERE merchant_id = p_merchant_id AND status = 'approved') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'APPROVED_PAYOUT');
  END IF;
  IF EXISTS (SELECT 1 FROM public.wallet_transactions wt
              WHERE wt.reference_id IN
                    (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
                 OR wt.reference_id IN
                    (SELECT id FROM public.refund_requests
                      WHERE order_id IN
                        (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id))) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WALLET_MOVEMENT');
  END IF;

  -- Order-linked rows first (children before parents; no FKs exist, so this
  -- is logical order, not constraint order).
  DELETE FROM public.chat_messages
   WHERE room_id IN (SELECT id FROM public.chat_rooms
                      WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('chat_messages', v_n);
  DELETE FROM public.chat_rooms
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('chat_rooms', v_n);
  DELETE FROM public.delivery_handoff_challenges
   WHERE ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('handoff_challenges', v_n);
  DELETE FROM public.delivery_incidents
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('incidents', v_n);
  DELETE FROM public.driver_delay_events
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('delay_events', v_n);
  DELETE FROM public.driver_earnings
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('driver_earnings', v_n);
  DELETE FROM public.order_edit_events
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('edit_events', v_n);
  DELETE FROM public.refusal_events
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('refusal_events', v_n);
  DELETE FROM public.complaints
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('complaints', v_n);
  UPDATE public.drivers SET current_delivery_id = NULL
   WHERE current_delivery_id IN (SELECT id FROM public.rides
                                  WHERE merchant_id = p_merchant_id
                                     OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('drivers_cleared', v_n);
  DELETE FROM public.order_dispatch
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('dispatch', v_n);
  DELETE FROM public.order_tracking
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('tracking', v_n);
  DELETE FROM public.order_items
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('order_items', v_n);
  DELETE FROM public.refund_requests
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('refund_requests', v_n);
  DELETE FROM public.payment_transactions
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('payment_transactions', v_n);
  DELETE FROM public.platform_commissions
   WHERE (reference_type = 'order'
          AND reference_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id))
      OR (reference_type = 'ride'
          AND reference_id IN (SELECT id FROM public.rides
                                WHERE merchant_id = p_merchant_id
                                   OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('commissions', v_n);
  DELETE FROM public.driver_obligations
   WHERE merchant_id = p_merchant_id
      OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('obligations', v_n);
  DELETE FROM public.rides
   WHERE merchant_id = p_merchant_id
      OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('rides', v_n);
  -- 1030 makes merchant_ledger append-only. This purge is the one decided exception: it removes a
  -- demo shop completely, on the owner's decision, with the demo flag, the exact name, and the absence
  -- of live orders, approved payouts and wallet movements all checked above.
  --
  -- The exception is announced in a transaction-local setting that names the merchant, not by
  -- disabling the trigger. ALTER TABLE ... DISABLE TRIGGER takes ACCESS EXCLUSIVE on merchant_ledger
  -- and holds it until this transaction commits, which is the whole purge: every other merchant's
  -- payout approval would wait behind a demo cleanup, for a lock proportional to the table rather than
  -- to the rows being removed. The setting takes no lock, names the one merchant, is local to this
  -- transaction and is cleared straight after the statement, so any later delete in this transaction
  -- is refused as usual. The guard allows only rows of the merchant it names.
  PERFORM set_config('delwaqty.merchant_ledger_purge', p_merchant_id::text, true);
  DELETE FROM public.merchant_ledger WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('ledger', v_n);
  PERFORM set_config('delwaqty.merchant_ledger_purge', '', true);
  DELETE FROM public.merchant_payout_requests WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('payout_requests', v_n);
  DELETE FROM public.pos_sales WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('pos_sales', v_n);
  DELETE FROM public.favorites
   WHERE merchant_id = p_merchant_id
      OR product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('favorites', v_n);
  DELETE FROM public.reviews
   WHERE merchant_id = p_merchant_id
      OR product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('reviews', v_n);
  DELETE FROM public.product_modifier_options
   WHERE group_id IN (SELECT id FROM public.product_modifier_groups
                       WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('modifier_options', v_n);
  DELETE FROM public.product_modifier_groups
   WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('modifier_groups', v_n);
  DELETE FROM public.product_modifiers
   WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('modifiers', v_n);
  DELETE FROM public.product_inventory
   WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('inventory', v_n);
  DELETE FROM public.pos_stock_moves WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('stock_moves', v_n);
  DELETE FROM public.pos_price_history WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('price_history', v_n);
  DELETE FROM public.products WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('products', v_n);
  DELETE FROM public.coupons WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('coupons', v_n);
  DELETE FROM public.offers WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('offers', v_n);
  DELETE FROM public.branches WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('branches', v_n);
  DELETE FROM public.catalog_categories WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('categories', v_n);
  DELETE FROM public.delivery_zones WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('zones', v_n);
  DELETE FROM public.working_hours WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('hours', v_n);
  DELETE FROM public.restaurant_settings WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('restaurant_settings', v_n);
  DELETE FROM public.merchant_profiles WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('profiles', v_n);
  DELETE FROM public.provider_business_profiles WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('business_profiles', v_n);
  DELETE FROM public.reservations WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('reservations', v_n);
  DELETE FROM public.orders WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('orders', v_n);
  DELETE FROM public.merchants WHERE id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('merchants', v_n);

  PERFORM public.write_audit('ADMIN_DEMO_MERCHANT_PURGED', 'merchants', p_merchant_id::text,
    jsonb_build_object('name', v_merchant.name, 'deleted', v_counts));
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'deleted', v_counts);
END $function$
;

DO $postcheck$
DECLARE
  v_md5 text;
  v_enabled "char";
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'merchant_ledger_no_delete'
                    AND tgrelid = 'public.merchant_ledger'::regclass AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1030: the BEFORE DELETE trigger is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'merchant_ledger_no_truncate'
                    AND tgrelid = 'public.merchant_ledger'::regclass AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1030: the BEFORE TRUNCATE trigger is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'merchant_ledger_no_update'
                    AND tgrelid = 'public.merchant_ledger'::regclass AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1030: the BEFORE UPDATE trigger is missing, so an existing amount can still be edited in place';
  END IF;
  -- A is ENABLE ALWAYS. O is the default state, and a trigger in O does not fire under
  -- session_replication_role = replica: asserting O here would certify the bypass as correct.
  SELECT tgenabled INTO v_enabled FROM pg_trigger WHERE tgname = 'merchant_ledger_no_delete'
                    AND tgrelid = 'public.merchant_ledger'::regclass;
  IF v_enabled <> 'A' THEN
    RAISE EXCEPTION '1030: the delete trigger is left in state %, expected A (ENABLE ALWAYS, so replica mode does not bypass it)', v_enabled;
  END IF;
  SELECT tgenabled INTO v_enabled FROM pg_trigger WHERE tgname = 'merchant_ledger_no_truncate'
                    AND tgrelid = 'public.merchant_ledger'::regclass;
  IF v_enabled <> 'A' THEN
    RAISE EXCEPTION '1030: the truncate trigger is left in state %, expected A (ENABLE ALWAYS, so replica mode does not bypass it)', v_enabled;
  END IF;
  SELECT tgenabled INTO v_enabled FROM pg_trigger WHERE tgname = 'merchant_ledger_no_update'
                    AND tgrelid = 'public.merchant_ledger'::regclass;
  IF v_enabled <> 'A' THEN
    RAISE EXCEPTION '1030: the update trigger is left in state %, expected A (ENABLE ALWAYS, so replica mode does not bypass it)', v_enabled;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    IF has_table_privilege('authenticated', 'public.merchant_ledger', 'DELETE') THEN
      RAISE EXCEPTION '1030: authenticated still holds DELETE on merchant_ledger';
    END IF;
    IF has_table_privilege('authenticated', 'public.merchant_ledger', 'TRUNCATE') THEN
      RAISE EXCEPTION '1030: authenticated still holds TRUNCATE on merchant_ledger';
    END IF;
    IF has_table_privilege('authenticated', 'public.merchant_ledger', 'UPDATE') THEN
      RAISE EXCEPTION '1030: authenticated still holds UPDATE on merchant_ledger';
    END IF;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
    IF has_table_privilege('service_role', 'public.merchant_ledger', 'DELETE') THEN
      RAISE EXCEPTION '1030: service_role still holds DELETE on merchant_ledger, so the setting in the trigger is a door for the key the server runs with';
    END IF;
    IF has_table_privilege('service_role', 'public.merchant_ledger', 'TRUNCATE') THEN
      RAISE EXCEPTION '1030: service_role still holds TRUNCATE on merchant_ledger';
    END IF;
    IF has_table_privilege('service_role', 'public.merchant_ledger', 'UPDATE') THEN
      RAISE EXCEPTION '1030: service_role still holds UPDATE on merchant_ledger, so the key the server runs with can edit an amount in place';
    END IF;
  END IF;
  SELECT md5(prosrc) INTO v_md5
    FROM pg_proc WHERE oid = 'public.admin_purge_demo_merchant(uuid, text)'::regprocedure;
  IF v_md5 <> '3ca8e20b9e29817d279e4e6ddd2607a3' THEN
    RAISE EXCEPTION '1030: the purge body is %, so the re-emission did not land as written', v_md5;
  END IF;
  RAISE NOTICE '1030: merchant_ledger refuses delete and truncate; the demo purge announces its merchant in a transaction-local setting and the guard allows only that merchant''s rows, with no table lock; authenticated holds neither privilege, and neither does service_role, which the revoke above takes both from; postgres and supabase_admin keep both and the trigger covers them';
END
$postcheck$;
