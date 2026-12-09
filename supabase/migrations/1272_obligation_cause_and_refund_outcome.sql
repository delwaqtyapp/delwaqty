-- 1272_obligation_cause_and_refund_outcome.sql
--
-- A refunded order resolves its captain's carried shortfall by why it was refunded,
-- and the reminder stops reading like an ordinary unpaid debt.
--
-- THE FINDING. 1256 carries the merchant's shortfall as an open goods obligation on
-- the captain (driver_obligations, kind = 'goods'). The row has no expiry and no
-- reversal: the refund path never touches driver_obligations at all. So a refunded
-- order leaves the captain owing cash on a sale the customer already got back, and
-- 1237's sweep keeps reminding him for it - its both arms filter `WHERE o.status =
-- 'open'` - while the dispatch gate keeps counting it in the open-obligation sums at
-- 000_baseline.sql:1585 and :3245. 1256's own header states this limitation rather
-- than hiding it; this file is the follow-up it asks for.
--
-- WHY THE OUTCOME CANNOT BE DERIVED FROM THE REFUND. The only reason the refund path
-- carries is refund_requests.reason_code, a six-value customer-complaint vocabulary
-- (missing_item, wrong_item, quality, late, damaged, other) that says what the
-- customer found wrong with the goods, not who is at fault. It cannot express "the
-- customer refused at the door" or "the captain never delivered": both would land in
-- 'other'. A rule written on it would be reading 'other' and deciding whether a
-- captain owes money. So the cause is recorded where it is known, by the party that
-- knows it, and the refund only looks it up.
--
-- THE THREE OUTCOMES, and they are not one question:
--   1. The customer refused at the door, or was not there, after the captain
--      collected. The captain did the job. 849 records exactly this and nothing else:
--      it inserts a delivery_incidents row with kind = 'customer_refused'. Cause
--      becomes 'customer_refused', and a refund WAIVES the obligation.
--   2. The captain never delivered, or lost or damaged the goods. The debt is real.
--      Every goods obligation born from a settlement is for goods that left the shop,
--      which is what cause = 'delivered' records, and a refund LEAVES IT OWING.
--   3. The shop could not fulfil. This is a DECISION THAT THE CASE HAS NO ROW, not an
--      omission of a case: a goods obligation is born from a settlement, a settlement
--      means the goods left the shop, and an order the shop could not fulfil never
--      settles. No settlement, no cash collected, no obligation to resolve. A third
--      cause value nothing can write would exist only to make the enum look complete,
--      and the first thing that would happen is someone resolving on it because it is
--      there.
--   One path belongs in 2 rather than 3 and is worth naming: a delivered order later
--   refunded because the shop could not fulfil. It lands as cause 'delivered', the
--   refund leaves it owing, and someone looks at it. The goods left the shop and the
--   captain carried them, so the conservative answer is the right one - a trigger that
--   quietly waived it would be deciding a fact it does not have.
--
-- UNKNOWN IS NOT A GUESS. Rows that exist today have no cause and cannot get one
-- honestly, so they are left NULL, and NULL means "leave the obligation exactly as it
-- is": no waiver, no settlement change, no new reminder wording. An admin can still
-- waive an individual row by hand with admin_waive_obligation (000_baseline.sql:4826),
-- which is why the conservative default is safe. Nothing here backfills.
--
-- WHY delivery_incidents.status IS IGNORED. Nothing in the tree ever writes status,
-- resolution or resolved_at on delivery_incidents, so the table is append-only in
-- practice: a refusal reported in error has no undo, and the default reads it as a fact
-- about the order for every goods obligation born after it. That is a decision, not an
-- oversight. Trusting a resolution that nothing sets would mean the cause silently stops
-- being recorded the day someone starts setting it, which is the worse failure; a refusal
-- that needs correcting is corrected by a human, and admin_waive_obligation
-- (000_baseline.sql:4826) already exists for exactly that.
--
-- THE REMINDER IS PART OF THIS FILE. 1237 sends two fixed texts with only the amount
-- and currency interpolated, so a refunded order's reminder reads word for word like
-- an ordinary unpaid one and reads as the platform billing the captain twice. The
-- overdue arm now says, for any obligation whose order was refunded and whose cause is
-- recorded, that the customer was refunded and why the amount is still on the captain -
-- in two sentences, because the fact differs. For cause = 'delivered' the goods left
-- with the captain and nobody paid the merchant for them. For cause =
-- 'customer_refused' the goods went back to the merchant, so saying they left with him
-- would be false in the one message a merchant reads while being told they owe money.
-- The ordinary text is unchanged for ordinary obligations, and unchanged for unknown
-- causes.
--
-- WHY THE SENTENCE KEYS ON THE REFUND AND NOT ON THE CAUSE. The two triggers here meet
-- in one order only. The refund trigger fires on the payment_status transition and
-- waives rows that already carry 'customer_refused'; the incident trigger sets the cause
-- on rows that already exist. So a refund recorded before the captain's refusal leaves
-- the row open with a refund behind it and the refusal stamped on afterwards, and
-- nothing in this file waives it. That gap is a rule this file does not close: closing
-- it would make the two triggers depend on each other's sequence, and statement order
-- inside one function is not something a trigger enforces. What this file must not do is
-- bill the captain for a delivery the customer refused, so the reminder sentence keys on
-- the refund and a recorded cause, and the row reaches a human with the right words
-- instead of the ordinary pay-it text.
--
-- WHAT THIS DOES NOT DO. It does not touch accounts, wallets, ledgers or the settle
-- itself. It writes one column, one status transition on one row, and one sentence in
-- one notification.
--
-- Rollback: supabase/rollback/1272_obligation_cause_and_refund_outcome_rollback.sql
-- DEPENDENCIES.txt: 1272 requires 1256 1237 (it adds a column the first creates rows
-- for, and replaces the sweep body the second installs).

-- ── the column ────────────────────────────────────────────────────────────
ALTER TABLE public.driver_obligations ADD COLUMN IF NOT EXISTS cause text;

ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_cause_check;
ALTER TABLE public.driver_obligations
  ADD CONSTRAINT driver_obligations_cause_check
  CHECK (cause IS NULL OR cause IN ('delivered', 'customer_refused'));

COMMENT ON COLUMN public.driver_obligations.cause IS
  'Why this obligation exists, recorded by the party that knows. delivered = the goods left the shop with the captain. customer_refused = the captain reported the customer refused the delivery (849). NULL = unknown, and nothing resolves on unknown.';

-- ── the cause at creation ─────────────────────────────────────────────────
-- A goods obligation on an order is born from a settlement, and a settlement means
-- the goods left the shop. That is the default, not the rule. The rule is that the
-- cause is a fact about the ORDER, resolved when the row is born, because the row is
-- not always born while the door is still open.
--
-- 1256 carries a stop-remittance shortfall as a NEW goods obligation on the same order
-- (1256:173), inserted with no cause in its column list. That row is created later
-- than the captain's refusal report in the path that matters, and an AFTER INSERT
-- trigger on delivery_incidents only reaches obligations that existed at that
-- instant. A blanket 'delivered' default would leave the carried row born delivered,
-- the waiver would never match it, and the reminder would then tell the captain the
-- goods left with him on the delivery the customer refused.
--
-- So the default reads delivery_incidents for the order: a refusal already on record
-- stamps 'customer_refused' at birth, and no refusal means 'delivered'. The cause
-- becomes a fact about the order instead of a race with whichever insert runs first,
-- which is also what makes the order of the merchant's remittance scan and the
-- captain's refusal report irrelevant - a fix that needs that race resolved in its
-- favour is not a fix. 1256 is not touched: its carried row inherits the truth here.
--
-- The other half of the same fact is the AFTER INSERT trigger below, which reaches the
-- obligations that already existed when the refusal is reported. Both orderings are
-- covered, and the test exercises both.
--
-- SECURITY DEFINER, so the lookup answers the same way for whoever inserts the row: a
-- caller whose RLS hides delivery_incidents would otherwise stamp 'delivered' on a
-- refusal it cannot see. Three things bound it.
--
--   The search_path is pinned on the function itself, `public, pg_temp`. A definer
--   function without a pinned path is the classic escalation: a caller who can create
--   objects in a schema earlier on the path can redirect an unqualified name inside the
--   body to their own function. Every name in this body is schema-qualified and the
--   path is fixed.
--
--   It is revoked from PUBLIC, anon and authenticated, and it still runs, because a
--   trigger function is invoked by the trigger mechanism and not by a caller holding
--   EXECUTE. That revoke is deliberate; do not "fix" it.
--
--   It runs as the migration runner's role, which owns both tables (postgres on the
--   deployed database). That is more than this body needs on its own, so reachability
--   is what bounds it: the only roles that can insert into driver_obligations are
--   postgres and service_role (000_baseline.sql:21130-21131), so a merchant or a
--   customer cannot make the trigger fire; the body is fixed at creation; and it reads
--   one boolean about one order and assigns one column on the new row. A dedicated role
--   with SELECT on delivery_incidents alone would be a smaller blast radius and a new
--   role to create, own, grant and drop in the rollback - the wrong trade for one
--   EXISTS read, and this paragraph is the record of the decision.
--
--   The owner is named rather than inherited: the DO block below sets it to the owner of
--   driver_obligations, so it is a stated fact instead of an accident of which role ran
--   the migration, and the postcheck asserts it along with prosecdef, the pinned
--   search_path and the ACL. Those are structural assertions, and they are the only kind
--   available here: the test runs as the owner, so it cannot show the definer doing what
--   this paragraph claims. What it shows is that the shape the claim rests on is still
--   installed.
CREATE OR REPLACE FUNCTION public._obligation_cause_default()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.cause IS NULL AND NEW.kind = 'goods' AND NEW.order_id IS NOT NULL THEN
    IF EXISTS (SELECT 1 FROM public.delivery_incidents di
                WHERE di.order_id = NEW.order_id
                  AND di.kind = 'customer_refused') THEN
      NEW.cause := 'customer_refused';
    ELSE
      NEW.cause := 'delivered';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._obligation_cause_default() FROM PUBLIC, anon, authenticated;

-- The owner is named, not inherited. A new function is owned by whoever applied the
-- migration, and this is the one function in this file whose reach depends on the
-- privilege it runs with, so its privilege is not left to be an accident of which role
-- ran the file. It takes the owner of the table it is a trigger on, and the postcheck
-- asserts that it did.
DO $m1272_owner$
DECLARE v_owner text;
BEGIN
  SELECT pg_get_userbyid(c.relowner) INTO v_owner
    FROM pg_class c WHERE c.oid = 'public.driver_obligations'::regclass;
  EXECUTE format('ALTER FUNCTION public._obligation_cause_default() OWNER TO %I', v_owner);
END
$m1272_owner$;

DROP TRIGGER IF EXISTS driver_obligations_cause_default ON public.driver_obligations;
CREATE TRIGGER driver_obligations_cause_default
  BEFORE INSERT ON public.driver_obligations
  FOR EACH ROW EXECUTE FUNCTION public._obligation_cause_default();

-- 849 records the customer's refusal as a delivery_incidents row with kind =
-- 'customer_refused'. That is the door that knows, so that is where the cause is
-- taken from - this file does not patch 849's body, because the fact is already
-- written down and a body patch is the drift risk.
--
-- The match is on order_id only, deliberately: after a reassignment this stamps every
-- open goods obligation for that order, whichever captain holds it. 907's rule is that
-- the order is the identity of the hold, so the refusal is a fact about the order and
-- not about who happened to be holding it at the moment the report landed. That is a
-- choice, not an accident of the WHERE clause.
CREATE OR REPLACE FUNCTION public._obligation_cause_customer_refused()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  UPDATE public.driver_obligations
     SET cause = 'customer_refused', updated_at = now()
   WHERE order_id = NEW.order_id
     AND kind = 'goods'
     AND status IN ('open', 'disputed');
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._obligation_cause_customer_refused() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS delivery_incidents_cause_customer_refused ON public.delivery_incidents;
CREATE TRIGGER delivery_incidents_cause_customer_refused
  AFTER INSERT ON public.delivery_incidents
  FOR EACH ROW
  WHEN (NEW.kind = 'customer_refused' AND NEW.order_id IS NOT NULL)
  EXECUTE FUNCTION public._obligation_cause_customer_refused();

-- ── the outcome on refund ─────────────────────────────────────────────────
-- payment_status = 'refunded' alone is not evidence that money moved: 1234's cancel
-- sets it even when the credit was skipped (its own todo carries that defect). So the
-- trigger resolves nothing unless the platform actually wrote a refund credit for this
-- order and this customer.
--
-- Two shapes of credit count, and they are the two 1234's _order_refund_credited already
-- counts (1234:85-95): reference_type = 'refund' with reference_id = the ORDER, and
-- reference_type = 'refund_request' with reference_id = the REQUEST id, which is the
-- shape an approved refund request leaves (457:167 sets payment_status = 'refunded' with
-- it). They are not one predicate with a wider list: the second compares against
-- refund_requests.id, not against the order id, so a check that only widened the
-- reference_type list would match nothing on the request path and resolve nothing.
CREATE OR REPLACE FUNCTION public._obligations_on_order_refunded()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.wallet_transactions wt
     WHERE wt.type = 'credit'
       AND wt.user_id = NEW.user_id
       AND (
            (wt.reference_type = 'refund' AND wt.reference_id = NEW.id)
         OR (wt.reference_type = 'refund_request'
             AND wt.reference_id IN (SELECT r.id FROM public.refund_requests r
                                      WHERE r.order_id = NEW.id))
       )
  ) THEN
    RETURN NEW;
  END IF;

  -- Case 1 only. Case 2 ('delivered') keeps owing and is left alone; unknown (NULL)
  -- is left alone; nothing here can see case 3, because those orders never had a
  -- settlement and so never had a goods obligation.
  UPDATE public.driver_obligations
     SET status = 'waived',
         settled_via = 'refund: customer refused the delivery',
         updated_at = now()
   WHERE order_id = NEW.id
     AND kind = 'goods'
     AND status IN ('open', 'disputed')
     AND cause = 'customer_refused';

  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._obligations_on_order_refunded() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS obligations_on_order_refunded ON public.orders;
CREATE TRIGGER obligations_on_order_refunded
  AFTER UPDATE OF payment_status ON public.orders
  FOR EACH ROW
  WHEN (NEW.payment_status = 'refunded' AND OLD.payment_status IS DISTINCT FROM 'refunded')
  EXECUTE FUNCTION public._obligations_on_order_refunded();

-- ── the reminder ──────────────────────────────────────────────────────────
-- 1237's sweep, with the overdue arm made cause-aware. Two anchors, each asserted to
-- appear exactly once, so a body that moved stops this file instead of being silently
-- replaced.
DO $m1272_reminder$
DECLARE
  v_def text; v_md5 text; v_len integer;
  v_a1 constant text := $q$    SELECT o.*, d.user_id AS driver_uid
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.due_at < now() AND o.reminded_overdue_at IS NULL AND d.user_id IS NOT NULL
     FOR UPDATE OF o SKIP LOCKED$q$;
  v_b1 constant text := $q$    SELECT o.*, d.user_id AS driver_uid,
           -- 1272: an obligation that survives a refund is not an ordinary unpaid
           -- debt, and the reminder has to say why he still owes.
           EXISTS (SELECT 1 FROM public.orders od
                    WHERE od.id = o.order_id AND od.payment_status = 'refunded') AS v_order_refunded
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.due_at < now() AND o.reminded_overdue_at IS NULL AND d.user_id IS NOT NULL
     FOR UPDATE OF o SKIP LOCKED$q$;
  v_a2 constant text := $q$            'عدّى ميعاد توريد ' || ob.amount::text || ' ' || ob.currency ||
              '. سددها عشان تفضل قادر تاخد طلبات كاش.',$q$;
  v_b2 constant text := $q$            'عدّى ميعاد توريد ' || ob.amount::text || ' ' || ob.currency ||
              '. سددها عشان تفضل قادر تاخد طلبات كاش.' ||
              -- 1272: keyed on the refund and on the recorded cause, in two branches.
              -- A refund recorded before the captain's refusal leaves the row open
              -- carrying customer_refused, so a sentence keyed on the refund alone has to
              -- cover that row too - and on a refusal the goods went back to the merchant,
              -- not out with the captain, so it cannot be the delivered wording. The
              -- ordinary pay-it text is for rows with no recorded cause: the platform does
              -- not know why that order was refunded and will not pretend it does.
              CASE WHEN ob.v_order_refunded AND ob.cause = 'customer_refused' THEN
                ' الطلب ده اترجع فلوسه للعميل، والبضاعة رجعت للتاجر، فالمبلغ لسه عليك.'
              WHEN ob.v_order_refunded AND ob.cause IS NOT NULL THEN
                ' الطلب ده اترجع فلوسه للعميل، بس البضاعة خرجت معاك ومحدش دفعها للتاجر — عشان كده المبلغ لسه عليك.'
              ELSE '' END,$q$;
BEGIN
  -- The body this file replaces, pinned. 1237 installed it; nothing has rewritten it
  -- since. A mismatch means it moved, and this file will not patch a body it does not
  -- recognise.
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._obligation_reminder_sweep()'::regprocedure;
  IF v_md5 IS DISTINCT FROM '429c234ef450ec6394ca6ffd7b6b68e3' OR v_len IS DISTINCT FROM 1820 THEN
    RAISE EXCEPTION '1272 pins the _obligation_reminder_sweep body at md5 429c234ef450ec6394ca6ffd7b6b68e3 length 1820 (1237); the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;

  v_def := pg_get_functiondef('public._obligation_reminder_sweep()'::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '1272: anchor 1 (the overdue arm of the reminder sweep) does not appear exactly once in the live public._obligation_reminder_sweep(), so this file will not guess at a body it does not recognise';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '1272: anchor 2 (the overdue reminder text) does not appear exactly once in the live public._obligation_reminder_sweep(), so this file will not guess at a body it does not recognise';
  END IF;
  v_def := replace(v_def, v_a1, v_b1);
  v_def := replace(v_def, v_a2, v_b2);
  EXECUTE v_def;
END
$m1272_reminder$;

REVOKE ALL ON FUNCTION public._obligation_reminder_sweep() FROM PUBLIC, anon, authenticated;

-- ── postchecks: each one can fail ─────────────────────────────────────────
DO $m1272_pc$
DECLARE v_src text; v_left integer; v_left_src text; v_left_len integer;
  v_secdef boolean; v_proconfig text[]; v_proowner oid; v_proacl aclitem[];
BEGIN
  -- The column and its check exist.
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'driver_obligations' AND column_name = 'cause') THEN
    RAISE EXCEPTION '1272 postcheck: driver_obligations.cause does not exist';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'driver_obligations_cause_check' AND conrelid = 'public.driver_obligations'::regclass) THEN
    RAISE EXCEPTION '1272 postcheck: driver_obligations_cause_check does not exist';
  END IF;

  -- Nothing was backfilled: a row with no cause stays without one.
  SELECT count(*)::integer INTO v_left FROM public.driver_obligations WHERE cause IS NOT NULL;
  RAISE NOTICE '1272: % obligation(s) carry a cause after this file (0 expected on a database that has not settled since)', v_left;

  -- The reminder body carries both the refund flag and the sentence, and the
  -- ordinary text is still there for every other row.
  v_src := pg_get_functiondef('public._obligation_reminder_sweep()'::regprocedure);
  IF position('v_order_refunded' IN v_src) = 0 THEN
    RAISE EXCEPTION '1272 postcheck: the installed _obligation_reminder_sweep has no refunded-order flag';
  END IF;
  IF position('محدش دفعها للتاجر' IN v_src) = 0 THEN
    RAISE EXCEPTION '1272 postcheck: the installed _obligation_reminder_sweep has no refunded-order sentence';
  END IF;
  IF position('والبضاعة رجعت للتاجر' IN v_src) = 0 THEN
    RAISE EXCEPTION '1272 postcheck: the installed _obligation_reminder_sweep has no returned-goods sentence for a refused delivery, so a refused row would get the delivered wording';
  END IF;
  IF position('سددها عشان تفضل قادر تاخد طلبات كاش' IN v_src) = 0 THEN
    RAISE EXCEPTION '1272 postcheck: the installed _obligation_reminder_sweep lost the ordinary overdue text';
  END IF;

  -- The reminder body this file installs is the body the rollback pins. If the two
  -- disagree about what is installed, the apply goes green and the rollback is
  -- already broken.
  SELECT md5(prosrc), length(prosrc) INTO v_left_src, v_left_len
    FROM pg_proc WHERE oid = 'public._obligation_reminder_sweep()'::regprocedure;
  IF v_left_src IS DISTINCT FROM 'b086f5751546e81883cac371a34cbde6' OR v_left_len IS DISTINCT FROM 3123 THEN
    RAISE EXCEPTION '1272 postcheck: the installed _obligation_reminder_sweep body is md5 % length %, and the rollback pins md5 b086f5751546e81883cac371a34cbde6 length 3123', v_left_src, v_left_len;
  END IF;

  -- The refund trigger exists and fires only on the transition.
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'obligations_on_order_refunded' AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1272 postcheck: obligations_on_order_refunded does not exist';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'delivery_incidents_cause_customer_refused' AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1272 postcheck: delivery_incidents_cause_customer_refused does not exist';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'driver_obligations_cause_default' AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1272 postcheck: driver_obligations_cause_default does not exist';
  END IF;
  -- The default resolves the cause from the order's incidents rather than defaulting
  -- every goods row to 'delivered'. A body that lost that lookup would leave the row
  -- 1256 carries born 'delivered' and never waived, so the apply stops here instead.
  IF position('delivery_incidents' IN pg_get_functiondef('public._obligation_cause_default()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1272 postcheck: _obligation_cause_default does not read delivery_incidents, so a goods obligation born after a refusal would be stamped delivered';
  END IF;

  -- The definer's shape is asserted, not trusted: a rewrite that drops SECURITY DEFINER,
  -- loses the pinned search_path, changes the owner or hands EXECUTE back to a client
  -- role would otherwise apply green. These are structural assertions. The test runs as
  -- the owner, so it cannot show the definer doing what the header claims; what these
  -- show is that the shape the claim rests on is still installed.
  SELECT p.prosecdef, p.proconfig, p.proowner, p.proacl
    INTO v_secdef, v_proconfig, v_proowner, v_proacl
    FROM pg_proc p WHERE p.oid = 'public._obligation_cause_default()'::regprocedure;
  IF v_secdef IS NOT TRUE THEN
    RAISE EXCEPTION '1272 postcheck: _obligation_cause_default is not SECURITY DEFINER, so the refusal lookup would run with the inserting caller''s visibility';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM unnest(COALESCE(v_proconfig, ARRAY[]::text[])) c
                  WHERE c LIKE 'search_path=%%' AND c LIKE '%%public%%' AND c LIKE '%%pg_temp%%') THEN
    RAISE EXCEPTION '1272 postcheck: _obligation_cause_default has no search_path pinned over public and pg_temp (proconfig %)', COALESCE(array_to_string(v_proconfig, ','), 'null');
  END IF;
  IF v_proowner IS DISTINCT FROM (SELECT relowner FROM pg_class WHERE oid = 'public.driver_obligations'::regclass) THEN
    RAISE EXCEPTION '1272 postcheck: _obligation_cause_default is owned by %, and driver_obligations by %; the owner is meant to be the table''s', pg_get_userbyid(v_proowner), pg_get_userbyid((SELECT relowner FROM pg_class WHERE oid = 'public.driver_obligations'::regclass));
  END IF;
  IF EXISTS (SELECT 1 FROM aclexplode(COALESCE(v_proacl, acldefault('f', v_proowner))) a WHERE a.grantee = 0) THEN
    RAISE EXCEPTION '1272 postcheck: PUBLIC still holds a privilege on _obligation_cause_default';
  END IF;
  IF has_function_privilege('anon', 'public._obligation_cause_default()'::regprocedure, 'EXECUTE')
     OR has_function_privilege('authenticated', 'public._obligation_cause_default()'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '1272 postcheck: anon or authenticated can execute _obligation_cause_default';
  END IF;
END
$m1272_pc$;
