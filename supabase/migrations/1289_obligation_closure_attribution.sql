-- 1289: a closed obligation must answer what was owed, what arrived, and who decided the
-- difference. Today it answers the first and lies about the other two.
--
-- THE DEFECT, in one sentence: a row can reach status = 'settled' carrying a difference between
-- what it owed and what it settled, with nothing in the table saying who decided to let that
-- difference go. Two of the eleven writers of status close a row with no amount at all
-- (driver_confirm_settlement, merchant_confirm_obligation_paid), one closes it writing nothing but
-- the status (admin_resolve_cash_dispute), one records the difference as a column and no debt
-- (admin_settle_from_insurance), and merchant_stop_remittance in cash mode records the full amount
-- as settled while the captain handed over less, then posts commissions on the amount that never
-- arrived. The shortfall column was never the problem; the absence of an owner for it was.
--
-- THE SHAPE, at the table rather than in eleven functions: a settled row must carry settled_via and
-- settled_amount, and if amount - settled_amount > 0 it must name a resolution AND the row that
-- backs it, by foreign key. Five resolutions, each with its own reference column:
--
--   carried        shortfall_carry_id     an OPEN goods obligation for the difference
--   waived         shortfall_audit_id     the audit_log row naming the authority and the reason
--   cash_declared  shortfall_audit_id     the audit_log row recording the merchant's declaration
--   insurance      shortfall_ledger_id    the merchant_cash_ledger row that covered it
--   merchant_borne shortfall_ledger_id    the merchant_cash_ledger row naming who bore it
--
-- The foreign keys are the point. A CHECK that admits the word without the record is a vocabulary;
-- these constraints require the record to exist.
--
-- THE CENSUS RUNS BEFORE THE CONSTRAINT, and it decides how far the constraint can go on the data
-- already in this database. Three categories, each counted and treated on its own:
--   B  settled, settled_via present, settled_amount NULL
--      -> backfilled from the writer's own meaning: the two writers that close this way are
--         declarations that the debt was paid in full (a captain entering the code, a merchant
--         confirming receipt), so settled_amount = amount is what they declared, not an invention.
--   C  settled, amount - settled_amount > 0, no resolution, and a merchant_borne_excess ledger row
--      exists for the order -> backfilled to merchant_borne with that row's id.
--   A  settled with no settled_via, and C rows with no ledger row to point at -> GRANDFATHERED.
--      Nothing in this file can invent an authority that did not record itself. The constraint is
--      added NOT VALID so those rows survive, and VALIDATE runs in the same file only when the
--      grandfathered count is zero. When it is not zero the file says the count, in a NOTICE, and
--      the follow-up is a per-row decision by the owner, not a bulk update.
--
-- THE ORDER-ID GAP, widened here as its own change: merchant_stop_remittance gates the handoff, the
-- insurance release and the commission post on `ob.order_id IS NOT NULL`, and 1256's carry is keyed
-- on order_id with a unique index that requires it. A goods obligation with a ride_id and no
-- order_id therefore reaches no carry at all. The carry now belongs to the settlement rather than
-- to one caller: the primitive creates or links it, its identity is carried_from_obligation_id
-- (unique per open carry), and it no longer needs an order_id to exist.
--
-- ROLLBACK: supabase/rollback/1289_obligation_closure_attribution_rollback.sql
-- DEPENDENCIES: 749 (the primitive, the ledger, the credit helper), 1174 (the admin paths),
--               1256 (the carry), 1286 (carried_at).
--
-- NUMBERING RULE (main's ruling, 2026-12-09): a migration number is the highest of the tree top and
-- production's applied high-water, plus one, skipping every number already claimed by a pushed file
-- on an open PR. At authoring: tree top 1286, production high-water 1285, so 1287 (#1497) and 1288
-- (#1498) were claimed, 1289 is this file, 1290 is #1510 and 1291 belongs to the DB keeper.

-- ─────────────────────────── 0. preconditions ────────────────────────────
-- Refuse to run against a chain this file was not written for, rather than patching by anchor and
-- finding out at 2am that the anchor matched something else.
DO $pre1289$
DECLARE
  v_missing text[] := '{}';
  v_md5 text;
  v_len int;
BEGIN
  IF to_regclass('public.driver_obligations') IS NULL THEN
    RAISE EXCEPTION '1289 A0: public.driver_obligations does not exist';
  END IF;
  IF to_regclass('public.merchant_cash_ledger') IS NULL THEN
    RAISE EXCEPTION '1289 A0: public.merchant_cash_ledger does not exist (749 is not applied)';
  END IF;
  IF to_regclass('public.audit_log') IS NULL THEN
    RAISE EXCEPTION '1289 A0: public.audit_log does not exist';
  END IF;
  SELECT array_agg(c) INTO v_missing FROM unnest(ARRAY[
    'status','settled_at','settled_via','settled_amount','actual_amount','shortfall',
    'cash_topup_amount','amount','kind','owed_to','order_id','ride_id','merchant_id','driver_id',
    'currency','carried_at']) c
   WHERE NOT EXISTS (SELECT 1 FROM information_schema.columns
                      WHERE table_schema='public' AND table_name='driver_obligations'
                        AND column_name = c);
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION '1289 A0: driver_obligations is missing % — the chain is not the one this file was written against', v_missing;
  END IF;
  IF to_regprocedure('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)') IS NULL THEN
    RAISE EXCEPTION '1289 A0: the six-argument _749_settle_obligation is not present (749 is not applied)';
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)'::regprocedure;
  IF v_md5 <> '72bad96b07881d37b6d4238972f69f4c' OR v_len <> 726 THEN
    RAISE EXCEPTION '1289 A0: _749_settle_obligation has drifted (md5 %, length %) from the 749 body this file was written against (72bad96b07881d37b6d4238972f69f4c, 726). Nothing has been changed by this attempt.', v_md5, v_len;
  END IF;
  IF to_regprocedure('public.log_admin_action(text,text,text,jsonb,jsonb,text,text)') IS NULL THEN
    RAISE EXCEPTION '1289 A0: public.log_admin_action is not present, so a waiver could be recorded nowhere';
  END IF;
END
$pre1289$;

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

-- ───────── 5. every writer that closes a row records what it settled ─────────
-- Patch by anchor, not by hand-copied body: several of these functions are themselves rewritten at
-- apply time by 570, 907 and 1256, so the body in the tree is not the body in the database. Each
-- patch refuses to guess: an anchor that does not appear exactly once raises and changes nothing.
DO $writers1289$
DECLARE
  v_def text; v_new text; v_a text; v_b text;
BEGIN
  -- (1) driver_confirm_settlement: the captain entering the admin code is declaring the debt paid.
  -- A declaration still has an amount, and the row has to record it.
  v_def := pg_get_functiondef('public.driver_confirm_settlement(uuid,text)'::regprocedure);
  v_a := $q$     SET status = 'settled', settled_at = now(), settled_via = 'admin_code',
         settlement_code = NULL, updated_at = now()$q$;
  v_b := $q$     SET status = 'settled', settled_at = now(), settled_via = 'admin_code',
         settled_amount = v_ob.amount, actual_amount = v_ob.amount, shortfall = 0,
         settlement_code = NULL, updated_at = now()$q$;
  IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
    RAISE EXCEPTION '1289 B1: the driver_confirm_settlement closure does not appear exactly once; nothing has been changed';
  END IF;
  v_new := replace(v_def, v_a, v_b);
  EXECUTE v_new;
  IF position('settled_amount = v_ob.amount, actual_amount = v_ob.amount' in
              pg_get_functiondef('public.driver_confirm_settlement(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1289 B1 postcheck: driver_confirm_settlement does not record what it settled';
  END IF;

  -- (2) merchant_confirm_obligation_paid: same shape, same declaration.
  v_def := pg_get_functiondef('public.merchant_confirm_obligation_paid(uuid)'::regprocedure);
  v_a := $q$     SET status = 'settled', settled_at = now(), settled_via = 'merchant_confirm',
         updated_at = now()$q$;
  v_b := $q$     SET status = 'settled', settled_at = now(), settled_via = 'merchant_confirm',
         settled_amount = v_ob.amount, actual_amount = v_ob.amount, shortfall = 0,
         updated_at = now()$q$;
  IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
    RAISE EXCEPTION '1289 B2: the merchant_confirm_obligation_paid closure does not appear exactly once; nothing has been changed';
  END IF;
  EXECUTE replace(v_def, v_a, v_b);
  IF position('settled_amount = v_ob.amount, actual_amount = v_ob.amount' in
              pg_get_functiondef('public.merchant_confirm_obligation_paid(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1289 B2 postcheck: merchant_confirm_obligation_paid does not record what it settled';
  END IF;
END
$writers1289$;

-- (3) admin_resolve_cash_dispute: the uphold branch writes nothing today, so the row it closes
-- carries whatever attribution it happened to have, and none at all when the row was disputed
-- before it was ever settled. The reopen branch erases the previous closure, which is the same
-- attribution defect in reverse.
DO $resolve1289$
DECLARE v_def text; v_a text; v_b text; v_n int;
BEGIN
  v_def := pg_get_functiondef('public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure);

  v_a := $q$UPDATE public.driver_obligations SET status = 'settled', updated_at = now() WHERE id = v_ob.id;$q$;
  v_b := $q$UPDATE public.driver_obligations
     SET status = 'settled', updated_at = now(),
         settled_at = COALESCE(settled_at, now()),
         settled_via = COALESCE(settled_via, 'admin_cash_dispute_upheld'),
         settled_amount = COALESCE(settled_amount, amount),
         actual_amount = COALESCE(actual_amount, settled_amount, amount),
         shortfall = COALESCE(shortfall, 0)
   WHERE id = v_ob.id;$q$;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 B3: the uphold closure appears % times, not once; nothing has been changed', v_n;
  END IF;
  v_def := replace(v_def, v_a, v_b);

  -- The reopen needs two locals: the carry it is about to deal with, and how much of the reopened
  -- debt was already paid.
  v_a := $q$  v_ob public.driver_obligations%ROWTYPE;$q$;
  v_b := $q$  v_ob public.driver_obligations%ROWTYPE;
  v_carry public.driver_obligations%ROWTYPE;
  v_satisfied numeric := 0;$q$;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 B3: the admin_resolve_cash_dispute declaration appears % times, not once; nothing has been changed', v_n;
  END IF;
  v_def := replace(v_def, v_a, v_b);

  v_a := $q$UPDATE public.driver_obligations
     SET status = 'open', settled_at = NULL, settled_via = NULL,
         due_at = now() + interval '2 hours', updated_at = now()
   WHERE id = v_ob.id;$q$;
  v_b := $q$-- 1289: reopening is legitimate; erasing the record of the previous closure is not. The row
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
   WHERE id = v_ob.id;$q$;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 B3: the reopen branch appears % times, not once; nothing has been changed', v_n;
  END IF;
  v_def := replace(v_def, v_a, v_b);

  -- The captain's notice quotes the amount to remit. With a paid carry kept against the reopened
  -- debt, that number is smaller, and telling him the full amount would ask for money twice.
  v_a := $q$trim(to_char(v_ob.amount, 'FM999990.##'))$q$;
  v_b := $q$trim(to_char(v_ob.amount - v_satisfied, 'FM999990.##'))$q$;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 B3: the captain notice amount appears % times, not once; nothing has been changed', v_n;
  END IF;
  v_def := replace(v_def, v_a, v_b);
  EXECUTE v_def;

  v_def := pg_get_functiondef('public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure);
  IF position('prior_settled_via = COALESCE(prior_settled_via, settled_via)' in v_def) = 0 THEN
    RAISE EXCEPTION '1289 B3 postcheck: the reopen branch still erases the previous closure';
  END IF;
  IF position('REOPEN_CARRY_STATE_UNRESOLVED' in v_def) = 0 THEN
    RAISE EXCEPTION '1289 B3 postcheck: the reopen does not name the carry state it cannot resolve';
  END IF;
  IF position('OBLIGATION_REOPEN_KEEPS_PAID_CARRY' in v_def) = 0 THEN
    RAISE EXCEPTION '1289 B3 postcheck: the reopen does not keep a paid carry against the reopened debt';
  END IF;
  IF position('admin_cash_dispute_upheld' in v_def) = 0 THEN
    RAISE EXCEPTION '1289 B3 postcheck: the uphold branch still records no attribution';
  END IF;
END
$resolve1289$;

-- ───────── 6. the settlement callers say how the difference was discharged ─────────
DO $callers1289$
DECLARE v_def text; v_a text; v_b text; v_n int;
BEGIN
  -- (4) admin_settle_from_insurance: the excess over available insurance is the merchant's loss,
  -- and the ledger row that says so exists by the time it settles.
  v_def := pg_get_functiondef('public.admin_settle_from_insurance(uuid,text)'::regprocedure);
  v_a := $q$  PERFORM public._749_settle_obligation(ob.id, 'insurance_guarantee', 0, v_consumed, v_excess, 0);$q$;
  -- A zero excess means the insurance covered the row in full: there is no difference to attribute,
  -- and the vocabulary says so - NULL on a settled row means there was no difference. Passing
  -- {"kind":"insurance"} there asked the primitive to find the merchant ledger row that backs a
  -- shortfall of nothing, and the guarantee payout died on it. The excess case keeps
  -- merchant_borne, which this function has already backed with its own merchant_borne_excess row.
  v_b := $q$  PERFORM public._749_settle_obligation(ob.id, 'insurance_guarantee', 0, v_consumed, v_excess, 0,
    CASE WHEN v_excess > 0 THEN '{"kind":"merchant_borne"}'::jsonb END);$q$;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 B4: the admin_settle_from_insurance settlement appears % times, not once; nothing has been changed', v_n;
  END IF;
  EXECUTE replace(v_def, v_a, v_b);

  -- (5) captain_confirm_remittance_qr, both branches. With the insurance switch closed the
  -- shortfall is carried as a new obligation (1256), so the settled row points at the carry; with
  -- it open, insurance covered it or the merchant bore the excess.
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  v_a := $q$      PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, v_short, 0);$q$;
  v_b := $q$      PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, v_short, 0,
        CASE WHEN v_ins_off THEN '{"kind":"carried"}'::jsonb
             WHEN v_excess > 0 THEN '{"kind":"merchant_borne"}'::jsonb
             ELSE '{"kind":"insurance"}'::jsonb END);$q$;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 B5: the QR shortfall settlement appears % times, not once; nothing has been changed', v_n;
  END IF;
  v_def := replace(v_def, v_a, v_b);

  -- (5b) the kill-switch branch of the same function, which settles for the cash that arrived and
  -- carries the remainder as a new open obligation. It reported p_shortfall = 0 to the primitive
  -- because the difference does not stay on this row, so no resolution was written and the settled
  -- row said amount 100 / settled 60 / nothing. With the closure constraint in place that is not a
  -- wrong number, it is a dead door: a merchant scanning a remittance QR while the insurance switch
  -- is off could not complete at all. The carry is written first here, and the row then names it.
  --
  -- The anchor is the carry block as it stands AFTER 1286, not as 1256 wrote it: 1286 adds the
  -- carried_at marker and its two comment lines, and an anchor taken from 1256 alone matches
  -- nothing and stops the chain. That is what this block did on its first run.
  v_a := $q$        IF ob.order_id IS NOT NULL THEN
          -- 1286: the marker. This row is a debt the delivery code must not settle:
          -- it holds cash that did not arrive, and only a cash route can close it.
          INSERT INTO public.driver_obligations (driver_id, order_id, merchant_id, kind, amount, owed_to, due_at, carried_at)
          SELECT v_d, ob.order_id, v_m, 'goods', v_short, 'merchant', now() + interval '24 hours', now()
           WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations d
                              WHERE d.order_id = ob.order_id AND d.kind = 'goods' AND d.status = 'open')
          ON CONFLICT DO NOTHING;
        END IF;
        v_carry_total := v_carry_total + v_short;$q$;
  v_b := $q$        v_carry_total := v_carry_total + v_short;$q$;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 B5b: the kill-switch carry insert appears % times, not once; nothing has been changed', v_n;
  END IF;
  v_def := replace(v_def, v_a, v_b);

  v_a := $q$        PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, 0, 0);$q$;
  -- The accumulation line is NOT part of this replacement. The replacement above already left
  -- exactly one of them in place when it removed the 1286 insert block, so repeating it here
  -- counted the carried difference twice in everything that reads v_carry_total - the captain's
  -- notification text and its 'carried' payload - while every row written stayed correct.
  v_b := $q$        -- The carry is not written here any more: this call mints its id and hands it over
        -- with the amount, the primitive writes the carry, settles the row and then proves the row
        -- it named is there, open, on this order and holding v_short.
        PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, 0, 0,
          '{"kind":"carried"}'::jsonb, gen_random_uuid(), v_short);$q$;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 B5b: the kill-switch settlement appears % times, not once; nothing has been changed', v_n;
  END IF;
  v_def := replace(v_def, v_a, v_b);
  EXECUTE v_def;

  -- The guarantee payout must not hand the primitive a resolution for a difference of zero. Read
  -- back rather than assumed, because the anchor above is a string replacement and the file it
  -- lands in is not the one this migration owns.
  DECLARE v_gp text := pg_get_functiondef('public.admin_settle_from_insurance(uuid,text)'::regprocedure);
  BEGIN
    IF position('{"kind":"insurance"}' in v_gp) > 0 THEN
      RAISE EXCEPTION '1289 B4 postcheck: the guarantee payout still passes an insurance resolution, which asks the primitive to back a difference of zero';
    END IF;
    IF position('{"kind":"merchant_borne"}' in v_gp) = 0 THEN
      RAISE EXCEPTION '1289 B4 postcheck: the guarantee payout no longer attributes the excess it makes the merchant bear';
    END IF;
    IF position('SETTLE_RESOLUTION_WITHOUT_SHORTFALL' in pg_get_functiondef('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric,jsonb,uuid,numeric)'::regprocedure)) = 0 THEN
      RAISE EXCEPTION '1289 postcheck: the primitive does not refuse a resolution with no shortfall to attribute';
    END IF;
  END;

  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('''{"kind":"carried"}''::jsonb, gen_random_uuid(), v_short' in v_def) = 0 THEN
    RAISE EXCEPTION '1289 B5b postcheck: the kill-switch branch does not hand the primitive a carry id and the amount that row must hold';
  END IF;
  -- 1286's marker has to survive the move: the carry this branch writes is the row the delivery
  -- code must refuse, and carried_at is what says so. Checked by column name rather than by the
  -- closing parenthesis that used to follow it, because the insert now also sets the carry's
  -- identity column and the list no longer ends there.
  IF (length(v_def) - length(replace(v_def, 'v_carry_total := v_carry_total + v_short', '')))
       / length('v_carry_total := v_carry_total + v_short') <> 1 THEN
    RAISE EXCEPTION '1289 B5b postcheck: the kill-switch branch accumulates the carried total % times, not once; the captain is told a number that is not what the branch carried',
      (length(v_def) - length(replace(v_def, 'v_carry_total := v_carry_total + v_short', '')))
        / length('v_carry_total := v_carry_total + v_short');
  END IF;

  -- (6) merchant_stop_remittance, cash mode. The merchant is declaring that the difference was
  -- handed to him in cash at the door: the row settled for the full amount, and the captain handed
  -- over less. That declaration gets the record admin_waive_obligation's shape has: a named actor,
  -- a required reason (p_reason is already required by this function), and a durable audit row.
  v_def := pg_get_functiondef('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'::regprocedure);
  v_a := $q$  ob public.driver_obligations%ROWTYPE; v_m uuid; v_short numeric;$q$;
  v_b := $q$  ob public.driver_obligations%ROWTYPE; v_m uuid; v_short numeric; v_audit uuid;$q$;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 B6: the merchant_stop_remittance declaration appears % times, not once; nothing has been changed', v_n;
  END IF;
  v_def := replace(v_def, v_a, v_b);

  v_a := $q$    PERFORM public._749_settle_obligation(ob.id, 'stop_remittance_cash', round(p_actual_amount, 2), ob.amount, v_short, v_short);$q$;
  v_b := $q$    v_audit := public.log_admin_action('OBLIGATION_SHORTFALL_CASH_AT_DOOR', 'driver_obligation',
      ob.id::text, NULL,
      jsonb_build_object('shortfall', v_short, 'received_now', round(p_actual_amount, 2), 'settled_amount', ob.amount),
      p_reason, 'GLOBAL');
    PERFORM public._749_settle_obligation(ob.id, 'stop_remittance_cash', round(p_actual_amount, 2), ob.amount, v_short, v_short,
      jsonb_build_object('kind', 'cash_declared', 'audit_id', v_audit));$q$;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 B6: the cash-mode settlement appears % times, not once; nothing has been changed', v_n;
  END IF;
  v_def := replace(v_def, v_a, v_b);

  v_a := $q$    PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', round(p_actual_amount, 2), round(p_actual_amount, 2), v_short, 0);$q$;
  v_b := $q$    PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', round(p_actual_amount, 2), round(p_actual_amount, 2), v_short, 0,
      CASE WHEN v_excess > 0 THEN '{"kind":"merchant_borne"}'::jsonb ELSE '{"kind":"insurance"}'::jsonb END);$q$;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 B6: the insurance-mode settlement appears % times, not once; nothing has been changed', v_n;
  END IF;
  EXECUTE replace(v_def, v_a, v_b);

  v_def := pg_get_functiondef('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'::regprocedure);
  IF position('OBLIGATION_SHORTFALL_CASH_AT_DOOR' in v_def) = 0 THEN
    RAISE EXCEPTION '1289 B6 postcheck: cash mode still settles the full amount with no record of the declaration';
  END IF;
END
$callers1289$;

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
