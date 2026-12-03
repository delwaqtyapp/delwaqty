-- 623: wallet payment at checkout - create_order debits the wallet balance.
--
-- Until now create_order refused p_payment_method = 'wallet'
-- (WALLET_PAYMENT_NOT_AVAILABLE, migration 415) because no wallet debit
-- existed: such orders sat payment_status 'pending' forever and delivered
-- free. This migration builds the debit.
--
-- Method: the live function text is patched in place with
-- pg_get_functiondef, the same way 566 and 550 patch it, so every other line
-- of the production body - the 566 idempotency-key mandate, the 550
-- search_path hardening, all of it - stays exactly as it is. The only two
-- edits are the removal of the wallet refusal and the debit itself, placed
-- after the platform credit has been spent and the total updated.
--
-- The debit:
--   * goes through public.wallet_pay, which takes the wallet row lock, writes
--     the ledger row and sets 410's ledger-write flag;
--   * charges the total actually due, after any platform credit;
--   * raises INSUFFICIENT_WALLET_BALANCE inside the order transaction, so the
--     order row, the stock decrement, the coupon redemption and the credit
--     spend all roll back together;
--   * is skipped when the credit covered the whole order (total 0): there is
--     nothing to charge, and the order is still marked paid;
--   * flips the order to payment_status 'paid' on success.
-- A replayed idempotency key returns the existing order before this point, so
-- a retry cannot debit twice.
--
-- Refunds need no new code: _finalize_order_cancel already credits the wallet
-- for an order at payment_status 'paid' and moves it to 'refunded', and
-- admin_review_refund (601) only credits an order still at 'paid', so a
-- cancelled wallet order cannot also be refunded by an admin approval.
--
-- Card stays refused: charging is still not built.
--
-- Provenance note, no behaviour change: 503's cancel_order comment describes
-- the customer self-cancel policy as owner-confirmed. That attribution is a
-- source comment, not evidence, and the policy itself is the code in 185.
-- 503 is applied and its file is not edited after the fact, so the wording is
-- corrected here rather than there.
--
-- Rollback: supabase/rollback/623_wallet_order_payment_rollback.sql.

DO $do$
DECLARE
  v_oid oid := 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_new text;
  v_pay_md5 text;
  v_refusal text;
  v_credit_anchor text := E'    v_total := v_total - v_credit;\n  end if;\n';
  v_debit text := $d$    v_total := v_total - v_credit;
  end if;

  -- 623: wallet orders are debited here, after the platform credit has been
  -- spent and the total updated, so the amount charged is what the customer
  -- actually owes. wallet_pay takes the wallet row lock and writes the ledger
  -- row under 410's guard; a short balance raises, which rolls back the whole
  -- order - no order row, no stock decrement, no coupon redemption, no credit
  -- spend - so a failed wallet checkout leaves nothing behind. A credit that
  -- covers the whole order leaves nothing to charge; the order is still paid.
  if p_payment_method = 'wallet' then
    if v_total > 0 then
      insert into public.wallets (user_id, balance, currency)
           values (v_uid, 0, 'EGP')
      on conflict (user_id) do nothing;
      if coalesce((select (public.wallet_pay(
            v_total, 'Order payment', 'order', v_order_id::text)) ->> 'ok')::boolean, false) is not true then
        raise exception 'INSUFFICIENT_WALLET_BALANCE';
      end if;
    end if;
    update public.orders
       set payment_status = 'paid',
           updated_at = now()
     where id = v_order_id;
  end if;
$d$;
BEGIN
  -- A0: the body is the one this migration was written against.
  IF position('WALLET_PAYMENT_NOT_AVAILABLE' in v_def) = 0 THEN
    RAISE EXCEPTION '623 A0: create_order does not carry the 415 wallet refusal; review by hand';
  END IF;
  IF position('623:' in v_def) > 0 THEN
    RAISE EXCEPTION '623 A0: create_order is already the 623 body';
  END IF;
  IF position('INVALID_IDEMPOTENCY_KEY' in v_def) = 0 THEN
    RAISE EXCEPTION '623 A0: create_order lost the 566 key mandate; review by hand';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_credit_anchor, '')))
     / length(v_credit_anchor) <> 1 THEN
    RAISE EXCEPTION '623 A0: platform-credit anchor must appear exactly once in create_order (found %); review by hand',
      (length(v_def) - length(replace(v_def, v_credit_anchor, ''))) / length(v_credit_anchor);
  END IF;
  IF position('CARD_PAYMENT_NOT_AVAILABLE' in v_def) = 0 THEN
    RAISE EXCEPTION '623 A0: card refusal missing; review by hand';
  END IF;

  -- 1. drop the wallet refusal, keep the card one
  v_refusal := $r$  if p_payment_method = 'wallet' then
    raise exception 'WALLET_PAYMENT_NOT_AVAILABLE';
  end if;
$r$;
  v_new := replace(v_def, v_refusal, '');
  IF v_new = v_def THEN
    RAISE EXCEPTION '623 A0: wallet refusal block not matched exactly; review by hand';
  END IF;

  -- 2. insert the debit after the credit spend
  v_new := replace(v_new, v_credit_anchor, v_debit);
  IF position('INSUFFICIENT_WALLET_BALANCE' in v_new) = 0 THEN
    RAISE EXCEPTION '623: debit block not inserted';
  END IF;

  EXECUTE v_new;

  -- Postchecks on the installed body.
  v_def := pg_get_functiondef(v_oid);
  IF position('623:' in v_def) = 0
     OR position('INSUFFICIENT_WALLET_BALANCE' in v_def) = 0 THEN
    RAISE EXCEPTION '623 postcheck: body is not the 623 body';
  END IF;
  IF position('WALLET_PAYMENT_NOT_AVAILABLE' in v_def) > 0 THEN
    RAISE EXCEPTION '623 postcheck: the wallet refusal survived';
  END IF;
  IF position('INVALID_IDEMPOTENCY_KEY' in v_def) = 0 THEN
    RAISE EXCEPTION '623 postcheck: the 566 key mandate is gone';
  END IF;
  IF position('CARD_PAYMENT_NOT_AVAILABLE' in v_def) = 0 THEN
    RAISE EXCEPTION '623 postcheck: the card refusal is gone';
  END IF;
  IF position($q$'public', 'pg_temp'$q$ in v_def) = 0 THEN
    RAISE EXCEPTION '623 postcheck: the 550 search_path hardening is gone';
  END IF;
  -- wallet_pay must be one of the two known bodies for the
  -- (numeric,text,text,text) overload, read as prosrc:
  --   a0211931... is the 559 body, live until 601 applies;
  --   a0b9ffb2... is the 601 body, live once 601 has applied.
  -- Either is fine, so the pin is correct under either apply order and still
  -- fails on real drift.
  v_pay_md5 := md5((SELECT prosrc FROM pg_proc
                     WHERE oid = 'public.wallet_pay(numeric,text,text,text)'::regprocedure));
  IF coalesce(v_pay_md5, '') NOT IN ('a0211931648ff7d2b7c0d59b9a739a13',
                       'a0b9ffb242cc57bfd29a6d65354555e6') THEN
    RAISE EXCEPTION '623 postcheck: wallet_pay(numeric,text,text,text) body drifted (md5 %); review by hand', v_pay_md5;
  END IF;
END
$do$;
