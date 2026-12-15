-- 1401: a refund credited under the remainder identity is a refund of that
-- order, including the legacy credits whose user_id was never written.
--
-- NUMBER: 1401, issued by the acting DB keeper on 2026-12-15 (#1933 comment
-- 7735870210) for the re-cut of PR #1814's surviving delta; this file is
-- its 1370 re-derived on today's ground.
--
-- THE DEFECT, AND WHAT 1398 ALREADY FIXED
--   1398 pays a merchant-fault refund in two credits when the order already
--   has a canonical refund: the first under 'refund', the remainder under
--   'refusal_refund_remainder', because 558's (user_id, type, reference_id)
--   uniqueness will not let a second row reuse 'refund'. _order_refund_credited
--   answers "how much has this order been refunded", and 1398 spliced the
--   remainder branch into it, matching the remainder's user against
--   wallet_transactions.user_id. That match is right for every credit the
--   live _wallet_credit writer makes (610's INSERT carries user_id,
--   measured at de235703) - and wrong for the legacy credits whose user_id
--   is NULL: five such credit rows stand on production today. A remainder
--   credit in that shape is invisible to every refund ceiling in the tree:
--     * 1258 offers the remainder a second time;
--     * 1338's refund caps under-count by exactly that remainder;
--     * 1398's own _merchant_fault_refund recomputes the cap, reuses the
--       same remainder reference, gets duplicate=true from _wallet_credit
--       and raises REFUND_CREDIT_FAILED instead of answering idempotently.
--   The old 1370 fixed this by dropping the user match entirely. That
--   counts a remainder credit belonging to a different wallet too, which
--   is the opposite error: a credit is this order's refund only if it
--   landed in this customer's wallet. This file keeps the match and adds
--   the wallet: a NULL-user credit counts when its wallet belongs to the
--   remainder's user, and a credit in a foreign wallet never counts.
--
-- THE FIX
--   One span in the branch 1398 installed. Nothing else about the helper
--   changes: same signature, same STABLE SECURITY DEFINER, same
--   search_path, same grants.
--
-- PINNED BOTH ENDS, dual-sourced (stripped prosrc). The pre-image is the
-- body 1398 leaves (682/af5c97a01966df15d9793182d3bc2a4a); 1234's body
-- (436/9a3a54bb13455022110507f3ce219a40) is what 1398 spliced, and the
-- chain and production agreed on it byte-identically at de235703. A body
-- that is neither image is refused by name.
--
-- Rollback: supabase/rollback/1401_order_refund_credited_counts_remainders_rollback.sql
-- restores 1398's branch and says plainly that legacy NULL-user remainder
-- credits stop counting again.

DO $a0_1401$
BEGIN
  IF to_regclass('public._1398_refusal_refund_remainders') IS NULL THEN
    RAISE EXCEPTION '1401 A0: _1398_refusal_refund_remainders is missing, so the remainder identity this file counts does not exist (1398 not applied)';
  END IF;
  IF to_regclass('public.wallets') IS NULL THEN
    RAISE EXCEPTION '1401 A0: public.wallets is missing; the wallet-ownership match has nothing to read';
  END IF;
END
$a0_1401$;

DO $apply1401$
DECLARE
  v_src text; v_def text; v_new text;
BEGIN
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._order_refund_credited(uuid)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1401: _order_refund_credited is missing (1234 not applied)';
  END IF;
  IF length(v_src) = 1054 AND md5(v_src) = '81d39449f0fd6656fa1ed3dd7ea1c0cf' THEN
    RAISE NOTICE '1401: _order_refund_credited already counts legacy remainder credits by wallet';
    RETURN;
  END IF;
  IF length(v_src) IS DISTINCT FROM 682 OR md5(v_src) IS DISTINCT FROM 'af5c97a01966df15d9793182d3bc2a4a' THEN
    RAISE EXCEPTION '1401: _order_refund_credited is % / %, neither the pinned pre-image (682/af5c97a01966df15d9793182d3bc2a4a, the body 1398 leaves) nor the post-image; read the body before patching it', length(v_src), md5(v_src);
  END IF;
  v_def := pg_get_functiondef('public._order_refund_credited(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, $o1$                                    WHERE r.order_id = p_order_id AND r.user_id = wt.user_id))$o1$, ''))) <> length($o1$                                    WHERE r.order_id = p_order_id AND r.user_id = wt.user_id))$o1$) THEN
    RAISE EXCEPTION '1401: the remainder user-match span does not appear exactly once - body drifted';
  END IF;
  v_new := replace(v_def, $o1$                                    WHERE r.order_id = p_order_id AND r.user_id = wt.user_id))$o1$, $n1$                                    WHERE r.order_id = p_order_id
                                      AND (r.user_id = wt.user_id
                                           OR (wt.user_id IS NULL
                                               AND EXISTS (SELECT 1 FROM public.wallets w
                                                            WHERE w.id = wt.wallet_id
                                                              AND w.user_id = r.user_id)))))$n1$);
  EXECUTE v_new;
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._order_refund_credited(uuid)'::regprocedure;
  IF length(v_src) IS DISTINCT FROM 1054 OR md5(v_src) IS DISTINCT FROM '81d39449f0fd6656fa1ed3dd7ea1c0cf' THEN
    RAISE EXCEPTION '1401: _order_refund_credited did not take the wallet match (found % / %)', length(v_src), md5(v_src);
  END IF;
  v_new := replace(v_src, $n1$                                    WHERE r.order_id = p_order_id
                                      AND (r.user_id = wt.user_id
                                           OR (wt.user_id IS NULL
                                               AND EXISTS (SELECT 1 FROM public.wallets w
                                                            WHERE w.id = wt.wallet_id
                                                              AND w.user_id = r.user_id)))))$n1$, $o1$                                    WHERE r.order_id = p_order_id AND r.user_id = wt.user_id))$o1$);
  IF length(v_new) IS DISTINCT FROM 682 OR md5(v_new) IS DISTINCT FROM 'af5c97a01966df15d9793182d3bc2a4a' THEN
    RAISE EXCEPTION '1401: the splice changed more than its span - the inverse replace does not return the pre-image';
  END IF;
END
$apply1401$;

REVOKE ALL ON FUNCTION public._order_refund_credited(uuid) FROM PUBLIC, anon;

DO $post_1401$
DECLARE
  v_md5 text; v_len integer;
BEGIN
  SELECT md5(rtrim(p.prosrc, E'\n')), length(rtrim(p.prosrc, E'\n')) INTO v_md5, v_len
    FROM pg_proc p WHERE p.oid = 'public._order_refund_credited(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '81d39449f0fd6656fa1ed3dd7ea1c0cf' OR v_len IS DISTINCT FROM 1054 THEN
    RAISE EXCEPTION '1401 postcheck: the installed helper is % / %, not the body this file wrote (1054/81d39449f0fd6656fa1ed3dd7ea1c0cf)', v_len, v_md5;
  END IF;
  IF has_function_privilege('anon', 'public._order_refund_credited(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1401 postcheck: anon can execute the refund helper';
  END IF;
  IF position('public.wallets' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._order_refund_credited(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1401 postcheck: the helper does not read wallet ownership, so legacy NULL-user remainder credits are invisible again';
  END IF;
END
$post_1401$;
