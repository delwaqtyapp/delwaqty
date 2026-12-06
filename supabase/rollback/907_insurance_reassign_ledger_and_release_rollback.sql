-- Rollback of 907: restore the ledger's unique (order_id, kind) index and the
-- four bodies that wrote it with an ON CONFLICT target, and put back the
-- handoff hook's release argument.
--
-- Read this before running it. Rolling 907 back re-opens the reassign leak: a
-- release that names the captain from the handoff row finds nothing after a
-- reassign, returns false, and leaves the current captain's cover held for
-- ever. It also re-opens the journal's omission, because the unique
-- (order_id, kind) index makes a second reserve event for the same order
-- unrepresentable. So this file refuses rather than restoring a shape the data
-- has outgrown: if a reassign has since written a second reserve row for one
-- order, the unique index cannot be rebuilt, and the guard below says so and
-- names the orders instead of failing on a bare unique violation.
--
-- Index first, bodies second: the unique index is rebuilt before the bodies that
-- name it are restored, so an interruption can never leave a writer that needs
-- the conflict target without the index behind it. That order only holds inside
-- one transaction, so this file MUST be run as a single transaction:
--
--     psql --single-transaction -f 907_insurance_reassign_ledger_and_release_rollback.sql
--
-- Run statement by statement, the index commits before the bodies are restored,
-- and a repeat reserve event written in that window meets the legacy uniqueness
-- rule with no conflict handler: the insurance operation behind it aborts. The
-- file cannot wrap itself - the rollback convention here forbids BEGIN/COMMIT in
-- the file - so the harness and every caller pass --single-transaction.
--
-- Postcheck at the end asserts the pre-907 shape is back: the unique index
-- exists, the plain one does not, the four bodies carry the ON CONFLICT target
-- again, the two guards 907 added to them are gone, driver_file_handoff_complaint
-- is 533's body again, and direct_handoffs.complaint_filed_by is gone. That
-- column is the one piece of 907 this file discards rather than reverses: it
-- records who filed each complaint and 533's body cannot rebuild it, so the drop
-- refuses while any row still carries a filer instead of deleting that record on
-- its own. See the guard at the handoff block.
-- ── also first: refuse while 908's consume body is installed ───────────────
-- 908 ships after this migration and re-emits _driver_insurance_consume so that
-- a guarantee payout charges the captain holding the cover. Restoring the 749
-- body below would silently revert that, so this file refuses and names 908.
DO $do$
BEGIN
  -- The marker is 908's behaviour, not its variable name: 908 charges the captain
  -- whose cover is held, so its ledger insert names v_holder. 907 resolves the
  -- hold as well - to take both accounts in one order - and still charges the
  -- captain it was called with (its insert names p_driver), so a variable name
  -- would have this file refuse on its own migration.
  IF position('v_holder, ''guarantee_payout''' in pg_get_functiondef('public._driver_insurance_consume(uuid,uuid,numeric)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '907 rollback refused: 908 has re-emitted _driver_insurance_consume (it charges the hold''s captain, which is 908''s fix). Roll 908 back first, then run this file. Nothing was changed.';
  END IF;
END $do$;

-- ── first: refuse if the data has outgrown the index this file restores ────
-- This runs before anything is restored, so a refusal leaves the database
-- exactly as it was: the bodies are not half-rolled-back and the index is
-- untouched. A file that cannot be made safe refuses, and this is what it
-- refuses on.
DO $do$
DECLARE
  v_rows text;
  v_n int;
BEGIN
  SELECT count(*), string_agg(order_id::text, ', ' ORDER BY order_id) INTO v_n, v_rows
    FROM (SELECT order_id FROM public.driver_insurance_ledger
           WHERE order_id IS NOT NULL
           GROUP BY order_id, kind HAVING count(*) > 1) d;
  IF v_n > 0 THEN
    RAISE EXCEPTION '907 rollback refused: % order(s) carry more than one ledger event of the same kind (%), which the unique (order_id, kind) index cannot represent. This is what 907 exists to record - a hold taken, released and taken again - so rolling it back would have to discard ledger rows. Nothing was changed.', v_n, v_rows;
  END IF;
END $do$;

-- ── then: rebuild the unique index, before the bodies that name it ─────────
-- Belt and braces, and the order is the point. The four bodies restored below
-- write the ledger with ON CONFLICT (order_id, kind), and Postgres infers that
-- conflict target from the unique index: if they are installed while the index
-- is missing, every reserve, release and consume call fails until the index
-- arrives. Doing the index first means the only window an interruption can
-- leave is one where the old bodies (which name no conflict target) run beside
-- an index nothing uses yet - harmless, and undone by re-running this file. The
-- reverse window is a money path that 500s.
DROP INDEX IF EXISTS public.driver_insurance_ledger_order_kind_driver_idx;
CREATE UNIQUE INDEX IF NOT EXISTS driver_insurance_ledger_order_kind_uidx
  ON public.driver_insurance_ledger (order_id, kind) WHERE order_id IS NOT NULL;

CREATE OR REPLACE FUNCTION public._driver_insurance_reserve(p_driver uuid, p_order uuid, p_amount numeric)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE a public.driver_insurance_accounts%ROWTYPE; v_id uuid; r public.driver_insurance_reservations%ROWTYPE;
BEGIN
  IF p_amount IS NULL OR p_amount < 0 THEN RETURN false; END IF;
  IF p_amount = 0 THEN RETURN true; END IF;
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
  VALUES (p_driver, 'reserve', p_order, round(p_amount, 2), a.balance, a.reserved + round(p_amount, 2), 'order acceptance')
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING;
  RETURN true;
END;
$function$;

REVOKE ALL ON FUNCTION public._driver_insurance_reserve(uuid, uuid, numeric) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._driver_insurance_reserve_capped(p_driver uuid, p_order uuid, p_amount numeric)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE a public.driver_insurance_accounts%ROWTYPE; v_cap numeric; v_id uuid;
BEGIN
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN 0; END IF;
  INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (p_driver) ON CONFLICT (driver_id) DO NOTHING;
  SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
  v_cap := LEAST(round(p_amount, 2), GREATEST(a.balance - a.reserved, 0));
  INSERT INTO public.driver_insurance_reservations (driver_id, order_id, amount, status)
  VALUES (p_driver, p_order, v_cap, 'held')
  ON CONFLICT (order_id) DO NOTHING RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    SELECT amount INTO v_cap FROM public.driver_insurance_reservations
     WHERE order_id = p_order AND driver_id = p_driver AND status = 'held';
    RETURN COALESCE(v_cap, 0);
  END IF;
  IF v_cap > 0 THEN
    UPDATE public.driver_insurance_accounts SET reserved = reserved + v_cap, updated_at = now()
     WHERE driver_id = p_driver;
    INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
    VALUES (p_driver, 'reserve', p_order, v_cap, a.balance, a.reserved + v_cap, 'order acceptance (capped at available insurance)')
    ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING;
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
BEGIN
  -- Lock order (877): the account first, then the reservation. FOUND below
  -- still refers to the reservation lookup, which is the one that decides.
  SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
  SELECT * INTO r FROM public.driver_insurance_reservations WHERE order_id = p_order AND driver_id = p_driver FOR UPDATE;
  IF NOT FOUND OR r.status <> 'held' THEN RETURN false; END IF;
  UPDATE public.driver_insurance_reservations SET status = 'released', released_at = now()
   WHERE order_id = p_order;
  UPDATE public.driver_insurance_accounts SET reserved = GREATEST(reserved - r.amount, 0), updated_at = now()
   WHERE driver_id = p_driver;
  INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
  VALUES (p_driver, 'release', p_order, -r.amount, a.balance, GREATEST(a.reserved - r.amount, 0), 'remittance QR scan / cancellation / return')
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING;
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
BEGIN
  -- 749 (round 26, LESSON-040): the insurance toggle is a kill-switch —
  -- when OFF, no guarantee payout may move frozen insurance money. Guard
  -- here (defense in depth) covers every consume call site, present and
  -- future; the entry RPCs reject explicitly as well (§4v).
  IF NOT public._insurance_enabled() THEN RETURN 0; END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN 0; END IF;
  INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (p_driver) ON CONFLICT (driver_id) DO NOTHING;
  SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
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
          'guarantee payout to merchant')
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING;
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

-- ── (c) put the handoff hook's release argument back ───────────────────────
DO $handoff907$
DECLARE
  v_def text;
  v_new constant text := $q$        PERFORM public._driver_insurance_release(
          COALESCE((SELECT rr.driver_id FROM public.driver_insurance_reservations rr
                     WHERE rr.order_id = p_order_id), v_drv), p_order_id);$q$;
  v_old constant text := $q$        PERFORM public._driver_insurance_release(v_drv, p_order_id);$q$;
  v_n int;
BEGIN
  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  IF position('driver_insurance_reservations' in v_def) = 0 THEN
    RAISE NOTICE '907 rollback: confirm_handoff already passes the handoff captain';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_new, ''))) / length(v_new);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '907 rollback: the holder lookup in confirm_handoff was found % times, expected exactly once', v_n;
  END IF;
  EXECUTE replace(v_def, v_new, v_old);
END $handoff907$;

-- ── (d) put the batch accept loop back ─────────────────────────────────────
-- 907 taught driver_accept_batch to skip a cancelled order, because the reserve
-- bodies now refuse one and a re-accepted batch that still holds a cancelled
-- order would come back as INSURANCE_INSUFFICIENT. Restoring the refusing bodies
-- makes the filter unnecessary, so it goes with them: leave it in place and the
-- rollback would silently change which orders a batch re-accept pays cover for.
DO $batch907$
DECLARE
  v_def text;
  v_new constant text := $q$  FOR o IN SELECT id FROM public.orders WHERE batch_id = p_batch_id
            AND lower(COALESCE(payment_method, '')) = 'cash'
            AND COALESCE(status, '') <> 'cancelled' ORDER BY created_at LOOP$q$;
  v_old constant text := $q$  FOR o IN SELECT id FROM public.orders WHERE batch_id = p_batch_id
            AND lower(COALESCE(payment_method, '')) = 'cash' ORDER BY created_at LOOP$q$;
  v_n int;
BEGIN
  v_def := pg_get_functiondef('public.driver_accept_batch(uuid)'::regprocedure);
  IF position('<> ''cancelled''' in v_def) = 0 THEN
    RAISE NOTICE '907 rollback: driver_accept_batch does not skip cancelled orders';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_new, ''))) / length(v_new);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '907 rollback: the filtered batch loop in driver_accept_batch was found % times, expected exactly once', v_n;
  END IF;
  EXECUTE replace(v_def, v_new, v_old);
END $batch907$;

-- ── (f) the obligation stops following the order ───────────────────────────
-- The span is marked in the body, so this file cuts it rather than carrying a
-- copy that drifts the moment the migration changes.
DO $rekey907$
DECLARE
  v_def text;
  v_from int;
  v_to int;
BEGIN
  v_def := pg_get_functiondef('public._trg_order_driver_insurance_reserve()'::regprocedure);
  IF position('907:START' in v_def) = 0 THEN
    RAISE NOTICE '907 rollback: the orders trigger does not re-key the obligation';
    RETURN;
  END IF;
  v_from := position(E'\n  -- 907:START' in v_def);
  v_to   := position('  -- 907:END' in v_def);
  IF v_from = 0 OR v_to = 0 OR v_to < v_from THEN
    RAISE EXCEPTION '907 rollback: the marked span is not in the orders trigger (start=%, end=%); nothing has been changed by this attempt', v_from, v_to;
  END IF;
  v_def := substr(v_def, 1, v_from - 1) || substr(v_def, v_to + length('  -- 907:END'));
  EXECUTE v_def;
END $rekey907$;

-- ── (g) a change of captain no longer voids the confirmation ──────────────
DROP TRIGGER IF EXISTS trg_direct_handoff_captain_change ON public.direct_handoffs;
DROP FUNCTION IF EXISTS public._direct_handoff_captain_change();

-- ── (h) the release request goes back to reading the order unlocked ────────
-- 749's body, as it was: it authorizes on an unlocked read and answers ok without
-- looking at what the release returned.
CREATE OR REPLACE FUNCTION public.driver_release_insurance_for_order(p_order_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; v_d uuid;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  SELECT id INTO v_d FROM public.drivers WHERE user_id = auth.uid();
  -- F1 FIX (trio security review, #611): the old check skipped entirely
  -- when the caller was not a driver (v_d IS NULL), so ANY authenticated
  -- user could release any order's insurance reservation (defeating the
  -- §4m capacity control). Allowed callers are ONLY: the assigned driver,
  -- the order's merchant owner, or owner/admin.
  IF NOT (
    (v_d IS NOT NULL AND o.driver_id = v_d)
    OR EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = o.merchant_id AND m.owner_user_id = auth.uid())
    OR public._is_owner_uid(auth.uid())
    OR public.is_admin()
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  PERFORM public._driver_insurance_release(o.driver_id, p_order_id);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- ── the handoff complaint: 533's filer back, and 907's column gone ────────
-- 907 re-emitted driver_file_handoff_complaint to record who filed a complaint
-- (direct_handoffs.complaint_filed_by) and to rate-limit by the filer instead of
-- by the captain holding the row now. Nothing else in the tree writes that
-- column. Undone nowhere else, rolling 907 back would leave a body reading a
-- column nothing maintains, and a column nothing owns.
--
-- The data first, then the body. Dropping the column deletes who filed each
-- complaint and nothing can rebuild it, so the drop is refused while any row
-- still carries a filer - a rollback should not quietly erase the record of who
-- complained. This guard runs before anything in this block writes, so a refusal
-- here leaves the database exactly as it was.
DO $hfcdrop$
DECLARE
  v_rows bigint;
  v_oldest timestamptz;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'direct_handoffs'
       AND column_name = 'complaint_filed_by'
  ) THEN
    RETURN;  -- 907 was never applied here, or this file already ran
  END IF;
  EXECUTE 'SELECT count(*), min(complaint_at) FROM public.direct_handoffs WHERE complaint_filed_by IS NOT NULL'
     INTO v_rows, v_oldest;
  IF v_rows > 0 THEN
    RAISE EXCEPTION
      '907 rollback refused: % direct_handoffs row(s), the oldest from %, record who filed the complaint in complaint_filed_by, and this rollback drops that column. 533''s body cannot rebuild the filer, so the loss would be permanent. Nothing has been changed by this attempt. Save the history first, then run this file again: SELECT order_id, complaint_filed_by, complaint_at FROM public.direct_handoffs WHERE complaint_filed_by IS NOT NULL ORDER BY complaint_at;  If the filer history is being abandoned deliberately, say so by clearing it - UPDATE public.direct_handoffs SET complaint_filed_by = NULL WHERE complaint_filed_by IS NOT NULL; - and run this file again.',
      v_rows, COALESCE(v_oldest::text, 'a time not recorded');
  END IF;
END
$hfcdrop$;

-- Then the body. This file restores 533's body, so it refuses unless the body
-- installed now is 907's: applied where 907 was never applied, or after somebody
-- changed the body, it says so instead of overwriting their change.
DO $hfc907rb$
DECLARE
  v_def text;
  v_need text[] := ARRAY[
    'complaint_filed_by = h.driver_id',
    'WHERE x.complaint_filed_by = h.driver_id'
  ];
  f text;
BEGIN
  IF to_regprocedure('public.driver_file_handoff_complaint(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '907 rollback: driver_file_handoff_complaint is missing. 533 shipped it and 907 only replaced it; this file will not create a body 907 may never have installed.';
  END IF;
  v_def := pg_get_functiondef('public.driver_file_handoff_complaint(uuid,text)'::regprocedure);
  FOREACH f IN ARRAY v_need LOOP
    IF position(f IN v_def) = 0 THEN
      RAISE EXCEPTION '907 rollback: the installed driver_file_handoff_complaint is not 907''s (no [%]). Either 907 was never applied or somebody changed the body since; nothing has been changed by this attempt.', f;
    END IF;
  END LOOP;
END
$hfc907rb$;

-- 533's body, byte for byte: the rate limit counts by the captain holding the
-- row again, and nothing writes complaint_filed_by.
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
  IF (SELECT count(*) FROM public.direct_handoffs x JOIN public.drivers d ON d.id = x.driver_id
       WHERE d.user_id = v_uid AND x.complaint_at > now() - interval '24 hours') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'RATE_LIMITED');
  END IF;
  UPDATE public.direct_handoffs SET state = 'complaint', complaint_reason = v_reason, complaint_at = now() WHERE order_id = p_order_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'شكوى سائق: لم يستلم أجرة التوصيل', 'الطلب ' || left(p_order_id::text, 8) || ' عليه شكوى من السائق.',
         'handoff_complaint', jsonb_build_object('order_id', p_order_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- The column goes with the body that read it, and only once it is empty - the
-- guard above has already refused if it is not. Keeping it would leave a field
-- nothing writes and nothing reads; dropping it with rows in it would delete the
-- record of who complained. Neither happens silently.
ALTER TABLE public.direct_handoffs DROP COLUMN IF EXISTS complaint_filed_by;

-- ── postcheck: the pre-907 shape is back ──────────────────────────────────
DO $rpc907rb$
DECLARE v_rpc text;
BEGIN
  v_rpc := pg_get_functiondef('public.driver_release_insurance_for_order(uuid)'::regprocedure);
  IF position('FROM public.orders WHERE id = p_order_id FOR UPDATE' in v_rpc) > 0 THEN
    RAISE EXCEPTION '907 rollback postcheck: the release request still locks the order';
  END IF;
END $rpc907rb$;

-- ── postcheck: the pre-907 shape is back ──────────────────────────────────
DO $do$
DECLARE
  v_bad text;
BEGIN
  IF to_regclass('public.driver_insurance_ledger_order_kind_uidx') IS NULL THEN
    RAISE EXCEPTION '907 rollback postcheck: the unique (order_id, kind) index was not restored';
  END IF;
  IF to_regclass('public.driver_insurance_ledger_order_kind_driver_idx') IS NOT NULL THEN
    RAISE EXCEPTION '907 rollback postcheck: the replacement index is still present';
  END IF;
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_bad
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.prosrc LIKE '%driver_insurance_ledger%'
     AND p.prosrc NOT LIKE '%ON CONFLICT (order_id, kind)%'
     AND p.prosrc LIKE '%INSERT INTO public.driver_insurance_ledger%'
     AND p.oid::regprocedure::text IN (
       'public._driver_insurance_reserve(uuid,uuid,numeric)',
       'public._driver_insurance_reserve_capped(uuid,uuid,numeric)',
       'public._driver_insurance_release(uuid,uuid)',
       'public._driver_insurance_consume(uuid,uuid,numeric)');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '907 rollback postcheck: these restored bodies still write the ledger without the ON CONFLICT target: %', v_bad;
  END IF;
  -- and the guards 907 added left with the bodies that carried them
  IF position('no reservation taken' in pg_get_functiondef('public._driver_insurance_reserve(uuid,uuid,numeric)'::regprocedure)) > 0
     OR position('no available cover for order' in pg_get_functiondef('public._driver_insurance_reserve_capped(uuid,uuid,numeric)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '907 rollback postcheck: a reserve body still carries 907''s eligibility guard';
  END IF;
  IF position('<> ''cancelled''' in pg_get_functiondef('public.driver_accept_batch(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '907 rollback postcheck: driver_accept_batch still skips cancelled orders';
  END IF;
  IF position('907:START' in pg_get_functiondef('public._trg_order_driver_insurance_reserve()'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '907 rollback postcheck: the orders trigger still re-keys the obligation';
  END IF;
  -- and the captain-change trigger left with part (g)
  IF EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
              WHERE c.relname = 'direct_handoffs' AND t.tgname = 'trg_direct_handoff_captain_change') THEN
    RAISE EXCEPTION '907 rollback postcheck: the captain-change trigger is still on direct_handoffs';
  END IF;
  IF to_regprocedure('public._direct_handoff_captain_change()') IS NOT NULL THEN
    RAISE EXCEPTION '907 rollback postcheck: the captain-change function is still present';
  END IF;
  -- and the complaint filer is back to 533's, with 907's column gone
  IF position('complaint_filed_by' in pg_get_functiondef('public.driver_file_handoff_complaint(uuid,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '907 rollback postcheck: driver_file_handoff_complaint still reads complaint_filed_by';
  END IF;
  IF position('JOIN public.drivers d ON d.id = x.driver_id' in pg_get_functiondef('public.driver_file_handoff_complaint(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '907 rollback postcheck: the rate limit does not count by the captain holding the row again';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'direct_handoffs'
                AND column_name = 'complaint_filed_by') THEN
    RAISE EXCEPTION '907 rollback postcheck: direct_handoffs still has complaint_filed_by';
  END IF;

END $do$;

-- ── merchant_stop_remittance back to the four-argument body 749 shipped ───
-- Written out, not patched in place. The block this replaces read the live
-- five-argument body, cut the guard out of its text and EXECUTEd the result: a
-- reader could not see what the restored function was, and the rollback-coverage
-- checker could not tell whether this file restored the name at all, so it
-- reported a gap on this migration. The body below is 749:2242 verbatim.
--
-- 907 made the real function take five arguments and left the four-argument name
-- as a delegate to it. Replacing that delegate with 749's body and then dropping
-- the five-argument form puts the shipped function back and leaves nothing
-- delegating, with no text surgery on a live definition.
CREATE OR REPLACE FUNCTION public.merchant_stop_remittance(p_obligation_id uuid, p_actual_amount numeric, p_reason text, p_mode text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  ob public.driver_obligations%ROWTYPE; v_m uuid; v_short numeric;
  v_consumed numeric; v_excess numeric; v_d_user uuid; v_m_user uuid;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid();
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  IF p_mode NOT IN ('insurance', 'cash') THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_MODE'); END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  IF p_actual_amount IS NULL OR p_actual_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND OR ob.merchant_id <> v_m THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF ob.status <> 'open' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF ob.kind <> 'goods' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_KIND'); END IF;
  IF round(p_actual_amount, 2) > ob.amount THEN RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_TOO_HIGH'); END IF;
  IF round(p_actual_amount, 2) = ob.amount THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'code', 'NO_SHORTFALL');
  END IF;
  v_short := ob.amount - round(p_actual_amount, 2);

  IF p_mode = 'insurance' THEN
    -- 749 (round 26, LESSON-040): the toggle is a kill-switch — the
    -- insurance path is a guarantee payout (§4v), unavailable while OFF.
    -- The merchant picks 'cash' instead. Cash mode is NEVER blocked.
    IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
    v_consumed := public._driver_insurance_consume(ob.driver_id, ob.order_id, v_short);
    v_excess := v_short - v_consumed;
    PERFORM public._merchant_cash_credit(v_m, v_consumed, ob.order_id, 'stop_remittance_shortfall',
      'stop remittance — ' || public._749_clean_text(p_reason), auth.uid());
    IF v_excess > 0 THEN
      -- RESOLVED 01:21 EET: the merchant's credit is CAPPED at the captain's
      -- available insurance; the excess is the MERCHANT's loss (he accepted
      -- the under-insured captain after BOTH notifications — warning +
      -- floating, §4q). The platform bears NOTHING. The excess is recorded
      -- as an informational ledger row (balance unchanged) + admin notified.
      INSERT INTO public.merchant_cash_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
      SELECT v_m, 'merchant_borne_excess', ob.order_id, v_excess,
             COALESCE((SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = v_m), 0),
             'merchant bore the excess: accepted the under-insured captain for this batch', auth.uid()
       WHERE NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
                          WHERE order_id = ob.order_id AND kind = 'merchant_borne_excess');
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
      SELECT u.id, 'نقص تأمين — حالة نزاع', 'وقف توريد: التأمين مش مغطي النقص (' || v_excess::text || ' جنيه). النقص ده على التاجر — هو وافق على الكابتن بعد التنبيهين.',
             'insurance_shortfall_dispute', jsonb_build_object('driver_id', ob.driver_id, 'merchant_id', v_m, 'order_id', ob.order_id, 'excess', v_excess), 'high', true
        FROM public.users u WHERE u.role = 'owner';
    END IF;
    PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', round(p_actual_amount, 2), round(p_actual_amount, 2), v_short, 0);
  ELSE
    -- Path (b): settled in full in cash — no insurance deduction, no credit.
    PERFORM public._749_settle_obligation(ob.id, 'stop_remittance_cash', round(p_actual_amount, 2), ob.amount, v_short, v_short);
  END IF;

  IF ob.order_id IS NOT NULL THEN
    PERFORM public._driver_insurance_release(ob.driver_id, ob.order_id);
    UPDATE public.direct_handoffs SET merchant_confirmed_at = COALESCE(merchant_confirmed_at, now()),
      driver_confirmed_at = COALESCE(driver_confirmed_at, now()), state = 'both_confirmed'
     WHERE order_id = ob.order_id AND state NOT IN ('both_confirmed', 'complaint', 'resolved');
    PERFORM public._749_post_remittance_commissions(ob.driver_id, v_m, ob.order_id, ob.amount);
  END IF;
  SELECT user_id INTO v_d_user FROM public.drivers WHERE id = ob.driver_id;
  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = v_m;
  IF p_mode = 'insurance' THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_m_user, 'تم تسوية النقص', 'تم تسوية النقص — ' || v_consumed::text || ' جنيه اتخصمت من تأمين الكابتن واتضافت لمحفظتك.' ||
            CASE WHEN v_excess > 0 THEN ' النقص اللي فوق تأمين الكابتن (' || v_excess::text || ' جنيه) عليك — انت وافقت على الكابتن بعد التنبيهين.' ELSE '' END,
            'stop_remittance', jsonb_build_object('obligation_id', ob.id, 'shortfall', v_short, 'merchant_borne_excess', v_excess), true);
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_d_user, 'تم خصم من فلوس التأمين', 'تم خصم ' || v_consumed::text || ' جنيه من فلوس التأمين — وردت أقل من المطلوب.',
            'stop_remittance', jsonb_build_object('obligation_id', ob.id, 'shortfall', v_short), true);
  ELSE
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_m_user, 'تم الاستلام كاش بالكامل', 'الكابتن دفع النقص كاش — استلمت فلوسك بالكامل.',
            'stop_remittance_cash', jsonb_build_object('obligation_id', ob.id, 'shortfall', v_short), true);
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_d_user, 'تمت التسوية كاش', 'دفعت النقص كاش للتاجر — مفيش خصم من التأمين.',
            'stop_remittance_cash', jsonb_build_object('obligation_id', ob.id, 'shortfall', v_short), true);
  END IF;
  RETURN jsonb_build_object('ok', true, 'settled_via',
    CASE WHEN p_mode = 'insurance' THEN 'stop_remittance' ELSE 'stop_remittance_cash' END,
    'shortfall', v_short,
    'credited_from_insurance', CASE WHEN p_mode = 'insurance' THEN v_consumed ELSE 0 END,
    'merchant_borne_excess', CASE WHEN p_mode = 'insurance' THEN v_excess ELSE 0 END);
END;
$function$;

DROP FUNCTION IF EXISTS public.merchant_stop_remittance(uuid, numeric, text, text, uuid);

DO $msr907post$
DECLARE
  v_src text;
BEGIN
  IF to_regprocedure('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '907 rollback postcheck: the five-argument merchant_stop_remittance is still there';
  END IF;
  v_src := pg_get_functiondef('public.merchant_stop_remittance(uuid,numeric,text,text)'::regprocedure);
  IF position('p_expected_driver_id' IN v_src) > 0 THEN
    RAISE EXCEPTION '907 rollback postcheck: the restored merchant_stop_remittance still names p_expected_driver_id';
  END IF;
  IF position('907:' IN v_src) > 0 THEN
    RAISE EXCEPTION '907 rollback postcheck: the restored merchant_stop_remittance still carries a 907 marker';
  END IF;
END $msr907post$;
