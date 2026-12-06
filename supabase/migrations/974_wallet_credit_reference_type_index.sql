-- 974: the (user_id, type, reference_id) index learns what kind of reference it has
--
-- WHY
-- 558 built wallet_transactions_user_type_ref_uniq on (user_id, type,
-- reference_id) at a time when reference_type was not part of the money
-- identity. 601 introduced reference_type and made it part of the key in
-- wallet_transactions_credit_ref_uniq on (wallet_id, type, reference_type,
-- reference_id), and left the 558 index alone; its header says so explicitly
-- ("That needs the shared index to change and is left for security review, not
-- this migration"). It also warned, in the same header, that writing user_id on
-- a credit row would make a cancel refund and a delay apology for one order
-- collide on this index. 610 then made _wallet_credit write user_id, which is
-- the change 601 warned about, so the 558 index - the stricter of the two -
-- started deciding credit rows. This collision was documented before it was
-- walked into. 749's comment on the index says it is "kept for debit rows"; it
-- was never scoped to them, and that comment described an intent the definition
-- did not implement.
--
-- The result: two obligations that 601's key and _wallet_credit's own
-- reference-aware lookup both treat as different money are refused by an index
-- that cannot see the difference. A refund for an order is ('refund', order)
-- and a delay apology for the same order is ('delay_apology', order): same
-- user, same type 'credit', same reference_id, different reference_type. The
-- first posts, the second hits a unique violation. Before 926 that violation
-- escaped _wallet_credit as a raw Postgres error; 926 translates it into
-- ok:false IDEMPOTENCY_CONFLICT, which makes the refusal survivable but does
-- not make the second obligation payable.
--
-- WHAT CHANGES
-- The index is dropped and recreated under the same name with the reference
-- type in the key:
--
--   (user_id, type, COALESCE(reference_type, ''), reference_id)
--   WHERE user_id IS NOT NULL AND reference_id IS NOT NULL
--
-- The new key contains every column of the old one - the old key is a prefix of
-- the new key, with one column inserted before reference_id - so it can only
-- permit a pair the old index refused; it can never refuse a pair the old index
-- allowed. That is the whole relaxation. COALESCE rather than a bare
-- reference_type column, because NULLs are distinct in a unique index and the
-- 4-arg wallet_pay / wallet_topup overloads can write a NULL reference_type: a
-- bare column would make every such row unique against every other one and
-- silently drop the guard 558 exists for. The empty string is not a
-- reference_type any caller writes, so the NULL bucket only ever meets itself.
--
-- What the index still refuses, unchanged: same user, same type, same
-- reference_type, same reference_id. That is the genuine duplicate, and it is
-- the reason the index exists.
--
-- WHY NO EXISTING ROW CAN VIOLATE IT
-- Not from reasoning about the data. The new key refines the old key, and the
-- old key is enforced by a live, valid unique index on the same table: a row
-- set that satisfies (user_id, type, reference_id) satisfies
-- (user_id, type, COALESCE(reference_type, ''), reference_id), because the
-- second key cannot be equal unless the first is. The precondition below
-- asserts the old index is unique, valid and not a table constraint, and then
-- probes for duplicate groups on the new key and aborts the apply if it finds
-- one - so the argument is checked against the database being migrated, not
-- against the author's snapshot of it.
--
-- THE TREE, FOR THE NAME (CONTRIBUTING.md:233)
-- wallet_transactions_user_type_ref_uniq appears in the tree in four places:
-- 558 and 559 create it (CREATE UNIQUE INDEX IF NOT EXISTS), 749 comments on
-- it, and 558's rollback drops it. Nothing else names it - no constraint (the
-- precondition asserts it is a plain index, not a constraint), no ON CONFLICT
-- inference on wallet_transactions, no view, policy, trigger or client code.
-- Dropping and recreating it under the same name breaks no dependent, and the
-- rollback restores the 558 definition exactly.
--
-- The table is a ledger and grows, so the rebuild takes a SHARE lock on
-- wallet_transactions for the length of one index build. CONCURRENTLY is not
-- available here: the migration runner wraps each file in a transaction.
--
-- Rollback: supabase/rollback/974_wallet_credit_reference_type_index_rollback.sql
-- restores the 558 key and comment, refuses to run when the index is not 974's
-- shape, and refuses with a count when rows now depend on the wider key.
-- Tests: supabase/tests/974_wallet_credit_reference_type_index_test.sql
-- proves a refund and a delay apology for one order both post, that the index
-- itself still refuses a genuine duplicate, and that a NULL reference_type is
-- still deduplicated. 926's 926n assertion, which recorded the collision by
-- name, is turned around in the same change.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

-- ── precondition: the 558 index, and no data the wider key would reject ────
DO $pre$
DECLARE
  v_def text;
  v_dupes integer;
BEGIN
  SELECT indexdef INTO v_def
    FROM pg_indexes
   WHERE schemaname = 'public'
     AND indexname = 'wallet_transactions_user_type_ref_uniq';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '974 aborted: wallet_transactions_user_type_ref_uniq is missing; 558 is not applied here';
  END IF;
  IF position('COALESCE' in v_def) > 0 OR position('reference_type' in v_def) > 0 THEN
    RAISE EXCEPTION '974 aborted: the index already carries reference_type, so this is not the 558 shape: %', v_def;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_index i
      JOIN pg_class c ON c.oid = i.indexrelid
     WHERE c.relname = 'wallet_transactions_user_type_ref_uniq'
       AND i.indisunique AND i.indisvalid
  ) THEN
    RAISE EXCEPTION '974 aborted: the existing index is not a valid unique index, so it is not the guard this migration reasons from';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_constraint con
      JOIN pg_class c ON c.oid = con.conindid
     WHERE c.relname = 'wallet_transactions_user_type_ref_uniq'
  ) THEN
    RAISE EXCEPTION '974 aborted: the index backs a constraint, so it cannot be dropped here';
  END IF;

  SELECT count(*) INTO v_dupes
    FROM (SELECT 1
            FROM public.wallet_transactions
           WHERE user_id IS NOT NULL AND reference_id IS NOT NULL
           GROUP BY user_id, type, COALESCE(reference_type, ''::text), reference_id
          HAVING count(*) > 1) d;
  IF v_dupes > 0 THEN
    RAISE EXCEPTION '974 aborted: % duplicate (user_id, type, coalesce(reference_type,''''), reference_id) groups exist in wallet_transactions - clean up before applying', v_dupes;
  END IF;
END $pre$;

-- ── the wider key ─────────────────────────────────────────────────────────
DROP INDEX public.wallet_transactions_user_type_ref_uniq;

CREATE UNIQUE INDEX wallet_transactions_user_type_ref_uniq
  ON public.wallet_transactions (user_id, type, COALESCE(reference_type, ''::text), reference_id)
  WHERE user_id IS NOT NULL AND reference_id IS NOT NULL;

COMMENT ON INDEX public.wallet_transactions_user_type_ref_uniq IS
  'Dedupe for every ledger row that has a user and a reference. The key carries the reference type (COALESCE to empty for a row that names none), so a refund and a delay apology on one order are different money, as 601''s wallet_transactions_credit_ref_uniq and _wallet_credit''s reference-aware lookup already treat them. Same user, type, reference type and reference is still refused. 974 replaced the 558 (user_id, type, reference_id) key, which could not see reference_type and so refused the second obligation.';

-- ── postcheck: the shape this migration exists to create ──────────────────
DO $post$
DECLARE
  v_def text;
BEGIN
  SELECT indexdef INTO v_def
    FROM pg_indexes
   WHERE schemaname = 'public'
     AND indexname = 'wallet_transactions_user_type_ref_uniq';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '974 postcheck: the index is gone';
  END IF;
  IF position('COALESCE(reference_type' in v_def) = 0 THEN
    RAISE EXCEPTION '974 postcheck: reference_type is not in the key: %', v_def;
  END IF;
  IF position('user_id IS NOT NULL' in v_def) = 0
     OR position('reference_id IS NOT NULL' in v_def) = 0 THEN
    RAISE EXCEPTION '974 postcheck: the partial predicate changed: %', v_def;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_index i
      JOIN pg_class c ON c.oid = i.indexrelid
     WHERE c.relname = 'wallet_transactions_user_type_ref_uniq'
       AND i.indisunique AND i.indisvalid
  ) THEN
    RAISE EXCEPTION '974 postcheck: the index is not a valid unique index';
  END IF;
END $post$;
