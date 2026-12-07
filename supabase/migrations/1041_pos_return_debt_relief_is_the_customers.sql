-- 1041_pos_return_debt_relief_is_the_customers.sql
--
-- 1041 is RESERVED by the keeper, not ALLOCATED: the number is recorded for this file and
-- becomes ALLOCATED when the file is readable on a ref, not on the strength of the number.
-- Nothing in this file depends on the number.
--
-- WHAT WAS WRONG
--   cashier_return_sale splits a refund into cash and debt relief by how the sale was paid, and
--   then caps the debt part by the open debt it reads from pos_debt_ledger. 985 scoped that read
--   to the sale: WHERE d.sale_id = v_sale.id. That is the same number as the customer's balance
--   only while every payment lands on a sale. It does not always: a payment recorded while the
--   customer owes nothing has no open sale for _pos_debt_adopt_payment to adopt it onto, so it
--   stays unallocated (sale_id NULL), the customer's balance goes negative, and the sale it was
--   meant to cover still reads as owing its full amount. A return of that sale is then booked
--   entirely as debt relief: the money the customer actually handed over stays on the books as
--   credit and nothing goes back across the counter.
--
--   Measured on PostgreSQL 16.2 against the body 1039 installs, not reasoned about:
--     payment of 100 with nothing owing   -> row unallocated, sale_id NULL, balance 0.00
--     100 of goods taken on credit        -> charge 100, balance 0.00
--     that sale returned in full          -> refund_cash 0.00 / refund_debt 100.00,
--                                            balance -100.00
--   The shop kept the cash and the customer was left holding store credit for goods they had
--   already brought back. That is the defect: a refund counted as debt forgiveness instead of
--   cash, on the ordinary sequence of a prepayment followed by a credit sale followed by a
--   return.
--
-- WHAT THIS FILE DOES, AND WHAT IT DOES NOT
--   Replaces the scope of that one sum: the debt a refund may relieve is the CUSTOMER's open
--   balance at this merchant, not this sale's. Nothing else in the body moves - the payment mix,
--   the cash/debt split, the GREATEST(v_open_debt, 0) clamp, the cap that turns excess debt into
--   cash, the reversal row, the commission call, the stock restore and the return it prints are
--   all untouched. The reversal row is still written against THIS sale, so the ledger keeps its
--   attribution and the per-customer balance is unchanged by the fix; only the question the
--   split asks changes from "what does this invoice still owe" to "what does this person still
--   owe", which is the question the split is actually about.
--
--   A customer who genuinely owes money still gets debt relief, not cash. That is the regression
--   this file must not break, and it is asserted: with two unpaid credit sales of 100 each, a
--   return of one is refund_cash 0.00 / refund_debt 100.00 and the balance falls 200 -> 100.
--
-- WHY THE PIN AND WHY ANCHORED SURGERY
--   The body this file patches is built at apply time by 1039 out of the 4-argument body 985
--   installed, so it exists nowhere in the tree as literal text and cannot be re-emitted whole
--   from a file. The guard is therefore measured in two parts: the pin below proves the body is
--   the one that was reviewed (bee7d0df / 17884, read as md5(prosrc) and length(prosrc) out of
--   pg_proc on PostgreSQL 16.2, matching the number the returns chain cross-checks), and each
--   anchor asserts exactly one match before anything is replaced. A body that has drifted aborts
--   by name with both numbers in the message rather than half-applying a rewrite of the wrong
--   text.
--
--   length() counts characters, not bytes. This body carries Arabic note strings, so
--   octet_length reports a different number for the same text; the cross-check in
--   .github/workflows/returns-gap-chain.yml is measured in characters for the same reason.
--
-- ORDERING: requires 985 (the debt ledger and the adoption trigger), 1001 (the caller body this
-- patches) and 1039 (which re-points that caller at the 5-argument helper). 1041 sorts above all
-- three.
--
-- ROLLBACK: supabase/rollback/1041_pos_return_debt_relief_is_the_customers_rollback.sql restores
-- bee7d0df / 17884, and the test goes red again.

DO $migration$
DECLARE
  v_sig constant text := 'public.cashier_return_sale(uuid,text,jsonb,text,uuid)';
  v_pin constant text := 'bee7d0dfe8afee7f759cba3f0a916ab9';
  v_len constant integer := 17884;
  v_new_pin constant text := 'c78f1e79e4a557e88e331ea669c21468';
  v_new_len constant integer := 18997;
  v_a1 constant text := '      -- 985: the debt still open is charges minus reversals MINUS PAYMENTS. Summing';
  v_a2 constant text := '        INTO v_open_debt FROM public.pos_debt_ledger d WHERE d.sale_id = v_sale.id;';
  v_src text;
  v_def text;
  v_n1 text;
  v_n2 text;
  v_hits integer;
BEGIN
  IF to_regprocedure(v_sig) IS NULL THEN
    RAISE EXCEPTION '1041 aborted: cashier_return_sale is not installed, so this file is being applied to a database it was not written against';
  END IF;
  IF to_regprocedure('public._pos_return_commission(uuid,numeric,numeric,numeric,uuid)') IS NULL THEN
    RAISE EXCEPTION '1041 aborted: the 5-argument _pos_return_commission is missing, so 1039 has not been applied here and this caller body is not the one this file patches';
  END IF;
  IF to_regclass('public.pos_debt_ledger') IS NULL THEN
    RAISE EXCEPTION '1041 aborted: public.pos_debt_ledger is absent, so the sum this file re-scopes has nothing to read and the refund split would book everything as cash';
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_sig);
  IF md5(v_src) IS DISTINCT FROM v_pin OR length(v_src) <> v_len THEN
    RAISE EXCEPTION '1041 aborted: cashier_return_sale is not the body this file was written against (live md5 %, length %; this file expects % / %). Re-read the live body, re-measure both numbers, and update this header - do not widen the pin',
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

  v_hits := (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1041 aborted: the 985 comment anchor matched % times in the live body, expected exactly 1 - the body has drifted and this file cannot say which sum is the money decision', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1041 aborted: the sale-scoped open-debt line matched % times in the live body, expected exactly 1', v_hits;
  END IF;

  v_def := replace(v_def, v_a1, v_n1);
  v_def := replace(v_def, v_a2, v_n2);
  IF position('d.customer_id = v_sale.pos_customer_id' IN v_def) = 0 THEN
    RAISE EXCEPTION '1041 aborted: the rebuilt definition does not carry the customer-scoped sum';
  END IF;
  IF position('WHERE d.sale_id = v_sale.id' IN v_def) > 0 THEN
    RAISE EXCEPTION '1041 aborted: the rebuilt definition still carries a sale-scoped open-debt read';
  END IF;

  EXECUTE v_def;

  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_sig);
  IF md5(v_src) IS DISTINCT FROM v_new_pin OR length(v_src) <> v_new_len THEN
    RAISE EXCEPTION '1041: the installed body is not the one this file pins (live md5 %, length %; expected % / %). The body was measured, not computed: re-read pg_proc and update both numbers in this file and in the returns-chain cross-check',
      md5(v_src), length(v_src), v_new_pin, v_new_len;
  END IF;
  IF position('d.customer_id = v_sale.pos_customer_id' IN v_src) = 0 THEN
    RAISE EXCEPTION '1041: the installed body does not read the customer''s open balance';
  END IF;
  IF position('d.sale_id = v_sale.id' IN v_src) > 0 THEN
    RAISE EXCEPTION '1041: the installed body still reads the sale''s open balance';
  END IF;
  IF position('v_rnew, v_id)' IN v_src) = 0 THEN
    RAISE EXCEPTION '1041: the installed body no longer passes the return header to _pos_return_commission, so 1039''s re-point was lost';
  END IF;
  IF NOT has_function_privilege('authenticated', v_sig, 'EXECUTE') THEN
    RAISE EXCEPTION '1041: authenticated lost EXECUTE on cashier_return_sale, so the till cannot take a return';
  END IF;
  IF has_function_privilege('anon', v_sig, 'EXECUTE') THEN
    RAISE EXCEPTION '1041: anon holds EXECUTE on cashier_return_sale';
  END IF;
END
$migration$;
