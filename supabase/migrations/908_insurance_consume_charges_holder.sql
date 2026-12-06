-- 908: a guarantee payout charges the captain who holds the order's cover.
--
-- 749 and 894 settle a handoff's goods obligation and then release the hold.
-- Two other paths, merchant_stop_remittance (749:2271) and
-- admin_settle_from_insurance (749:2360), pass ob.driver_id into
-- _driver_insurance_consume. The obligation keeps the captain it was created
-- for, and a reassign does not update it, while the reservation row is moved to
-- the new captain by 749's take-over. So after a reassign the lookup by
-- (order, captain) found nothing, the no-reservation branch took the payout out
-- of the previous captain's balance, and the current captain's hold was never
-- consumed: his cover stayed frozen for ever.
--
-- Measured on a local PostgreSQL 16 with the bodies as shipped at master
-- 343304f5b, insurance on, captain A released at balance 5000, captain B
-- holding 1000 of cover for the order at balance 5000:
--   * before this migration, consume(A, order, 300): A's balance 4700.00, B's
--     hold still 'held', B's reserved still 1000.00, and the ledger's payout row
--     names A, who holds nothing;
--   * after it, consume(A, order, 300): the same call resolves the hold to B,
--     warns, charges B (balance 4700.00), consumes the hold and frees the full
--     1000.00 of B's reserved.
--
-- The caller's captain stays in the signature and is advisory. This is the same
-- shape as 907's release, and it is a defect rather than a decision because the
-- money that pays a guarantee is the cover frozen for that order: the
-- alternative takes it from a captain whose cover was already released and
-- leaves the frozen cover stranded on someone else, so both harms land on the
-- wrong person at once.
--
-- Ordering: 908 applies after 907, and its body carries no ON CONFLICT
-- (order_id, kind) target, because 907 removed the index that clause infers. The
-- body is valid whether or not 907's index is present, so a 907 rollback alone
-- does not break it - but 907's rollback refuses while this body is installed,
-- because restoring the 749 body would silently revert this fix.
--
-- The rollback restores the body 907 left behind and asserts it came back.

CREATE OR REPLACE FUNCTION public._driver_insurance_consume(p_driver uuid, p_order uuid, p_amount numeric)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.driver_insurance_reservations%ROWTYPE; a public.driver_insurance_accounts%ROWTYPE;
        v_take numeric; v_free numeric; v_want numeric; v_uid uuid;
        v_holder uuid;   -- 908
BEGIN
  -- 749 (round 26, LESSON-040): the insurance toggle is a kill-switch —
  -- when OFF, no guarantee payout may move frozen insurance money. Guard
  -- here (defense in depth) covers every consume call site, present and
  -- future; the entry RPCs reject explicitly as well (§4v).
  IF NOT public._insurance_enabled() THEN RETURN 0; END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN 0; END IF;
  -- 908: the hold names the captain whose cover pays this guarantee. A reassign
  -- moves the reservation row (749:1437-1445) and does not move the caller's
  -- name: two settlement paths pass ob.driver_id, which keeps the captain the
  -- obligation was created for. Looking the hold up by (order, captain) found
  -- nothing after a reassign, so the payout came out of a captain whose cover
  -- had already been released, while the current captain's hold stayed held for
  -- ever. The order is the identity of the hold; the captain is an attribute.
  -- With no reservation row at all there is nothing to resolve and the named
  -- captain pays from balance, exactly as before.
  SELECT driver_id INTO v_holder FROM public.driver_insurance_reservations WHERE order_id = p_order;
  IF v_holder IS NULL THEN v_holder := p_driver; END IF;
  IF p_driver IS NOT NULL AND p_driver <> v_holder THEN
    RAISE WARNING '908: guarantee payout on order % was called for captain %, whose hold belongs to captain % - charging the holder', p_order, p_driver, v_holder;
  END IF;
  INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (v_holder) ON CONFLICT (driver_id) DO NOTHING;
  -- 907(e), carried into this body: the settlement that calls this also releases
  -- the hold, and a transaction that holds one account while it asks for the
  -- other is the shape that deadlocked - two settlements on two reassigned
  -- orders, in opposite roles, one dying with 40P01. Both accounts are taken in
  -- one order by driver id, before either is read.
  IF p_driver IS NOT NULL AND p_driver <> v_holder THEN
    INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (p_driver) ON CONFLICT (driver_id) DO NOTHING;
    IF v_holder < p_driver THEN
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_holder FOR UPDATE;
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
    ELSE
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_holder FOR UPDATE;
    END IF;
  END IF;
  SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = v_holder FOR UPDATE;
  -- The reservation for THIS order is read before the take is computed: the
  -- money it holds is this order's own and may be spent on this order.
  SELECT * INTO r FROM public.driver_insurance_reservations WHERE order_id = p_order AND driver_id = v_holder FOR UPDATE;
  -- FREE COVER, and the reason this guard exists: the balance is not all
  -- spendable. Everything reserved for OTHER open orders is promised to those
  -- orders, and driver_insurance_accounts enforces CHECK (reserved <= balance).
  -- The old body took LEAST(p_amount, a.balance) and updated balance alone in
  -- the no-reservation branch, so a captain holding cover for other orders got
  -- a 23514 out of a live money RPC - a 500 on his screen - and, in the held
  -- branch, could still push reserved above balance. Taking at most the free
  -- cover makes both branches safe by arithmetic, not by luck:
  --   held:  new balance B-t, new reserved R-r, and t <= B-(R-r) so R-r <= B-t
  --   else:  new balance B-t, new reserved R,   and t <= B-R     so R   <= B-t
  v_free := a.balance - GREATEST(a.reserved - CASE WHEN FOUND AND r.status = 'held' THEN r.amount ELSE 0 END, 0);
  v_want := round(p_amount, 2);
  v_take := LEAST(v_want, GREATEST(v_free, 0));
  -- Nothing free is a real state, not an error: the captain's cover is fully
  -- committed to other orders. He is told, in his own language, what was not
  -- covered and who carries it, and the callers' excess arithmetic follows the
  -- returned 0. A refusal he can read, never a constraint violation.
  IF v_take <= 0 THEN
    SELECT d.user_id INTO v_uid FROM public.drivers d WHERE d.id = v_holder;
    IF v_uid IS NOT NULL THEN
      -- Idempotent per order through the table's own once-only mechanism: the
      -- deterministic idempotency_key below plus ON CONFLICT DO NOTHING, so the
      -- DATABASE enforces it and a replayed consume writes one notice whatever
      -- the isolation level. It is a transactional row, so it rolls back with
      -- the money it describes and cannot announce a charge that failed.
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push, idempotency_key)
      VALUES (v_uid, 'تأمينك مش مغطي المبلغ',
              'تأمينك محجوز لطلبات تانية، فمقدرش يغطي ' || trim(to_char(v_want, 'FM999990.##')) ||
              ' جنيه على الطلب ' || left(p_order::text, 8) || '. المبلغ ده على التاجر.',
              'insurance_uncovered', jsonb_build_object('order_id', p_order, 'requested', v_want, 'covered', 0),
              'high', true, 'insurance-uncovered-' || p_order::text)
      ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    END IF;
    RETURN 0;
  END IF;
  IF FOUND AND r.status = 'held' THEN
    UPDATE public.driver_insurance_reservations SET status = 'consumed', consumed_at = now() WHERE order_id = p_order;
    -- LESSON-032: the reservation is DONE at consume time (every consume
    -- call site settles the obligation right after), so free the FULL
    -- reservation. Freeing only v_take strands the remainder forever,
    -- because _driver_insurance_release refuses non-'held' rows.
    UPDATE public.driver_insurance_accounts
       SET balance = balance - v_take, reserved = GREATEST(reserved - r.amount, 0), updated_at = now()
     WHERE driver_id = v_holder;
  ELSE
    UPDATE public.driver_insurance_accounts SET balance = balance - v_take, updated_at = now() WHERE driver_id = v_holder;
  END IF;
  INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
  VALUES (v_holder, 'guarantee_payout', p_order, -v_take, a.balance - v_take,
          GREATEST(a.reserved - CASE WHEN FOUND AND r.status = 'held' THEN r.amount ELSE 0 END, 0),
          'guarantee payout to merchant');
  -- Partial cover is as visible to him as none: he is told the part his cover
  -- did not reach, because the merchant will raise it with him.
  IF v_take < v_want THEN
    SELECT d.user_id INTO v_uid FROM public.drivers d WHERE d.id = v_holder;
    IF v_uid IS NOT NULL THEN
      -- Same key as the zero-cover notice: one row per order, enforced by the
      -- unique index, silent on a replay.
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push, idempotency_key)
      VALUES (v_uid, 'تأمينك غطى جزء من المبلغ',
              'تأمينك غطى ' || trim(to_char(v_take, 'FM999990.##')) || ' من ' ||
              trim(to_char(v_want, 'FM999990.##')) || ' جنيه على الطلب ' || left(p_order::text, 8) ||
              '. الباقي على التاجر.',
              'insurance_uncovered', jsonb_build_object('order_id', p_order, 'requested', v_want, 'covered', v_take),
              'high', true, 'insurance-uncovered-' || p_order::text)
      ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    END IF;
  END IF;
  RETURN v_take;
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_insurance_consume(uuid, uuid, numeric) FROM PUBLIC, anon, authenticated;

-- ── postcheck: the payout path resolves the hold by order ──────────────────
DO $do$
DECLARE
  v_src text;
  v_body text;
BEGIN
  v_src := pg_get_functiondef('public._driver_insurance_consume(uuid,uuid,numeric)'::regprocedure);
  IF position('v_holder' in v_src) = 0 THEN
    RAISE EXCEPTION '908 postcheck: _driver_insurance_consume does not resolve the hold by order';
  END IF;
  IF position('ON CONFLICT (order_id, kind)' in v_src) > 0 THEN
    RAISE EXCEPTION '908 postcheck: _driver_insurance_consume still carries the ledger conflict target 907 removed';
  END IF;
  -- the reservation lookup must not filter on the caller's captain any more
  v_body := substr(v_src, position('BEGIN' in v_src));
  IF position('order_id = p_order AND driver_id = p_driver' in v_body) > 0 THEN
    RAISE EXCEPTION '908 postcheck: the reservation lookup still filters on the caller''s captain';
  END IF;
  IF position('driver_id = v_holder FOR UPDATE' in v_body) = 0 THEN
    RAISE EXCEPTION '908 postcheck: the reservation is not re-read under lock against the resolved holder';
  END IF;
  -- 907(e) carried into this body: both accounts are taken in one order by
  -- driver id before either is read, so a payout and the release that follows it
  -- cannot take the pair in opposite order
  IF position('v_holder < p_driver' in v_body) = 0 THEN
    RAISE EXCEPTION '908 postcheck: the payout body does not take both accounts in one order by driver id';
  END IF;
END $do$;
