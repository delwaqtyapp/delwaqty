-- 908: a guarantee payout charges the captain whose cover is frozen for the order.
--
-- 749 and 894 settle a handoff's goods obligation and then release the hold.
-- Two other paths, merchant_stop_remittance (749:2271) and
-- admin_settle_from_insurance (749:2360), pass ob.driver_id into
-- _driver_insurance_consume. The obligation keeps the captain it was created
-- for, while the reservation row follows the order: 749's take-over moves it to
-- the new captain. So after a reassign the lookup by (order, captain) found
-- nothing, the no-reservation branch took the payout out of the previous
-- captain's balance, and the current captain's hold was never consumed: his
-- cover stayed frozen for ever.
--
-- The payer is the captain whose cover is frozen for this order. That is a fact
-- about the reservation, and it is read where the money is taken, not assumed
-- from a stored row:
--
--   * a HELD reservation for the order names the payer, and that hold is what
--     the payout consumes;
--   * a released (or consumed) reservation is not a destination. The cover was
--     given back, so the payout follows the obligation's captain out of his
--     balance, exactly as it did before this migration. Reading the row anyway
--     charged a captain whose cover had been released, and left the cover that
--     was still frozen on someone else;
--   * if the cover moves to another captain while the payout is being taken,
--     the call refuses and charges nobody. Deriving the payer once, before the
--     reservation is locked, and then charging that name is how a reassignment
--     during settlement charged the previous captain. The refusal says what
--     happened and that nothing was charged; the caller tries again and the
--     next read sees the cover where it now is.
--
-- The rule lives in one function, _driver_insurance_payer, because the two
-- callers also have to name the payer: the debit confirmation went to the
-- obligation's original captain, who was told his insurance was debited while
-- the captain who paid got no notice at all.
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
-- Ordering: 908 applies after 907, and its body carries no ON CONFLICT
-- (order_id, kind) target, because 907 removed the index that clause infers. The
-- body is valid whether or not 907's index is present, so a 907 rollback alone
-- does not break it - but 907's rollback refuses while this body is installed,
-- because restoring the 749 body would silently revert this fix.
--
-- The rollback restores the bodies 907 leaves behind, drops the helper and
-- asserts all of it came back.

-- ── (a) the rule, in one place ─────────────────────────────────────────────
-- Held cover first, then the obligation's captain. A held reservation is the
-- order's own frozen money and it follows the order, so it wins; with no cover
-- held there is no reservation destination and the obligation's captain pays.
-- The handoff is the last resort, for an order that carries a handoff and no
-- goods obligation at all (a direct order, 533).
CREATE OR REPLACE FUNCTION public._driver_insurance_payer(p_order uuid)
 RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(
    (SELECT r.driver_id FROM public.driver_insurance_reservations r
      WHERE r.order_id = p_order AND r.status = 'held'),
    (SELECT o.driver_id FROM public.driver_obligations o
      WHERE o.order_id = p_order AND o.kind = 'goods' AND o.driver_id IS NOT NULL
      LIMIT 1),
    (SELECT h.driver_id FROM public.direct_handoffs h
      WHERE h.order_id = p_order AND h.driver_id IS NOT NULL));
$function$;
REVOKE ALL ON FUNCTION public._driver_insurance_payer(uuid) FROM PUBLIC, anon, authenticated;

-- ── (b) the payout ─────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._driver_insurance_consume(p_driver uuid, p_order uuid, p_amount numeric)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.driver_insurance_reservations%ROWTYPE; a public.driver_insurance_accounts%ROWTYPE;
        v_take numeric; v_free numeric; v_want numeric; v_uid uuid;
        v_holder uuid;   -- 908
        v_now uuid;      -- 908: the payer re-derived under the lock
BEGIN
  -- 749 (round 26, LESSON-040): the insurance toggle is a kill-switch —
  -- when OFF, no guarantee payout may move frozen insurance money. Guard
  -- here (defense in depth) covers every consume call site, present and
  -- future; the entry RPCs reject explicitly as well (§4v).
  IF NOT public._insurance_enabled() THEN RETURN 0; END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN 0; END IF;
  -- 908: the payer is the captain whose cover is frozen for this order, read
  -- from the reservation and not from the caller's argument, which is the
  -- captain the obligation was created for. With no held cover the named
  -- captain pays from balance, exactly as before this migration.
  v_holder := public._driver_insurance_payer(p_order);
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
  -- money it holds is this order's own and may be spent on this order. It has to
  -- be HELD and it has to be the payer's: a released row is not cover, and a row
  -- under another captain is cover for whoever holds it now.
  SELECT * INTO r FROM public.driver_insurance_reservations
   WHERE order_id = p_order AND driver_id = v_holder AND status = 'held' FOR UPDATE;
  IF NOT FOUND THEN
    -- Nothing held for this payer. That is a real state when the cover was
    -- released before this call, and it is a race when the cover moved while
    -- this call was waiting for the lock. Telling the two apart is the whole
    -- point: re-derive the payer under the lock we now hold, and if it is
    -- someone else, refuse rather than charge the name that has gone stale.
    v_now := public._driver_insurance_payer(p_order);
    -- NULL is the state with nothing to resolve at all (no hold, no obligation,
    -- no handoff), and then the caller's captain is the payer, exactly as when
    -- the function started. Only a real, different captain is a move.
    IF v_now IS NOT NULL AND v_now IS DISTINCT FROM v_holder THEN
      RAISE EXCEPTION '908: the cover for order % changed captain while this payout was being taken, so nothing has been charged. Try again.', left(p_order::text, 8);
    END IF;
  END IF;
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

-- ── (b2) the authorization reads the identity that pays ────────────────────
-- The settlement's permission check and its payout must read the same captain.
-- Before this section admin_settle_from_insurance authorized on
-- _749_obligation_region, which is the OBLIGATION's captain, while (b) charges
-- the captain holding the cover. After a take-over those are two different
-- people: a region-limited approver whose grant covers the captain the
-- obligation was created for could move the balance of the captain who holds the
-- cover, and the captain whose money left was never authorized.
--
-- The fallback is written out rather than implied. With nothing to resolve (no
-- hold, no obligation, no handoff) the obligation's captain is the payer, exactly
-- as (b) falls back; and a region that still cannot be resolved goes through
-- _ops_scope_region to the country level, never to "no region" - a null that
-- authorizes is worse than the defect this fixes.
CREATE OR REPLACE FUNCTION public._749_obligation_payer_region(p_obligation_id uuid)
 RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_captain uuid; v_order uuid; v_merchant uuid; v_region uuid;
BEGIN
  SELECT ob.driver_id, ob.order_id, ob.merchant_id
    INTO v_captain, v_order, v_merchant
    FROM public.driver_obligations ob WHERE ob.id = p_obligation_id;
  -- The captain the payout will charge. _driver_insurance_payer answers NULL when
  -- there is nothing to resolve, and then the obligation's captain pays, which is
  -- the same fallback (b) makes.
  v_captain := COALESCE(public._driver_insurance_payer(v_order), v_captain);
  SELECT COALESCE(public._driver_region(v_captain), public._merchant_region(v_merchant))
    INTO v_region;
  RETURN public._ops_scope_region(v_region);
END;
$function$;
REVOKE ALL ON FUNCTION public._749_obligation_payer_region(uuid) FROM PUBLIC, anon, authenticated;

-- The caller's two reads of the old region (the NULL guard and the check) become
-- reads of the payer's region. Anchored on the exact call text and counted: this
-- refuses rather than half-applying if the body moved.
DO $do$
DECLARE
  v_def text;
  v_old text := 'public._749_obligation_region(p_obligation_id)';
  v_new text := 'public._749_obligation_payer_region(p_obligation_id)';
  v_n int;
BEGIN
  v_def := pg_get_functiondef('public.admin_settle_from_insurance(uuid,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF v_n <> 2 THEN
    RAISE EXCEPTION '908: the settlement region check appears % times in admin_settle_from_insurance, expected the NULL guard and the permission check (2). Nothing has been changed by this attempt', v_n;
  END IF;
  EXECUTE replace(v_def, v_old, v_new);
  RAISE NOTICE '908: admin_settle_from_insurance authorizes the captain the payout charges';
END $do$;

DO $do$
DECLARE v_src text;
BEGIN
  v_src := pg_get_functiondef('public.admin_settle_from_insurance(uuid,text)'::regprocedure);
  IF position('public._749_obligation_payer_region(p_obligation_id)' in v_src) = 0 THEN
    RAISE EXCEPTION '908 postcheck: admin_settle_from_insurance does not authorize on the payer''s region';
  END IF;
  IF position('public._749_obligation_region(p_obligation_id)' in v_src) > 0 THEN
    RAISE EXCEPTION '908 postcheck: admin_settle_from_insurance still authorizes on the obligation''s region';
  END IF;
END $do$;

-- ── (c) the debit confirmation goes to the captain who was debited ─────────
-- Both callers told ob.driver_id's user "your insurance was debited". With the
-- payer resolved above, that captain can be someone else: the payer heard
-- nothing from these RPCs, and the captain who was told had nothing taken.
--
-- The recipient is read from the payout row the consume just wrote, not from the
-- rule: the notice says "you were debited", so the person it belongs to is the
-- one the ledger says was charged. Reading the rule again here would be a second
-- derivation of the same fact, and it would be read after the consume has
-- already consumed the hold - which answers a different captain than the one who
-- paid. merchant_stop_remittance's cash mode debits nobody and writes no payout
-- row, so it falls back to the obligation's captain, which is who paid cash.
DO $do$
DECLARE
  v_msr text := CASE WHEN to_regprocedure('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)') IS NOT NULL
                     THEN 'public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'
                     ELSE 'public.merchant_stop_remittance(uuid,numeric,text,text)' END;
  v_def text;
  v_old text := '  SELECT user_id INTO v_d_user FROM public.drivers WHERE id = ob.driver_id;';
  v_new text := '  SELECT user_id INTO v_d_user FROM public.drivers
   WHERE id = COALESCE((SELECT l.driver_id FROM public.driver_insurance_ledger l
                         WHERE l.order_id = ob.order_id AND l.kind = ''guarantee_payout''
                         ORDER BY l.id DESC LIMIT 1), ob.driver_id);';
  v_n int;
BEGIN
  v_def := pg_get_functiondef(v_msr::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '908: the debit-notice anchor in merchant_stop_remittance appears % times, expected exactly once. Nothing has been changed by this attempt', v_n;
  END IF;
  EXECUTE replace(v_def, v_old, v_new);
  RAISE NOTICE '908: merchant_stop_remittance notifies the captain the ledger charged';

  v_def := pg_get_functiondef('public.admin_settle_from_insurance(uuid,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '908: the debit-notice anchor in admin_settle_from_insurance appears % times, expected exactly once. Nothing has been changed by this attempt', v_n;
  END IF;
  EXECUTE replace(v_def, v_old, v_new);
  RAISE NOTICE '908: admin_settle_from_insurance notifies the captain the ledger charged';
END $do$;

-- ── (d) a debit notice only when something was debited ─────────────────────
-- Both callers tell the captain "X was deducted from your insurance" whatever
-- the consume returned. A captain whose cover is already committed to other
-- orders is charged nothing, and a notice that says he was charged anyway costs
-- the wallet screen its credibility: the next real deduction is the one he
-- argues about. So the notice is guarded by the amount the payout actually took,
-- and the body already states that amount.
--
-- VALUES (v_d_user, ...) becomes SELECT v_d_user, ... WHERE v_consumed > 0: the
-- statement and its wording stay exactly as shipped, only the condition is
-- added. The patch is anchored on ASCII only, so it does not depend on the
-- message text, and it refuses rather than half-applying if the statement moved.
DO $do$
DECLARE
  v_msr text := CASE WHEN to_regprocedure('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)') IS NOT NULL
                     THEN 'public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'
                     ELSE 'public.merchant_stop_remittance(uuid,numeric,text,text)' END;
  v_fn text;
  v_def text; v_pos int; v_rest text; v_end int; v_out text; v_shift int;
BEGIN
  FOREACH v_fn IN ARRAY ARRAY[v_msr,
                              'public.admin_settle_from_insurance(uuid,text)'] LOOP
    v_def := pg_get_functiondef(v_fn::regprocedure);
    v_pos := position('VALUES (v_d_user,' in v_def);
    IF v_pos = 0 THEN
      RAISE EXCEPTION '908: the debit notice in % no longer starts with VALUES (v_d_user, ...). Nothing has been changed by this attempt', v_fn;
    END IF;
    v_rest := substr(v_def, v_pos);
    v_end := position(', true);' in v_rest);
    IF v_end = 0 THEN
      RAISE EXCEPTION '908: the debit notice in % has no ", true);" to end it. Nothing has been changed by this attempt', v_fn;
    END IF;
    v_shift := length('SELECT v_d_user,') - length('VALUES (v_d_user,');
    v_out := overlay(v_def placing 'SELECT v_d_user,' from v_pos for length('VALUES (v_d_user,'));
    v_out := overlay(v_out placing ', true WHERE v_consumed > 0;'
                      from v_pos + v_end - 1 + v_shift for length(', true);'));
    EXECUTE v_out;
    RAISE NOTICE '908: % only tells a captain what it actually took', v_fn;
  END LOOP;
END $do$;

-- ── postcheck: the payout resolves the payer where the money is taken ──────
DO $do$
DECLARE
  v_msr text := CASE WHEN to_regprocedure('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)') IS NOT NULL
                     THEN 'public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'
                     ELSE 'public.merchant_stop_remittance(uuid,numeric,text,text)' END;
  v_src text;
  v_body text;
  v_payer text;
BEGIN
  v_payer := pg_get_functiondef('public._driver_insurance_payer(uuid)'::regprocedure);
  IF position('status = ''held''' in v_payer) = 0 THEN
    RAISE EXCEPTION '908 postcheck: the payer rule does not require a held reservation';
  END IF;
  IF position('kind = ''goods''' in v_payer) = 0 THEN
    RAISE EXCEPTION '908 postcheck: the payer rule has no obligation to fall back on';
  END IF;

  v_src := pg_get_functiondef('public._driver_insurance_consume(uuid,uuid,numeric)'::regprocedure);
  IF position('_driver_insurance_payer(p_order)' in v_src) = 0 THEN
    RAISE EXCEPTION '908 postcheck: _driver_insurance_consume does not resolve the payer through the rule';
  END IF;
  IF position('ON CONFLICT (order_id, kind)' in v_src) > 0 THEN
    RAISE EXCEPTION '908 postcheck: _driver_insurance_consume still carries the ledger conflict target 907 removed';
  END IF;
  v_body := substr(v_src, position('BEGIN' in v_src));
  IF position('order_id = p_order AND driver_id = p_driver' in v_body) > 0 THEN
    RAISE EXCEPTION '908 postcheck: the reservation lookup still filters on the caller''s captain';
  END IF;
  -- a released row is not a destination, and a row under another captain is not
  -- this payer's cover: both are refused by the filter, not by a later branch
  IF position('status = ''held'' FOR UPDATE' in v_body) = 0 THEN
    RAISE EXCEPTION '908 postcheck: the reservation is not read as held cover under lock';
  END IF;
  -- and the cover moving under the lock is refused, not charged to a stale name
  IF position('changed captain while this payout was being taken' in v_body) = 0 THEN
    RAISE EXCEPTION '908 postcheck: the payout can still charge a payer that moved while it waited';
  END IF;
  IF position('v_holder < p_driver' in v_body) = 0 THEN
    RAISE EXCEPTION '908 postcheck: the payout body does not take both accounts in one order by driver id';
  END IF;

  IF position('l.kind = ''guarantee_payout''' in pg_get_functiondef(v_msr::regprocedure)) = 0 THEN
    RAISE EXCEPTION '908 postcheck: merchant_stop_remittance still notifies the obligation''s captain of a debit';
  END IF;
  IF position('l.kind = ''guarantee_payout''' in pg_get_functiondef('public.admin_settle_from_insurance(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '908 postcheck: admin_settle_from_insurance still notifies the obligation''s captain of a debit';
  END IF;
  -- and neither caller announces a deduction the payout did not make
  IF position('WHERE v_consumed > 0' in pg_get_functiondef(v_msr::regprocedure)) = 0
     OR position('WHERE v_consumed > 0' in pg_get_functiondef('public.admin_settle_from_insurance(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '908 postcheck: a caller can still announce a deduction that never happened';
  END IF;
END $do$;
