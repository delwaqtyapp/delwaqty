-- 1370: a refund credited under the remainder identity is a refund of that order
--
-- NUMBER: 1370, allocated by the migration keeper in its own words - "the number is the
-- keeper's, the work is the money lane's, and both are now recorded" - ledger cut v228
-- (sha256 18622d3eadf964f4061c509a999c4bedff13d8d335e46d07282aba732be30d4b). It was
-- 1368 for about ten minutes and moved because migration and test files share one
-- sequence: supabase/tests/1368_shelf_qty_guard_refuses_a_privileged_writer_test.sql is
-- a shelf-quantity guard, a different artifact, so this file names the artifact its
-- number belongs to rather than leaving a reader to guess between them.
--
-- THE DEFECT
--   1344 pays a merchant-fault refund in two credits when the order already has a
--   canonical refund: the first under 'refund', the remainder under
--   'refusal_refund_remainder', because 558's (user_id, type, reference_id) uniqueness
--   will not let a second row reuse 'refund'. _order_refund_credited is the helper that
--   answers "how much has this order been refunded", and it counted only 'refund' and
--   'refund_request' (1234:79-96). Nothing redefined it, so on any order that used the
--   remainder identity every refund ceiling in the tree under-counted by exactly that
--   remainder:
--     * 1258:121  v_remaining = total_amount - _order_refund_credited(order) offers the
--                 remainder a second time;
--     * 1338:676 and 1338:872 compute a refund cap from the same number;
--     * 1344's own _merchant_fault_refund recomputes the cap, reuses the same remainder
--                 reference, gets duplicate=true from _wallet_credit and raises
--                 REFUND_CREDIT_FAILED instead of answering idempotently.
--
-- THE FIX
--   The helper's question is "how much has this order been refunded", and a credit that
--   is a refund remainder is a refund of that order. The third branch below adds that
--   identity. Nothing else about the helper changes: same signature, same STABLE
--   SECURITY DEFINER, same search_path, same grants.
--
-- WHAT WOULD BREAK THIS FILE, AND WHAT WOULD NOT
--   It pins 1234's _order_refund_credited body, and 1344 does not write that function -
--   so a re-cut of 1344 cannot move this file's pins. What a 1344 re-cut CAN move is the
--   remainder identity this file reads: the table _1344_refusal_refund_remainders and its
--   (order_id, user_id) shape, and the reference_type string 1344 writes on the credit.
--   If the re-cut renames or reshapes either, this branch must change with it, and the
--   pre-check below is what makes that a refusal at apply time rather than a helper that
--   silently counts nothing and a ceiling that silently under-counts again.
--
-- RE-DERIVED PINS
--   The pre-image is the body 1234 installs (bba033f7 / 437) and the post-image is this
--   file's own text (b4c43d5a / 656), both hashed from the file rather than read off a
--   run.

DO $pre$
DECLARE
  v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public._order_refund_credited(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'bba033f7d19de795061d6a60a96deb01' OR v_len IS DISTINCT FROM 437 THEN
    RAISE EXCEPTION '1370: _order_refund_credited is md5 % length %, not the body 1234 installs (bba033f7 / 437); refusing to replace a body this file was not written against', v_md5, v_len;
  END IF;
  IF to_regclass('public._1344_refusal_refund_remainders') IS NULL THEN
    RAISE EXCEPTION '1370: _1344_refusal_refund_remainders is missing, so the remainder identity this file counts does not exist';
  END IF;
END
$pre$;

CREATE OR REPLACE FUNCTION public._order_refund_credited(p_order_id uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
  SELECT coalesce(sum(wt.amount), 0)::numeric
    FROM public.wallet_transactions wt
   WHERE wt.type = 'credit'
     AND wt.reference_id IS NOT NULL
     AND (
          (wt.reference_type = 'refund' AND wt.reference_id = p_order_id)
       OR (wt.reference_type = 'refund_request'
           AND wt.reference_id IN (SELECT r.id FROM public.refund_requests r
                                    WHERE r.order_id = p_order_id))
       OR (wt.reference_type = 'refusal_refund_remainder'
           AND wt.reference_id IN (SELECT r.id FROM public._1344_refusal_refund_remainders r
                                    WHERE r.order_id = p_order_id))
     );
$fn$;

REVOKE ALL ON FUNCTION public._order_refund_credited(uuid) FROM PUBLIC, anon;

DO $post$
DECLARE
  v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public._order_refund_credited(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'b4c43d5a723cf8bae75e1946c9afa1a8' OR v_len IS DISTINCT FROM 656 THEN
    RAISE EXCEPTION '1370 postcheck: the installed helper is md5 % length %, not the body this file wrote (b4c43d5a / 656)', v_md5, v_len;
  END IF;
  IF has_function_privilege('anon', 'public._order_refund_credited(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1370 postcheck: anon can execute the refund helper';
  END IF;
END
$post$;
