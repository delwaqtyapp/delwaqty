-- Rollback of 1041_pos_return_debt_relief_is_the_customers.
--
-- The exact inverse of the forward surgery: put the sale-scoped open-debt read back, and put the
-- 985 comment that explained it back with it. Nothing else in the body is touched, because
-- nothing else in the body was changed.
--
-- WHAT THIS DOES TO THE MONEY, SAID PLAINLY. It does not touch a single recorded return: every
-- pos_returns row, every reversal in pos_debt_ledger and every balance stays exactly as it is.
-- What changes is how the NEXT return splits - and it splits the old way again, so a customer who
-- has prepaid and then returns credit goods goes back to receiving debt relief instead of cash.
-- Running this re-opens the defect 1041 closes. That is what a rollback is for, and it is worth
-- knowing before running it.
--
-- It refuses by name if the live body is not the one 1041 installed, so it cannot be run twice,
-- and it cannot quietly rewrite a body some later migration has since replaced.
DO $rollback$
DECLARE
  v_sig constant text := 'public.cashier_return_sale(uuid,text,jsonb,text,uuid)';
  v_pin constant text := 'c78f1e79e4a557e88e331ea669c21468';
  v_len constant integer := 18997;
  v_old_pin constant text := 'bee7d0dfe8afee7f759cba3f0a916ab9';
  v_old_len constant integer := 17884;
  v_a1 constant text := '      -- 985: the debt still open is charges minus reversals MINUS PAYMENTS. Summing';
  v_a2 constant text := '        INTO v_open_debt FROM public.pos_debt_ledger d WHERE d.sale_id = v_sale.id;';
  v_n1 text;
  v_n2 text;
  v_src text;
  v_def text;
  v_hits integer;
BEGIN
  IF to_regprocedure(v_sig) IS NULL THEN
    RAISE EXCEPTION '1041 rollback: cashier_return_sale is not installed; nothing to roll back';
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_sig);
  IF md5(v_src) IS DISTINCT FROM v_pin OR length(v_src) <> v_len THEN
    RAISE EXCEPTION '1041 rollback: cashier_return_sale is not the body 1041 installed (live md5 %, length %; expected % / %). Either it has already been rolled back, or a later migration owns it now - in both cases this file is not the one to run',
      md5(v_src), length(v_src), v_pin, v_len;
  END IF;

  v_def := pg_get_functiondef(to_regprocedure(v_sig));

  v_n1 := $q$      -- THE DEBT A REFUND MAY RELIEVE IS THE CUSTOMER'S, NOT THIS SALE'S. 985 scoped this
      -- sum to sale_id, which is the same number only while every payment lands on a sale. A
      -- payment made when the customer owes nothing finds no open sale to adopt it, so it stays
      -- unallocated, the balance goes negative, and the sale it was meant to cover still reads as
      -- owing its full amount. A return of that sale was then booked entirely as debt relief: the
      -- customer's cash stayed on the books as credit and nothing went back over the counter.
      -- Measured on PostgreSQL 16.2 before this change: 100 paid with nothing owing, 100 taken on
      -- credit, 100 returned in full, and the return came back refund_cash 0.00 / refund_debt
      -- 100.00 with the customer's balance at -100.00. Summing the customer's own ledger answers
      -- the question the split is actually asking - what does this person still owe - and the
      -- reversal row below is still written against this sale, so attribution is unchanged.
$q$ || v_a1;
  v_n2 := $q$        INTO v_open_debt FROM public.pos_debt_ledger d
       WHERE d.merchant_id = p_merchant_id AND d.customer_id = v_sale.pos_customer_id;$q$;

  v_hits := (length(v_def) - length(replace(v_def, v_n1, ''))) / length(v_n1);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1041 rollback: the 1041 comment block matched % times in the live body, expected exactly 1', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_n2, ''))) / length(v_n2);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1041 rollback: the customer-scoped open-debt line matched % times in the live body, expected exactly 1', v_hits;
  END IF;

  v_def := replace(v_def, v_n1, v_a1);
  v_def := replace(v_def, v_n2, v_a2);
  EXECUTE v_def;

  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_sig);
  IF md5(v_src) IS DISTINCT FROM v_old_pin OR length(v_src) <> v_old_len THEN
    RAISE EXCEPTION '1041 rollback: the restored body is not the one 1041 replaced (live md5 %, length %; expected % / %)',
      md5(v_src), length(v_src), v_old_pin, v_old_len;
  END IF;
END
$rollback$;
