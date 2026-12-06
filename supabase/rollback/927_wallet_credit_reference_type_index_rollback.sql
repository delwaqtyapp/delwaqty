-- 927 rollback: put the 558 (user_id, type, reference_id) key back
--
-- Restores the index 927 replaced, under the same name, with the 558 predicate
-- and the comment 749 put on it. Refuses to run when the index is not 927's
-- shape, so a rollback aimed at the wrong database changes nothing.
--
-- Refuses, with a count, when rows now depend on the wider key: a refund and a
-- delay apology for one order can both exist after 927, and the narrower key
-- cannot hold both. That is not a rollback this file can perform silently -
-- somebody has to decide what happens to those rows first, so the message names
-- how many groups are in the way.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

-- ── guard: only 927's index is reversed here ──────────────────────────────
DO $guard$
DECLARE
  v_def text;
  v_dupes integer;
BEGIN
  SELECT indexdef INTO v_def
    FROM pg_indexes
   WHERE schemaname = 'public'
     AND indexname = 'wallet_transactions_user_type_ref_uniq';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '927 rollback: wallet_transactions_user_type_ref_uniq is missing; nothing has been changed by this attempt.';
  END IF;
  IF position('COALESCE(reference_type' in v_def) = 0 THEN
    RAISE EXCEPTION '927 rollback: the index does not carry 927''s reference_type key, so this is not the index this rollback reverses: %', v_def;
  END IF;

  SELECT count(*) INTO v_dupes
    FROM (SELECT 1
            FROM public.wallet_transactions
           WHERE user_id IS NOT NULL AND reference_id IS NOT NULL
           GROUP BY user_id, type, reference_id
          HAVING count(*) > 1) d;
  IF v_dupes > 0 THEN
    RAISE EXCEPTION '927 rollback: % (user_id, type, reference_id) duplicate groups exist - the 558 key cannot hold them. Decide what happens to those rows first; nothing has been changed by this attempt.', v_dupes;
  END IF;
END $guard$;

-- ── the 558 key, exactly ──────────────────────────────────────────────────
DROP INDEX public.wallet_transactions_user_type_ref_uniq;

CREATE UNIQUE INDEX wallet_transactions_user_type_ref_uniq
  ON public.wallet_transactions (user_id, type, reference_id)
  WHERE user_id IS NOT NULL AND reference_id IS NOT NULL;

COMMENT ON INDEX public.wallet_transactions_user_type_ref_uniq IS
  'Kept for debit rows, where user_id and reference_id are both set. Credit rows carry user_id (610) and are made idempotent by wallet_transactions_credit_ref_uniq on (wallet_id, type, reference_type, reference_id) plus the reference-aware check inside _wallet_credit, not by leaving user_id NULL. A credit with reference_id NULL is covered by neither.';

-- ── postcheck: the shape the rollback exists to restore ───────────────────
DO $post$
DECLARE
  v_def text;
BEGIN
  SELECT indexdef INTO v_def
    FROM pg_indexes
   WHERE schemaname = 'public'
     AND indexname = 'wallet_transactions_user_type_ref_uniq';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '927 rollback postcheck: the index is gone';
  END IF;
  IF position('reference_type' in v_def) > 0 THEN
    RAISE EXCEPTION '927 rollback postcheck: reference_type is still in the key: %', v_def;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_index i
      JOIN pg_class c ON c.oid = i.indexrelid
     WHERE c.relname = 'wallet_transactions_user_type_ref_uniq'
       AND i.indisunique AND i.indisvalid
  ) THEN
    RAISE EXCEPTION '927 rollback postcheck: the index is not a valid unique index';
  END IF;
END $post$;
