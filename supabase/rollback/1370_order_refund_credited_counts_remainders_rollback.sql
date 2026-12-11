-- 1370 rollback: put back the helper 1234 installs, which counts only 'refund' and
-- 'refund_request'.
--
-- Pre-image: this file's own body (b4c43d5a / 656), so the rollback refuses to run
-- around a helper somebody else has replaced since. Post-image: 1234's body
-- (bba033f7 / 437), which is the state every caller in the tree was written against
-- before 1370.
--
-- Rolling this back restores the defect it fixes: a refund credited under
-- 'refusal_refund_remainder' stops counting toward the order's ceiling, so 1258 offers
-- the remainder again and 1344's recompute raises REFUND_CREDIT_FAILED. That is the
-- documented reason to roll it back only together with 1344, never alone on a database
-- where 1344 is live.
DO $pre$
DECLARE
  v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public._order_refund_credited(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'b4c43d5a723cf8bae75e1946c9afa1a8' OR v_len IS DISTINCT FROM 656 THEN
    RAISE EXCEPTION '1370 rollback: _order_refund_credited is md5 % length %, not the body 1370 installs (b4c43d5a / 656); refusing to roll back around a body this file did not write', v_md5, v_len;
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
     );
$fn$;

REVOKE ALL ON FUNCTION public._order_refund_credited(uuid) FROM PUBLIC, anon;

DO $post$
DECLARE
  v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public._order_refund_credited(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'bba033f7d19de795061d6a60a96deb01' OR v_len IS DISTINCT FROM 437 THEN
    RAISE EXCEPTION '1370 rollback: the restored helper is md5 % length %, not the body 1234 installs (bba033f7 / 437)', v_md5, v_len;
  END IF;
END
$post$;
