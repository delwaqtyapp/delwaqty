-- 1388: the carried shortfall and the obligation closure attribution, carried from 1286
-- and 1289. Re-cut of 1345 (PR #1787) on master cd19c6d5.
--
-- WHY A RE-CUT. Production's registry high-water is 1386. 1286 and 1289 are both on
-- master, both numbered below it, and neither has a row there, so the applier will never
-- select them again. The keeper measured the objects and not the filenames:
-- driver_obligations has no carried_at and no shortfall_resolution, so the delivery code
-- can settle a carried shortfall debt, and a row can reach 'settled' with an unexplained
-- difference and nothing records who let it go. 1345 carried the same work above the old
-- line (1290); the line moved to 1386 under it, so this file carries it again. The body
-- below is 1388's, unchanged except for its own number: every pin and anchor in it was
-- re-verified against master cd19c6d5 for this re-cut - the six-argument primitive still
-- hashes to the 749 body (md5(prosrc) 72bad96b07881d37b6d4238972f69f4c, length 726,
-- recomputed from 749's file text), the nine-argument body and the census/backfill bodies
-- are byte-identical to 1289's, and no file after 1328 writes any of the seven functions
-- this file splices (1324 and 1328 call the nine-argument primitive through its defaults
-- and write their own functions; 1380-1387 do not name these objects at all).
--
-- WHAT IS ABSENT ON PRODUCTION: 1286's marker column, its backfill, its two splices and
-- its refusal; 1289's ten columns, four foreign keys, the carry identity index, the census
-- and backfill functions, the three closure constraints, and the nine-argument settlement
-- primitive that replaces the six-argument one.
--
-- ── THE RULE THIS FILE ANSWERS TO, and why it does not install a body to answer it ──
--
--   any migration that reinstalls a function body must carry the comparisons the chain
--   currently holds, and the schema-wide pgTAP test is what catches it when one does not.
--
-- 1286's copy of captain_confirm_delivery_code is the case that rule is about: it is 896's
-- body with a refusal added, and the comparison fix (PR #1785: <> to IS DISTINCT FROM)
-- changes two of its comparisons. That fix is still not on master at cd19c6d5 - 896's
-- bare <> comparisons are the chain's live text (896 lines 80 and 102), and 1386, which
-- re-issued the vacated 1344 number, patches captain_report_customer_refused, not this
-- body. A carrier that installed 1286's body would overwrite the fix whenever it lands and
-- put the bare <> back, and an unassigned order would pass the ownership check again.
-- This file never writes that body, before or after the fix: every change it makes to a
-- function that already exists is a splice into the live definition, found by an anchor
-- that is not one of the comparisons, and the helper below proves after each splice that
-- removing the inserted text from the new body gives the old body back exactly. So the
-- comparisons survive whether the fix ran before this file or never ran at all, and the
-- proof is mechanical rather than a claim in a header. The test asserts the same identity
-- from outside: the delivery-code body with this file's refusal block removed is the body
-- that was there before it ran.
--
-- The one whole body it does install is the nine-argument _749_settle_obligation, and 1289 is the
-- last writer of it in the tree: only 749 and 1289 define it, 749 defines the six-argument form this
-- file drops, and no file after 1289 rewrites it (1320 lists it as family and fixes three other
-- functions). So the body below is the chain's current body, not an older one.
--
-- ── THE TWO MEASURED FACTS, kept as findings and not as clean results ──
--
-- 1286's backfill prints its count rather than assuming it. On production that is the first time
-- this count can be taken at all, because the column it filters on is created by this file; so a
-- zero there says production has never had a carried shortfall row marked, and every carried row it
-- holds looks like one the delivery created. That is the door, stated as a number.
--
-- 1289's closure constraint is added NOT VALID and is only validated when the grandfathered count is
-- zero. On production the census cannot have run before, so this file's census is the first count.
-- If either number comes back non-zero, the NOTICE prints it, the constraint stays unvalidated, and
-- the follow-up is one decision per row by the owner. This file does not make the constraint
-- stricter than 1289 made it, and it does not repair a row whose authority nobody recorded.
--
-- ── WHAT IT DOES NOT DO ──
-- It changes no logic in either file. The splices are 1289's own anchor text, character for
-- character, applied through one helper instead of three DO blocks so that each of the thirteen gets
-- the same three-state rule and the same exactness proof. The helper is a pg_temp function: it dies
-- with the session and there is nothing for the rollback to drop.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint). Rollback:
-- supabase/rollback/1388_carried_shortfall_and_closure_attribution_rollback.sql

SET LOCAL lock_timeout = '10s';

-- ─────────── the one implementation of the three-state splice rule ───────────
-- Already applied (the text this splice inserts is in the body and its anchor is not): skip, and
-- say so. Not applied (the anchor appears exactly once): splice. Anything else: refuse, naming the
-- counts, and change nothing.
--
-- After the splice it reads the definition back and proves three things: what is stored is the text
-- that was executed, the inserted text appears exactly once, and replacing the inserted text with
-- the old text reproduces the old body byte for byte. That last one is the proof that a splice
-- touched nothing else, which is what protects 1344's comparisons in
-- captain_confirm_delivery_code and the later bodies in every other function here.
CREATE OR REPLACE FUNCTION pg_temp._1388_splice(p_sig text, p_old text, p_new text, p_need text,
                                     p_skip text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql AS $splice1388$
DECLARE
  v_def   text;
  v_after text;
  v_now   text;
  v_n     int;
  v_skip  text := COALESCE(p_skip, p_need);
BEGIN
  v_def := pg_get_functiondef(to_regprocedure(p_sig));

  IF position(v_skip in v_def) > 0 THEN
    RAISE NOTICE '1388: % already carries this change (%), so the splice is skipped', p_sig, left(v_skip, 48);
    RETURN;
  END IF;

  v_n := (length(v_def) - length(replace(v_def, p_old, ''))) / length(p_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1388: the anchor for % appears % times in %, not once. Nothing has been changed; read the body before patching it', p_sig, v_n, p_sig;
  END IF;

  v_after := replace(v_def, p_old, p_new);
  EXECUTE v_after;

  v_now := pg_get_functiondef(to_regprocedure(p_sig));
  IF v_now IS DISTINCT FROM v_after THEN
    RAISE EXCEPTION '1388: the body stored for % is not the text this splice executed', p_sig;
  END IF;
  v_n := (length(v_now) - length(replace(v_now, p_new, ''))) / length(p_new);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1388: the inserted text appears % times in % after the splice, not once', v_n, p_sig;
  END IF;
  IF replace(v_now, p_new, p_old) IS DISTINCT FROM v_def THEN
    RAISE EXCEPTION '1388: the splice into % changed more than its anchor. Every other line of that body, including any comparison a later migration fixed, has to come back identical', p_sig;
  END IF;
  RAISE NOTICE '1388: spliced into % and proved the rest of the body is unchanged', p_sig;
END
$splice1388$;

-- ═══════════════════════════ 1286: the carried shortfall ═══════════════════════════

-- ─────────── A0: the shapes this file patches ─────────────────────────────
DO $a0$
BEGIN
  IF to_regprocedure('public.captain_confirm_delivery_code(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1286 A0: captain_confirm_delivery_code(uuid,text) is missing; 896 must land first';
  END IF;
  IF to_regprocedure('public.captain_confirm_remittance_qr(text)') IS NULL THEN
    RAISE EXCEPTION '1286 A0: captain_confirm_remittance_qr(text) is missing; 1256 must land first';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'driver_obligations'
                    AND column_name = 'status') THEN
    RAISE EXCEPTION '1286 A0: public.driver_obligations is not the table this file was written against';
  END IF;
END $a0$;

-- ─────────── the marker ───────────────────────────────────────────────────
-- NULL means "the delivery created this row". A timestamp means "this row was carried
-- after a settlement, and the delivery code did not create it".
ALTER TABLE public.driver_obligations
  ADD COLUMN IF NOT EXISTS carried_at timestamptz;

COMMENT ON COLUMN public.driver_obligations.carried_at IS
  'Set when the row is a shortfall carried after a settlement (1256), not the obligation the delivery created. The delivery code refuses to settle a marked row; a cash route must close it.';

-- ─────────── the rows already in that shape ───────────────────────────────
-- The marker is set where 1256 creates the row from here on, but rows created before
-- this file existed carry no marker, and a door that is only shut for future rows is
-- still a door.
--
-- The predicate is the shape 1256 creates and nothing else: an OPEN goods obligation on
-- an order that already has a non-open goods obligation. No other writer produces that
-- pair - `_record_order_settlement` inserts only when the order has no goods obligation
-- at any status (1256's own guard, added because this index stopped being strict), and
-- none of 1234's refund doors touch driver_obligations.
--
-- It marks; it never moves an amount. `carried_at` changes which door may close the row.
--
-- THE COUNT IS THE FINDING, so it is printed rather than assumed. Zero means no order on
-- this database has ever had a shortfall carried, which says something about 1256's
-- reach rather than that the backfill was unnecessary. Whoever applies this should read
-- that line.
DO $bf$
DECLARE v_n integer; v_marked integer;
BEGIN
  SELECT count(*) INTO v_n
    FROM public.driver_obligations d
   WHERE d.carried_at IS NULL
     AND d.kind = 'goods'
     AND d.status = 'open'
     AND d.ride_id IS NULL
     AND d.order_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.driver_obligations g
                  WHERE g.order_id = d.order_id AND g.kind = 'goods' AND g.status <> 'open');
  RAISE NOTICE '1286 backfill: % open goods obligation(s) already in the carried-shortfall shape', v_n;
  IF v_n = 0 THEN
    RAISE NOTICE '1286 backfill: nothing to mark. That is a finding about 1256''s reach on this database, not a clean result.';
    RETURN;
  END IF;
  UPDATE public.driver_obligations d
     SET carried_at = d.created_at
   WHERE d.carried_at IS NULL
     AND d.kind = 'goods'
     AND d.status = 'open'
     AND d.ride_id IS NULL
     AND d.order_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.driver_obligations g
                  WHERE g.order_id = d.order_id AND g.kind = 'goods' AND g.status <> 'open');
  SELECT count(*) INTO v_marked
    FROM public.driver_obligations d
   WHERE d.carried_at IS NOT NULL
     AND d.kind = 'goods'
     AND d.status = 'open'
     AND d.ride_id IS NULL;
  RAISE NOTICE '1286 backfill: % row(s) now carry the marker', v_marked;
END $bf$;


-- ─────────── 1256's carry insert stamps the marker ────────────────────────
-- 1286's own anchor and replacement, character for character. On a database where 1286 applied the
-- anchor is gone and the marker is in the body, so this is a skip; on production it is the splice.
-- A fourth state belongs to this splice alone: where 1289 applied, its splice 9 removed the
-- stamped insert whole and its splice 10 left the primitive hand-off in its place, so neither
-- the anchor nor the stamped marker is in the body - the three-state rule alone reads that as
-- drift and refuses the chain's correct body. The superseded state is named by the hand-off
-- text with no carry insert left beside it; a body carrying the hand-off AND an insert is a
-- state neither 1286 nor 1289 leaves, and it refuses rather than being read as either.
DO $carry1388$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.captain_confirm_remittance_qr(text)'));
  IF position('gen_random_uuid(), v_short' in v_def) > 0 THEN
    IF position('INSERT INTO public.driver_obligations' in v_def) > 0 THEN
      RAISE EXCEPTION '1388 aborted: captain_confirm_remittance_qr hands the primitive a carry id and still writes the carry itself, which is not a state 1286 or 1289 leaves; re-review the chain before this carrier runs';
    END IF;
    RAISE NOTICE '1388: 1289 already superseded the QR carry insert here (the primitive writes the carry and stamps carried_at), so the 1286 stamp splice has nothing to stamp';
    RETURN;
  END IF;
  PERFORM pg_temp._1388_splice(
    'public.captain_confirm_remittance_qr(text)',
    $o$        IF ob.order_id IS NOT NULL THEN
          INSERT INTO public.driver_obligations (driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
          SELECT v_d, ob.order_id, v_m, 'goods', v_short, 'merchant', now() + interval '24 hours'
           WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations d
                              WHERE d.order_id = ob.order_id AND d.kind = 'goods' AND d.status = 'open')
          ON CONFLICT DO NOTHING;
        END IF;$o$,
    $n$        IF ob.order_id IS NOT NULL THEN
          -- 1286: the marker. This row is a debt the delivery code must not settle:
          -- it holds cash that did not arrive, and only a cash route can close it.
          INSERT INTO public.driver_obligations (driver_id, order_id, merchant_id, kind, amount, owed_to, due_at, carried_at)
          SELECT v_d, ob.order_id, v_m, 'goods', v_short, 'merchant', now() + interval '24 hours', now()
           WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations d
                              WHERE d.order_id = ob.order_id AND d.kind = 'goods' AND d.status = 'open')
          ON CONFLICT DO NOTHING;
        END IF;$n$,
    $m$due_at, carried_at)$m$);
END
$carry1388$;

-- ─────────── the delivery-code route refuses it ───────────────────────────
-- The refusal goes in before the code is consumed, found by the statement that consumes it. The
-- anchor is not one of the comparisons, so a body where 1344 has already replaced them is spliced
-- the same way a body where it has not.
DO $code1388$
BEGIN
  PERFORM pg_temp._1388_splice(
    'public.captain_confirm_delivery_code(uuid,text)',
    $o$  UPDATE public.orders
     SET delivery_code_used_at = now(), delivery_code_attempts = 0, delivery_code_locked_until = NULL
   WHERE id = p_order_id;$o$,
    $n$  -- 1286: the code settles the obligation the delivery created. A row 1256 carried
  -- after a shortfall was settled is a different thing: it holds the cash that did not
  -- arrive, and only the routes that take cash can close it - the remittance QR, or
  -- the merchant's own confirmation. The code's meaning is "the goods arrived", not
  -- "here is cash", so it has nothing to say about a debt created after the delivery
  -- was already confirmed. Refused before the code is consumed and before the no-scan
  -- penalty, so a refusal moves nothing at all.
  IF EXISTS (SELECT 1 FROM public.driver_obligations ob
              WHERE ob.order_id = p_order_id AND ob.kind = 'goods'
                AND ob.status = 'open' AND ob.carried_at IS NOT NULL) THEN
    RETURN jsonb_build_object('ok', false,
                              'code', 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE',
                              'settled', false);
  END IF;

  UPDATE public.orders
     SET delivery_code_used_at = now(), delivery_code_attempts = 0, delivery_code_locked_until = NULL
   WHERE id = p_order_id;$n$,
    $m$CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE$m$);
END
$code1388$;

-- ─────────── 1286's postcheck, by what the bodies do ──────────────────────
-- 1286 pinned the whole body by md5. That pin cannot be carried: on a chain where 1344 applied, the
-- body is not 1286's, and asking for 1286's hash would report a correct database as broken. The
-- questions that matter are these, and they hold in both worlds.
DO $post1286$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'driver_obligations'
                    AND column_name = 'carried_at') THEN
    RAISE EXCEPTION '1388 postcheck: driver_obligations.carried_at was not added';
  END IF;

  -- The remittance-QR body is deliberately not asserted for the marker here. On the chain
  -- 1289 already ran, so the carry insert this block's first draft looked for is gone from
  -- that body - the primitive writes the carry and stamps carried_at itself - and asking the
  -- QR body for the marker reports the chain's correct body as broken. The marker's writer
  -- is asserted where it lives after this file's splices: the nine-argument primitive's
  -- carried_at in section 7 below, and the QR body's hand-off of the carry id to it.

  -- The delivery-code body is deliberately not asserted by token here. On the chain 1286 is
  -- already applied, so every token in its refusal block is satisfied by the pre-image, and a
  -- position() test could not tell this carrier's splice from a no-op: tool/check_postcheck_tokens
  -- refuses exactly that shape, and it is right to. The change detector for this body is the
  -- splice itself - pg_temp._1388_splice raises unless the inserted text is present and the anchor
  -- is gone (skip) or the anchor is present exactly once (splice), then proves that removing the
  -- inserted text reproduces the old body byte for byte, which is what keeps 1344's comparisons.
  -- The behaviour is proven in supabase/tests/1388_..._test.sql, in both worlds: the refusal fires
  -- for a carried shortfall, an ordinary obligation still settles, and the third run moves nothing.
  RAISE NOTICE '1388: carried_at is present; the marker''s writer is asserted in section 7, where the splices have run';
END
$post1286$;

-- ═══════════════ 1289: a closed obligation answers who let the difference go ═══════════════

-- ─────────── 0. preconditions, with the already-applied state named ───────
-- 1289's own precondition pins the six-argument primitive by md5, and 1289 itself drops that
-- function, so the pin refuses the state 1289 leaves. Here the applied state is a skip: the
-- nine-argument form present and the six-argument one gone means the pin has nothing to say. A
-- database with neither, or with a six-argument body that has drifted, still refuses.
DO $pre1388$
DECLARE
  v_missing text[];
  v_md5 text;
  v_len int;
  v_six  boolean;
  v_nine boolean;
BEGIN
  IF to_regclass('public.driver_obligations') IS NULL THEN
    RAISE EXCEPTION '1388 A0: public.driver_obligations does not exist';
  END IF;
  IF to_regclass('public.merchant_cash_ledger') IS NULL THEN
    RAISE EXCEPTION '1388 A0: public.merchant_cash_ledger does not exist (749 is not applied)';
  END IF;
  IF to_regclass('public.audit_log') IS NULL THEN
    RAISE EXCEPTION '1388 A0: public.audit_log does not exist';
  END IF;
  SELECT array_agg(c) INTO v_missing FROM unnest(ARRAY[
    'status','settled_at','settled_via','settled_amount','actual_amount','shortfall',
    'cash_topup_amount','amount','kind','owed_to','order_id','ride_id','merchant_id','driver_id',
    'currency','carried_at']) c
   WHERE NOT EXISTS (SELECT 1 FROM information_schema.columns
                      WHERE table_schema='public' AND table_name='driver_obligations'
                        AND column_name = c);
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION '1388 A0: driver_obligations is missing % - the chain is not the one this file was written against', v_missing;
  END IF;

  v_six  := to_regprocedure('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)') IS NOT NULL;
  v_nine := to_regprocedure('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric,jsonb,uuid,numeric)') IS NOT NULL;

  IF v_nine AND NOT v_six THEN
    RAISE NOTICE '1388: 1289 applied on this database (nine-argument primitive present, six-argument one gone). The pin is skipped; the columns, the constraints and the splices below are all no-ops here';
    RETURN;
  END IF;

  IF NOT v_six THEN
    RAISE EXCEPTION '1388 A0: neither the six-argument nor the nine-argument _749_settle_obligation is present (749 is not applied)';
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)'::regprocedure;
  IF v_md5 <> '72bad96b07881d37b6d4238972f69f4c' OR v_len <> 726 THEN
    RAISE EXCEPTION '1388 A0: _749_settle_obligation has drifted (md5 %, length %) from the 749 body this carrier was written against (72bad96b07881d37b6d4238972f69f4c, 726). Nothing has been changed by this attempt.', v_md5, v_len;
  END IF;
  IF to_regprocedure('public.log_admin_action(text,text,text,jsonb,jsonb,text,text)') IS NULL THEN
    RAISE EXCEPTION '1388 A0: public.log_admin_action is not present, so a waiver could be recorded nowhere';
  END IF;
END
$pre1388$;

-- ─────────────────────────── 1. the columns ──────────────────────────────
ALTER TABLE public.driver_obligations
  ADD COLUMN IF NOT EXISTS shortfall_resolution text,
  ADD COLUMN IF NOT EXISTS shortfall_audit_id uuid,
  ADD COLUMN IF NOT EXISTS shortfall_ledger_id bigint,
  ADD COLUMN IF NOT EXISTS shortfall_carry_id uuid,
  ADD COLUMN IF NOT EXISTS carried_from_obligation_id uuid,
  ADD COLUMN IF NOT EXISTS prior_settled_at timestamptz,
  ADD COLUMN IF NOT EXISTS prior_settled_via text,
  ADD COLUMN IF NOT EXISTS prior_settled_amount numeric,
  ADD COLUMN IF NOT EXISTS reopened_at timestamptz,
  ADD COLUMN IF NOT EXISTS reopened_satisfied_amount numeric;

COMMENT ON COLUMN public.driver_obligations.shortfall_resolution IS
  'How the difference between amount and settled_amount was discharged: carried, waived, cash_declared, insurance, merchant_borne. NULL on a settled row means there was no difference.';
COMMENT ON COLUMN public.driver_obligations.carried_from_obligation_id IS
  'On a carried row: the settled obligation whose shortfall this row holds. The carry is identified by this column, not by order_id, so a ride-keyed shortfall can carry too.';
COMMENT ON COLUMN public.driver_obligations.reopened_at IS
  'Set when a settlement was overturned. prior_settled_at / _via / _amount keep what the overturned settlement was, because a reopened row must still be able to say it was once settled and by whom.';
COMMENT ON COLUMN public.driver_obligations.reopened_satisfied_amount IS
  'On a reopened row: how much of it was already paid by the carry the overturned settlement created. The reopened debt is this much smaller, and the payment is not erased by the reopen.';

DO $fk1289$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='driver_obligations_shortfall_audit_fkey') THEN
    ALTER TABLE public.driver_obligations
      ADD CONSTRAINT driver_obligations_shortfall_audit_fkey
      FOREIGN KEY (shortfall_audit_id) REFERENCES public.audit_log(id);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='driver_obligations_shortfall_ledger_fkey') THEN
    ALTER TABLE public.driver_obligations
      ADD CONSTRAINT driver_obligations_shortfall_ledger_fkey
      FOREIGN KEY (shortfall_ledger_id) REFERENCES public.merchant_cash_ledger(id);
  END IF;
  -- 1289: this reference stays IMMEDIATE. Deferring it was tried and is not usable: a deferred
  -- reference queues a trigger event for every write to this table, and PostgreSQL then refuses
  -- any ALTER TABLE on it in the same transaction - "cannot ALTER TABLE because it has pending
  -- trigger events" - which is what VALIDATE CONSTRAINT does, and what the census repair in this
  -- very file does. The carry is therefore written before the settle names it, under a status the
  -- one-open-goods index does not cover, and opened once the settling row has closed.
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='driver_obligations_shortfall_carry_fkey') THEN
    ALTER TABLE public.driver_obligations
      ADD CONSTRAINT driver_obligations_shortfall_carry_fkey
      FOREIGN KEY (shortfall_carry_id) REFERENCES public.driver_obligations(id);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='driver_obligations_carried_from_fkey') THEN
    ALTER TABLE public.driver_obligations
      ADD CONSTRAINT driver_obligations_carried_from_fkey
      FOREIGN KEY (carried_from_obligation_id) REFERENCES public.driver_obligations(id);
  END IF;
END
$fk1289$;

-- One open carry per settled obligation, with or without an order. This is what lets the carry
-- exist for a ride-keyed obligation, where (order_id, kind) cannot express it.
CREATE UNIQUE INDEX IF NOT EXISTS driver_obligations_carried_from_uidx
  ON public.driver_obligations (carried_from_obligation_id)
  WHERE carried_from_obligation_id IS NOT NULL AND status = 'open';

-- ─────────────────────────── 2. the census ───────────────────────────────
-- Counted, treated, and printed. A constraint that fails on existing data in production is a
-- constraint that gets dropped in a hurry, so the number comes before the constraint.
--
-- THE FOUR POPULATIONS ARE COMPUTED IN ONE PLACE, AND THIS IS IT. The census block below raises its
-- NOTICE from this function, and supabase/tests/1289_obligation_closure_attribution_test.sql calls
-- the same function on rows it seeds. A second copy of these WHERE clauses in a test would be a test
-- that can agree with itself while disagreeing with the file it claims to cover - the defect this
-- repository keeps finding in two-vocabulary lists. Anything that needs these numbers later calls
-- this function rather than re-deriving them.
--
-- It is callable on an empty database and answers zeros without erroring, because that is the honest
-- answer for a database with no obligations. A test that seeds nothing therefore reads zeros, and
-- its assertion has to say so rather than let 0 pass as a result.
CREATE OR REPLACE FUNCTION public._1289_closure_census()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT jsonb_build_object(
    'a', (SELECT count(*) FROM public.driver_obligations
           WHERE status = 'settled' AND settled_via IS NULL),
    'b', (SELECT count(*) FROM public.driver_obligations
           WHERE status = 'settled' AND settled_via IS NOT NULL AND settled_amount IS NULL),
    'c', (SELECT count(*) FROM public.driver_obligations
           WHERE status = 'settled' AND settled_via IS NOT NULL AND settled_amount IS NOT NULL
             AND amount - settled_amount > 0 AND shortfall_resolution IS NULL),
    'c_linked', (SELECT count(*) FROM public.driver_obligations d
                  WHERE d.status = 'settled' AND d.settled_via IS NOT NULL
                    AND d.settled_amount IS NOT NULL
                    AND d.amount - d.settled_amount > 0 AND d.shortfall_resolution IS NULL
                    AND EXISTS (SELECT 1 FROM public.merchant_cash_ledger l
                                 WHERE l.merchant_id = d.merchant_id
                                   AND l.kind = 'merchant_borne_excess'
                                   AND l.order_id IS NOT DISTINCT FROM d.order_id))
  );
$function$;
REVOKE ALL ON FUNCTION public._1289_closure_census() FROM PUBLIC, anon, authenticated;

-- THE TWO REPAIRS, IN ONE FUNCTION, FOR THE SAME REASON THE CENSUS IS ONE FUNCTION.
-- The census block below runs these statements, and supabase/tests/1289_obligation_closure_attribution_test.sql
-- runs them too, on rows it seeds with a non-empty A, B and C. A copy of those two UPDATEs in the test
-- would be a test that can agree with itself while disagreeing with the file it claims to cover, and a
-- backfill that only ever runs on an empty database is a backfill nobody has seen work. The counts it
-- returns are the two numbers the NOTICE below prints.
CREATE OR REPLACE FUNCTION public._1289_closure_backfill()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn1289$
DECLARE v_b int := 0; v_c int := 0;
BEGIN
  -- B: the two writers that close without an amount are declarations that the debt was paid in
  -- full. Writing the amount they declared is a record of the declaration, not a measurement.
  -- Restricted to those two settled_via values on purpose: any other writer that left the amount
  -- NULL left it NULL while settling for less, and backfilling it to the full amount would erase
  -- the difference instead of recording it. Those rows are grandfathered, not repaired.
  UPDATE public.driver_obligations
     SET settled_amount = amount,
         actual_amount = COALESCE(actual_amount, amount),
         shortfall = COALESCE(shortfall, 0),
         updated_at = now()
   WHERE status = 'settled' AND settled_amount IS NULL
     AND settled_via IN ('admin_code', 'merchant_confirm');
  GET DIAGNOSTICS v_b = ROW_COUNT;

  -- C, only where the ledger row that bore the difference already exists.
  UPDATE public.driver_obligations d
     SET shortfall_resolution = 'merchant_borne',
         shortfall_ledger_id = (SELECT l.id FROM public.merchant_cash_ledger l
                                 WHERE l.merchant_id = d.merchant_id
                                   AND l.kind = 'merchant_borne_excess'
                                   AND l.order_id IS NOT DISTINCT FROM d.order_id
                                 ORDER BY l.id DESC LIMIT 1),
         updated_at = now()
   WHERE d.status = 'settled' AND d.settled_via IS NOT NULL AND d.settled_amount IS NOT NULL
     AND d.amount - d.settled_amount > 0 AND d.shortfall_resolution IS NULL
     AND EXISTS (SELECT 1 FROM public.merchant_cash_ledger l
                  WHERE l.merchant_id = d.merchant_id
                    AND l.kind = 'merchant_borne_excess'
                    AND l.order_id IS NOT DISTINCT FROM d.order_id);
  GET DIAGNOSTICS v_c = ROW_COUNT;

  RETURN jsonb_build_object('b', v_b, 'c', v_c);
END
$fn1289$;
REVOKE ALL ON FUNCTION public._1289_closure_backfill() FROM PUBLIC, anon, authenticated;

DO $census1289$
DECLARE
  v jsonb; v_a int; v_b int; v_c int; v_c_linked int; v_bf jsonb;
BEGIN
  v := public._1289_closure_census();
  v_a := (v->>'a')::int;
  v_b := (v->>'b')::int;
  v_c := (v->>'c')::int;
  v_c_linked := (v->>'c_linked')::int;

  RAISE NOTICE '1289 census: A (settled, no settled_via) = % -> grandfathered; B (settled, no settled_amount) = % -> backfilled from the declaring writer; C (settled with a difference, no resolution) = %, of which % have a merchant_borne_excess ledger row to point at and the rest are grandfathered',
    v_a, v_b, v_c, v_c_linked;

  -- The two repairs and their counts. One call, so the test runs these statements.
  v_bf := public._1289_closure_backfill();

  RAISE NOTICE '1289 census: backfilled % row(s) in B and % row(s) in C; % row(s) remain grandfathered and are named in the PR body as the follow-up',
    (v_bf->>'b')::int, (v_bf->>'c')::int, v_a + (v_c - v_c_linked);
END
$census1289$;

-- ─────────────────── 3. the constraints the table now carries ─────────────
-- WHAT BLOCKS A VALIDATE, and the query that counts it. A NOT VALID constraint that nobody can
-- explain is a constraint somebody drops in a year. Each of the three constraints below is blocked
-- by exactly the population this query returns, and by nothing else:
--
--   SELECT count(*) FROM public.driver_obligations
--    WHERE status = 'settled'
--      AND (settled_via IS NULL OR settled_amount IS NULL
--           OR (amount - settled_amount > 0
--               AND (shortfall_resolution IS NULL
--                    OR (shortfall_resolution = 'carried' AND shortfall_carry_id IS NULL)
--                    OR (shortfall_resolution IN ('waived','cash_declared') AND shortfall_audit_id IS NULL)
--                    OR (shortfall_resolution IN ('insurance','merchant_borne') AND shortfall_ledger_id IS NULL))));
--
-- What clears it: one decision per row, by the owner or by an admin acting on his instruction -
-- waive it with a reason, point it at the record that discharged it, or close it - and then
-- ALTER TABLE public.driver_obligations VALIDATE CONSTRAINT <name>. The census above prints that
-- count on every application, so the number is never unknown for the database in front of you; it
-- is only unknown for the one this file was written against.
DO $chk1289$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='driver_obligations_shortfall_vocabulary_check') THEN
    ALTER TABLE public.driver_obligations
      ADD CONSTRAINT driver_obligations_shortfall_vocabulary_check
      CHECK (shortfall_resolution IS NULL OR shortfall_resolution IN
             ('carried','waived','cash_declared','insurance','merchant_borne')) NOT VALID;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='driver_obligations_closure_attribution_check') THEN
    ALTER TABLE public.driver_obligations
      ADD CONSTRAINT driver_obligations_closure_attribution_check
      CHECK (
        status <> 'settled'
        OR (
          settled_via IS NOT NULL
          AND settled_amount IS NOT NULL
          AND (
            amount - settled_amount <= 0
            OR ( shortfall_resolution = 'carried'
                 AND shortfall_carry_id IS NOT NULL
                 AND shortfall_audit_id IS NULL AND shortfall_ledger_id IS NULL )
            OR ( shortfall_resolution IN ('waived','cash_declared')
                 AND shortfall_audit_id IS NOT NULL
                 AND shortfall_carry_id IS NULL AND shortfall_ledger_id IS NULL )
            OR ( shortfall_resolution IN ('insurance','merchant_borne')
                 AND shortfall_ledger_id IS NOT NULL
                 AND shortfall_carry_id IS NULL AND shortfall_audit_id IS NULL )
          )
        )
      ) NOT VALID;
  END IF;
  -- A reopened row must be able to say that it was once settled.
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='driver_obligations_reopen_record_check') THEN
    ALTER TABLE public.driver_obligations
      ADD CONSTRAINT driver_obligations_reopen_record_check
      CHECK (reopened_at IS NULL OR prior_settled_at IS NOT NULL OR prior_settled_via IS NOT NULL) NOT VALID;
  END IF;
END
$chk1289$;

-- Validate only when the census left nothing behind. A VALIDATE that fails rolls the whole file
-- back, and a file that cannot be applied is a file nobody applies twice.
DO $val1289$
DECLARE v_left int;
BEGIN
  SELECT count(*) INTO v_left FROM public.driver_obligations
   WHERE status = 'settled'
     AND (settled_via IS NULL OR settled_amount IS NULL
          OR (amount - settled_amount > 0
              AND (shortfall_resolution IS NULL
                   OR (shortfall_resolution = 'carried' AND shortfall_carry_id IS NULL)
                   OR (shortfall_resolution IN ('waived','cash_declared') AND shortfall_audit_id IS NULL)
                   OR (shortfall_resolution IN ('insurance','merchant_borne') AND shortfall_ledger_id IS NULL))));
  IF v_left = 0 THEN
    ALTER TABLE public.driver_obligations VALIDATE CONSTRAINT driver_obligations_shortfall_vocabulary_check;
    ALTER TABLE public.driver_obligations VALIDATE CONSTRAINT driver_obligations_closure_attribution_check;
    ALTER TABLE public.driver_obligations VALIDATE CONSTRAINT driver_obligations_reopen_record_check;
    RAISE NOTICE '1289: no row violates the closure attribution rule, so the constraints are VALID on this database';
  ELSE
    RAISE NOTICE '1289: % settled row(s) predate the rule and cannot be made to satisfy it without inventing an authority for them. The constraints are NOT VALID: they bind every row written from now on. What blocks VALIDATE is exactly the population the census query in the comment above this block returns, and what clears it is one decision per row, then VALIDATE CONSTRAINT. The count above is that number on this database.', v_left;
  END IF;
END
$val1289$;

-- ────────────── 4. the primitive: a shortfall needs an owner, and a carry ──────────────
-- The six-argument form is dropped rather than left beside the new one: a defaulted parameter on
-- top of an existing exact-arity function is an ambiguous call, and PostgreSQL answers that with
-- "function is not unique" rather than picking one (the same finding 907 recorded for
-- merchant_stop_remittance).
DROP FUNCTION IF EXISTS public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric);
-- The seven-argument form this file itself created before it took a carry id is dropped for the
-- same reason the six-argument one is: a defaulted nine-argument form beside it makes every
-- seven-argument call ambiguous.
DROP FUNCTION IF EXISTS public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric,jsonb);

CREATE OR REPLACE FUNCTION public._749_settle_obligation(p_obligation_id uuid, p_settled_via text,
  p_actual_amount numeric, p_settled_amount numeric, p_shortfall numeric, p_cash_topup numeric,
  p_resolution jsonb DEFAULT NULL,
  p_carry_id uuid DEFAULT NULL, p_carry_amount numeric DEFAULT NULL)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  ob public.driver_obligations%ROWTYPE;
  v_kind text; v_audit uuid; v_ledger bigint; v_carry uuid; v_carry_amount numeric;
  v_carry_row public.driver_obligations%ROWTYPE;
BEGIN
  SELECT * INTO ob FROM public.driver_obligations
   WHERE id = p_obligation_id AND status = 'open' FOR UPDATE;
  IF NOT FOUND THEN
    RETURN;
  END IF;

  -- 1289: a shortfall with no attributed resolution is the lie this file exists to make
  -- impossible. Refuse before the row changes, so the failure names the caller's obligation and
  -- the amount rather than surfacing later as a constraint violation with no context.
  --
  -- THE RESOLUTION IS READ WHETHER OR NOT THE CALLER REPORTS A SHORTFALL. 1256's kill-switch
  -- branch settles a row for the cash that arrived, reports p_shortfall = 0 because the difference
  -- does not live on that row, and carries it as a new open obligation. The row still says amount
  -- 100 and settled_amount 60, so the table needs the artefact that holds the 40, and p_resolution
  -- is where the caller names it. Reading the resolution only when p_shortfall > 0 is what let that
  -- branch write a row the closure constraint refuses, and it turned a working door into a dead one.
  IF p_resolution IS NOT NULL AND COALESCE(p_resolution->>'kind','') <> '' THEN
    v_kind := p_resolution->>'kind';
    v_audit := NULLIF(p_resolution->>'audit_id','')::uuid;
    v_ledger := NULLIF(p_resolution->>'ledger_id','')::bigint;
    v_carry := NULLIF(p_resolution->>'carry_id','')::uuid;
  END IF;

  -- The carry's identity and amount may arrive as parameters rather than inside the resolution:
  -- a caller that mints the row hands over what it minted. Reading them is the whole point of the
  -- two parameters, and forgetting to read them is how a call that supplies everything still
  -- reports that it supplied nothing.
  IF p_carry_id IS NOT NULL THEN
    IF v_carry IS NOT NULL AND v_carry <> p_carry_id THEN
      RAISE EXCEPTION 'SETTLE_CARRY_ID_CONFLICT: obligation % was given carry % and its resolution names %', p_obligation_id, p_carry_id, v_carry;
    END IF;
    v_carry := p_carry_id;
  END IF;
  IF p_carry_amount IS NOT NULL THEN
    v_carry_amount := p_carry_amount;
  END IF;

  IF p_shortfall IS NOT NULL AND p_shortfall > 0 AND v_kind IS NULL THEN
    RAISE EXCEPTION 'SETTLE_SHORTFALL_UNATTRIBUTED: obligation % would close with a shortfall of % and nothing saying who decided it', p_obligation_id, p_shortfall
      USING HINT = 'pass p_resolution, one of {"kind":"carried"} {"kind":"waived","audit_id":...} {"kind":"cash_declared","audit_id":...} {"kind":"insurance"} {"kind":"merchant_borne"}';
  END IF;

  -- A resolution kind that promises a backing artefact, on a row that settles in full, is a
  -- contradiction in the call. It is the shape that made a guarantee payout die on a shortfall of
  -- zero: the caller passed {"kind":"insurance"} because the insurance had covered the whole row,
  -- and the guard below then went looking for a ledger row backing a difference that did not exist.
  -- It raised SETTLE_SHORTFALL_UNBACKED, naming a missing artefact instead of the contradiction, and
  -- the payout failed on a shortfall of nothing. Refuse the contradiction by its own name.
  --
  -- Two things this predicate is not. It is not p_shortfall: that is a parameter callers
  -- legitimately leave at zero - the kill-switch carry branch settles with p_shortfall 0 and
  -- p_settled_amount v_cash while the difference on the row is real, because it names that
  -- difference as p_carry_amount and the carry row holds it - and a guard keyed on the parameter
  -- would reject the one call this file exists to keep working, while looking right. And it is not
  -- every kind: cash_declared is deliberately absent, because it asserts a difference that was
  -- SATISFIED - the captain handed over less at the door, the merchant declared the rest received,
  -- the row settles in full and cash_declared records how - so a zero difference is its normal
  -- case, not a contradiction. The four kinds below assert a backing artefact for a difference that
  -- is still unsettled, and that is the set this rule is about.
  --
  -- `amount - settled_amount <= 0` is the condition the closure constraint itself uses for "there
  -- is no difference", so this checks what the table checks.
  IF v_kind IN ('carried', 'insurance', 'merchant_borne', 'waived')
     AND ob.amount - COALESCE(p_settled_amount, ob.amount) <= 0 THEN
    RAISE EXCEPTION 'SETTLE_RESOLUTION_WITHOUT_SHORTFALL: obligation % was handed resolution % and settles in full, so there is no difference to attribute (amount %, settled %)',
      p_obligation_id, v_kind, ob.amount, COALESCE(p_settled_amount, ob.amount)
      USING HINT = 'a row that settles in full records no resolution; pass p_resolution only when amount - settled_amount is above zero';
  END IF;

  IF v_kind IS NOT NULL THEN
    -- The ledger-backed resolutions find their own record: the caller's job is to say what
    -- happened, and the row that proves it is already in the ledger by the time it settles.
    IF v_kind IN ('insurance','merchant_borne') AND v_ledger IS NULL THEN
      SELECT l.id INTO v_ledger FROM public.merchant_cash_ledger l
       WHERE l.merchant_id = ob.merchant_id
         AND l.kind = CASE WHEN v_kind = 'insurance' THEN 'stop_remittance_shortfall' ELSE 'merchant_borne_excess' END
         AND l.order_id IS NOT DISTINCT FROM ob.order_id
       ORDER BY l.id DESC LIMIT 1;
      IF v_ledger IS NULL THEN
        RAISE EXCEPTION 'SETTLE_SHORTFALL_UNBACKED: obligation % settles a % shortfall of % but there is no % ledger row for merchant % on order %',
          p_obligation_id, v_kind, p_shortfall,
          CASE WHEN v_kind = 'insurance' THEN 'stop_remittance_shortfall' ELSE 'merchant_borne_excess' END,
          ob.merchant_id, ob.order_id;
      END IF;
    END IF;

    -- carried: the difference moves to a row of its own, and this call creates that row. The
    -- caller either supplies its identity and amount, or reports the difference as p_shortfall
    -- and this call mints both. What it may not do is name a row that already exists: adopting
    -- somebody else's carry made "the difference is carried" and "that carry over there holds it"
    -- the same sentence, and no guard can tell an honest link from a settlement that named
    -- nothing. A carry is created here, or the call fails here.
    IF v_kind = 'carried' THEN
      IF v_carry IS NOT NULL THEN
        IF EXISTS (SELECT 1 FROM public.driver_obligations x WHERE x.id = v_carry) THEN
          RAISE EXCEPTION 'SETTLE_CARRY_ID_IN_USE: obligation % settles with the difference carried into %, and an obligation with that id already exists', p_obligation_id, v_carry
            USING HINT = 'pass an id no obligation uses; a carried settlement creates exactly one carry and never adopts one';
        END IF;
      ELSE
        IF p_shortfall IS NULL OR p_shortfall <= 0 THEN
          RAISE EXCEPTION 'SETTLE_CARRY_UNNAMED: obligation % closes with the difference carried, reports no shortfall to create a carry from, and names none', p_obligation_id
            USING HINT = 'pass p_shortfall, or pass p_carry_id and p_carry_amount for the row that will hold the difference';
        END IF;
        v_carry := gen_random_uuid();
      END IF;
      IF p_carry_amount IS NOT NULL AND p_carry_amount > 0 THEN
        v_carry_amount := p_carry_amount;
      ELSIF p_shortfall IS NOT NULL AND p_shortfall > 0 THEN
        v_carry_amount := p_shortfall;
      ELSE
        RAISE EXCEPTION 'SETTLE_CARRY_WRONG_AMOUNT: obligation % names carry % with no positive amount to put in it', p_obligation_id, v_carry;
      END IF;
    END IF;
  END IF;

  -- The carry is written BEFORE the row it belongs to names it, because the reference is
  -- immediate and the settling row may not point at a row that does not exist yet. It goes in
  -- under status 'disputed', which the one-open-goods-per-order index does not cover, and is
  -- opened as soon as the settling row has closed and the order is free. The transient status
  -- never leaves this transaction: if anything below raises, the whole call rolls back.
  IF v_kind = 'carried' AND v_carry IS NOT NULL THEN
    INSERT INTO public.driver_obligations
      (id, driver_id, ride_id, order_id, merchant_id, kind, amount, currency, owed_to, due_at,
       status, carried_at, carried_from_obligation_id)
    VALUES
      (v_carry, ob.driver_id, ob.ride_id, ob.order_id, ob.merchant_id, 'goods', v_carry_amount,
       ob.currency, 'merchant', now() + interval '24 hours', 'disputed', now(), p_obligation_id);
  END IF;

  UPDATE public.driver_obligations SET status = 'settled', settled_at = now(),
    settled_via = p_settled_via, actual_amount = p_actual_amount,
    settled_amount = p_settled_amount, shortfall = p_shortfall, cash_topup_amount = p_cash_topup,
    shortfall_resolution = v_kind, shortfall_audit_id = v_audit,
    shortfall_ledger_id = v_ledger, shortfall_carry_id = v_carry,
    updated_at = now()
   WHERE id = p_obligation_id AND status = 'open'
  RETURNING * INTO ob;

  -- The settling row has closed, so this order holds no open goods obligation any more and the
  -- carry can be opened. Then the assertion reads it back.
  IF v_kind = 'carried' AND v_carry IS NOT NULL THEN
    UPDATE public.driver_obligations SET status = 'open', updated_at = now()
     WHERE id = v_carry AND status = 'disputed';

    -- The supplied id is the point of the whole shape: the settle named a row, so this call proves
    -- that row is there, is the shape the resolution claims, and holds the amount the caller said
    -- it would. IS NOT DISTINCT FROM on the order, because the order-less arm has no order to
    -- compare and an equality test there would pass on NULL and check nothing.
    SELECT * INTO v_carry_row FROM public.driver_obligations WHERE id = v_carry;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'SETTLE_CARRY_MISSING: obligation % settled with the difference carried into %, and no obligation with that id exists', p_obligation_id, v_carry;
    END IF;
    IF v_carry_row.kind <> 'goods' OR v_carry_row.status <> 'open'
       OR v_carry_row.order_id IS DISTINCT FROM ob.order_id
       OR v_carry_row.amount IS DISTINCT FROM v_carry_amount
       OR v_carry_row.carried_from_obligation_id IS DISTINCT FROM p_obligation_id THEN
      RAISE EXCEPTION 'SETTLE_CARRY_WRONG_AMOUNT: obligation % settled with % carried into %, and the row holds kind %, status %, order %, amount %, carried from %',
        p_obligation_id, v_carry_amount, v_carry, v_carry_row.kind, v_carry_row.status,
        v_carry_row.order_id, v_carry_row.amount, v_carry_row.carried_from_obligation_id;
    END IF;
  END IF;

  -- Only a row that actually transitioned, and only the goods leg: the sale
  -- completed, so both commissions post on the settled goods total.
  IF FOUND AND ob.kind = 'goods' AND ob.order_id IS NOT NULL THEN
    PERFORM public._749_post_remittance_commissions(ob.driver_id, ob.merchant_id, ob.order_id, ob.amount);
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public._749_settle_obligation(uuid, text, numeric, numeric, numeric, numeric, jsonb, uuid, numeric) FROM PUBLIC, anon, authenticated;


-- ───────── 5. the thirteen splices, through the helper above ─────────────
-- 1289's own anchor and replacement text, in 1289's order. The order matters for one pair:
-- splice 9 removes the QR route's carry insert and its skip marker is the text splice 10
-- installs, so the removal is evaluated before the settlement splice runs - run the other
-- way, the settlement plants the marker in the same run and the removal then reads its own
-- file's work as 1289's and skips, leaving the insert in place. Each call is the same
-- three-state rule and the same exactness proof, so a body 1289 or 1344 or 1324 has already rewritten
-- is either spliced correctly or refused, never overwritten.

-- 1289 splice 1 of 13
DO $blk1388$
BEGIN
PERFORM pg_temp._1388_splice(
    'public.driver_confirm_settlement(uuid,text)',
    $o$     SET status = 'settled', settled_at = now(), settled_via = 'admin_code',
         settlement_code = NULL, updated_at = now()$o$,
    $n$     SET status = 'settled', settled_at = now(), settled_via = 'admin_code',
         settled_amount = v_ob.amount, actual_amount = v_ob.amount, shortfall = 0,
         settlement_code = NULL, updated_at = now()$n$,
    $m$settled_amount = v_ob.amount, actual_amount = v_ob.amount$m$);

-- 1289 splice 2 of 13
PERFORM pg_temp._1388_splice(
    'public.merchant_confirm_obligation_paid(uuid)',
    $o$     SET status = 'settled', settled_at = now(), settled_via = 'merchant_confirm',
         updated_at = now()$o$,
    $n$     SET status = 'settled', settled_at = now(), settled_via = 'merchant_confirm',
         settled_amount = v_ob.amount, actual_amount = v_ob.amount, shortfall = 0,
         updated_at = now()$n$,
    $m$settled_amount = v_ob.amount, actual_amount = v_ob.amount$m$);

-- 1289 splice 3 of 13
PERFORM pg_temp._1388_splice(
    'public.admin_resolve_cash_dispute(uuid,boolean,text)',
    $o$UPDATE public.driver_obligations SET status = 'settled', updated_at = now() WHERE id = v_ob.id;$o$,
    $n$UPDATE public.driver_obligations
     SET status = 'settled', updated_at = now(),
         settled_at = COALESCE(settled_at, now()),
         settled_via = COALESCE(settled_via, 'admin_cash_dispute_upheld'),
         settled_amount = COALESCE(settled_amount, amount),
         actual_amount = COALESCE(actual_amount, settled_amount, amount),
         shortfall = COALESCE(shortfall, 0)
   WHERE id = v_ob.id;$n$,
    $m$admin_cash_dispute_upheld$m$);

-- 1289 splice 4 of 13
PERFORM pg_temp._1388_splice(
    'public.admin_resolve_cash_dispute(uuid,boolean,text)',
    $o$  v_ob public.driver_obligations%ROWTYPE;$o$,
    $n$  v_ob public.driver_obligations%ROWTYPE;
  v_carry public.driver_obligations%ROWTYPE;
  v_satisfied numeric := 0;$n$,
    $m$v_satisfied numeric := 0;$m$);

-- 1289 splice 5 of 13
PERFORM pg_temp._1388_splice(
    'public.admin_resolve_cash_dispute(uuid,boolean,text)',
    $o$UPDATE public.driver_obligations
     SET status = 'open', settled_at = NULL, settled_via = NULL,
         due_at = now() + interval '2 hours', updated_at = now()
   WHERE id = v_ob.id;$o$,
    $n$-- 1289: reopening is legitimate; erasing the record of the previous closure is not. The row
  -- keeps what the overturned settlement was, and says when it was overturned.
  -- The carry this settlement created is the same debt the reopened row now owes again, so it
  -- cannot simply be left open: that charges the captain twice. Three states, and the third is
  -- named rather than folded into the others:
  --   open     unpaid  -> waived, with the reason recorded
  --   settled  paid    -> kept as a payment against the reopened debt, and the row says how much
  --   other    neither -> refused, because the money question needs a person
  IF v_ob.shortfall_carry_id IS NOT NULL THEN
    SELECT * INTO v_carry FROM public.driver_obligations
     WHERE id = v_ob.shortfall_carry_id FOR UPDATE;
    IF FOUND THEN
      IF v_carry.status = 'open' THEN
        UPDATE public.driver_obligations SET status = 'waived', updated_at = now()
         WHERE id = v_carry.id AND status = 'open';
        PERFORM public.log_admin_action('OBLIGATION_CARRY_WAIVED_ON_REOPEN', 'driver_obligation',
          v_carry.id::text, NULL,
          jsonb_build_object('reopened_obligation', v_ob.id, 'settlement_overturned', true),
          'the settlement that created this carry was overturned, so the debt is back on the parent row',
          'GLOBAL');
      ELSIF v_carry.status = 'settled' THEN
        v_satisfied := COALESCE(v_carry.settled_amount, v_carry.amount, 0);
        UPDATE public.driver_obligations
           SET carried_from_obligation_id = v_ob.id, updated_at = now()
         WHERE id = v_carry.id AND carried_from_obligation_id IS NULL;
        PERFORM public.log_admin_action('OBLIGATION_REOPEN_KEEPS_PAID_CARRY', 'driver_obligation',
          v_carry.id::text, NULL,
          jsonb_build_object('reopened_obligation', v_ob.id, 'already_paid', v_satisfied,
                             'carry_settled_via', v_carry.settled_via),
          'the carry was paid before the settlement was overturned; the payment stays against the reopened debt',
          'GLOBAL');
      ELSE
        RAISE EXCEPTION 'REOPEN_CARRY_STATE_UNRESOLVED: carry % is in state %, which is neither an unpaid carry to waive nor a paid carry to keep, so nothing has been reopened', v_carry.id, v_carry.status
          USING HINT = 'settle, waive or dispute the carry to a final state, or reopen the parent by hand with a record';
      END IF;
    END IF;
  END IF;
  UPDATE public.driver_obligations
     SET status = 'open',
         prior_settled_at = COALESCE(prior_settled_at, settled_at),
         prior_settled_via = COALESCE(prior_settled_via, settled_via),
         prior_settled_amount = COALESCE(prior_settled_amount, settled_amount),
         reopened_at = now(),
         reopened_satisfied_amount = v_satisfied,
         settled_at = NULL, settled_via = NULL, settled_amount = NULL,
         due_at = now() + interval '2 hours', updated_at = now()
   WHERE id = v_ob.id;$n$,
    $m$REOPEN_CARRY_STATE_UNRESOLVED$m$);

-- 1289 splice 6 of 13
PERFORM pg_temp._1388_splice(
    'public.admin_resolve_cash_dispute(uuid,boolean,text)',
    $o$trim(to_char(v_ob.amount, 'FM999990.##'))$o$,
    $n$trim(to_char(v_ob.amount - v_satisfied, 'FM999990.##'))$n$,
    $m$v_ob.amount - v_satisfied$m$);

-- 1289 splice 7 of 13
PERFORM pg_temp._1388_splice(
    'public.admin_settle_from_insurance(uuid,text)',
    $o$  PERFORM public._749_settle_obligation(ob.id, 'insurance_guarantee', 0, v_consumed, v_excess, 0);$o$,
    $n$  PERFORM public._749_settle_obligation(ob.id, 'insurance_guarantee', 0, v_consumed, v_excess, 0,
    CASE WHEN v_excess > 0 THEN '{"kind":"merchant_borne"}'::jsonb END);$n$,
    $m${"kind":"merchant_borne"}$m$);

-- 1289 splice 8 of 13
PERFORM pg_temp._1388_splice(
    'public.captain_confirm_remittance_qr(text)',
    $o$      PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, v_short, 0);$o$,
    $n$      PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, v_short, 0,
        CASE WHEN v_ins_off THEN '{"kind":"carried"}'::jsonb
             WHEN v_excess > 0 THEN '{"kind":"merchant_borne"}'::jsonb
             ELSE '{"kind":"insurance"}'::jsonb END);$n$,
    $m${"kind":"carried"}$m$);

-- 1289 splice 9 of 13
PERFORM pg_temp._1388_splice(
    'public.captain_confirm_remittance_qr(text)',
    $o$        IF ob.order_id IS NOT NULL THEN
          -- 1286: the marker. This row is a debt the delivery code must not settle:
          -- it holds cash that did not arrive, and only a cash route can close it.
          INSERT INTO public.driver_obligations (driver_id, order_id, merchant_id, kind, amount, owed_to, due_at, carried_at)
          SELECT v_d, ob.order_id, v_m, 'goods', v_short, 'merchant', now() + interval '24 hours', now()
           WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations d
                              WHERE d.order_id = ob.order_id AND d.kind = 'goods' AND d.status = 'open')
          ON CONFLICT DO NOTHING;
        END IF;
        v_carry_total := v_carry_total + v_short;$o$,
    $n$        v_carry_total := v_carry_total + v_short;$n$,
    $m$gen_random_uuid(), v_short$m$);

-- 1289 splice 10 of 13
PERFORM pg_temp._1388_splice(
    'public.captain_confirm_remittance_qr(text)',
    $o$        PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, 0, 0);$o$,
    $n$        -- The carry is not written here any more: this call mints its id and hands it over
        -- with the amount, the primitive writes the carry, settles the row and then proves the row
        -- it named is there, open, on this order and holding v_short.
        PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, 0, 0,
          '{"kind":"carried"}'::jsonb, gen_random_uuid(), v_short);$n$,
    $m$v_carry_total := v_carry_total + v_short$m$, $s$gen_random_uuid(), v_short$s$);

-- 1289 splice 11 of 13
PERFORM pg_temp._1388_splice(
    'public.merchant_stop_remittance(uuid,numeric,text,text,uuid)',
    $o$  ob public.driver_obligations%ROWTYPE; v_m uuid; v_short numeric;$o$,
    $n$  ob public.driver_obligations%ROWTYPE; v_m uuid; v_short numeric; v_audit uuid;$n$,
    $m$v_audit uuid$m$);

-- 1289 splice 12 of 13
PERFORM pg_temp._1388_splice(
    'public.merchant_stop_remittance(uuid,numeric,text,text,uuid)',
    $o$    PERFORM public._749_settle_obligation(ob.id, 'stop_remittance_cash', round(p_actual_amount, 2), ob.amount, v_short, v_short);$o$,
    $n$    v_audit := public.log_admin_action('OBLIGATION_SHORTFALL_CASH_AT_DOOR', 'driver_obligation',
      ob.id::text, NULL,
      jsonb_build_object('shortfall', v_short, 'received_now', round(p_actual_amount, 2), 'settled_amount', ob.amount),
      p_reason, 'GLOBAL');
    PERFORM public._749_settle_obligation(ob.id, 'stop_remittance_cash', round(p_actual_amount, 2), ob.amount, v_short, v_short,
      jsonb_build_object('kind', 'cash_declared', 'audit_id', v_audit));$n$,
    $m$OBLIGATION_SHORTFALL_CASH_AT_DOOR$m$);

-- 1289 splice 13 of 13
PERFORM pg_temp._1388_splice(
    'public.merchant_stop_remittance(uuid,numeric,text,text,uuid)',
    $o$    PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', round(p_actual_amount, 2), round(p_actual_amount, 2), v_short, 0);$o$,
    $n$    PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', round(p_actual_amount, 2), round(p_actual_amount, 2), v_short, 0,
      CASE WHEN v_excess > 0 THEN '{"kind":"merchant_borne"}'::jsonb ELSE '{"kind":"insurance"}'::jsonb END);$n$,
    $m$ELSE '{"kind":"insurance"}'::jsonb END$m$);
END
$blk1388$;

-- ───────────────────────── 7. postchecks ────────────────────────────────
DO $pc1289$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)') IS NOT NULL THEN
    RAISE EXCEPTION '1289 PC: the six-argument primitive is still present beside the seven-argument one, so a six-argument call is ambiguous';
  END IF;
  v_def := pg_get_functiondef('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric,jsonb,uuid,numeric)'::regprocedure);
  IF position('SETTLE_SHORTFALL_UNATTRIBUTED' in v_def) = 0 THEN
    RAISE EXCEPTION '1289 PC: the primitive does not refuse an unattributed shortfall';
  END IF;
  IF position('carried_from_obligation_id' in v_def) = 0
     OR position('carried_at' in v_def) = 0 THEN
    RAISE EXCEPTION '1289 PC: the primitive does not create the carry with 1286''s carried_at marker';
  END IF;
  IF position('v_carry := p_carry_id' in v_def) = 0 THEN
    RAISE EXCEPTION '1289 PC: the primitive takes p_carry_id and never reads it, so a caller that supplies the carry still settles naming nothing';
  END IF;
  IF position('SETTLE_CARRY_ID_IN_USE' in v_def) = 0 THEN
    RAISE EXCEPTION '1289 PC: the primitive adopts an existing carry instead of refusing the id';
  END IF;
  IF position('SETTLE_CARRY_MISSING' in v_def) = 0 THEN
    RAISE EXCEPTION '1289 PC: the primitive settles with a carry id and never proves the row exists';
  END IF;
  IF position('IS NOT DISTINCT FROM ob.order_id' in v_def) = 0 THEN
    RAISE EXCEPTION '1289 PC: the carry assertion compares the order with an equality test, which checks nothing on the order-less arm';
  END IF;
  -- The QR route hands the carry to the primitive instead of writing it: the kill-switch
  -- settlement mints the carry id and names the amount, and splice 9 removed the route's
  -- own insert. Asserted here, after the splices, because before them the chain's body
  -- already holds this text (1289 put it there) and production's does not - the assertion
  -- certifies the state this file is responsible for leaving, in both worlds.
  IF position('gen_random_uuid(), v_short' in
       pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1289 PC: the remittance QR does not hand the primitive a carry id, so the kill-switch shortfall settles naming no carry';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='driver_obligations_shortfall_carry_fkey'
                  AND NOT condeferrable) THEN
    RAISE EXCEPTION '1289 PC: the carry reference is deferred; a deferred reference queues a trigger event for every write and blocks ALTER TABLE in the same transaction, which this file''s own census repair needs';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'driver_obligations_closure_attribution_check') THEN
    RAISE EXCEPTION '1289 PC: the closure attribution constraint is not on the table';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public'
                  AND indexname='driver_obligations_carried_from_uidx') THEN
    RAISE EXCEPTION '1289 PC: the carry has no identity index';
  END IF;
  -- Every resolution column is a real reference, not a bare uuid.
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname='driver_obligations_shortfall_ledger_fkey' AND contype='f') THEN
    RAISE EXCEPTION '1289 PC: the ledger reference is not a foreign key';
  END IF;
END
$pc1289$;
