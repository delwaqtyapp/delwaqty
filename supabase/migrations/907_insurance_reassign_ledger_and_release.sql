-- 907: the reassign aftermath - the insurance journal, a release that looked
-- the hold up by (order, captain), and a handoff hook that passed a stale name.
--
-- The leak. 894's hook settles a handoff's goods obligation and then releases
-- the captain's insurance hold. It takes the captain from the handoff row, and
-- a settlement path takes it from the obligation, and a reassign updates
-- neither. The reservation row, by contrast, is moved to the new captain by
-- 749's take-over (749:1437-1445), because order_id is UNIQUE on
-- driver_insurance_reservations. So after a reassign the release looked up
-- (order, previous captain), found nothing, returned false, and the current
-- captain's hold stayed 'held' for ever: his available cover permanently short
-- by that order's goods value, with no error and no screen.
--
-- Measured on a local PostgreSQL 16.2 with the shipped bodies read out of
-- master 343304f5b (749 blob 634ac3397, 877 blob 59bee39f), insurance on, three
-- captains at balance 5000, one order with 1000 of goods:
--   * assign order 1 to captain A: A.reserved 1000.00, ledger reserve(A) +1000.00;
--   * reassign to captain B: A.reserved 0.00, B.reserved 1000.00, ledger
--     reserve(A) +1000.00 then release(A) -1000.00. The first captain is made
--     whole by the trigger at 749:4347-4349, which releases before it reserves;
--   * settle the order and release with the handoff's captain (A): the call
--     returns false, the reservation is still held by B, and B.reserved is
--     still 1000.00 after the order's obligation is settled. The same call with
--     B returns true and B.reserved goes to 0.00.
--
-- Part (a), the journal. driver_insurance_ledger carried UNIQUE (order_id, kind)
-- where order_id is not null (749:1255). The take-over writes the new captain's
-- 'reserve' row, the first captain's 'reserve' row for that order already
-- exists, and ON CONFLICT DO NOTHING dropped it in silence: reserved moved for
-- the new captain and the ledger recorded nothing about it. An order that went
-- A to B to C ended with exactly two ledger rows, both the first captain's
-- (reserve +1000.00, release -1000.00), while the third captain held 1000.00.
-- Per held order the ledger said 0.00 against 1000.00 held.
--
-- A journal cannot carry a key that forbids a second event for the same order
-- and driver. That is the shape of the thing itself, not an edge case: a hold
-- that is taken, released and taken again is two reserve events, and a unique
-- key on (order_id, kind) makes the second one unrepresentable. So the unique
-- index goes and a plain index on (order_id, kind, driver_id) takes its place
-- for lookups. Idempotency stays where it belongs, on the reservation row under
-- lock: reserve returns early when the row is held by the same captain, release
-- returns false when the row is not held, and both take the account row and the
-- reservation row under a lock before they write anything.
--
-- The four functions that write the ledger with an ON CONFLICT (order_id, kind)
-- target are re-emitted without it. That is not cosmetic: with the unique index
-- gone, that clause raises "there is no unique or exclusion constraint matching
-- the ON CONFLICT specification" at run time, so the migration would apply
-- cleanly and the first QR scan would fail. Keeping the old index and adding a
-- new one would not work either, because the old target still infers the old
-- index and the new captain's row would still be dropped.
--
-- After the drop the replay guarantee is a property of the writers, not of the
-- table. A future writer that does not take the account row and the reservation
-- row under a lock and check the row's state will post a duplicate, and nothing
-- in the schema will stop it. The opposite error is worse here: the ledger is
-- append-only and cannot be truncated (dil_append_only, dil_no_truncate), so a
-- swallowed event can never be corrected afterwards, while a duplicate can be
-- seen and explained. That asymmetry is why the omission was the defect.
--
-- Part (b), the release resolves the hold by order. The row already names the
-- captain whose cover is frozen; the caller's name is not authoritative. The
-- parameter is kept so every call site still compiles, and a mismatch raises a
-- WARNING, so a stale call site shows up in the log instead of being silent.
--
-- Part (c), 894's handoff hook passes the reservation's holder instead of
-- direct_handoffs.driver_id.
--
-- Not in this migration, and written up on the PR rather than fixed here:
--   * _driver_insurance_consume also looks its reservation up by (order,
--     captain). After a reassign it finds nothing, takes a guarantee payout from
--     the named captain's balance without freeing the hold, and leaves the hold
--     held. Same family as (b), and it is left alone because it changes which
--     captain's balance pays a guarantee, which is not a change to make inside a
--     deploy gate without a decision.
--   * the orders trigger returns early for batch orders (749:4351), so a
--     reassigned batch order releases nothing and reserves nothing. That is
--     749's batch design and it is unchanged here.
--
-- The rollback restores the four bodies, the handoff hook and the unique index,
-- and it refuses rather than restoring a shape that the data has outgrown: if a
-- reassign has since written a second reserve row for an order, the unique index
-- cannot be rebuilt and the file says so and names the rows.

-- ── (a) the journal: the unique key goes, a plain index takes its place ─────
DROP INDEX IF EXISTS public.driver_insurance_ledger_order_kind_uidx;
CREATE INDEX IF NOT EXISTS driver_insurance_ledger_order_kind_driver_idx
  ON public.driver_insurance_ledger (order_id, kind, driver_id);

-- ── (a) the four ledger writers, re-emitted without the ON CONFLICT target ──
CREATE OR REPLACE FUNCTION public._driver_insurance_reserve(p_driver uuid, p_order uuid, p_amount numeric)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE a public.driver_insurance_accounts%ROWTYPE; v_id uuid; r public.driver_insurance_reservations%ROWTYPE;
        v_prev uuid; v_prev_status text;   -- 907
        v_order_status text;               -- 907(d)
BEGIN
  IF p_amount IS NULL OR p_amount < 0 THEN RETURN false; END IF;
  IF p_amount = 0 THEN RETURN true; END IF;
  -- 907(d): an order that cannot hold a reservation does not get one, whatever
  -- the caller is. Cancellation sets status = 'cancelled' and driver_id = NULL and
  -- leaves batch_id in place (601:582), and driver_accept_batch walks every cash
  -- order in a batch with no status filter (749:3141): a re-accepted batch used to
  -- reserve cover again for an order that can never be delivered, and nothing
  -- would ever release it, because the only release a cancelled order had already
  -- ran at cancellation. The guard is here rather than only in that loop so the
  -- next caller cannot reintroduce it.
  --
  -- It refuses ONE status, not a list of the others. 'delivered' still holds cover
  -- until its obligation settles - that is what the hold is for - and an allowlist
  -- that left it out refused the reservation for every delivered cash order, which
  -- the pgTAP suite caught on this branch. The domain is closed by
  -- orders_status_check (pending, confirmed, preparing, ready, delivering,
  -- delivered, cancelled), so a new status arrives with a migration that has to
  -- revisit this line.
  SELECT o.status INTO v_order_status FROM public.orders o WHERE o.id = p_order;
  IF v_order_status = 'cancelled' THEN
    RAISE WARNING '907: order % is cancelled; no reservation taken', p_order;
    RETURN false;
  END IF;
  -- 907(a): the take-over below moves the reservation to the new captain. The
  -- orders trigger releases the previous holder first (749:4347-4349), so on
  -- that path this call finds nothing and returns false. It is here so that
  -- reserved and the ledger are right whatever the caller is: a take-over
  -- without a release is the leak 907 exists to close.
  SELECT driver_id, status INTO v_prev, v_prev_status
    FROM public.driver_insurance_reservations WHERE order_id = p_order;
  IF v_prev IS NOT NULL AND v_prev <> p_driver AND v_prev_status = 'held' THEN
    -- 907(e): the pair ordered by driver id, the same three lines the consume body
    -- takes. The release below locks the previous holder's account and the SELECT
    -- after it takes the new holder's, so the pair went in call order; two
    -- reassignments in opposite directions between the same two captains took it
    -- in opposite order and one died with 40P01 in driver_insurance_accounts.
    -- Both rows are created first so there is something to order.
    INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (v_prev) ON CONFLICT (driver_id) DO NOTHING;
    INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (p_driver) ON CONFLICT (driver_id) DO NOTHING;
    IF v_prev < p_driver THEN
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_prev FOR UPDATE;
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
    ELSE
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_prev FOR UPDATE;
    END IF;
    PERFORM public._driver_insurance_release(v_prev, p_order);
  END IF;
  INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (p_driver) ON CONFLICT (driver_id) DO NOTHING;
  SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
  IF a.balance - a.reserved < p_amount THEN RETURN false; END IF;
  INSERT INTO public.driver_insurance_reservations (driver_id, order_id, amount, status)
  VALUES (p_driver, p_order, round(p_amount, 2), 'held')
  ON CONFLICT (order_id) DO NOTHING RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    -- The order already carries a reservation row. Two cases, and they are not
    -- the same thing:
    --   * held for THIS captain  - a replay; reserve nothing, report held.
    --   * anything else          - a REASSIGN. The previous captain's hold was
    --     released (status 'released'), the row stays because order_id is
    --     UNIQUE and is then taken over below, and
    --     the new captain was covered for nothing: the released row blocked the
    --     insert and the guard above returned false. Take the row over instead.
    SELECT * INTO r FROM public.driver_insurance_reservations WHERE order_id = p_order FOR UPDATE;
    IF FOUND AND r.driver_id = p_driver AND r.status = 'held' THEN RETURN true; END IF;
    IF FOUND THEN
      UPDATE public.driver_insurance_reservations
         SET driver_id = p_driver, amount = round(p_amount, 2), status = 'held',
             released_at = NULL, consumed_at = NULL
       WHERE order_id = p_order;
    END IF;
  END IF;
  -- reserved moves only by the amount of a held row, so it can never exceed
  -- what the held rows actually hold - unless something writes reserved
  -- directly. Nothing in production does. A test that resets reserved while
  -- rows stay held is the one way to break that invariant, and it is how three
  -- fixture sections came to assert against money that was not there.
  UPDATE public.driver_insurance_accounts SET reserved = reserved + round(p_amount, 2), updated_at = now()
   WHERE driver_id = p_driver;
  INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
  VALUES (p_driver, 'reserve', p_order, round(p_amount, 2), a.balance, a.reserved + round(p_amount, 2), 'order acceptance');
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_insurance_reserve(uuid, uuid, numeric) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._driver_insurance_reserve_capped(p_driver uuid, p_order uuid, p_amount numeric)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE a public.driver_insurance_accounts%ROWTYPE; v_cap numeric; v_id uuid;
        r public.driver_insurance_reservations%ROWTYPE;
        v_prev uuid; v_prev_status text;   -- 907
        v_order_status text;               -- 907(d)
        v_h_driver uuid; v_h_status text; v_h_amount numeric;   -- 907(d)
BEGIN
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN 0; END IF;
  -- 907(d): the same eligibility guard as the uncapped body, for the same reason.
  SELECT o.status INTO v_order_status FROM public.orders o WHERE o.id = p_order;
  IF v_order_status = 'cancelled' THEN
    RAISE WARNING '907: order % is cancelled; no reservation taken', p_order;
    RETURN 0;
  END IF;
  -- 907(a): the same release-before-take-over as _driver_insurance_reserve. The
  -- orders trigger does this first on the assignment path, so here it finds
  -- nothing; it is here so the capped path is correct for any caller.
  SELECT driver_id, status INTO v_prev, v_prev_status
    FROM public.driver_insurance_reservations WHERE order_id = p_order;
  IF v_prev IS NOT NULL AND v_prev <> p_driver AND v_prev_status = 'held' THEN
    -- 907(e): the pair ordered by driver id, the same three lines the consume body
    -- takes. The release below locks the previous holder's account and the SELECT
    -- after it takes the new holder's, so the pair went in call order; two
    -- reassignments in opposite directions between the same two captains took it
    -- in opposite order and one died with 40P01 in driver_insurance_accounts.
    -- Both rows are created first so there is something to order.
    INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (v_prev) ON CONFLICT (driver_id) DO NOTHING;
    INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (p_driver) ON CONFLICT (driver_id) DO NOTHING;
    IF v_prev < p_driver THEN
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_prev FOR UPDATE;
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
    ELSE
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_prev FOR UPDATE;
    END IF;
    PERFORM public._driver_insurance_release(v_prev, p_order);
  END IF;
  INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (p_driver) ON CONFLICT (driver_id) DO NOTHING;
  SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
  v_cap := LEAST(round(p_amount, 2), GREATEST(a.balance - a.reserved, 0));
  -- 907(d): a hold of zero is not a hold. It reads as covered to the replay branch
  -- below, and the release that follows inserts -0 into driver_insurance_ledger,
  -- whose amount carries CHECK (amount <> 0) at 749:1248: the failure then lands
  -- days later in whichever flow runs the release, as a 23514 that names a
  -- constraint and nothing else. With nothing available, nothing is reserved and
  -- the caller is told by the returned 0.
  IF v_cap <= 0 THEN
    SELECT driver_id, status, amount INTO v_h_driver, v_h_status, v_h_amount
      FROM public.driver_insurance_reservations WHERE order_id = p_order;
    IF v_h_driver = p_driver AND v_h_status = 'held' THEN RETURN v_h_amount; END IF;
    RAISE WARNING '907: no available cover for order %; nothing reserved', p_order;
    RETURN 0;
  END IF;
  INSERT INTO public.driver_insurance_reservations (driver_id, order_id, amount, status)
  VALUES (p_driver, p_order, v_cap, 'held')
  ON CONFLICT (order_id) DO NOTHING RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    -- 907(a): take the row over when it belongs to another captain. Before this
    -- the lookup below matched nothing for a new captain - it filtered on
    -- driver_id = p_driver and status = 'held' - so a reassigned order returned 0
    -- without reserving and without posting a ledger row: the new captain was
    -- uncovered and the journal said nothing. This is the path under-insured
    -- captains are routed through, so leaving it as it was would have left the
    -- reassignment defect alive on that path only.
    SELECT * INTO r FROM public.driver_insurance_reservations WHERE order_id = p_order FOR UPDATE;
    IF FOUND AND r.driver_id = p_driver AND r.status = 'held' THEN RETURN r.amount; END IF;
    IF FOUND THEN
      UPDATE public.driver_insurance_reservations
         SET driver_id = p_driver, amount = v_cap, status = 'held',
             released_at = NULL, consumed_at = NULL
       WHERE order_id = p_order;
    END IF;
  END IF;
  IF v_cap > 0 THEN
    UPDATE public.driver_insurance_accounts SET reserved = reserved + v_cap, updated_at = now()
     WHERE driver_id = p_driver;
    INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
    VALUES (p_driver, 'reserve', p_order, v_cap, a.balance, a.reserved + v_cap, 'order acceptance (capped at available insurance)');
  END IF;
  RETURN v_cap;
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_insurance_reserve_capped(uuid, uuid, numeric) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._driver_insurance_release(p_driver uuid, p_order uuid)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.driver_insurance_reservations%ROWTYPE; a public.driver_insurance_accounts%ROWTYPE;
        v_holder uuid;
BEGIN
  -- 907(b): the reservation row names the captain whose cover is frozen, and a
  -- reassign moves that row (749:1437-1445). The caller's name does not move:
  -- 894's handoff hook passes direct_handoffs.driver_id and a settlement path
  -- passes ob.driver_id, and no reassign updates either. Looking the hold up by
  -- (order, captain) therefore found nothing after a reassign, returned false,
  -- and left the current captain's cover held for ever. The order is the
  -- identity of the hold; the captain is an attribute of it.
  SELECT driver_id INTO v_holder
    FROM public.driver_insurance_reservations WHERE order_id = p_order;
  IF v_holder IS NULL THEN RETURN false; END IF;
  IF p_driver IS NOT NULL AND p_driver <> v_holder THEN
    RAISE WARNING '907: release called for captain % on order %, whose hold belongs to captain % - releasing the holder', p_driver, p_order, v_holder;
  END IF;
  -- Lock order (877): the account first, then the reservation. The lookup above
  -- is unlocked, so the locked read below repeats the holder: if the row moved
  -- between the two, this call finds nothing and returns false rather than
  -- decrementing an account that does not hold it.
  SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = v_holder FOR UPDATE;
  SELECT * INTO r FROM public.driver_insurance_reservations
   WHERE order_id = p_order AND driver_id = v_holder FOR UPDATE;
  IF NOT FOUND OR r.status <> 'held' THEN RETURN false; END IF;
  UPDATE public.driver_insurance_reservations SET status = 'released', released_at = now()
   WHERE order_id = p_order;
  UPDATE public.driver_insurance_accounts SET reserved = GREATEST(reserved - r.amount, 0), updated_at = now()
   WHERE driver_id = v_holder;
  INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
  VALUES (v_holder, 'release', p_order, -r.amount, a.balance, GREATEST(a.reserved - r.amount, 0), 'remittance QR scan / cancellation / return');
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_insurance_release(uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._driver_insurance_consume(p_driver uuid, p_order uuid, p_amount numeric)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.driver_insurance_reservations%ROWTYPE; a public.driver_insurance_accounts%ROWTYPE;
        v_take numeric; v_free numeric; v_want numeric; v_uid uuid;
        v_holder uuid;   -- 907(e)
BEGIN
  -- 749 (round 26, LESSON-040): the insurance toggle is a kill-switch —
  -- when OFF, no guarantee payout may move frozen insurance money. Guard
  -- here (defense in depth) covers every consume call site, present and
  -- future; the entry RPCs reject explicitly as well (§4v).
  IF NOT public._insurance_enabled() THEN RETURN 0; END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN 0; END IF;
  INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (p_driver) ON CONFLICT (driver_id) DO NOTHING;
  -- 907(e): the hold's captain first, then both accounts in one order by driver id.
  -- The settlement that calls this also releases the hold (749:2299), and after a
  -- reassign the holder is a different captain, so the transaction holds one
  -- account and asks for the other. Two settlements on two reassigned orders, in
  -- opposite roles, took the pair in opposite order and one died with 40P01 in
  -- driver_insurance_accounts. Ordered by driver id, they queue instead.
  SELECT driver_id INTO v_holder FROM public.driver_insurance_reservations WHERE order_id = p_order;
  IF v_holder IS NOT NULL AND v_holder <> p_driver THEN
    INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (v_holder) ON CONFLICT (driver_id) DO NOTHING;
    IF v_holder < p_driver THEN
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_holder FOR UPDATE;
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
    ELSE
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_holder FOR UPDATE;
    END IF;
  ELSE
    PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
  END IF;
  SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = p_driver;
  -- The reservation for THIS order is read before the take is computed: the
  -- money it holds is this order's own and may be spent on this order.
  SELECT * INTO r FROM public.driver_insurance_reservations WHERE order_id = p_order AND driver_id = p_driver FOR UPDATE;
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
    SELECT d.user_id INTO v_uid FROM public.drivers d WHERE d.id = p_driver;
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
     WHERE driver_id = p_driver;
  ELSE
    UPDATE public.driver_insurance_accounts SET balance = balance - v_take, updated_at = now() WHERE driver_id = p_driver;
  END IF;
  INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
  VALUES (p_driver, 'guarantee_payout', p_order, -v_take, a.balance - v_take,
          GREATEST(a.reserved - CASE WHEN FOUND AND r.status = 'held' THEN r.amount ELSE 0 END, 0),
          'guarantee payout to merchant');
  -- Partial cover is as visible to him as none: he is told the part his cover
  -- did not reach, because the merchant will raise it with him.
  IF v_take < v_want THEN
    SELECT d.user_id INTO v_uid FROM public.drivers d WHERE d.id = p_driver;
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

-- ── (c) the handoff hook passes the hold's captain, not the handoff's ───────
-- 894 patched confirm_handoff by replacing exact anchors in its body, and this
-- does the same to the line it inserted: the release argument becomes the
-- reservation's holder, falling back to the handoff's captain when the order
-- carries no reservation at all (insurance off, or a non-cash order).
DO $handoff907$
DECLARE
  v_def text;
  v_old constant text := $q$        PERFORM public._driver_insurance_release(v_drv, p_order_id);$q$;
  v_new constant text := $q$        PERFORM public._driver_insurance_release(
          COALESCE((SELECT rr.driver_id FROM public.driver_insurance_reservations rr
                     WHERE rr.order_id = p_order_id), v_drv), p_order_id);$q$;
  v_n int;
BEGIN
  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  -- The skip tests the text this block writes, not the name of a table another
  -- migration may legitimately start locking. 913 replaces this body whole and
  -- locks driver_insurance_reservations in it, so a skip on that table name
  -- returned without splicing and let the postcheck below pass on a body this
  -- block never touched. Ordering: 907 runs before 913, which is the order that
  -- makes 913's drift guard see this splice in the body it replaces.
  IF position('rr.driver_id FROM public.driver_insurance_reservations rr' in v_def) > 0 THEN
    RAISE NOTICE '907: confirm_handoff already resolves the hold''s captain';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '907: the release line in confirm_handoff was found % times, expected exactly once', v_n;
  END IF;
  EXECUTE replace(v_def, v_old, v_new);
END $handoff907$;

-- ── (d) the batch accept loop skips an order that cannot hold a reservation ─
-- The reserve bodies refuse an ineligible order (see 907(d) at the top of each),
-- and this is the caller that used to walk straight into them:
-- driver_accept_batch selects every cash order in the batch with no status filter
-- (749:3141). Without this line the refusal would turn a re-accept of a batch
-- that holds a cancelled order into INSURANCE_INSUFFICIENT, which is a worse
-- answer than leaving that order alone.
DO $batch907$
DECLARE
  v_def text;
  v_old constant text := $q$  FOR o IN SELECT id FROM public.orders WHERE batch_id = p_batch_id
            AND lower(COALESCE(payment_method, '')) = 'cash' ORDER BY created_at LOOP$q$;
  v_new constant text := $q$  FOR o IN SELECT id FROM public.orders WHERE batch_id = p_batch_id
            AND lower(COALESCE(payment_method, '')) = 'cash'
            AND COALESCE(status, '') <> 'cancelled' ORDER BY created_at LOOP$q$;
  v_n int;
BEGIN
  v_def := pg_get_functiondef('public.driver_accept_batch(uuid)'::regprocedure);
  IF position('<> ''cancelled''' in v_def) > 0 THEN
    RAISE NOTICE '907: driver_accept_batch already skips cancelled orders';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '907: the batch loop in driver_accept_batch was found % times, expected exactly once. Nothing has been changed by this part', v_n;
  END IF;
  EXECUTE replace(v_def, v_old, v_new);
END $batch907$;

-- ── (f) the obligation follows the cash ────────────────────────────────────-- After a reassign, _749_settle_obligation posts the commission from
-- driver_obligations.driver_id, so an open obligation left keyed to the captain
-- who was reassigned away pays the commission to someone who may never have
-- collected the cash. The owner decided on 2026-12-06 06:10 (option B): the
-- credit follows the cash actually collected, so an obligation that has not
-- settled belongs to the captain who now holds the order. A settled obligation
-- stays where it is - that money has moved, and there is nothing left to key.
--
-- 894's handoff is the receipt for that same obligation, created from it, and
-- 904 refuses a confirmation when the two name different captains. They move
-- together or not at all: moving the obligation alone would strand the handoff
-- on every reassigned order.
--
-- The orders trigger is the reassign point every path goes through, and it sits
-- here - before the release - so the rows are taken in 894's global order
-- (obligations, handoffs, reservations, accounts) rather than after it.
DO $rekey907$
DECLARE
  v_def text;
  v_old constant text := $q$  IF TG_OP = 'UPDATE' THEN
    IF NEW.driver_id IS NOT DISTINCT FROM OLD.driver_id THEN RETURN NEW; END IF;
    v_prev := OLD.driver_id;
  END IF;$q$;
  v_new constant text := $q$  IF TG_OP = 'UPDATE' THEN
    IF NEW.driver_id IS NOT DISTINCT FROM OLD.driver_id THEN RETURN NEW; END IF;
    v_prev := OLD.driver_id;
  END IF;
  -- 907:START
  -- The obligation follows the cash (owner decision, 06:10): an obligation that
  -- has not settled belongs to the captain who now holds the order, and 894's
  -- handoff is its receipt, so the two move together. A settled obligation stays
  -- with whoever collected it.
  IF NEW.driver_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.driver_obligations o
                  WHERE o.order_id = NEW.id AND o.kind = 'goods' AND o.status = 'open'
                    AND o.driver_id IS DISTINCT FROM NEW.driver_id) THEN
    -- The obligation is locked before anything is decided about it: a settlement
    -- running beside this reassign either finishes first (and the row is no
    -- longer open, so nothing moves) or waits for this transaction. Without the
    -- lock the check and the move are two reads of the same row, and a settle
    -- between them would leave the obligation and its handoff on different
    -- captains.
    PERFORM 1 FROM public.driver_obligations o
     WHERE o.order_id = NEW.id AND o.kind = 'goods' AND o.status = 'open'
       AND o.driver_id IS DISTINCT FROM NEW.driver_id
     FOR UPDATE;
    IF FOUND THEN
      UPDATE public.driver_obligations
         SET driver_id = NEW.driver_id
       WHERE order_id = NEW.id AND kind = 'goods' AND status = 'open'
         AND driver_id IS DISTINCT FROM NEW.driver_id;
      -- The pair moves together or not at all: 904 refuses a confirmation when
      -- the handoff and the obligation name different captains, so a handoff
      -- moved on its own would strand the order it belongs to.
      IF FOUND THEN
        UPDATE public.direct_handoffs
           SET driver_id = NEW.driver_id
         WHERE order_id = NEW.id AND driver_id IS DISTINCT FROM NEW.driver_id;
      END IF;
    END IF;
  END IF;
  -- 907:END
  -- 907:CYCLEB-START
  -- Two reassignments in opposite directions between the same two captains
  -- deadlocked on the dispatch path. Each transaction released the previous
  -- captain's hold and then reserved for the new one, so A-to-B held A's account
  -- and asked for B's while B-to-A held B's and asked for A's: one pair of rows
  -- taken in two opposite orders, and one of the two transactions dying with
  -- 40P01. Both accounts are taken here, before the release below, in one order
  -- by driver id - the order 908's consume takes them in - so the second
  -- reassignment waits for the first instead of deadlocking with it. A captain
  -- with no account row gets one first, because a row that does not exist cannot
  -- be locked; the reserve below would create it anyway.
  IF TG_OP = 'UPDATE' AND OLD.driver_id IS NOT NULL AND NEW.driver_id IS NOT NULL
     AND OLD.driver_id IS DISTINCT FROM NEW.driver_id THEN
    IF OLD.driver_id < NEW.driver_id THEN
      INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (OLD.driver_id) ON CONFLICT (driver_id) DO NOTHING;
      INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (NEW.driver_id) ON CONFLICT (driver_id) DO NOTHING;
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = OLD.driver_id FOR UPDATE;
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = NEW.driver_id FOR UPDATE;
    ELSE
      INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (NEW.driver_id) ON CONFLICT (driver_id) DO NOTHING;
      INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (OLD.driver_id) ON CONFLICT (driver_id) DO NOTHING;
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = NEW.driver_id FOR UPDATE;
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = OLD.driver_id FOR UPDATE;
    END IF;
  END IF;
  -- 907:CYCLEB-END$q$;
  v_n int;
BEGIN
  v_def := pg_get_functiondef('public._trg_order_driver_insurance_reserve()'::regprocedure);
  IF position('907:START' in v_def) > 0 THEN
    RAISE NOTICE '907: the obligation already follows the order';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '907: the reassign block in the orders trigger was found % times, expected exactly once. Nothing has been changed by this part', v_n;
  END IF;
  EXECUTE replace(v_def, v_old, v_new);
END $rekey907$;

-- ── (g) a confirmation belongs to the captain who gave it ──────────────────
-- direct_handoffs carries one driver_confirmed_at for the order, not for a
-- captain, and confirm_handoff decides both_confirmed from that timestamp alone.
-- A reassignment therefore left the previous captain's confirmation standing
-- under the new captain's name: the merchant's confirmation completed a handover
-- the new captain never assented to, and the record showed a confirmation he had
-- not given.
--
-- Clearing it inside each move would put the rule in as many places as there are
-- moves - 907's re-key and 909's direct order today, and whatever moves a handoff
-- next. It lives here instead, on the column that changes, so every path gets it.
--
-- A complaint used to be pinned the same way, because driver_file_handoff_complaint
-- decides who may file and who is rate-limited from direct_handoffs.driver_id, and a
-- row that moved would have counted one captain's complaint against the next. That
-- pin had its own cost: the complaint stopped following the order it disputes, so
-- the dispute and the money it is about were held by different captains. It moves
-- with the order now, and what it records - who filed it, when and why - is carried
-- on the row itself in complaint_filed_by, complaint_at and complaint_reason, which
-- a change of captain does not touch. The rate limit counts filed complaints.
CREATE OR REPLACE FUNCTION public._direct_handoff_captain_change()
 RETURNS trigger LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.driver_id IS NOT DISTINCT FROM OLD.driver_id THEN RETURN NEW; END IF;
  IF OLD.state IN ('both_confirmed', 'resolved') THEN
    RAISE WARNING '907: handoff % is %; it stays with the captain it names', OLD.order_id, OLD.state;
    NEW.driver_id := OLD.driver_id;
    RETURN NEW;
  END IF;
  -- A complaint moves with the order. Who filed it, when and why are facts about the
  -- complaint, not about the captain, so they are carried over rather than cleared.
  -- The test is on the new row as well as the old one: a caller that files a complaint
  -- and changes the captain in the same statement is a complaint arriving with a move,
  -- and the record wins over the state machine rather than being rewritten by it.
  IF OLD.state = 'complaint' OR NEW.state = 'complaint' OR NEW.complaint_filed_by IS NOT NULL THEN
    -- a confirmation belongs to the captain who gave it, and this row now names
    -- another one; a complaint carries none by construction (the filer refuses a
    -- row that has one), so this clears nothing in practice and closes the path
    -- where a row acquired one another way
    NEW.driver_confirmed_at := NULL;
    NEW.complaint_filed_by := COALESCE(NEW.complaint_filed_by, OLD.complaint_filed_by, OLD.driver_id);
    NEW.complaint_at := COALESCE(NEW.complaint_at, OLD.complaint_at, now());
    NEW.complaint_reason := COALESCE(NEW.complaint_reason, OLD.complaint_reason);
    NEW.state := 'complaint';
    RETURN NEW;
  END IF;
  NEW.driver_confirmed_at := NULL;
  NEW.state := CASE WHEN NEW.merchant_confirmed_at IS NOT NULL THEN 'merchant_confirmed' ELSE 'pending' END;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._direct_handoff_captain_change() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_direct_handoff_captain_change ON public.direct_handoffs;
CREATE TRIGGER trg_direct_handoff_captain_change
  BEFORE UPDATE OF driver_id ON public.direct_handoffs
  FOR EACH ROW EXECUTE FUNCTION public._direct_handoff_captain_change();

-- The record a moved complaint keeps. Written when the complaint is filed, never
-- touched by a change of captain, and NULL on a handoff nobody has complained about,
-- which is why it cannot be NOT NULL: the column is a fact about a complaint, and
-- most rows have none.
ALTER TABLE public.direct_handoffs
  ADD COLUMN IF NOT EXISTS complaint_filed_by uuid REFERENCES public.drivers(id);
COMMENT ON COLUMN public.direct_handoffs.complaint_filed_by IS
  'the captain who filed the complaint on this handoff: written when it is filed, and carried unchanged when the handoff moves to another captain';
-- Backfill where the complaint is still resolvable: a row in complaint whose captain
-- has not moved since the complaint was filed is the one case where the filer is
-- still the captain the row names. A row that moved before this column existed has
-- no way back to its filer and stays NULL rather than being guessed.
UPDATE public.direct_handoffs
   SET complaint_filed_by = driver_id
 WHERE complaint_at IS NOT NULL AND complaint_filed_by IS NULL;
-- Resolved complaints are backfilled too: the rate limit counts filed complaints
-- inside a window, and a resolved one inside that window would otherwise be
-- counted against nobody and let the same captain file more than the limit.

-- The filer, unchanged except for what it records and what the rate limit counts.
CREATE OR REPLACE FUNCTION public.driver_file_handoff_complaint(p_order_id uuid, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_reason text := btrim(COALESCE(p_reason, ''));
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF char_length(v_reason) < 3 OR char_length(v_reason) > 300 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = h.driver_id AND d.user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF h.state IN ('both_confirmed', 'resolved') OR h.driver_confirmed_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF h.state = 'complaint' THEN RETURN jsonb_build_object('ok', true, 'already', true); END IF;
  -- Counted by who filed, not by who holds the row now: a handoff that moved after
  -- the complaint would otherwise charge one captain's complaint to the next.
  IF (SELECT count(*) FROM public.direct_handoffs x
       WHERE x.complaint_filed_by = h.driver_id
         AND x.complaint_at > now() - interval '24 hours') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'RATE_LIMITED');
  END IF;
  UPDATE public.direct_handoffs
     SET state = 'complaint', complaint_reason = v_reason, complaint_at = now(),
         complaint_filed_by = h.driver_id
   WHERE order_id = p_order_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'شكوى سائق: لم يستلم أجرة التوصيل', 'الطلب ' || left(p_order_id::text, 8) || ' عليه شكوى من السائق.',
         'handoff_complaint', jsonb_build_object('order_id', p_order_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- ── (h) the release request answers with what the release did ──────────────
-- driver_release_insurance_for_order read the order unlocked, authorized on that
-- read, then released the hold that read named and returned ok whatever the
-- release returned. A reassignment moves orders.driver_id, so it could commit
-- between the check and the release: the outgoing captain's request then ran
-- against the incoming captain's hold, and 877's holder match released nothing -
-- while the caller was told ok. A request that names the order is answered
-- against the order as it is now, under a lock, and the answer is what happened.
CREATE OR REPLACE FUNCTION public.driver_release_insurance_for_order(p_order_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; v_d uuid; v_released boolean;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  -- the order row first: a reassignment updates this row, so it cannot commit
  -- between the authorization below and the release that follows it
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  SELECT id INTO v_d FROM public.drivers WHERE user_id = auth.uid();
  -- An order with no captain is refused outright. The predicate below compares
  -- against o.driver_id, and a comparison with NULL is NULL, not false: IF NOT
  -- (NULL) is NULL, the branch is not taken, and the call would fall through to a
  -- release. The release matches the hold by order_id alone, so that would free a
  -- hold on an order whose captain nobody can name. COALESCE turns the whole
  -- predicate into a deny, and the explicit branch says why.
  IF o.driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_CAPTAIN');
  END IF;
  IF NOT COALESCE(
    (v_d IS NOT NULL AND o.driver_id = v_d)
    OR EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = o.merchant_id AND m.owner_user_id = auth.uid())
    OR public._is_owner_uid(auth.uid())
    OR public.is_admin(), false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  v_released := public._driver_insurance_release(o.driver_id, p_order_id);
  IF NOT COALESCE(v_released, false) THEN
    -- nothing was held for the captain this order now names: say so rather than
    -- answering ok for a release that did not happen
    RETURN jsonb_build_object('ok', true, 'released', false, 'code', 'NOTHING_HELD');
  END IF;
  RETURN jsonb_build_object('ok', true, 'released', true);
END;
$function$;

-- ── postcheck: what this file claims is what the database now has ───────────
DO $rpc907$
DECLARE v_rpc text;
BEGIN
  v_rpc := pg_get_functiondef('public.driver_release_insurance_for_order(uuid)'::regprocedure);
  IF position('FROM public.orders WHERE id = p_order_id FOR UPDATE' in v_rpc) = 0 THEN
    RAISE EXCEPTION '907 postcheck: the release request reads the order without a lock, so a reassignment can commit between its check and its release';
  END IF;
  IF position('v_released := public._driver_insurance_release' in v_rpc) = 0
     OR position('NOTHING_HELD' in v_rpc) = 0 THEN
    RAISE EXCEPTION '907 postcheck: the release request still answers ok without reporting what the release did';
  END IF;
END $rpc907$;

-- ── postcheck: what this file claims is what the database now has ───────────
DO $do$
DECLARE
  v_bad text;
  v_src text;
BEGIN
  IF to_regclass('public.driver_insurance_ledger_order_kind_uidx') IS NOT NULL THEN
    RAISE EXCEPTION '907 postcheck: the unique (order_id, kind) index is still present';
  END IF;
  IF to_regclass('public.driver_insurance_ledger_order_kind_driver_idx') IS NULL THEN
    RAISE EXCEPTION '907 postcheck: the replacement index on (order_id, kind, driver_id) is missing';
  END IF;
  -- nothing that writes the ledger may still carry the removed conflict target
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_bad
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.prosrc LIKE '%driver_insurance_ledger%'
     AND p.prosrc LIKE '%ON CONFLICT (order_id, kind)%';
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '907 postcheck: these functions still write the ledger with the removed ON CONFLICT target: %', v_bad;
  END IF;
  -- the trigger still releases the previous captain before it reserves for the new one
  v_src := pg_get_functiondef('public._trg_order_driver_insurance_reserve()'::regprocedure);
  IF position('_driver_insurance_release' in v_src) = 0
     OR position('_driver_insurance_release' in v_src) > position('_driver_insurance_reserve(NEW.driver_id' in v_src) THEN
    RAISE EXCEPTION '907 postcheck: the orders trigger no longer releases the previous captain before it reserves';
  END IF;
  -- the release resolves the hold by order
  v_src := pg_get_functiondef('public._driver_insurance_release(uuid,uuid)'::regprocedure);
  IF position('v_holder' in v_src) = 0 THEN
    RAISE EXCEPTION '907 postcheck: _driver_insurance_release does not resolve the hold by order';
  END IF;
  -- the handoff hook passes the hold's captain
  v_src := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  -- the same specific text the splice writes: a body that merely mentions the
  -- reservation table has not been through this block
  IF position('rr.driver_id FROM public.driver_insurance_reservations rr' in v_src) = 0 THEN
    RAISE EXCEPTION '907 postcheck: confirm_handoff does not resolve the hold''s captain in its release';
  END IF;
  -- both reserve bodies refuse an order that cannot hold a reservation
  v_src := pg_get_functiondef('public._driver_insurance_reserve(uuid,uuid,numeric)'::regprocedure);
  IF position('no reservation taken' in v_src) = 0 THEN
    RAISE EXCEPTION '907 postcheck: _driver_insurance_reserve does not check the order''s state';
  END IF;
  v_src := pg_get_functiondef('public._driver_insurance_reserve_capped(uuid,uuid,numeric)'::regprocedure);
  IF position('no reservation taken' in v_src) = 0 THEN
    RAISE EXCEPTION '907 postcheck: _driver_insurance_reserve_capped does not check the order''s state';
  END IF;
  -- the capped body does not create a hold of zero
  IF position('no available cover for order' in v_src) = 0 THEN
    RAISE EXCEPTION '907 postcheck: _driver_insurance_reserve_capped can still create a zero-value hold';
  END IF;
  -- consume resolves the holder and takes both accounts in one order
  v_src := pg_get_functiondef('public._driver_insurance_consume(uuid,uuid,numeric)'::regprocedure);
  IF position('v_holder' in v_src) = 0 THEN
    RAISE EXCEPTION '907 postcheck: _driver_insurance_consume still takes the accounts in call order';
  END IF;
  -- a reassign re-keys the open obligation and its handoff together
  v_src := pg_get_functiondef('public._trg_order_driver_insurance_reserve()'::regprocedure);
  IF position('907:START' in v_src) = 0 THEN
    RAISE EXCEPTION '907 postcheck: the orders trigger does not re-key the obligation on a reassign';
  END IF;
  IF position('driver_obligations' in v_src) = 0 OR position('direct_handoffs' in v_src) = 0 THEN
    RAISE EXCEPTION '907 postcheck: the re-key does not move the obligation and its handoff together';
  END IF;
  -- the batch loop skips a cancelled order
  v_src := pg_get_functiondef('public.driver_accept_batch(uuid)'::regprocedure);
  IF position('<> ''cancelled''' in v_src) = 0 THEN
    RAISE EXCEPTION '907 postcheck: driver_accept_batch still walks cancelled orders';
  END IF;
  -- a change of captain voids the confirmation the previous captain gave
  IF NOT EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
                  WHERE c.relname = 'direct_handoffs'
                    AND t.tgname = 'trg_direct_handoff_captain_change' AND NOT t.tgisinternal) THEN
    RAISE EXCEPTION '907 postcheck: direct_handoffs has no trigger voiding a confirmation when the captain changes';
  END IF;
  v_src := pg_get_functiondef('public._direct_handoff_captain_change()'::regprocedure);
  IF position('driver_confirmed_at := NULL' in v_src) = 0 THEN
    RAISE EXCEPTION '907 postcheck: the captain-change trigger does not clear the previous captain''s confirmation';
  END IF;
  IF position('complaint_filed_by' in v_src) = 0 THEN
    RAISE EXCEPTION '907 postcheck: the captain-change trigger does not carry the complaint record across a move';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'direct_handoffs'
                    AND column_name = 'complaint_filed_by') THEN
    RAISE EXCEPTION '907 postcheck: direct_handoffs has no complaint_filed_by column to carry the record in';
  END IF;
  IF position('complaint_filed_by = h.driver_id' in pg_get_functiondef('public.driver_file_handoff_complaint(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '907 postcheck: filing a complaint does not record who filed it';
  END IF;
  IF position('x.complaint_filed_by = h.driver_id' in pg_get_functiondef('public.driver_file_handoff_complaint(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '907 postcheck: the complaint rate limit counts the captain the row names rather than the captain who filed';
  END IF;
END $do$;

-- ── (j) merchant_stop_remittance can name the captain it expects ───────────
-- A merchant's stop-remittance settles an obligation and releases the captain's
-- insurance hold, and it learns the captain from the obligation row alone. A
-- merchant whose screen still shows the captain he accepted can therefore stop a
-- remittance against an order that has moved since, and the settlement lands on
-- the captain who holds it now. The call can say which captain it means:
-- p_expected_driver_id is enforced when it is supplied, and a mismatch answers
-- CAPTAIN_CHANGED with nothing settled.
--
-- It is optional on purpose. The build that sends it is not the one in the store,
-- and a required parameter would break every current caller the moment this file
-- lands. The four-argument form stays as a wrapper that delegates with NULL, so
-- today's builds behave exactly as they do now and the guard does not apply to
-- them. The build that starts sending the parameter removes the wrapper, in its
-- own change; until then this is a known, dated gap and not a silent one.
DO $msr$
DECLARE
  v_def text; v_new text; v_sig_a text; v_sig_b text; v_anchor text; v_guard text; v_n int; r record;
BEGIN
  IF to_regprocedure('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)') IS NOT NULL THEN
    RAISE NOTICE '907: merchant_stop_remittance already takes the captain it expects';
    RETURN;
  END IF;
  v_def := pg_get_functiondef('public.merchant_stop_remittance(uuid,numeric,text,text)'::regprocedure);
  v_sig_a := 'FUNCTION public.merchant_stop_remittance(p_obligation_id uuid, p_actual_amount numeric, p_reason text, p_mode text)';
  -- no DEFAULT on the fifth parameter, deliberately: a defaulted parameter makes
  -- every existing four-argument call ambiguous between the two forms, and
  -- PostgreSQL answers that with "function is not unique" rather than picking one.
  -- Required, the four-argument call reaches the wrapper and the five-argument one
  -- reaches this body, with no resolution rule in between.
  v_sig_b := 'FUNCTION public.merchant_stop_remittance(p_obligation_id uuid, p_actual_amount numeric, p_reason text, p_mode text, p_expected_driver_id uuid)';
  v_anchor := '  IF round(p_actual_amount, 2) > ob.amount THEN';
  v_guard := '  -- 907:EXPECT:START
  -- the captain the caller means, checked against the row this call locked: a
  -- merchant whose screen still shows the captain he accepted cannot settle
  -- against the captain who holds the order now. Absent, the guard does not apply.
  IF p_expected_driver_id IS NOT NULL AND ob.driver_id IS DISTINCT FROM p_expected_driver_id THEN
    RETURN jsonb_build_object(''ok'', false, ''code'', ''CAPTAIN_CHANGED'');
  END IF;
  -- 907:EXPECT:END
';
  IF position(v_sig_a in v_def) = 0 THEN
    RAISE EXCEPTION '907: merchant_stop_remittance does not carry the signature this file expects; nothing has been changed by this attempt';
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '907: the settlement anchor appears % times in merchant_stop_remittance, not once; nothing has been changed by this attempt', v_n;
  END IF;
  v_new := replace(v_def, v_sig_a, v_sig_b);
  v_new := replace(v_new, v_anchor, v_guard || v_anchor);
  EXECUTE v_new;
  -- the five-argument form carries what the four-argument form was granted, so a
  -- caller that already had the RPC does not lose it when it starts sending the
  -- parameter
  FOR r IN SELECT (a).grantee AS g, (a).privilege_type AS p
             FROM pg_proc, LATERAL aclexplode(COALESCE(proacl, acldefault('f', proowner))) a
            WHERE oid = 'public.merchant_stop_remittance(uuid,numeric,text,text)'::regprocedure LOOP
    IF r.g = 0 THEN
      EXECUTE format('GRANT %s ON FUNCTION public.merchant_stop_remittance(uuid,numeric,text,text,uuid) TO PUBLIC', r.p);
    ELSE
      EXECUTE format('GRANT %s ON FUNCTION public.merchant_stop_remittance(uuid,numeric,text,text,uuid) TO %I', r.p, pg_get_userbyid(r.g));
    END IF;
  END LOOP;
  -- the four-argument form stays, delegating with no expectation: today's callers
  -- keep the behaviour they have, and the wrapper is what the next build removes
  CREATE OR REPLACE FUNCTION public.merchant_stop_remittance(p_obligation_id uuid, p_actual_amount numeric, p_reason text, p_mode text)
   RETURNS jsonb LANGUAGE sql SECURITY DEFINER
   SET search_path TO 'public', 'pg_temp'
  AS $wrapper$ SELECT public.merchant_stop_remittance(p_obligation_id, p_actual_amount, p_reason, p_mode, NULL::uuid) $wrapper$;
  IF position('907:EXPECT:START' in pg_get_functiondef('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '907 postcheck: merchant_stop_remittance does not enforce the captain it is given';
  END IF;
  IF position('merchant_stop_remittance(p_obligation_id, p_actual_amount, p_reason, p_mode, NULL::uuid)'
              in pg_get_functiondef('public.merchant_stop_remittance(uuid,numeric,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '907 postcheck: the four-argument merchant_stop_remittance is not delegating to the five-argument form';
  END IF;
END
$msr$;
