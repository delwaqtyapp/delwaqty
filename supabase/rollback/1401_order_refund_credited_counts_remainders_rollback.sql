-- 1401 rollback: put back the helper 1398 leaves, which counts a remainder
-- credit only when its user_id matches the remainder's user.
--
-- Pre-image: this file's own body (1054/81d39449f0fd6656fa1ed3dd7ea1c0cf,
-- stripped), so the rollback refuses to run around a helper somebody else
-- has replaced since. Post-image: 1398's body
-- (682/af5c97a01966df15d9793182d3bc2a4a) - NOT 1234's, because 1398's
-- remainder branch is what keeps refunded money from reopening, and this
-- rollback does not own removing it.
--
-- Rolling this back restores the narrower count: a remainder credit whose
-- user_id is NULL stops counting toward the order's ceiling even when its
-- wallet belongs to the customer, so 1258 offers that remainder again and
-- 1398's recompute can raise REFUND_CREDIT_FAILED on such an order. That
-- is the documented cost, and the reason to roll it back only together
-- with the rest of the series.
DO $rb1401$
DECLARE
  v_src text; v_def text; v_new text;
BEGIN
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._order_refund_credited(uuid)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1401 rollback: _order_refund_credited is missing';
  END IF;
  IF length(v_src) = 682 AND md5(v_src) = 'af5c97a01966df15d9793182d3bc2a4a' THEN
    RAISE NOTICE '1401 rollback: _order_refund_credited is already at 1398''s body';
    RETURN;
  END IF;
  IF length(v_src) IS DISTINCT FROM 1054 OR md5(v_src) IS DISTINCT FROM '81d39449f0fd6656fa1ed3dd7ea1c0cf' THEN
    RAISE EXCEPTION '1401 rollback: _order_refund_credited is % / %, neither the body 1401 wrote (1054/81d39449f0fd6656fa1ed3dd7ea1c0cf) nor 1398''s (682/af5c97a01966df15d9793182d3bc2a4a); refusing to roll back around a body this file did not write', length(v_src), md5(v_src);
  END IF;
  v_def := pg_get_functiondef('public._order_refund_credited(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, $n1$                                    WHERE r.order_id = p_order_id
                                      AND (r.user_id = wt.user_id
                                           OR (wt.user_id IS NULL
                                               AND EXISTS (SELECT 1 FROM public.wallets w
                                                            WHERE w.id = wt.wallet_id
                                                              AND w.user_id = r.user_id)))))$n1$, ''))) <> length($n1$                                    WHERE r.order_id = p_order_id
                                      AND (r.user_id = wt.user_id
                                           OR (wt.user_id IS NULL
                                               AND EXISTS (SELECT 1 FROM public.wallets w
                                                            WHERE w.id = wt.wallet_id
                                                              AND w.user_id = r.user_id)))))$n1$) THEN
    RAISE EXCEPTION '1401 rollback: the wallet-match span does not appear exactly once - body drifted';
  END IF;
  v_new := replace(v_def, $n1$                                    WHERE r.order_id = p_order_id
                                      AND (r.user_id = wt.user_id
                                           OR (wt.user_id IS NULL
                                               AND EXISTS (SELECT 1 FROM public.wallets w
                                                            WHERE w.id = wt.wallet_id
                                                              AND w.user_id = r.user_id)))))$n1$, $o1$                                    WHERE r.order_id = p_order_id AND r.user_id = wt.user_id))$o1$);
  EXECUTE v_new;
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._order_refund_credited(uuid)'::regprocedure;
  IF length(v_src) IS DISTINCT FROM 682 OR md5(v_src) IS DISTINCT FROM 'af5c97a01966df15d9793182d3bc2a4a' THEN
    RAISE EXCEPTION '1401 rollback: the restored helper is % / %, not 1398''s body (682/af5c97a01966df15d9793182d3bc2a4a)', length(v_src), md5(v_src);
  END IF;
END
$rb1401$;

REVOKE ALL ON FUNCTION public._order_refund_credited(uuid) FROM PUBLIC, anon;
