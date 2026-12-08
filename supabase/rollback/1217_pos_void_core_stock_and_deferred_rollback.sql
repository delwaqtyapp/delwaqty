-- 1053_pos_void_core_stock_and_deferred_rollback.sql
-- Restores _pos_void_core to the body 985 installs: md5 5d9080e5148a635e2c859d9ef54b385e / 4959.
--
-- It restores 985's body, NOT production's 442 body. That is deliberate: production's body
-- carries neither 983's stock kinds nor 985's deferred reversal, so rolling back to it would
-- silently undo 983's fix as well as this file's composition. If both have to go, 985's rollback
-- and 983's rollback are the files that do that, each saying so in its own header.
--
-- It refuses when 998 has run above it: 998's output carries the legacy-arm ledger insert, and
-- restoring 985's body underneath it would drop that fix without saying so. Roll 998 back first.
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch. DDL is top-level.

-- Precondition: 998 is not applied.
DO $r1053a$
DECLARE v_src text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = to_regprocedure('public._pos_void_core(uuid,text,uuid)');
  IF v_src IS NOT NULL AND v_src LIKE '%void restore (legacy)%' THEN
    RAISE EXCEPTION '1053 rollback: 1054 is applied above this migration - roll 1054 back before 1053';
  END IF;
END
$r1053a$;

-- 985's body, re-emitted so the rollback restores a body that exists and can be pinned.
CREATE OR REPLACE FUNCTION public._pos_void_core(p_sale_id uuid, p_reason text, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sale public.pos_sales%ROWTYPE;
  v_move record;
  v_line jsonb;
BEGIN
  SELECT * INTO v_sale FROM public.pos_sales WHERE id = p_sale_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'sale not found';
  END IF;
  IF v_sale.voided_at IS NOT NULL OR v_sale.status = 'voided' THEN
    RAISE EXCEPTION 'sale already voided';
  END IF;
  IF v_sale.staff_id IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtextextended(v_sale.staff_id::text, 442002));
  END IF;
  IF v_sale.staff_id IS NOT NULL THEN
    -- Staff sale: the sale's OWN moves are authoritative (#251/S3).
    -- Untracked lines decremented nothing and recorded no move, so
    -- nothing is restored for them -- their stamped stock_applied is 0.
    FOR v_move IN
      SELECT m.product_id, -sum(m.qty) AS restore_qty
        FROM public.pos_stock_moves m
       WHERE m.sale_id = p_sale_id AND m.kind = 'sale' AND m.product_id IS NOT NULL
       GROUP BY m.product_id
    LOOP
      UPDATE public.products
         SET stock_quantity = stock_quantity + v_move.restore_qty, updated_at = now()
       WHERE id = v_move.product_id AND stock_quantity IS NOT NULL;
      INSERT INTO public.pos_stock_moves
        (merchant_id, product_id, kind, qty, note, created_by, sale_id)
      VALUES
        (v_sale.merchant_id, v_move.product_id, 'void_restore',
         v_move.restore_qty, 'void ' || p_sale_id, p_actor, p_sale_id);
    END LOOP;
  ELSE
    -- Genuinely legacy sale (staff_id NULL, 365 semantics): restore the
    -- line's stamped stock_applied (clamped) decrement, merchant-scoped,
    -- tracked stock only.
    FOR v_line IN SELECT * FROM jsonb_array_elements(v_sale.items) LOOP
      UPDATE public.products
         SET stock_quantity = stock_quantity + COALESCE((v_line->>'stock_applied')::numeric,
                                                        (v_line->>'qty')::numeric)::int,
             updated_at = now()
       WHERE id = (v_line->>'product_id')::uuid
         AND merchant_id = v_sale.merchant_id
         AND stock_quantity IS NOT NULL;
    END LOOP;
  END IF;
  -- 985: money that has arrived must not be undone by a void. A credit sale whose debt
  -- has been paid down is refunded through the return path, which knows what was
  -- collected; voiding it would reverse commission on money the platform received and
  -- leave the customer in credit.
  IF v_sale.pos_customer_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.pos_debt_ledger l
     WHERE l.sale_id = v_sale.id AND l.kind = 'payment'
  ) THEN
    RAISE EXCEPTION 'SALE_DEBT_PAID: this credit sale has payments against it; return it instead of voiding it';
  END IF;
  -- Reverse the still-open platform commission posting, if any.
  UPDATE public.platform_commissions
     SET status = 'reversed'
   WHERE reference_type = 'pos_sale'
     AND reference_id = v_sale.id
     -- 985: a credit sale's commission is written 'deferred' and only becomes
     -- 'computed' when the debt is collected. A void of an uncollected credit
     -- sale must reverse it too, or the platform keeps a commission on a sale
     -- that no longer exists.
     AND status IN ('computed', 'deferred');
  -- Reverse what is still OWED on this sale, not "one reversal per charge row".
  -- Keying on the charge row made the check "is there any reversal for this sale", so a
  -- partial return that had already reversed part of the charge suppressed the void's
  -- own reversal entirely and the remaining debt survived on a voided sale. The amount
  -- is the identity: one reversal for the outstanding balance, and the check asks
  -- whether that balance has already been reversed.
  INSERT INTO public.pos_debt_ledger
    (merchant_id, customer_id, sale_id, client_op_id, kind, amount, note, created_by)
  SELECT v_sale.merchant_id, v_sale.pos_customer_id, p_sale_id,
         md5('void-reversal:' || p_sale_id::text || ':' || b.open_amt::text)::uuid,
         'reversal', b.open_amt, 'عكس مديونية لإلغاء العملية', p_actor
    FROM (SELECT COALESCE(sum(CASE d.kind WHEN 'charge' THEN d.amount
                                         WHEN 'reversal' THEN -d.amount
                                         WHEN 'payment' THEN -d.amount ELSE 0 END), 0) AS open_amt
            FROM public.pos_debt_ledger d WHERE d.sale_id = p_sale_id) b
   WHERE v_sale.pos_customer_id IS NOT NULL
     AND b.open_amt > 0
     AND NOT EXISTS (SELECT 1 FROM public.pos_debt_ledger r
                      WHERE r.sale_id = p_sale_id AND r.kind = 'reversal'
                        AND r.client_op_id = md5('void-reversal:' || p_sale_id::text || ':' || b.open_amt::text)::uuid)
  ON CONFLICT (merchant_id, client_op_id) DO NOTHING;
  UPDATE public.pos_sales
     SET voided_at = now(), voided_by = p_actor,
         void_reason = NULLIF(btrim(coalesce(p_reason, '')), ''),
         status = 'voided', updated_at = now()
   WHERE id = v_sale.id;
  RETURN jsonb_build_object('id', p_sale_id, 'voided', true);
END;
$function$;

-- The state this rollback exists to produce, asserted rather than assumed.
DO $r1053b$
DECLARE v_src text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = to_regprocedure('public._pos_void_core(uuid,text,uuid)');
  ASSERT v_src IS NOT NULL, '1053 rollback: _pos_void_core is missing';
  IF md5(v_src) IS DISTINCT FROM '5d9080e5148a635e2c859d9ef54b385e' OR length(v_src) <> 4959 THEN
    RAISE EXCEPTION '1053 rollback: _pos_void_core is not the body 985 installs (live md5 %, length %)', md5(v_src), length(v_src);
  END IF;
END
$r1053b$;
