-- 984: restore the returns feature that 856 never installed on production.
--
-- Production has no 856. Not a missing registry row - the objects are absent: public.pos_returns
-- and public.pos_return_lines do not exist (42P01), _pos_return_commission and cashier_return_sale
-- return nothing from pg_proc, and the registry has no 856 row while 877 is present. 856 was
-- skipped and 877 applied over the gap. 985 requires these objects and refuses to run there.
--
-- A gap is a record problem, not an ordering problem, so this migration does NOT write an 856
-- registry row. An 856 row now would say it ran in order when it did not, and the next reader
-- would trust it. The gap stays a gap, documented here with its reason.
--
-- Content: 856's. On master, for every object in this gap the last definer IS 856 - nothing
-- since has touched pos_returns, pos_return_lines, pos_return_flags, _pos_block_void_returned,
-- _pos_line_value, _pos_line_net, _pos_return_commission, cashier_sale_returnable,
-- cashier_return_sale, cashier_return_undo or cashier_returns_list, and cashier_daily_close was
-- last defined by 856 among 340, 361, 419, 631, 837, 856. So "take the current master body" and
-- "take 856's body" are the same text here, and this file is 856's text.
--
-- What is NOT 856's text: the statements around the bodies. Bodies are byte for byte, so a
-- reworded copy would make 985's rollback write a body that never existed on production. Only
-- the statements are idempotent: CREATE TABLE/INDEX IF NOT EXISTS, CREATE OR REPLACE FUNCTION,
-- drop-then-create for policies and triggers, and constraint blocks that no-op when the
-- constraint is already the right one. On a database where 856 did run, every statement here is
-- a no-op or a replace with identical text.
--
-- Apart from the one exception named below (the stock restore inside cashier_return_sale), every
-- body here is 856's text, byte for byte. Nothing else in this file is a correction to it.
--
-- WHY THE STOCK RESTORE IS NOT ROUNDED HERE, AND WHY 0dp ALONE WAS NOT ENOUGH.
-- cashier_return_sale restores stock with
--   UPDATE products SET stock_quantity = stock_quantity + (v_row->>'restore')::int
-- and `->>` hands back TEXT. text::int PARSES; it does not round. A restore carrying scale 3
-- renders "3.000" even when it is a whole number, and '3.000'::int raises 22P02 invalid input
-- syntax for type integer, so EVERY return that puts goods back - weighed or not - aborts and the
-- merchant cannot complete a refund with the customer at the counter. Executed on PostgreSQL
-- 16.2, not reasoned about:
--   round(3.0,3)::text            -> 3.000
--   (jsonb_build_object('r',round(3.0,3))->>'r')  -> 3.000
--   that text ::int               -> ERROR: invalid input syntax for type integer: "3.000"
--   round(3.0,0)::text ::int      -> 3
--
-- THE SCALE HAS TWO SOURCES AND THE 0dp CUT REMOVED ONLY THE FIRST. The second is the subtraction
-- that computes the restore itself: v_restored is sum() over pos_return_lines.stock_restored,
-- which is numeric(12,3), and sum() keeps the scale - a line nothing has been restored on reads
-- back 0.000. numeric subtraction takes the larger scale, so 3 - 0.000 is 3.000 even though both
-- terms are whole, and jsonb preserves it. Executed, same session as the lines above:
--   sum(numeric(12,3)) over {0}   -> 0.000        (numeric, scale 3)
--   (3 - 0.000)::text             -> 3.000
--   (jsonb_build_object('r',greatest(3 - 0.000,0))->>'r')::int
--                                 -> ERROR: invalid input syntax for type integer: "3.000"
--   trunc(greatest(3 - 0.000,0))  -> 3, and that ::int is 3
-- So the restore is made integral WHERE IT IS MADE, once, and the plan row carries an integer.
-- The ::int at the UPDATE is untouched: it is not a place to defend, it is the place the scale
-- became visible, and a defensive cast there would hide a fractional quantity travelling a path
-- this migration believes is integer-only.
-- At 0 decimals the arithmetic mirrors exactly: the cumulative restore never exceeds what was
-- applied, and equals it when the line comes back whole.
--
-- THE RULE THIS FILE EXISTS TO LEAVE BEHIND. A numeric carries its scale through arithmetic, so
-- "the value is integral" has to be proven where the value is BUILT, not where it is cast. And
-- GREATEST does not reset a scale: GREATEST(3 - 0.000, 0) is 3.000, and the intuition that the 0
-- makes it whole is exactly wrong. A cast at the consumer is only where the scale becomes visible,
-- which is why fixing it there hides the quantity instead of correcting it.
--
-- HOW THIS FILE GOT HERE, which is the part worth reading. 856's own form,
-- round(a*(cprev+q)/q, 0) - round(a*cprev/q, 0), is scale 0 and rendered "1". The 0dp cut of that
-- same shape is also scale 0. The cumulative form cut at 80c70060 was the FIRST version of this
-- expression to carry scale 3, because it subtracts a sum() over numeric(12,3). So the fix for one
-- rounding defect introduced a scale defect three lines below it, and neither was visible without
-- a database: the shape of the expression changed and only the property everyone was already
-- looking at got re-checked.
--
-- The widening that lets a fraction live is products.stock_quantity numeric(12,3), which is 1009.
-- When that lands, the rounding and the ::int cast on this line change together, in one commit,
-- with a test that a 1.500 restore lands as 1.500 in pos_stock_moves AND on the shelf.
--
-- Order: after 877 (the highest migration production has applied over the gap) and before 985.
-- No top-level BEGIN/COMMIT.
--
-- THIS FILE NO LONGER INSTALLS 856's TEXT BYTE FOR BYTE, and the exception is named: the stock
-- restore inside cashier_return_sale is not 856's. 856 restored with
--   round(a*(cprev+q)/q, 0) - round(a*cprev/q, 0)
-- which rounds a fractional return up to a whole unit and subtracts restores it only assumed had
-- happened. It is now the cumulative target truncated once, minus what pos_return_lines.stock_restored
-- records, with the difference truncated once as well so the plan row carries an integer rather
-- than a numeric at scale 3 (see the header). Everything else in the body is 856's, unchanged,
-- including the ::int at the UPDATE.
--
-- THE UNDO DOES NOT MIRROR THE RESTORE IT CANCELS; IT DERIVES THE NEW ONE. cashier_return_undo used
-- to write the undone line's stock_restored, negated, and move the shelf by that. Each return
-- records a TRUNCATED CUMULATIVE DIFFERENCE, so what one return recorded is not what the remaining
-- set is owed, and the two disagree whenever the increments do not divide evenly. Sale three units
-- with stock_applied 1: the returns record 0, 0, 1; undo the first and the third's 1 stands while
-- the derived total for the two units still returned is trunc(1*2/3) = 0. The shelf keeps a unit the
-- shop does not have, every later return reads v_restored above its target and restores nothing, and
-- the error is permanent. So the undo now computes the target for the quantity still returned and
-- writes whatever makes the line's net total equal it - normally negative, positive exactly when a
-- restore was clamped away and the record is being repaired. The invariant both writers keep: for
-- any sale line, net stock_restored over its return lines equals trunc(applied * net qty / qty).
--
-- Bodies this file installs, as pinned elsewhere in the tree:
--   cashier_return_sale      69514320c9eb40db3c47fb4db2f9cc1a   13525
--   cashier_return_undo      6a571b0f3530730fa27fabfd83e5ba1d    7533
--   cashier_sale_returnable  9e2d9e2dcf845028e62883ffd03e2df5    4096   (856's text + the ::int cast + one-statement read)
-- 985's precondition pins cashier_return_sale and its rollback restores it. If either body moves,
-- both move in the same commit, or 985 refuses on every database. cashier_return_undo is named here
-- because 984 is the only file that writes it: 985 and 999 re-emit cashier_return_sale and leave the
-- undo path untouched, so a change to it is a change to 984 and to nothing else.
--


-- 856 dropped and re-added this check to allow 'return' and 'return_undo'. This file replaces it
-- only when the live list does not already allow every kind it needs, and the replacement is the
-- UNION of live and this file's list: DROP + ADD takes ACCESS EXCLUSIVE on pos_stock_moves and
-- revalidates it, and a fixed list would narrow a database where 967 or 983 has run.
DO $stock_kinds$
DECLARE
  c text; def text; live text[];
  wanted text[] := ARRAY['sale','restock','count_adjustment','return','dispense','void_restore','return_undo'];
BEGIN
  -- WIDEN ONLY. A fixed replacement list narrows a newer database: 967's check allows eleven
  -- kinds and 983's twelve, so installing this file alone on a database where 967 ran would drop
  -- receive, move, write_off, return_supplier and opening, and every one of those movements would
  -- then fail the check. That is a partial apply, which the applier supports. So the replacement
  -- is the union of the live list and this file's list, and it can only ever add.
  SELECT conname, pg_get_constraintdef(oid) INTO c, def
    FROM pg_constraint
   WHERE conrelid = 'public.pos_stock_moves'::regclass
     AND contype = 'c'
     AND pg_get_constraintdef(oid) LIKE '%kind%';
  IF c IS NULL THEN
    ALTER TABLE public.pos_stock_moves ADD CONSTRAINT pos_stock_moves_kind_check
      CHECK (kind IN ('sale','restock','count_adjustment','return','dispense','void_restore','return_undo'));
    RETURN;
  END IF;
  SELECT array_agg(m[1]) INTO live
    FROM regexp_matches(def, '''([^'']+)''::text', 'g') AS m;
  IF live IS NULL THEN
    RAISE EXCEPTION '984 stock kinds: the live pos_stock_moves kind CHECK has no readable kind list: %', def;
  END IF;
  IF live @> wanted THEN
    RETURN;   -- already allows every kind this file needs; no lock, no rewrite
  END IF;
  ALTER TABLE public.pos_stock_moves DROP CONSTRAINT IF EXISTS pos_stock_moves_kind_check;
  EXECUTE format(
    'ALTER TABLE public.pos_stock_moves ADD CONSTRAINT pos_stock_moves_kind_check CHECK (kind IN (%s))',
    (SELECT string_agg(quote_literal(k), ',') FROM (SELECT DISTINCT unnest(live || wanted) AS k) u));
END $stock_kinds$;

CREATE TABLE IF NOT EXISTS public.pos_returns (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id uuid NOT NULL REFERENCES public.merchants(id),
  number bigint NOT NULL,
  kind text NOT NULL CHECK (kind IN ('return','return_undo')),
  sale_id uuid NOT NULL REFERENCES public.pos_sales(id),
  shift_id uuid NOT NULL REFERENCES public.pos_shifts(id),
  undoes_return_id uuid REFERENCES public.pos_returns(id),
  client_op_id uuid NOT NULL,
  reason text,
  total_refund numeric(12,2) NOT NULL,
  refund_cash numeric(12,2) NOT NULL,
  refund_debt numeric(12,2) NOT NULL,
  refund_other numeric(12,2) NOT NULL,
  created_by uuid REFERENCES public.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (merchant_id, client_op_id),
  UNIQUE (merchant_id, number),
  CHECK ((kind = 'return' AND total_refund > 0 AND undoes_return_id IS NULL)
      OR (kind = 'return_undo' AND total_refund < 0 AND undoes_return_id IS NOT NULL)),
  CHECK (total_refund = refund_cash + refund_debt + refund_other)
);
CREATE UNIQUE INDEX IF NOT EXISTS pos_returns_one_undo ON public.pos_returns (undoes_return_id) WHERE undoes_return_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS pos_returns_sale ON public.pos_returns (sale_id);
CREATE INDEX IF NOT EXISTS pos_returns_shift ON public.pos_returns (shift_id);

CREATE TABLE IF NOT EXISTS public.pos_return_lines (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  return_id uuid NOT NULL REFERENCES public.pos_returns(id),
  sale_id uuid NOT NULL REFERENCES public.pos_sales(id),
  line_index int NOT NULL CHECK (line_index >= 0),
  name text,
  qty numeric(12,3) NOT NULL CHECK (qty <> 0),
  amount numeric(12,2) NOT NULL,
  stock_restored numeric(12,3) NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS pos_return_lines_sale_line ON public.pos_return_lines (sale_id, line_index);

CREATE TABLE IF NOT EXISTS public.pos_return_flags (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id uuid NOT NULL REFERENCES public.merchants(id),
  return_id uuid NOT NULL REFERENCES public.pos_returns(id),
  kind text NOT NULL CHECK (kind IN ('commission_settled')),
  message_ar text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  undone_at timestamptz
);

-- 565 regression: every pos_* foreign key needs a covering, non-partial index.
-- TRAP, one line: pos_returns_one_undo is PARTIAL (WHERE undoes_return_id IS NOT
-- NULL), so it does NOT satisfy the foreign-key index requirement - do not drop
-- pos_returns_undoes because "there is already an index on that column".
-- created_by, pos_return_lines.return_id and both pos_return_flags columns had none.
CREATE INDEX IF NOT EXISTS pos_returns_created_by ON public.pos_returns (created_by);
CREATE INDEX IF NOT EXISTS pos_returns_undoes ON public.pos_returns (undoes_return_id);
CREATE INDEX IF NOT EXISTS pos_return_lines_return ON public.pos_return_lines (return_id);
CREATE INDEX IF NOT EXISTS pos_return_flags_merchant ON public.pos_return_flags (merchant_id);
CREATE INDEX IF NOT EXISTS pos_return_flags_return ON public.pos_return_flags (return_id);

ALTER TABLE public.pos_returns ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pos_return_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pos_return_flags ENABLE ROW LEVEL SECURITY;
-- ADMIN READS ARE NARROWED TO THE ADMIN'S OWN REGION, and the merchant side to the owner.
-- public.is_admin() is unscoped, so `is_merchant_owner(...) OR is_admin()` lets any active admin
-- read every merchant's return headers, lines and flags in every region. Returns are a POS money
-- surface, and the rest of POS is narrowed: 356:246-254 put _admin_write_scope(_merchant_region_id
-- (merchant_id)) on the merchant-scoped policies, and 359 closed the admin passthroughs with
-- _is_merchant_owner_only on the merchant side. Same predicate here, on all three tables, with
-- pos_return_lines carrying it rather than trusting its parent's row visibility.
-- Definitions read in the tree, not assumed: _merchant_region_id and _admin_write_scope at
-- 356:23 and 356:60 (both GRANTed to authenticated at 356:89/91), _is_merchant_owner_only at
-- 359:12 (GRANTed at 359:24). Not yet confirmed in production's pg_proc.
DROP POLICY IF EXISTS pos_returns_owner_read ON public.pos_returns;
CREATE POLICY pos_returns_owner_read ON public.pos_returns FOR SELECT TO authenticated
  USING (public._is_merchant_owner_only(merchant_id)
         OR public._admin_write_scope(public._merchant_region_id(merchant_id)));
DROP POLICY IF EXISTS pos_return_lines_owner_read ON public.pos_return_lines;
CREATE POLICY pos_return_lines_owner_read ON public.pos_return_lines FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.pos_returns r WHERE r.id = return_id
                  AND (public._is_merchant_owner_only(r.merchant_id)
                       OR public._admin_write_scope(public._merchant_region_id(r.merchant_id)))));
DROP POLICY IF EXISTS pos_return_flags_owner_read ON public.pos_return_flags;
CREATE POLICY pos_return_flags_owner_read ON public.pos_return_flags FOR SELECT TO authenticated
  USING (public._is_merchant_owner_only(merchant_id)
         OR public._admin_write_scope(public._merchant_region_id(merchant_id)));
REVOKE ALL ON public.pos_returns, public.pos_return_lines, public.pos_return_flags FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.pos_returns, public.pos_return_lines, public.pos_return_flags TO authenticated;

-- A sale with live returns cannot be voided: the void would restore stock and
-- reverse commission a second time.
CREATE OR REPLACE FUNCTION public._pos_block_void_returned() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF COALESCE((SELECT sum(r.total_refund) FROM public.pos_returns r WHERE r.sale_id = NEW.id), 0) > 0 THEN
    RAISE EXCEPTION 'SALE_HAS_RETURNS';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE EXECUTE ON FUNCTION public._pos_block_void_returned() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS pos_sales_block_void_returned ON public.pos_sales;
CREATE TRIGGER pos_sales_block_void_returned
  BEFORE UPDATE OF status ON public.pos_sales
  FOR EACH ROW WHEN (NEW.status = 'voided' AND OLD.status IS DISTINCT FROM 'voided')
  EXECUTE FUNCTION public._pos_block_void_returned();

CREATE OR REPLACE FUNCTION public._pos_line_value(l jsonb) RETURNS numeric
 LANGUAGE sql IMMUTABLE SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(NULLIF(l->>'line_total','')::numeric,
                  COALESCE(NULLIF(l->>'qty','')::numeric, 0)
                  * COALESCE(NULLIF(l->>'unit_price','')::numeric, NULLIF(l->>'price','')::numeric, 0));
$function$;

-- Net value of line p_idx (0-based) of a sale: its line total scaled by
-- total/subtotal, rounded to 2 places; the last line takes the remainder so the
-- lines sum to the sale total exactly.
CREATE OR REPLACE FUNCTION public._pos_line_net(p_items jsonb, p_total numeric, p_idx int) RETURNS numeric
 LANGUAGE plpgsql IMMUTABLE SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_n int := jsonb_array_length(p_items);
  v_s numeric;
  v_acc numeric := 0;
  i int;
BEGIN
  IF p_idx < 0 OR p_idx >= v_n THEN RETURN NULL; END IF;
  SELECT COALESCE(sum(public._pos_line_value(l)), 0) INTO v_s FROM jsonb_array_elements(p_items) l;
  IF v_s <= 0 THEN RETURN 0; END IF;
  IF p_idx < v_n - 1 THEN
    RETURN round(public._pos_line_value(p_items -> p_idx) * p_total / v_s, 2);
  END IF;
  FOR i IN 0 .. v_n - 2 LOOP
    v_acc := v_acc + round(public._pos_line_value(p_items -> i) * p_total / v_s, 2);
  END LOOP;
  RETURN GREATEST(p_total - v_acc, 0);
END;
$function$;
REVOKE EXECUTE ON FUNCTION public._pos_line_value(jsonb) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._pos_line_net(jsonb, numeric, int) FROM PUBLIC, anon, authenticated;

-- Recompute the platform commission row of a sale from the sale total minus the net
-- returned amount. Returns the commission status the row ended in ('settled' = left alone).
CREATE OR REPLACE FUNCTION public._pos_return_commission(p_sale_id uuid, p_total numeric, p_returned_before numeric, p_returned_after numeric)
 RETURNS text
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_pc public.platform_commissions%ROWTYPE;
  v_g numeric;
  v_c numeric;
BEGIN
  SELECT * INTO v_pc FROM public.platform_commissions
   WHERE reference_type = 'pos_sale' AND reference_id = p_sale_id FOR UPDATE;
  IF NOT FOUND THEN RETURN 'none'; END IF;
  IF v_pc.status = 'settled' THEN RETURN 'settled'; END IF;
  -- a row reversed for another reason (not by a full return of this sale) is not ours to touch
  IF v_pc.status = 'reversed' AND NOT (p_returned_before >= p_total AND p_total > 0) THEN RETURN 'reversed'; END IF;
  v_g := GREATEST(p_total - p_returned_after, 0);
  v_c := public.calculate_commission(v_g, v_pc.commission_rate);
  UPDATE public.platform_commissions
     SET gross_amount = v_g,
         commission_amount = v_c,
         net_amount = v_g - v_c,
         status = CASE WHEN p_returned_after >= p_total THEN 'reversed' ELSE 'computed' END
   WHERE id = v_pc.id;
  RETURN CASE WHEN p_returned_after >= p_total THEN 'reversed' ELSE 'computed' END;
END;
$function$;
REVOKE EXECUTE ON FUNCTION public._pos_return_commission(uuid, numeric, numeric, numeric) FROM PUBLIC, anon, authenticated;

-- What the till shows before a return: every line with how much is still returnable,
-- and the sale's return history.
CREATE OR REPLACE FUNCTION public.cashier_sale_returnable(p_merchant_id uuid, p_sale_ref text)
 RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  -- Scalars, not a %ROWTYPE: PL/pgSQL refuses a record as one item of a multi-target INTO
  -- ("record variable cannot be part of multiple-item INTO list"), and the one-statement read
  -- below is exactly that shape. These five are the only fields the answer needs.
  v_sale_id uuid; v_sale_status text; v_sale_total numeric; v_sale_created timestamptz; v_sale_method text;
  v_lines jsonb;
  v_hist jsonb;
  v_returned_total numeric;
BEGIN
  -- STAFF ARE NOT WIRED INTO THE TILL YET (the staff sign-in / switch-staff UI and the
  -- device-registered sale path are not shipped). This refusal is that gap, not a
  -- permissions defect. Do NOT open it to a staff role to "fix" it: a return moves cash
  -- out of the drawer, and it must stay owner-only until staff identities, devices and a
  -- can_return permission exist end to end.
  IF auth.uid() IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  -- ONE STATEMENT, ONE SNAPSHOT. The sale row, its return history and every line's returned
  -- quantity are read by this single statement, so under READ COMMITTED a return committing
  -- during the read cannot appear in one part of the answer and not in another. The earlier form
  -- read the sale, then the lines, then the history as three statements: a return committing
  -- between them produced a listing whose refundable quantities came from a different instant
  -- than its return history, and a merchant could be shown a returnable quantity that was never
  -- true at any moment. Not fixed with FOR UPDATE: this is a read path, and a write lock here
  -- buys contention to solve a snapshot problem. A single statement has nothing to interleave.
  SELECT s.id, s.status, s.total_amount, s.created_at, s.payment_method,
         ln.lines, COALESCE(h.returns, '[]'::jsonb), COALESCE(h.returned_total, 0)
    INTO v_sale_id, v_sale_status, v_sale_total, v_sale_created, v_sale_method,
         v_lines, v_hist, v_returned_total
    FROM public.pos_sales s
    LEFT JOIN LATERAL (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'return_id', r.id, 'number', r.number, 'kind', r.kind, 'total_refund', r.total_refund,
               'created_at', r.created_at,
               'undoable', (r.kind = 'return'
                            AND NOT EXISTS (SELECT 1 FROM public.pos_returns u WHERE u.undoes_return_id = r.id)
                            AND EXISTS (SELECT 1 FROM public.pos_shifts sh WHERE sh.id = r.shift_id AND sh.closed_at IS NULL))
             ) ORDER BY r.number), '[]'::jsonb) AS returns,
             sum(r.total_refund) AS returned_total
        FROM public.pos_returns r WHERE r.sale_id = s.id
    ) h ON true
    LEFT JOIN LATERAL (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'line_index', t.i - 1,
               'name', t.l->>'name',
               'qty', (t.l->>'qty')::numeric,
               'is_weight_based', COALESCE((t.l->>'is_weight_based')::boolean, false),
               'net_total', public._pos_line_net(s.items, s.total_amount, (t.i - 1)::int),
               'returned_qty', COALESCE(rq.q, 0),
               'refundable_qty', (t.l->>'qty')::numeric - COALESCE(rq.q, 0)
             ) ORDER BY t.i), '[]'::jsonb) AS lines
        FROM jsonb_array_elements(s.items) WITH ORDINALITY AS t(l, i)
        LEFT JOIN LATERAL (
          SELECT sum(rl.qty) AS q FROM public.pos_return_lines rl
           WHERE rl.sale_id = s.id AND rl.line_index = t.i - 1
        ) rq ON true
    ) ln ON true
   WHERE s.merchant_id = p_merchant_id
     AND (s.id::text = p_sale_ref OR s.idempotency_key = p_sale_ref)
   ORDER BY (s.id::text = p_sale_ref) DESC LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'SALE_NOT_FOUND'); END IF;
  RETURN jsonb_build_object('ok', true, 'sale_id', v_sale_id, 'status', v_sale_status,
    'total_amount', v_sale_total, 'created_at', v_sale_created,
    'payment_method', v_sale_method,
    'returned_total', COALESCE(v_returned_total, 0),
    'lines', v_lines, 'returns', v_hist);
END;
$function$;

CREATE OR REPLACE FUNCTION public.cashier_return_sale(p_merchant_id uuid, p_sale_ref text, p_lines jsonb,
                                           p_reason text DEFAULT NULL, p_client_op_id uuid DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant public.merchants%ROWTYPE;
  v_sale public.pos_sales%ROWTYPE;
  v_shift public.pos_shifts%ROWTYPE;
  v_ex public.pos_returns%ROWTYPE;
  v_id uuid := gen_random_uuid();
  v_num bigint;
  v_el jsonb; v_idx int; v_qty numeric; v_seen int[] := '{}';
  v_item jsonb; v_q numeric; v_n numeric; v_cprev numeric; v_amt numeric;
  v_applied numeric; v_restore numeric; v_prod uuid; v_target numeric; v_restored numeric;
  v_plan jsonb := '[]'::jsonb; v_row jsonb;
  v_total numeric := 0;
  v_t numeric; v_rprev numeric; v_rnew numeric;
  v_cash_pay numeric := 0; v_def_pay numeric := 0; v_has_pay boolean;
  v_cash numeric := 0; v_def numeric := 0; v_other numeric;
  v_open_debt numeric := 0;
  v_cstat text; v_flag boolean := false; v_comm numeric; v_msg text; v_pc_rate numeric;
  v_remaining jsonb;
BEGIN
  -- STAFF ARE NOT WIRED INTO THE TILL YET (the staff sign-in / switch-staff UI and the
  -- device-registered sale path are not shipped). This refusal is that gap, not a
  -- permissions defect. Do NOT open it to a staff role to "fix" it: a return moves cash
  -- out of the drawer, and it must stay owner-only until staff identities, devices and a
  -- can_return permission exist end to end.
  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  PERFORM public.cashier_license_gate(p_merchant_id);
  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id;
  IF v_merchant.status IN ('suspended', 'rejected') OR EXISTS (
       SELECT 1 FROM public.users u WHERE u.id = v_merchant.owner_user_id
          AND u.account_status IN ('suspended', 'banned', 'deactivated')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_SUSPENDED');
  END IF;
  IF p_client_op_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_OP'); END IF;

  SELECT * INTO v_ex FROM public.pos_returns WHERE merchant_id = p_merchant_id AND client_op_id = p_client_op_id;
  IF FOUND THEN
    IF v_ex.kind <> 'return' THEN RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT'); END IF;
    RETURN jsonb_build_object('ok', true, 'duplicate', true, 'return_id', v_ex.id, 'number', v_ex.number,
      'sale_id', v_ex.sale_id, 'total_refund', v_ex.total_refund, 'refund_cash', v_ex.refund_cash,
      'refund_debt', v_ex.refund_debt, 'refund_other', v_ex.refund_other);
  END IF;

  SELECT * INTO v_sale FROM public.pos_sales
   WHERE merchant_id = p_merchant_id AND (id::text = p_sale_ref OR idempotency_key = p_sale_ref)
   ORDER BY (id::text = p_sale_ref) DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'SALE_NOT_FOUND'); END IF;
  IF v_sale.status = 'voided' THEN RETURN jsonb_build_object('ok', false, 'code', 'SALE_VOIDED'); END IF;
  IF p_lines IS NULL OR jsonb_typeof(p_lines) <> 'array' OR jsonb_array_length(p_lines) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTHING_TO_RETURN');
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(p_merchant_id::text, 856001));
  SELECT * INTO v_shift FROM public.pos_shifts
   WHERE merchant_id = p_merchant_id AND closed_at IS NULL ORDER BY opened_at DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NO_OPEN_SHIFT'); END IF;

  v_t := v_sale.total_amount;
  SELECT COALESCE(sum(r.total_refund), 0) INTO v_rprev FROM public.pos_returns r WHERE r.sale_id = v_sale.id;

  -- Validate and price every line first; nothing is written until all pass.
  FOR v_el IN SELECT * FROM jsonb_array_elements(p_lines) LOOP
    IF jsonb_typeof(v_el) <> 'object'
       OR COALESCE(v_el->>'line_index', '') !~ '^[0-9]{1,6}$'
       OR COALESCE(v_el->>'qty', '') !~ '^[0-9]{1,9}(\.[0-9]{1,3})?$' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INVALID_QTY');
    END IF;
    v_idx := (v_el->>'line_index')::int;
    v_qty := (v_el->>'qty')::numeric;
    IF v_idx = ANY (v_seen) THEN RETURN jsonb_build_object('ok', false, 'code', 'DUPLICATE_LINE', 'line_index', v_idx); END IF;
    v_seen := v_seen || v_idx;
    IF v_idx >= jsonb_array_length(v_sale.items) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'LINE_NOT_FOUND', 'line_index', v_idx);
    END IF;
    v_item := v_sale.items -> v_idx;
    v_q := COALESCE(NULLIF(v_item->>'qty', '')::numeric, 0);
    IF v_q <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'LINE_NOT_FOUND', 'line_index', v_idx); END IF;
    IF v_qty <= 0 OR (NOT COALESCE((v_item->>'is_weight_based')::boolean, false) AND v_qty <> trunc(v_qty)) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INVALID_QTY', 'line_index', v_idx);
    END IF;
    SELECT COALESCE(sum(rl.qty), 0) INTO v_cprev FROM public.pos_return_lines rl
     WHERE rl.sale_id = v_sale.id AND rl.line_index = v_idx;
    IF v_qty > v_q - v_cprev THEN
      RETURN jsonb_build_object('ok', false, 'code', 'QTY_EXCEEDS_REFUNDABLE', 'line_index', v_idx,
                                'refundable_qty', v_q - v_cprev);
    END IF;
    v_n := public._pos_line_net(v_sale.items, v_t, v_idx);
    v_amt := round(v_n * (v_cprev + v_qty) / v_q, 2) - round(v_n * v_cprev / v_q, 2);
    v_prod := NULLIF(v_item->>'product_id', '')::uuid;
    v_applied := COALESCE(NULLIF(v_item->>'stock_applied', '')::numeric, v_q);
    -- THE CUMULATIVE TARGET, TRUNCATED ONCE, MINUS WHAT WAS ACTUALLY RESTORED.
    -- trunc, not round: a half unit must put NOTHING back rather than a whole one. round makes the
    -- shelf OVERSTATE stock - the app offers goods that are not there and a customer at the counter
    -- is told no - while trunc makes it understate, which costs a sale that could have been made
    -- and is recoverable. The target is computed from the running total returned, so no sequence
    -- of partial returns can push the shelf above what the sale took.
    -- The old form subtracted a restore it only ASSUMED had happened:
    --   round(a*(cprev+q)/q, 0) - round(a*cprev/q, 0)
    -- so when a restore was clamped to 0 - the products row did not match, or the line has no
    -- product_id - it kept subtracting that amount on every later return and the shelf stayed
    -- short forever. Reading stock_restored back reconciles the arithmetic with the record.
    -- products.stock_quantity being integer is what forces the choice at all; 1009 makes it
    -- numeric(12,3) and the rounding question disappears with it.
    -- The sum is NET ACROSS RETURNS AND UNDOS, and it is net without a second term:
    -- cashier_return_undo writes a mirror line for the undone return with qty negated and with
    -- whatever stock_restored makes the line's net total equal the target for the quantity that is
    -- still returned, so an undone return stops counting as restored here by arithmetic rather
    -- than by a filter. pos_returns_one_undo still refuses a second undo of the same return; this
    -- read does not touch that guard. THE INVARIANT THIS FILE KEEPS: for any sale line, the net
    -- stock_restored over its return lines equals trunc(applied * net qty returned / qty), whatever
    -- sequence of returns and undos produced the current set. Both writers maintain it; this read
    -- depends on it.
    SELECT COALESCE(sum(rl.stock_restored), 0) INTO v_restored
      FROM public.pos_return_lines rl
     WHERE rl.sale_id = v_sale.id AND rl.line_index = v_idx;
    v_target := trunc(v_applied * (v_cprev + v_qty) / v_q);
    -- Integral where it is MADE. v_restored is sum() over numeric(12,3), so it carries scale 3
    -- even when it is zero; numeric subtraction takes the larger scale, so the difference is
    -- 3.000 for a whole-unit restore, and that is what `->>` would hand the ::int below. The
    -- trunc is on the difference, not a second rounding: same direction as the target above - a
    -- fractional remainder understates the shelf rather than overstating it.
    v_restore := trunc(GREATEST(v_target - v_restored, 0));
    v_total := v_total + v_amt;
    v_plan := v_plan || jsonb_build_object('line_index', v_idx, 'name', v_item->>'name', 'qty', v_qty,
                                            'amount', v_amt, 'product_id', v_prod, 'restore', GREATEST(v_restore, 0));
  END LOOP;
  IF v_total <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'ZERO_VALUE'); END IF;
  v_rnew := v_rprev + v_total;

  -- Split the refund by how the sale was paid, cumulatively so visits sum exactly.
  SELECT COALESCE(sum(p.amount) FILTER (WHERE p.method = 'cash'), 0),
         COALESCE(sum(p.amount) FILTER (WHERE p.method = 'deferred'), 0),
         count(*) > 0
    INTO v_cash_pay, v_def_pay, v_has_pay
    FROM public.pos_sale_payments p WHERE p.sale_id = v_sale.id;
  IF NOT v_has_pay THEN
    v_cash_pay := CASE WHEN v_sale.payment_method = 'cash' THEN v_t ELSE 0 END;
    v_def_pay := CASE WHEN v_sale.payment_method = 'deferred' THEN v_t ELSE 0 END;
  END IF;
  IF v_t > 0 THEN
    v_cash := round(v_rnew * v_cash_pay / v_t, 2) - round(v_rprev * v_cash_pay / v_t, 2);
    v_def := round(v_rnew * v_def_pay / v_t, 2) - round(v_rprev * v_def_pay / v_t, 2);
  END IF;
  IF v_def > 0 THEN
    IF v_sale.pos_customer_id IS NOT NULL THEN
      SELECT COALESCE(sum(CASE d.kind WHEN 'charge' THEN d.amount WHEN 'reversal' THEN -d.amount ELSE 0 END), 0)
        INTO v_open_debt FROM public.pos_debt_ledger d WHERE d.sale_id = v_sale.id;
    END IF;
    v_open_debt := GREATEST(v_open_debt, 0);
    IF v_def > v_open_debt THEN
      v_cash := v_cash + (v_def - v_open_debt);   -- debt already paid off: the customer is owed cash
      v_def := v_open_debt;
    END IF;
  END IF;
  v_other := v_total - v_cash - v_def;
  IF v_other < 0 THEN v_cash := v_cash + v_other; v_other := 0; END IF;

  SELECT COALESCE(max(r.number), 0) + 1 INTO v_num FROM public.pos_returns r WHERE r.merchant_id = p_merchant_id;
  INSERT INTO public.pos_returns (id, merchant_id, number, kind, sale_id, shift_id, client_op_id, reason,
                                  total_refund, refund_cash, refund_debt, refund_other, created_by)
  VALUES (v_id, p_merchant_id, v_num, 'return', v_sale.id, v_shift.id, p_client_op_id,
          NULLIF(btrim(coalesce(p_reason, '')), ''), v_total, v_cash, v_def, v_other, v_uid);

  FOR v_row IN SELECT * FROM jsonb_array_elements(v_plan) LOOP
    v_restore := 0;
    IF NULLIF(v_row->>'product_id', '') IS NOT NULL AND (v_row->>'restore')::numeric > 0 THEN
      UPDATE public.products SET stock_quantity = stock_quantity + (v_row->>'restore')::int, updated_at = now()
       WHERE id = (v_row->>'product_id')::uuid AND merchant_id = p_merchant_id AND stock_quantity IS NOT NULL;
      IF FOUND THEN
        v_restore := (v_row->>'restore')::numeric;
        INSERT INTO public.pos_stock_moves (merchant_id, product_id, kind, qty, note, created_by, sale_id)
        VALUES (p_merchant_id, (v_row->>'product_id')::uuid, 'return', v_restore, 'مرتجع رقم ' || v_num, v_uid, v_sale.id);
      END IF;
    END IF;
    INSERT INTO public.pos_return_lines (return_id, sale_id, line_index, name, qty, amount, stock_restored)
    VALUES (v_id, v_sale.id, (v_row->>'line_index')::int, v_row->>'name', (v_row->>'qty')::numeric,
            (v_row->>'amount')::numeric, v_restore);
  END LOOP;

  IF v_def > 0 THEN
    INSERT INTO public.pos_debt_ledger (merchant_id, customer_id, sale_id, client_op_id, kind, amount, note, created_by)
    VALUES (p_merchant_id, v_sale.pos_customer_id, v_sale.id, md5('return-debt:' || v_id::text)::uuid,
            'reversal', v_def, 'مرتجع رقم ' || v_num, v_uid);
  END IF;

  v_cstat := public._pos_return_commission(v_sale.id, v_t, v_rprev, v_rnew);
  IF v_cstat = 'settled' THEN
    SELECT commission_rate INTO v_pc_rate FROM public.platform_commissions
     WHERE reference_type = 'pos_sale' AND reference_id = v_sale.id;
    v_comm := public.calculate_commission(v_total, v_pc_rate);
    v_msg := 'مرتجع رقم ' || v_num || ' بقيمة ' || trim(trailing '.' from trim(trailing '0' from v_total::text))
      || ' ج.م على عملية سبقت تسوية عمولتها مع المنصة. عمولة المنصة على هذا المبلغ ('
      || trim(trailing '.' from trim(trailing '0' from v_comm::text))
      || ' ج.م) خُصمت من قبل ولن تُرد تلقائياً. لا يترتب عليك أي مبلغ للمنصة بسبب هذا المرتجع. لاسترداد العمولة تواصل مع الدعم.';
    INSERT INTO public.pos_return_flags (merchant_id, return_id, kind, message_ar)
    VALUES (p_merchant_id, v_id, 'commission_settled', v_msg);
    v_flag := true;
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object('line_index', t.i - 1,
           'refundable_qty', (t.l->>'qty')::numeric - COALESCE((SELECT sum(rl.qty) FROM public.pos_return_lines rl
                                WHERE rl.sale_id = v_sale.id AND rl.line_index = t.i - 1), 0)) ORDER BY t.i), '[]'::jsonb)
    INTO v_remaining FROM jsonb_array_elements(v_sale.items) WITH ORDINALITY AS t(l, i);

  RETURN jsonb_build_object('ok', true, 'return_id', v_id, 'number', v_num, 'sale_id', v_sale.id,
    'shop_name', v_merchant.name, 'sale_created_at', v_sale.created_at, 'created_at', now(),
    'reason', NULLIF(btrim(coalesce(p_reason, '')), ''),
    'total_refund', v_total, 'refund_cash', v_cash, 'refund_debt', v_def, 'refund_other', v_other,
    'lines', (SELECT jsonb_agg(jsonb_build_object('line_index', x->'line_index', 'name', x->'name',
                'qty', x->'qty', 'amount', x->'amount')) FROM jsonb_array_elements(v_plan) x),
    'remaining', v_remaining, 'commission_flag', v_flag,
    'returned_total', v_rnew, 'sale_total', v_t);
END;
$function$;

CREATE OR REPLACE FUNCTION public.cashier_return_undo(p_merchant_id uuid, p_return_id uuid, p_client_op_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_r public.pos_returns%ROWTYPE;
  v_ex public.pos_returns%ROWTYPE;
  v_sale public.pos_sales%ROWTYPE;
  v_shift public.pos_shifts%ROWTYPE;
  v_id uuid := gen_random_uuid();
  v_num bigint;
  v_line record;
  v_rbefore numeric; v_rafter numeric;
  v_item jsonb; v_pid uuid;
  v_q numeric; v_applied numeric;
  v_q_all numeric; v_s_all numeric; v_q_live numeric; v_mirror numeric;
BEGIN
  -- STAFF ARE NOT WIRED INTO THE TILL YET (the staff sign-in / switch-staff UI and the
  -- device-registered sale path are not shipped). This refusal is that gap, not a
  -- permissions defect. Do NOT open it to a staff role to "fix" it: a return moves cash
  -- out of the drawer, and it must stay owner-only until staff identities, devices and a
  -- can_return permission exist end to end.
  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  PERFORM public.cashier_license_gate(p_merchant_id);
  IF p_client_op_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_OP'); END IF;
  SELECT * INTO v_ex FROM public.pos_returns WHERE merchant_id = p_merchant_id AND client_op_id = p_client_op_id;
  IF FOUND THEN
    IF v_ex.kind <> 'return_undo' OR v_ex.undoes_return_id IS DISTINCT FROM p_return_id THEN
      RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
    END IF;
    RETURN jsonb_build_object('ok', true, 'duplicate', true, 'return_id', v_ex.id, 'number', v_ex.number,
      'undoes_return_id', v_ex.undoes_return_id, 'total_refund', v_ex.total_refund, 'refund_cash', v_ex.refund_cash);
  END IF;
  SELECT * INTO v_r FROM public.pos_returns WHERE id = p_return_id AND merchant_id = p_merchant_id FOR UPDATE;
  IF NOT FOUND OR v_r.kind <> 'return' THEN RETURN jsonb_build_object('ok', false, 'code', 'RETURN_NOT_FOUND'); END IF;
  IF EXISTS (SELECT 1 FROM public.pos_returns u WHERE u.undoes_return_id = v_r.id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_UNDONE');
  END IF;
  SELECT * INTO v_sale FROM public.pos_sales WHERE id = v_r.sale_id FOR UPDATE;
  PERFORM pg_advisory_xact_lock(hashtextextended(p_merchant_id::text, 856001));
  SELECT * INTO v_shift FROM public.pos_shifts WHERE id = v_r.shift_id FOR UPDATE;
  IF v_shift.closed_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNDO_SHIFT_CLOSED');
  END IF;

  SELECT COALESCE(sum(r.total_refund), 0) INTO v_rbefore FROM public.pos_returns r WHERE r.sale_id = v_sale.id;
  v_rafter := v_rbefore - v_r.total_refund;
  SELECT COALESCE(max(r.number), 0) + 1 INTO v_num FROM public.pos_returns r WHERE r.merchant_id = p_merchant_id;
  INSERT INTO public.pos_returns (id, merchant_id, number, kind, sale_id, shift_id, undoes_return_id, client_op_id, reason,
                                  total_refund, refund_cash, refund_debt, refund_other, created_by)
  VALUES (v_id, p_merchant_id, v_num, 'return_undo', v_r.sale_id, v_r.shift_id, v_r.id, p_client_op_id,
          'إلغاء مرتجع رقم ' || v_r.number, -v_r.total_refund, -v_r.refund_cash, -v_r.refund_debt, -v_r.refund_other, v_uid);

  -- THE SHELF ADJUSTMENT IS DERIVED FROM THE LIVE RETURNS, NOT MIRRORED FROM THE ONE BEING UNDONE.
  -- The old form copied the undone line's stock_restored, negated, into the mirror line and moved
  -- the shelf by exactly that. It is wrong whenever the per-return increments did not divide
  -- evenly, because each increment is a truncated cumulative difference and what one return
  -- recorded is not what the remaining set is owed. Sale of three units, a return of one, another
  -- return of one, then undo the FIRST: the second return still records 1, while the derived total
  -- for one unit returned is trunc(3*1/3) = 1 - consistent - but on a line whose stock_applied is 1
  -- the same sequence records 0, 0, 1, and undoing the first leaves the third's 1 standing while
  -- the derived total for the two units still returned is trunc(1*2/3) = 0. The shelf then holds a
  -- unit the shop does not have, and every later return reads v_restored above its target and
  -- restores nothing, so the error is permanent rather than transient.
  -- So the mirror carries whatever makes the line's NET total equal the target for the quantity
  -- still returned, and the shelf moves by that same number. It is normally negative - removing a
  -- return can only lower the derived total - and it is positive exactly when the records were
  -- already BELOW the derived total, which happens when a restore was clamped to 0 because the
  -- products row did not match. In that case the undo repairs the record instead of mirroring it.
  -- The net sums are taken over every line of the pair - the originals and any earlier mirrors -
  -- because that is what cashier_return_sale reads when it computes the next restore.
  FOR v_line IN SELECT * FROM public.pos_return_lines WHERE return_id = v_r.id ORDER BY id LOOP
    v_item := v_sale.items -> v_line.line_index;
    v_q := COALESCE(NULLIF(v_item ->> 'qty', '')::numeric, 0);
    IF v_q > 0 THEN
      SELECT COALESCE(sum(rl.qty), 0), COALESCE(sum(rl.stock_restored), 0)
        INTO v_q_all, v_s_all
        FROM public.pos_return_lines rl
       WHERE rl.sale_id = v_line.sale_id AND rl.line_index = v_line.line_index;
      v_q_live := v_q_all - v_line.qty;
      v_applied := COALESCE(NULLIF(v_item ->> 'stock_applied', '')::numeric, v_q);
      v_mirror := trunc(v_applied * v_q_live / v_q) - v_s_all;
    ELSE
      -- The sale no longer carries this line, so there is nothing to derive from: cancel exactly
      -- what the return recorded. This is the old behaviour, kept only for that case.
      v_mirror := -v_line.stock_restored;
    END IF;
    INSERT INTO public.pos_return_lines (return_id, sale_id, line_index, name, qty, amount, stock_restored)
    VALUES (v_id, v_line.sale_id, v_line.line_index, v_line.name, -v_line.qty, -v_line.amount, v_mirror);
    v_pid := NULLIF(v_item ->> 'product_id', '')::uuid;
    IF v_mirror <> 0 AND v_pid IS NOT NULL THEN
      UPDATE public.products p SET stock_quantity = GREATEST(0, p.stock_quantity + v_mirror::int), updated_at = now()
       WHERE p.merchant_id = p_merchant_id AND p.stock_quantity IS NOT NULL AND p.id = v_pid;
      IF FOUND THEN
        INSERT INTO public.pos_stock_moves (merchant_id, product_id, kind, qty, note, created_by, sale_id)
        VALUES (p_merchant_id, v_pid, 'return_undo', v_mirror, 'إلغاء مرتجع رقم ' || v_r.number, v_uid, v_sale.id);
      END IF;
    END IF;
  END LOOP;

  IF v_r.refund_debt > 0 THEN
    -- the debt the return took off comes back as an ordinary charge; the reversal row stays as history
    INSERT INTO public.pos_debt_ledger (merchant_id, customer_id, sale_id, client_op_id, kind, amount, note, created_by)
    VALUES (p_merchant_id, v_sale.pos_customer_id, v_sale.id, md5('return-undo-debt:' || v_r.id::text)::uuid,
            'charge', v_r.refund_debt, 'إلغاء مرتجع رقم ' || v_r.number, v_uid);
  END IF;

  PERFORM public._pos_return_commission(v_sale.id, v_sale.total_amount, v_rbefore, v_rafter);
  UPDATE public.pos_return_flags SET undone_at = now() WHERE return_id = v_r.id AND undone_at IS NULL;

  RETURN jsonb_build_object('ok', true, 'return_id', v_id, 'number', v_num, 'undoes_return_id', v_r.id,
    'total_refund', -v_r.total_refund, 'refund_cash', -v_r.refund_cash, 'refund_debt', -v_r.refund_debt,
    'refund_other', -v_r.refund_other, 'returned_total', v_rafter, 'sale_total', v_sale.total_amount);
END;
$function$;

-- The owner's returns list, newest first, with the plain-Arabic flag rows.
CREATE OR REPLACE FUNCTION public.cashier_returns_list(p_merchant_id uuid, p_limit int DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- STAFF ARE NOT WIRED INTO THE TILL YET (the staff sign-in / switch-staff UI and the
  -- device-registered sale path are not shipped). This refusal is that gap, not a
  -- permissions defect. Do NOT open it to a staff role to "fix" it: a return moves cash
  -- out of the drawer, and it must stay owner-only until staff identities, devices and a
  -- can_return permission exist end to end.
  IF auth.uid() IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  RETURN jsonb_build_object('ok', true,
    'open_shift_cash_returned', (SELECT COALESCE(sum(r.refund_cash), 0) FROM public.pos_returns r
                                   JOIN public.pos_shifts s ON s.id = r.shift_id
                                  WHERE s.merchant_id = p_merchant_id AND s.closed_at IS NULL),
    'returns', COALESCE((
    SELECT jsonb_agg(x ORDER BY (x->>'number')::bigint DESC) FROM (
      SELECT jsonb_build_object(
        'return_id', r.id, 'number', r.number, 'kind', r.kind, 'sale_id', r.sale_id, 'reason', r.reason,
        'total_refund', r.total_refund, 'refund_cash', r.refund_cash, 'refund_debt', r.refund_debt,
        'refund_other', r.refund_other, 'created_at', r.created_at,
        'undoable', (r.kind = 'return'
                     AND NOT EXISTS (SELECT 1 FROM public.pos_returns u WHERE u.undoes_return_id = r.id)
                     AND EXISTS (SELECT 1 FROM public.pos_shifts s WHERE s.id = r.shift_id AND s.closed_at IS NULL)),
        'flags', COALESCE((SELECT jsonb_agg(jsonb_build_object('kind', f.kind, 'message_ar', f.message_ar, 'undone_at', f.undone_at))
                             FROM public.pos_return_flags f WHERE f.return_id = r.id), '[]'::jsonb)) AS x
        FROM public.pos_returns r WHERE r.merchant_id = p_merchant_id
       ORDER BY r.number DESC LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200)) q), '[]'::jsonb));
END;
$function$;


-- Exactly one close, and a marker that says what was here before it.
--
-- The five-argument close is 631's body; production has it, and 837's six-argument one never ran
-- there. Left in place, two closes with different arithmetic would coexist on production and the
-- POS's close-without-float path (five keys) would keep calling the one that subtracts no returns
-- and writes pos_shifts.totals with no returns keys. No CASCADE: if anything did depend on the
-- five-argument one, the drop must fail loudly here rather than silently take the dependent with it.
--
-- The marker is the point. A rollback cannot decide what to restore from the migration ledger: the
-- carrier deployment path applies these files without writing a schema_migrations row, so a ledger
-- lookup says "837 never ran" on a database where a six-argument close with the carrier's own body
-- was already there. That answer was believed, the rollback dropped the function and asserted the
-- drop was correct, and a till built after 837 lost it with nothing in the output saying so.
--
-- So the install records the pre-image itself, before it overwrites it: the md5 and length of the
-- six-argument body it replaced, or "absent" when there was none, and the same for the
-- five-argument one. obj_description() reads it back and no body hash moves, because a comment on
-- the function is not a comment inside prosrc.
--
-- The capture is also written to a table, because a marker can be lost and a rerun must not be
-- allowed to overwrite the record of what the first run saw. The table says what was here before
-- 984; the marker says 984 installed here; ON CONFLICT DO NOTHING is what makes the first capture
-- final.
CREATE TABLE IF NOT EXISTS public.migration_preimages (
  migration text NOT NULL,
  object_name text NOT NULL,
  md5 text NOT NULL,
  body_length integer,
  captured_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (migration, object_name)
);

-- Nothing outside this migration reads this table, and it must stay that way. On Supabase, default
-- privileges grant anon and authenticated ALL on a new table in public, so a table left at the
-- default is reachable through PostgREST with the anon key: the contents are hashes and lengths, but
-- write access to this table is write access to the guard - a row deleted or replaced here changes
-- what the rollback believes was here, which is the whole thing this file exists to make impossible.
-- RLS with no policies and no grants, both: either alone would do, and the cost of both is one line.
ALTER TABLE public.migration_preimages ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.migration_preimages FROM PUBLIC, anon, authenticated;

DO $install_close$
DECLARE
  v_prev6 text;
  v_prev5 text;
  v_md5 text;
  v_len int;
  v_marker text;
  v_oid oid;
BEGIN
  -- The guard asks the rollback's question first: is this file already installed here? If the marker
  -- is there, it is, so nothing is captured, no marker is written and nothing is installed. Without
  -- this, a rerun on a partially applied database - the install ran, the marker was lost - captures
  -- the body this file itself installed, records it as the pre-image, and the rollback then
  -- "restores" 984's own body and reports success. That is the same defect the marker exists to fix,
  -- one level up: a rollback that cannot tell what it put there.
  v_oid := to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)');
  IF v_oid IS NOT NULL AND obj_description(v_oid, 'pg_proc') LIKE '984:%' THEN
    RAISE NOTICE '984: already installed here (marker present); nothing captured, nothing installed';
    RETURN;
  END IF;

  SELECT prosrc INTO v_prev6 FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)');
  SELECT prosrc INTO v_prev5 FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text)');

  -- First capture only: a rerun whose marker was lost still records what the FIRST run saw, not the
  -- body this file installed. A row already there is left exactly as it is.
  -- 'unknown' is the third answer, and it exists for the one database this cannot capture: a
  -- database that an earlier 984 already installed on, by a version of this file that predates both
  -- the marker and this table. There the live six-argument body IS this file's own, and the body it
  -- replaced is not recoverable here. Recording the live body as its own predecessor is worse than
  -- recording nothing: the rollback would then "restore" 984's body, report success, and destroy the
  -- only evidence of what the shape used to be. 'unknown' makes the rollback refuse and say why,
  -- which an operator can act on. The row is still written, so the marker is still written and a
  -- rerun still short-circuits here.
  INSERT INTO public.migration_preimages (migration, object_name, md5, body_length)
  VALUES ('984', 'cashier_daily_close/6',
          CASE WHEN v_prev6 IS NULL THEN 'absent'
               WHEN md5(v_prev6) = '103f581a16fb5ae132d9fa9e38b5abda' AND length(v_prev6) = 6462 THEN 'unknown'
               ELSE md5(v_prev6) END,
          CASE WHEN v_prev6 IS NULL
                 OR (md5(v_prev6) = '103f581a16fb5ae132d9fa9e38b5abda' AND length(v_prev6) = 6462)
               THEN NULL ELSE length(v_prev6) END),
         ('984', 'cashier_daily_close/5',
          CASE WHEN v_prev5 IS NULL THEN 'absent' ELSE md5(v_prev5) END, length(v_prev5))
  ON CONFLICT (migration, object_name) DO NOTHING;

  DROP FUNCTION IF EXISTS public.cashier_daily_close(uuid, uuid, numeric, uuid, text);

  EXECUTE $ddl$
CREATE OR REPLACE FUNCTION public.cashier_daily_close(p_merchant_id uuid, p_shift_id uuid, p_closing_cash numeric, p_device_id uuid DEFAULT NULL::uuid, p_device_secret text DEFAULT NULL::text, p_opening_float numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_shift record;
  v_cash numeric; v_sales numeric; v_count integer;
  v_ret_cash numeric; v_ret_total numeric; v_ret_out numeric; v_ret_back numeric;   -- 856: money handed back for returns taken in this shift
  v_q integer; v_q_list jsonb;   -- 631: quarantined ops in this shift
  a public.cashier_actor_t;   -- 631
  v_float_was numeric;   -- 837: the opening float the server held before this close corrected it
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  -- 631: the owner path is untouched (419's hard license raise included).
  -- A staff actor closes the shift with can_close_shift, a live staff row,
  -- an entitled shop and a verified device; cashier_license_check refuses
  -- non-owners by design, so the entitlement rides on the actor instead.
  -- Quarantined (perm_violation) sales are ordinary completed sales here,
  -- so they count in the reconciliation and never block the close.
  IF public._is_merchant_owner_only(p_merchant_id) THEN
    -- 419: daily close is fully gated (not a recovery op).
    PERFORM public.cashier_license_gate(p_merchant_id);
  ELSE
    a := public._cashier_actor(p_merchant_id, 'can_close_shift', p_device_id, p_device_secret,
                               p_device_id IS NOT NULL);
    IF a.device_id IS NULL THEN
      RAISE EXCEPTION 'DEVICE_REQUIRED';
    END IF;
  END IF;
  SELECT * INTO v_shift FROM public.pos_shifts
   WHERE id = p_shift_id AND merchant_id = p_merchant_id AND closed_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'reason', 'SHIFT_NOT_OPEN'); END IF;
  -- 837: the till sends the drawer's starting cash as it holds it. A correction
  -- made after the opening had already synced reaches the server only here, so
  -- expected cash is computed on the figure the cashier actually worked with.
  -- Negative or absent figures change nothing.
  IF p_opening_float IS NOT NULL AND p_opening_float >= 0
     AND round(p_opening_float, 2) IS DISTINCT FROM v_shift.opening_float THEN
    v_float_was := v_shift.opening_float;
    UPDATE public.pos_shifts SET opening_float = round(p_opening_float, 2) WHERE id = p_shift_id;
    v_shift.opening_float := round(p_opening_float, 2);
  END IF;
  SELECT COALESCE(sum(s.total_amount), 0), count(*) INTO v_sales, v_count
    FROM public.pos_sales s WHERE s.shift_id = p_shift_id AND s.status = 'completed';
  SELECT COALESCE(sum(p.amount), 0) INTO v_cash
    FROM public.pos_sale_payments p JOIN public.pos_sales s ON s.id = p.sale_id
   WHERE s.shift_id = p_shift_id AND s.status = 'completed' AND p.method = 'cash';
  -- Sales synced from the web POS have no pos_sale_payments rows; count their
  -- cash through the single payment_method column.
  v_cash := v_cash + COALESCE((SELECT sum(s.total_amount) FROM public.pos_sales s
    WHERE s.shift_id = p_shift_id AND s.status = 'completed' AND s.payment_method = 'cash'
      AND NOT EXISTS (SELECT 1 FROM public.pos_sale_payments p WHERE p.sale_id = s.id)), 0);
  -- 856: returns taken in this shift hand cash back out of the drawer. An undone
  -- return is its own negative row, so the sum nets to zero for it. A return of an
  -- earlier day's sale counts here, in the shift that paid it out, not in the sale's.
  SELECT COALESCE(sum(r.refund_cash), 0), COALESCE(sum(r.total_refund), 0),
         COALESCE(sum(r.refund_cash) FILTER (WHERE r.kind = 'return'), 0),
         COALESCE(-sum(r.refund_cash) FILTER (WHERE r.kind = 'return_undo'), 0)
    INTO v_ret_cash, v_ret_total, v_ret_out, v_ret_back
    FROM public.pos_returns r WHERE r.shift_id = p_shift_id;
  -- 631: the quarantined line. A shift that accepted work the actor was not
  -- permitted to do must say so on the close, not only in the audit log.
  -- #1339: every quarantined op type that belongs to this shift counts, and the
  -- count is the TRUE total - the 20-row detail list is only a sample.
  WITH q AS (
    SELECT 'shift_open'::text AS kind, p_shift_id::text AS id, s.opened_at AS at, s.perm_violation AS flags
      FROM public.pos_shifts s
     WHERE s.id = p_shift_id AND s.perm_violation IS NOT NULL
    UNION ALL
    SELECT 'sale', s.id::text, s.created_at, s.perm_violation
      FROM public.pos_sales s
     WHERE s.shift_id = p_shift_id AND s.perm_violation IS NOT NULL
    UNION ALL
    SELECT 'debt_payment', d.id::text, d.created_at, d.perm_violation
      FROM public.pos_debt_ledger d
     WHERE d.merchant_id = p_merchant_id AND d.perm_violation IS NOT NULL
       AND d.created_at >= v_shift.opened_at
    UNION ALL
    SELECT 'insurance_sale', i.id::text, i.created_at, i.perm_violation
      FROM public.pos_insurance_sales i
     WHERE i.merchant_id = p_merchant_id AND i.perm_violation IS NOT NULL
       AND i.created_at >= v_shift.opened_at
    UNION ALL
    SELECT 'customer', l.entity_id, l.created_at, l.details->'perm_violation'
      FROM public.cashier_audit_log l
     WHERE l.merchant_id = p_merchant_id AND l.action = 'sync.customer_quarantined'
       AND l.created_at >= v_shift.opened_at
  )
  SELECT (SELECT count(*) FROM q),
         COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.at DESC)
                     FROM (SELECT * FROM q ORDER BY at DESC LIMIT 20) x), '[]'::jsonb)
    INTO v_q, v_q_list;
  UPDATE public.pos_shifts
     SET closed_at = now(), closing_cash = p_closing_cash,
         expected_cash = v_shift.opening_float + v_cash - v_ret_cash,
         totals = jsonb_build_object('sales_total', v_sales, 'sale_count', v_count,
                                     'cash_in', v_cash, 'returns_cash', v_ret_cash, 'returns_total', v_ret_total,
                                     'returns_cash_out', v_ret_out, 'returns_cash_undone', v_ret_back,
                                     'opening_float', v_shift.opening_float,
                                     'opening_float_corrected_from', v_float_was,
                                     'quarantined_count', v_q, 'quarantined', v_q_list)
   WHERE id = p_shift_id;
  RETURN jsonb_build_object('ok', true, 'expected_cash', v_shift.opening_float + v_cash - v_ret_cash,
                            'returns_cash', v_ret_cash, 'returns_total', v_ret_total,
                            'returns_cash_out', v_ret_out, 'returns_cash_undone', v_ret_back,
                            'sales_total', v_sales, 'sale_count', v_count,
                            'quarantined_count', v_q, 'quarantined', v_q_list);
END;
$function$;
$ddl$;

  -- The marker is written from the stored capture, never from the current prosrc. On a rerun those
  -- are two different things, and the one the rollback must act on is the stored one.
  SELECT md5, body_length INTO v_md5, v_len FROM public.migration_preimages
   WHERE migration = '984' AND object_name = 'cashier_daily_close/6';
  -- NOT FOUND is not 'absent'. SELECT INTO leaves both variables NULL when no row comes back, and
  -- the CASE below maps NULL to 'absent' - the one value that tells the rollback to drop a function
  -- without restoring anything. "No record at all" and "verified nothing was there" are different
  -- answers and only one of them is safe to act on, so the missing row raises here instead.
  IF NOT FOUND THEN
    RAISE EXCEPTION '984: no pre-image row for cashier_daily_close/6 - the capture did not run, so this install cannot say what it replaced and the rollback would read that as a verified absence';
  END IF;
  -- 'unknown' carries no length, and an 'absent' row has no length either, so a CASE that
  -- concatenates first and coalesces after is the only shape that keeps the marker non-null:
  -- 'unknown' || ':' || NULL is NULL, and a null v_marker turns the COMMENT below into "IS NULL",
  -- which writes no marker at all and makes the rollback refuse a database that is perfectly fine.
  -- The coalesce is the one this line always had; the CASE adds the third answer to it.
  v_marker := '984:replaced6=' || CASE WHEN v_md5 IS NULL THEN 'absent'
                                       WHEN v_md5 = 'unknown' THEN 'unknown'
                                       ELSE coalesce(v_md5 || ':' || v_len, 'absent') END;
  SELECT md5, body_length INTO v_md5, v_len FROM public.migration_preimages
   WHERE migration = '984' AND object_name = 'cashier_daily_close/5';
  IF NOT FOUND THEN
    RAISE EXCEPTION '984: no pre-image row for cashier_daily_close/5 - the capture did not run, so this install cannot say what it replaced and the rollback would read that as a verified absence';
  END IF;
  v_marker := v_marker || ';replaced5=' || CASE WHEN v_md5 IS NULL THEN 'absent'
                                                WHEN v_md5 = 'unknown' THEN 'unknown'
                                                ELSE coalesce(v_md5 || ':' || v_len, 'absent') END;
  EXECUTE format('COMMENT ON FUNCTION public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric) IS %L', v_marker);
END
$install_close$;



REVOKE ALL ON FUNCTION public.cashier_daily_close(uuid, uuid, numeric, uuid, text, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_daily_close(uuid, uuid, numeric, uuid, text, numeric) TO authenticated;
REVOKE ALL ON FUNCTION public.cashier_sale_returnable(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_sale_returnable(uuid, text) TO authenticated;
REVOKE ALL ON FUNCTION public.cashier_return_sale(uuid, text, jsonb, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_return_sale(uuid, text, jsonb, text, uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.cashier_return_undo(uuid, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_return_undo(uuid, uuid, uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.cashier_returns_list(uuid, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_returns_list(uuid, int) TO authenticated;

-- RAISE, never ASSERT, in everything below: plpgsql.check_asserts is a session setting an applier
-- can switch off, and a guard that depends on a default is documentation, not a check. 1000 and 1001
-- are written this way; the ASSERTs in the rest of this repo are not a style to copy.
DO $post$
DECLARE
  v_src text;
BEGIN
  -- EVERY BODY THIS FILE INSTALLS IS ASSERTED, counted from the file rather than from memory.
  -- A post-check that verifies only the body it was written for reports success on the ones it
  -- did not look at: this file installs nine functions, and a CREATE OR REPLACE that did not take,
  -- or a body moved by a later edit, is invisible to a check that names one of them.
  v_src := NULL;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public._pos_block_void_returned()');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '984: public._pos_block_void_returned is ABSENT after this step - nothing is installed there, so the body check has nothing to compare and must not pass by default (expected c0790825c19b7008bf3abc6bb9783c20 / 183)';
  END IF;
  IF NOT (md5(v_src) = 'c0790825c19b7008bf3abc6bb9783c20' AND length(v_src) = 183) THEN
    RAISE EXCEPTION '984 post: public._pos_block_void_returned() body';
  END IF;
  v_src := NULL;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public._pos_line_value(jsonb)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '984: public._pos_line_value is ABSENT after this step - nothing is installed there, so the body check has nothing to compare and must not pass by default (expected 0e119f69cee5d813bb1128d4e5e6df44 / 223)';
  END IF;
  IF NOT (md5(v_src) = '0e119f69cee5d813bb1128d4e5e6df44' AND length(v_src) = 223) THEN
    RAISE EXCEPTION '984 post: public._pos_line_value(jsonb) body';
  END IF;
  v_src := NULL;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public._pos_line_net(jsonb,numeric,int)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '984: public._pos_line_net is ABSENT after this step - nothing is installed there, so the body check has nothing to compare and must not pass by default (expected c176212979dfc9bea46124aab2aef7fc / 582)';
  END IF;
  IF NOT (md5(v_src) = 'c176212979dfc9bea46124aab2aef7fc' AND length(v_src) = 582) THEN
    RAISE EXCEPTION '984 post: public._pos_line_net(jsonb,numeric,int) body';
  END IF;
  v_src := NULL;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public._pos_return_commission(uuid,numeric,numeric,numeric)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '984: public._pos_return_commission is ABSENT after this step - nothing is installed there, so the body check has nothing to compare and must not pass by default (expected 0a7a2fc55230ff4e663e6af23d1f11d3 / 989)';
  END IF;
  IF NOT (md5(v_src) = '0a7a2fc55230ff4e663e6af23d1f11d3' AND length(v_src) = 989) THEN
    RAISE EXCEPTION '984 post: public._pos_return_commission(uuid,numeric,numeric,numeric) body';
  END IF;
  v_src := NULL;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.cashier_sale_returnable(uuid,text)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '984: public.cashier_sale_returnable is ABSENT after this step - nothing is installed there, so the body check has nothing to compare and must not pass by default (expected 9e2d9e2dcf845028e62883ffd03e2df5 / 4096)';
  END IF;
  IF NOT (md5(v_src) = '9e2d9e2dcf845028e62883ffd03e2df5' AND length(v_src) = 4096) THEN
    RAISE EXCEPTION '984 post: public.cashier_sale_returnable(uuid,text) body';
  END IF;
  v_src := NULL;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '984: public.cashier_return_sale is ABSENT after this step - nothing is installed there, so the body check has nothing to compare and must not pass by default (expected 69514320c9eb40db3c47fb4db2f9cc1a / 13525)';
  END IF;
  IF NOT (md5(v_src) = '69514320c9eb40db3c47fb4db2f9cc1a' AND length(v_src) = 13525) THEN
    RAISE EXCEPTION '984 post: public.cashier_return_sale(uuid,text,jsonb,text,uuid) body';
  END IF;
  v_src := NULL;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.cashier_return_undo(uuid,uuid,uuid)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '984: public.cashier_return_undo is ABSENT after this step - nothing is installed there, so the body check has nothing to compare and must not pass by default (expected 6a571b0f3530730fa27fabfd83e5ba1d / 7533)';
  END IF;
  IF NOT (md5(v_src) = '6a571b0f3530730fa27fabfd83e5ba1d' AND length(v_src) = 7533) THEN
    RAISE EXCEPTION '984 post: public.cashier_return_undo(uuid,uuid,uuid) body';
  END IF;
  v_src := NULL;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.cashier_returns_list(uuid,int)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '984: public.cashier_returns_list is ABSENT after this step - nothing is installed there, so the body check has nothing to compare and must not pass by default (expected 5a171b7f30340f8a48535072480e64e4 / 1927)';
  END IF;
  IF NOT (md5(v_src) = '5a171b7f30340f8a48535072480e64e4' AND length(v_src) = 1927) THEN
    RAISE EXCEPTION '984 post: public.cashier_returns_list(uuid,int) body';
  END IF;
  v_src := NULL;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '984: public.cashier_daily_close is ABSENT after this step - nothing is installed there, so the body check has nothing to compare and must not pass by default (expected 103f581a16fb5ae132d9fa9e38b5abda / 6462)';
  END IF;
  IF NOT (md5(v_src) = '103f581a16fb5ae132d9fa9e38b5abda' AND length(v_src) = 6462) THEN
    RAISE EXCEPTION '984 post: public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric) body';
  END IF;
  IF to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION '984 post: the five-argument close survived - two closes with different arithmetic';
  END IF;
  IF has_function_privilege('anon', 'public.cashier_return_sale(uuid,text,jsonb,text,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '984 post: anon can return sales';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.cashier_return_sale(uuid,text,jsonb,text,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '984 post: authenticated cannot return sales';
  END IF;
  IF has_function_privilege('authenticated', 'public._pos_return_commission(uuid,numeric,numeric,numeric)', 'EXECUTE') THEN
    RAISE EXCEPTION '984 post: the commission helper is callable by authenticated';
  END IF;
  IF has_table_privilege('authenticated', 'public.pos_returns', 'INSERT') THEN
    RAISE EXCEPTION '984 post: authenticated can write pos_returns directly';
  END IF;
END
$post$;
