-- 770 — a POS sale charges the merchant's commission wallet (item 7).
--
-- The owner's model: the platform's commission on a sale is money the
-- merchant owes, and it leaves his prepaid wallet. Orders already do this
-- at delivery (_direct_commission_post, 533). Till sales did not: a
-- pos_sales row recorded the commission in platform_commissions and
-- stopped there, so a merchant could sell all day and his wallet never
-- moved.
--
-- Where the debit hangs
-- ---------------------
-- One trigger on public.platform_commissions, not one call per RPC. Every
-- POS commission row, whatever wrote it, passes through that table:
--   * pos_create_sale (the merchant app / Windows till, 693)
--   * cashier_sync_push (the offline outbox, 631)
--   * admin_backfill_missing_commissions (596/607, a sale that was
--     recorded before any rate existed)
-- Hooking the row keeps one code path and needs no rewrite of any of
-- those three (the two big ones are 7k and 20k characters, and prod's
-- installed bodies are not byte-identical to the migration files, so
-- re-emitting them would quietly overwrite whatever else differs).
--
-- It also keeps 596/607's safety net intact: when no rule matches, those
-- paths record NO commission row and flag the sale. No row, no debit —
-- the flag still means "nothing charged yet, backfill me".
--
-- A backfill is a charge, deliberately
-- ------------------------------------
-- Because the debit hangs on the row, an admin who runs
-- admin_backfill_missing_commissions charges the merchant for a sale that
-- was recorded earlier. That is intended: running the backfill is an
-- explicit admin action against named sales, not something this migration
-- does on its own. The trigger itself never reaches back in time - it only
-- ever sees the row being inserted, and nothing here touches a sale that
-- already carries a commission row. What changes is that a backfilled sale
-- now says so: the commission row records priced_late/priced_at, and the
-- wallet line reads "commission priced late, after the sale was recorded".
-- A merchant who can explain a charge does not dispute it. And a sale the
-- resolver cannot price is skipped and listed in the run's result, with the
-- reason, instead of aborting a backfill over many sales.
--
-- Voiding a sale
-- --------------
-- _pos_void_core sets the commission row's status to 'reversed', and sets the
-- sale itself to 'voided'. Either one credits the merchant back through the
-- same helper: the commission transition covers the normal void, and the
-- sale transition covers the case where the commission row had already been
-- settled and _pos_void_core therefore never touches it (it only reverses
-- rows still in 'computed'), which would otherwise leave the debit in the
-- wallet on a sale the merchant voided. The credit is what the debit took
-- (the ledger row is the truth for what was charged, not the commission
-- row's current figure), and a sale that was never charged is never credited.
-- The (pos_sale_id, kind) key allows one reversal row per sale, so the two
-- events cannot credit twice.
--
-- Ledger key
-- ----------
-- The ledger is keyed (order_id, kind) for orders. A till sale has no
-- order, so it gets its own key: merchant_commission_ledger.pos_sale_id
-- with a partial unique index, and kinds 'commission' /
-- 'commission_reversal' reused (a till commission IS a commission; the
-- statement tells them apart by which key is set). order_id stays NULL
-- for these rows.
--
-- One owner for _mwallet_post
-- ---------------------------
-- 749 also patches _mwallet_post (P-MWALLET2: it snapshots the merchant's
-- grace hours at the start of a negative episode). This migration therefore
-- does NOT re-emit that function: it anchor-patches the installed body in
-- place to carry the sale key, so whatever 749 put there survives, and then
-- drops the old 6-argument signature so exactly one _mwallet_post remains.
-- After both land, 770 owns _mwallet_post: patch
-- _mwallet_post(uuid, text, numeric, uuid, text, uuid, uuid). The 6-argument
-- signature no longer exists, and a 6-argument call resolves to the 7-argument
-- one through the trailing default, so existing callers are untouched.
--
-- Order of application: 749, then 770. Nothing here requires 749 to apply:
-- the backfill patch checks for _resolve_commission_rate and falls back to
-- the 590 source when 749 is not in the database yet, so 770 and its test
-- pass on their own branch. With 749 present the three-level resolver is
-- used. The order still matters in the other direction, and fails loudly:
-- 749's P-MWALLET2 patch looks _mwallet_post up by the 6-argument signature,
-- which 770 removes, so 749 applied after 770 aborts instead of quietly
-- dropping the grace snapshot.
--
-- No top-level BEGIN/COMMIT.

-- ─── 1. the ledger learns a second key ───────────────────────────────────
ALTER TABLE public.merchant_commission_ledger
  ADD COLUMN IF NOT EXISTS pos_sale_id uuid;

CREATE UNIQUE INDEX IF NOT EXISTS merchant_commission_ledger_pos_sale_kind_uidx
  ON public.merchant_commission_ledger (pos_sale_id, kind)
  WHERE pos_sale_id IS NOT NULL;

-- The old shape said: a commission row must carry an order. A till sale
-- has no order, so the reference check now accepts either key. Dropped by
-- definition, not by a guessed constraint name.
DO $chk$
DECLARE c record;
BEGIN
  FOR c IN
    SELECT conname FROM pg_constraint
     WHERE conrelid = 'public.merchant_commission_ledger'::regclass
       AND contype = 'c'
       AND pg_get_constraintdef(oid) LIKE '%order_id IS NOT NULL%'
  LOOP
    EXECUTE format('ALTER TABLE public.merchant_commission_ledger DROP CONSTRAINT %I', c.conname);
  END LOOP;
END
$chk$;

ALTER TABLE public.merchant_commission_ledger
  DROP CONSTRAINT IF EXISTS merchant_commission_ledger_reference_check;
ALTER TABLE public.merchant_commission_ledger
  ADD CONSTRAINT merchant_commission_ledger_reference_check
  CHECK (kind IN ('topup', 'adjust')
         OR order_id IS NOT NULL
         OR pos_sale_id IS NOT NULL);

-- ─── 2. the wallet takes a sale key, without losing what 749 put there ───
DO $mwallet$
DECLARE
  v_def text;
  v_new text;
  v_n   integer;
  v_a1 constant text := $q$p_order uuid, p_reason text, p_actor uuid)$q$;
  v_r1 constant text := $q$p_order uuid, p_reason text, p_actor uuid, p_pos_sale uuid DEFAULT NULL)$q$;
  v_a2 constant text := $q$(merchant_id, kind, order_id, amount, balance_after, reason, actor_id)$q$;
  v_r2 constant text := $q$(merchant_id, kind, order_id, pos_sale_id, amount, balance_after, reason, actor_id)$q$;
  v_a3 constant text := $q$VALUES (p_merchant, p_kind, p_order, p_amount, v_new, p_reason, p_actor)$q$;
  v_r3 constant text := $q$VALUES (p_merchant, p_kind, p_order, p_pos_sale, p_amount, v_new, p_reason, p_actor)$q$;
  v_a4 constant text := $q$ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING$q$;
  v_r4 constant text := $q$ON CONFLICT DO NOTHING$q$;
BEGIN
  v_def := pg_get_functiondef('public._mwallet_post(uuid, text, numeric, uuid, text, uuid)'::regprocedure);
  v_new := v_def;

  v_n := (length(v_new) - length(replace(v_new, v_a1, ''))) / length(v_a1);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '770: _mwallet_post signature anchor not found exactly once (body drifted)';
  END IF;
  v_new := replace(v_new, v_a1, v_r1);

  v_n := (length(v_new) - length(replace(v_new, v_a2, ''))) / length(v_a2);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '770: _mwallet_post ledger column anchor not found exactly once (body drifted)';
  END IF;
  v_new := replace(v_new, v_a2, v_r2);

  v_n := (length(v_new) - length(replace(v_new, v_a3, ''))) / length(v_a3);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '770: _mwallet_post ledger values anchor not found exactly once (body drifted)';
  END IF;
  v_new := replace(v_new, v_a3, v_r3);

  v_n := (length(v_new) - length(replace(v_new, v_a4, ''))) / length(v_a4);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '770: _mwallet_post conflict anchor not found exactly once (body drifted)';
  END IF;
  v_new := replace(v_new, v_a4, v_r4);

  -- Everything else in the body, including 749's grace snapshot, is carried
  -- over untouched. The new signature makes this a second function until the
  -- old one is dropped below, so no caller is ever without one.
  EXECUTE v_new;
  REVOKE ALL ON FUNCTION public._mwallet_post(uuid, text, numeric, uuid, text, uuid, uuid)
    FROM PUBLIC, anon, authenticated;
  DROP FUNCTION public._mwallet_post(uuid, text, numeric, uuid, text, uuid);

  IF position('grace_hours_at_start' in pg_get_functiondef('public._mwallet_post(uuid, text, numeric, uuid, text, uuid, uuid)'::regprocedure)) = 0
     AND EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'merchant_commission_accounts'
                    AND column_name = 'grace_hours_at_start') THEN
    RAISE EXCEPTION '770: the rewrite dropped 749''s grace snapshot from _mwallet_post';
  END IF;
END
$mwallet$;

-- ─── 3. the debit and its reversal ───────────────────────────────────────
CREATE OR REPLACE FUNCTION public._pos_commission_debit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
  v_actor    uuid;
  v_sale_created timestamptz;
  v_reason   text;
BEGIN
  IF NEW.reference_type IS DISTINCT FROM 'pos_sale' THEN RETURN NEW; END IF;
  IF NEW.status IS DISTINCT FROM 'computed' THEN RETURN NEW; END IF;
  IF COALESCE(NEW.commission_amount, 0) <= 0 THEN RETURN NEW; END IF;

  SELECT s.merchant_id, s.cashier_user_id, s.created_at
    INTO v_merchant, v_actor, v_sale_created
    FROM public.pos_sales s WHERE s.id = NEW.reference_id;
  IF v_merchant IS NULL THEN RETURN NEW; END IF;

  -- The statement line says which sale, when it happened, and says plainly
  -- when the charge is being priced well after the sale.
  v_reason := 'pos sale ' || left(NEW.reference_id::text, 8)
              || ' of ' || to_char(COALESCE(v_sale_created, now()), 'YYYY-MM-DD');
  IF COALESCE(v_sale_created, now()) < now() - interval '1 hour' THEN
    v_reason := v_reason || ' (commission priced late, after the sale was recorded)';
  END IF;

  PERFORM public._mwallet_post(
    v_merchant, 'commission', -NEW.commission_amount, NULL, v_reason, v_actor,
    NEW.reference_id);

  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._pos_commission_debit() FROM PUBLIC, anon, authenticated;

-- The credit side is one helper, reached from two events: the commission row
-- going to 'reversed' (the normal void), and the sale going to 'voided'
-- (which _pos_void_core always does, even when it leaves the commission row
-- alone because that row is no longer 'computed').
--
-- Why both: _pos_void_core updates platform_commissions only WHERE
-- status = 'computed' (442). A POS commission that reached 'settled' before
-- the void never gets a 'reversed' transition - finalize_driver_earnings
-- settles commission rows, and a merchant owner who also has a drivers row is
-- enough for that to happen - so a trigger on that transition alone would
-- leave the merchant's commission debit in the wallet on a sale he voided.
-- The sale's own status change is the event that always happens.
--
-- Crediting twice is impossible: the (pos_sale_id, kind) key allows one
-- commission_reversal row per sale and the helper returns early when it
-- already exists, so the order inside _pos_void_core (commission first, sale
-- second) credits once.
CREATE OR REPLACE FUNCTION public._pos_sale_credit_back(p_sale uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
  v_actor    uuid;
  v_charged  numeric;
BEGIN
  IF p_sale IS NULL THEN RETURN; END IF;

  -- Give back exactly what was taken, and nothing when nothing was taken. The
  -- ledger row is the record of the charge; the commission row's figure is
  -- only what it should have been.
  SELECT -l.amount INTO v_charged
    FROM public.merchant_commission_ledger l
   WHERE l.pos_sale_id = p_sale AND l.kind = 'commission';
  IF v_charged IS NULL OR v_charged <= 0 THEN RETURN; END IF;

  -- Already credited by the other event, or by a retried void.
  IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger l
              WHERE l.pos_sale_id = p_sale AND l.kind = 'commission_reversal') THEN
    RETURN;
  END IF;

  SELECT s.merchant_id, s.cashier_user_id
    INTO v_merchant, v_actor
    FROM public.pos_sales s WHERE s.id = p_sale;
  IF v_merchant IS NULL THEN RETURN; END IF;

  PERFORM public._mwallet_post(
    v_merchant, 'commission_reversal', v_charged, NULL,
    'pos sale voided ' || left(p_sale::text, 8)
      || ' : credited the ' || v_charged::text || ' that was charged',
    v_actor, p_sale);
END;
$function$;
REVOKE ALL ON FUNCTION public._pos_sale_credit_back(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._pos_commission_reverse()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF NEW.reference_type IS DISTINCT FROM 'pos_sale' THEN RETURN NEW; END IF;
  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN RETURN NEW; END IF;
  IF NEW.status IS DISTINCT FROM 'reversed' THEN RETURN NEW; END IF;
  PERFORM public._pos_sale_credit_back(NEW.reference_id);
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._pos_commission_reverse() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._pos_sale_void_credit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  PERFORM public._pos_sale_credit_back(NEW.id);
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._pos_sale_void_credit() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS platform_commissions_a_pos_debit ON public.platform_commissions;
CREATE TRIGGER platform_commissions_a_pos_debit
  AFTER INSERT ON public.platform_commissions
  FOR EACH ROW EXECUTE FUNCTION public._pos_commission_debit();

DROP TRIGGER IF EXISTS platform_commissions_a_pos_reverse ON public.platform_commissions;
CREATE TRIGGER platform_commissions_a_pos_reverse
  AFTER UPDATE OF status ON public.platform_commissions
  FOR EACH ROW EXECUTE FUNCTION public._pos_commission_reverse();

-- The sale's own void, which happens whether or not the commission row moved.
DROP TRIGGER IF EXISTS pos_sales_a_void_credit ON public.pos_sales;
CREATE TRIGGER pos_sales_a_void_credit
  AFTER UPDATE OF status ON public.pos_sales
  FOR EACH ROW
  WHEN (NEW.status = 'voided' AND OLD.status IS DISTINCT FROM 'voided')
  EXECUTE FUNCTION public._pos_sale_void_credit();

-- ─── 4. a charge the merchant can explain ────────────────────────────────
-- A sale the till could not price records no commission row and is flagged
-- COMMISSION_MISSING. It is charged later, when an admin runs
-- admin_backfill_missing_commissions (607). Two things were wrong with that
-- charge: it resolved the rate with the 590 single source, so a governorate or
-- per-merchant rule never reached it, and nothing said the charge was late, so
-- the merchant's statement showed a commission with no explanation.
--
-- A third thing changes here: 749's resolver RAISES when no platform rate
-- exists, where the 590 source returned NULL and the sale was listed as still
-- missing. An admin running a backfill over a hundred sales must not lose the
-- whole run over one of them, so this patch catches that raise for the sale it
-- happens on, skips it, lists it in the RPC's no_platform_rate array with the
-- reason, and carries on with the rest. The resolver keeps raising: that is
-- right for a single priced sale, and the backfill is the caller choosing to
-- continue.
DO $late$
DECLARE
  v_def text;
  v_a1 constant text := $q$ v_unattributed jsonb := '[]'::jsonb;$q$;
  v_r1 constant text := $q$ v_unattributed jsonb := '[]'::jsonb;
 v_no_rate jsonb := '[]'::jsonb;
 v_rate_failed boolean := false;$q$;
  v_a2 constant text := $q$ v_rate := public.get_commission_rate('merchant', v_merchant.type, v_merchant.owner_user_id);$q$;
  v_r2 constant text := $q$ -- 770: the same three-level resolver the delivery path uses (749), so a
 -- governorate or per-merchant rule reaches a backfilled sale too. That
 -- resolver lives in 749; on a database that has not got 749 yet, this falls
 -- back to the 590 source the backfill used before, which returns NULL
 -- instead of raising. So 770 applies and its test passes on its own branch,
 -- and the better resolver takes over as soon as 749 is in.
 --
 -- The resolver raises when no platform rate exists. One sale without a rate
 -- must not lose a run over a hundred, so it is skipped and reported.
 v_rate_failed := false;
 BEGIN
  IF to_regprocedure('public._resolve_commission_rate(text, uuid, uuid)') IS NULL THEN
   v_rate := public.get_commission_rate('merchant', v_merchant.type, v_merchant.owner_user_id);
  ELSE
   v_rate := public._resolve_commission_rate('merchant', v_sale.merchant_id,
   public._merchant_region(v_sale.merchant_id));
  END IF;
 EXCEPTION WHEN raise_exception THEN
  v_rate_failed := true;
  v_no_rate := v_no_rate || jsonb_build_object('sale_id', v_sale.id, 'reason', SQLERRM);
 END;
 IF v_rate_failed THEN
  CONTINUE;
 END IF;$q$;
  v_a3 constant text := $q$'rate', v_rate, 'commission', v_comm),$q$;
  v_r3 constant text := $q$'rate', v_rate, 'commission', v_comm, 'priced_late', true, 'priced_at', now()),$q$;
  v_a4 constant text := $q$ 'skipped_void', v_void, 'unattributed', v_unattributed);$q$;
  v_r4 constant text := $q$ 'skipped_void', v_void, 'unattributed', v_unattributed,
 'no_platform_rate', v_no_rate);$q$;
BEGIN
  v_def := pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure);
  IF position('no_platform_rate' in v_def) > 0 THEN
    RAISE NOTICE '770: backfill already carries the late-pricing record and the no-rate skip';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
      RAISE EXCEPTION '770: backfill declare anchor not found exactly once (body drifted)';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
      RAISE EXCEPTION '770: backfill rate anchor not found exactly once (body drifted)';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
      RAISE EXCEPTION '770: backfill audit anchor not found exactly once (body drifted)';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a4, ''))) / length(v_a4) <> 1 THEN
      RAISE EXCEPTION '770: backfill return anchor not found exactly once (body drifted)';
    END IF;
    v_def := replace(v_def, v_a1, v_r1);
    v_def := replace(v_def, v_a2, v_r2);
    v_def := replace(v_def, v_a3, v_r3);
    v_def := replace(v_def, v_a4, v_r4);
    EXECUTE v_def;
    IF position('priced_late' in pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure)) = 0
       OR position('no_platform_rate' in pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure)) = 0 THEN
      RAISE EXCEPTION '770 postcheck: the backfill still prices silently or still aborts on a missing rate';
    END IF;
  END IF;
END
$late$;

-- ─── 5. the merchant's statement names the sale ──────────────────────────
-- A till charge and its refund carry no order id, so merchant_wallet_status
-- (535) serialized a null order_ref and the merchant's statement showed a
-- wallet line with nothing tying it to a sale. The statement now falls back to
-- the sale key and also returns the line's reason, which is where "commission
-- priced late" lives. Additive: order lines keep their order_ref exactly, and
-- the client already renders order_ref.
DO $stmt$
DECLARE
  v_def text;
  v_a1 constant text := $q$ 'ledger', COALESCE((SELECT jsonb_agg(jsonb_build_object('kind', kind, 'order_ref', left(order_id::text, 8),$q$;
  v_r1 constant text := $q$ 'ledger', COALESCE((SELECT jsonb_agg(jsonb_build_object('kind', kind, 'order_ref', left(COALESCE(order_id, pos_sale_id)::text, 8), 'reason', reason,$q$;
BEGIN
  v_def := pg_get_functiondef('public.merchant_wallet_status(uuid)'::regprocedure);
  IF position('pos_sale_id' in v_def) > 0 THEN
    RAISE NOTICE '770: the merchant statement already names the sale';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
      RAISE EXCEPTION '770: merchant_wallet_status ledger anchor not found exactly once (body drifted)';
    END IF;
    v_def := replace(v_def, v_a1, v_r1);
    EXECUTE v_def;
  END IF;
END
$stmt$;

-- ─── 6. postchecks ───────────────────────────────────────────────────────
DO $post$
DECLARE v_n int;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'merchant_commission_ledger'
       AND column_name = 'pos_sale_id') THEN
    RAISE EXCEPTION '770 postcheck: merchant_commission_ledger.pos_sale_id is missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_indexes
     WHERE schemaname = 'public' AND indexname = 'merchant_commission_ledger_pos_sale_kind_uidx') THEN
    RAISE EXCEPTION '770 postcheck: the (pos_sale_id, kind) unique index is missing';
  END IF;

  SELECT count(*) INTO v_n FROM pg_trigger
   WHERE tgrelid = 'public.platform_commissions'::regclass
     AND tgname IN ('platform_commissions_a_pos_debit', 'platform_commissions_a_pos_reverse')
     AND NOT tgisinternal AND tgenabled = 'O';
  IF v_n <> 2 THEN
    RAISE EXCEPTION '770 postcheck: expected 2 enabled triggers on platform_commissions, found %', v_n;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.pos_sales'::regclass
                    AND tgname = 'pos_sales_a_void_credit'
                    AND NOT tgisinternal AND tgenabled = 'O') THEN
    RAISE EXCEPTION '770 postcheck: the sale-void credit trigger is missing';
  END IF;
  IF to_regprocedure('public._pos_sale_credit_back(uuid)') IS NULL THEN
    RAISE EXCEPTION '770 postcheck: _pos_sale_credit_back is missing';
  END IF;

  -- A void must be able to credit a commission row that was already settled,
  -- which is what the sale-level trigger is for.
  IF position('pos_sale_id' in pg_get_functiondef('public.merchant_wallet_status(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '770 postcheck: the merchant statement still hides the sale reference';
  END IF;

  -- One owner: the old signature is gone, the new one exists, and existing
  -- 6-argument callers still resolve to it through the trailing default.
  IF to_regprocedure('public._mwallet_post(uuid, text, numeric, uuid, text, uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '770 postcheck: the 6-argument _mwallet_post survived';
  END IF;
  IF to_regprocedure('public._mwallet_post(uuid, text, numeric, uuid, text, uuid, uuid)') IS NULL THEN
    RAISE EXCEPTION '770 postcheck: _mwallet_post does not carry the sale key';
  END IF;

  -- The reference check must accept a row that carries only a sale key.
  -- The probe row is rolled back by the raise below; a check_violation here
  -- means the old "commission needs an order" rule is still in force.
  BEGIN
    INSERT INTO public.merchant_commission_ledger
      (merchant_id, kind, order_id, pos_sale_id, amount, balance_after, reason)
    VALUES (gen_random_uuid(), 'commission', NULL, gen_random_uuid(), -1, -1, '770 postcheck');
    RAISE EXCEPTION '770 postcheck probe passed' USING ERRCODE = 'P0001';
  EXCEPTION
    WHEN check_violation THEN
      RAISE EXCEPTION '770 postcheck: the ledger still refuses a commission row keyed only by a sale';
    WHEN OTHERS THEN
      IF SQLERRM <> '770 postcheck probe passed' THEN RAISE; END IF;
  END;
END
$post$;
