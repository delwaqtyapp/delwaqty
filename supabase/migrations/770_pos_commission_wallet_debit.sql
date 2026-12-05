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
--   * pos_create_sale            (the merchant app / Windows till, 693)
--   * cashier_sync_push          (the offline outbox, 631)
--   * admin_backfill_missing_commissions (596/607, a sale that was
--     recorded before any rate existed)
-- Hooking the row keeps one code path and needs no rewrite of any of
-- those three (the two big ones are 7k and 20k characters, and prod's
-- installed bodies are not byte-identical to the migration files, so
-- re-emitting them would quietly overwrite whatever else differs).
--
-- It also keeps 596/607's safety net intact: when no rule matches, those
-- paths record NO commission row and flag the sale. No row, no debit —
-- the flag still means "nothing charged yet, backfill me", and the
-- backfill charges the wallet when it finally records the row.
--
-- Voiding a sale
-- --------------
-- _pos_void_core sets the commission row's status to 'reversed'. A second
-- trigger credits the merchant back, but only when a debit for that sale
-- actually exists, so voiding a sale that was never charged cannot hand
-- the merchant free credit.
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
-- _mwallet_post keeps its signature and behaviour; the posting core moved
-- into _mwallet_post_core so both keys share one implementation.
--
-- No backfill of past sales: charging merchants for sales that were never
-- charged is the owner's decision, not this migration's.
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

-- ─── 2. one posting core, two keys ───────────────────────────────────────
CREATE OR REPLACE FUNCTION public._mwallet_post_core(
  p_merchant uuid, p_kind text, p_amount numeric,
  p_order uuid, p_pos_sale uuid, p_reason text, p_actor uuid)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  a public.merchant_commission_accounts%ROWTYPE;
  v_new numeric; v_buf numeric; v_exists bigint;
BEGIN
  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;
  INSERT INTO public.merchant_commission_accounts (merchant_id) VALUES (p_merchant)
    ON CONFLICT (merchant_id) DO NOTHING;
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant FOR UPDATE;
  -- Idempotent per key and kind. The account row lock above serialises
  -- every posting for this merchant, so the check cannot race itself.
  IF p_pos_sale IS NOT NULL THEN
    SELECT id INTO v_exists FROM public.merchant_commission_ledger
     WHERE merchant_id = p_merchant AND pos_sale_id = p_pos_sale AND kind = p_kind;
  ELSIF p_order IS NOT NULL THEN
    SELECT id INTO v_exists FROM public.merchant_commission_ledger
     WHERE merchant_id = p_merchant AND order_id = p_order AND kind = p_kind;
  END IF;
  IF v_exists IS NOT NULL THEN RETURN NULL; END IF;
  v_new := a.balance + p_amount;
  INSERT INTO public.merchant_commission_ledger
    (merchant_id, kind, order_id, pos_sale_id, amount, balance_after, reason, actor_id)
  VALUES (p_merchant, p_kind, p_order, p_pos_sale, p_amount, v_new, p_reason, p_actor);
  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  UPDATE public.merchant_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()
                            WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,
    locked_at = CASE WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,
    updated_at = now()
  WHERE merchant_id = p_merchant;
  RETURN v_new;
END;
$function$;
REVOKE ALL ON FUNCTION public._mwallet_post_core(uuid, text, numeric, uuid, uuid, text, uuid) FROM PUBLIC, anon, authenticated;

-- Unchanged entry point for every existing caller (533, 604, 616, 749).
CREATE OR REPLACE FUNCTION public._mwallet_post(
  p_merchant uuid, p_kind text, p_amount numeric, p_order uuid, p_reason text, p_actor uuid)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  RETURN public._mwallet_post_core(p_merchant, p_kind, p_amount, p_order, NULL, p_reason, p_actor);
END;
$function$;
REVOKE ALL ON FUNCTION public._mwallet_post(uuid, text, numeric, uuid, text, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._mwallet_post_pos(
  p_merchant uuid, p_kind text, p_amount numeric, p_pos_sale uuid, p_reason text, p_actor uuid)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  RETURN public._mwallet_post_core(p_merchant, p_kind, p_amount, NULL, p_pos_sale, p_reason, p_actor);
END;
$function$;
REVOKE ALL ON FUNCTION public._mwallet_post_pos(uuid, text, numeric, uuid, text, uuid) FROM PUBLIC, anon, authenticated;

-- ─── 3. the debit and its reversal ───────────────────────────────────────
CREATE OR REPLACE FUNCTION public._pos_commission_debit()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_merchant uuid; v_actor uuid;
BEGIN
  IF NEW.reference_type IS DISTINCT FROM 'pos_sale' THEN RETURN NEW; END IF;
  IF NEW.status IS DISTINCT FROM 'computed' THEN RETURN NEW; END IF;
  IF COALESCE(NEW.commission_amount, 0) <= 0 THEN RETURN NEW; END IF;
  SELECT s.merchant_id, s.cashier_user_id INTO v_merchant, v_actor
    FROM public.pos_sales s WHERE s.id = NEW.reference_id;
  IF v_merchant IS NULL THEN RETURN NEW; END IF;
  PERFORM public._mwallet_post_pos(
    v_merchant, 'commission', -NEW.commission_amount, NEW.reference_id,
    'pos sale ' || left(NEW.reference_id::text, 8), v_actor);
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._pos_commission_debit() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._pos_commission_reverse()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_merchant uuid; v_actor uuid;
BEGIN
  IF NEW.reference_type IS DISTINCT FROM 'pos_sale' THEN RETURN NEW; END IF;
  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN RETURN NEW; END IF;
  IF NEW.status IS DISTINCT FROM 'reversed' THEN RETURN NEW; END IF;
  IF COALESCE(NEW.commission_amount, 0) <= 0 THEN RETURN NEW; END IF;
  -- Only give back what was taken: a sale voided without ever being
  -- charged (no rule at the time, or sold before 770) must not credit.
  IF NOT EXISTS (
    SELECT 1 FROM public.merchant_commission_ledger l
     WHERE l.pos_sale_id = NEW.reference_id AND l.kind = 'commission'
  ) THEN
    RETURN NEW;
  END IF;
  SELECT s.merchant_id, s.cashier_user_id INTO v_merchant, v_actor
    FROM public.pos_sales s WHERE s.id = NEW.reference_id;
  IF v_merchant IS NULL THEN RETURN NEW; END IF;
  PERFORM public._mwallet_post_pos(
    v_merchant, 'commission_reversal', NEW.commission_amount, NEW.reference_id,
    'pos sale voided ' || left(NEW.reference_id::text, 8), v_actor);
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._pos_commission_reverse() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS platform_commissions_a_pos_debit ON public.platform_commissions;
CREATE TRIGGER platform_commissions_a_pos_debit
  AFTER INSERT ON public.platform_commissions
  FOR EACH ROW EXECUTE FUNCTION public._pos_commission_debit();

DROP TRIGGER IF EXISTS platform_commissions_a_pos_reverse ON public.platform_commissions;
CREATE TRIGGER platform_commissions_a_pos_reverse
  AFTER UPDATE OF status ON public.platform_commissions
  FOR EACH ROW EXECUTE FUNCTION public._pos_commission_reverse();

-- ─── 4. postchecks ───────────────────────────────────────────────────────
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

-- ─── 5. a charge the merchant can explain ────────────────────────────────
-- A sale the till could not price records no commission row and is flagged
-- COMMISSION_MISSING. It is charged later, when an admin runs
-- admin_backfill_missing_commissions (607). Two things were wrong with that
-- charge: it resolved the rate with the 590 single source, so a governorate or
-- per-merchant rule never reached it, and nothing said the charge was late, so
-- the merchant's statement showed a commission with no explanation. A merchant
-- who cannot explain a charge disputes it, and a dispute costs more than the
-- charge.
DO $late$
DECLARE
  v_def text;
  v_a1 constant text := $q$    v_rate := public.get_commission_rate('merchant', v_merchant.type, v_merchant.owner_user_id);$q$;
  v_r1 constant text := $q$    -- 770: the same three-level resolver the debit side uses, so a governorate
    -- or per-merchant rule reaches a backfilled sale too (749's resolver).
    v_rate := public._resolve_commission_rate('merchant', v_sale.merchant_id,
                                              public._merchant_region_id(v_sale.merchant_id));$q$;
  v_a2 constant text := $q$            jsonb_build_object('merchant_id', v_sale.merchant_id, 'total', v_sale.total_amount,
                               'rate', v_rate, 'commission', v_comm),$q$;
  v_r2 constant text := $q$            jsonb_build_object('merchant_id', v_sale.merchant_id, 'total', v_sale.total_amount,
                               'rate', v_rate, 'commission', v_comm,
                               'priced_late', true, 'priced_at', now()),$q$;
BEGIN
  v_def := pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure);
  IF position('priced_late' in v_def) > 0 THEN
    RAISE NOTICE '770: backfill already carries the late-pricing record';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
      RAISE EXCEPTION '770: backfill rate anchor not found exactly once (body drifted)';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
      RAISE EXCEPTION '770: backfill audit anchor not found exactly once (body drifted)';
    END IF;
    v_def := replace(replace(v_def, v_a1, v_r1), v_a2, v_r2);
    EXECUTE v_def;
    IF position('priced_late' in pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure)) = 0 THEN
      RAISE EXCEPTION '770 postcheck: the backfill still prices silently';
    END IF;
  END IF;
END
$late$;

-- The ledger reason says which sale and when it happened, and says plainly
-- when the commission is being priced well after the sale, so the statement
-- line explains itself.
CREATE OR REPLACE FUNCTION public._pos_commission_debit()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_merchant uuid; v_actor uuid; v_sale_created timestamptz; v_reason text;
BEGIN
  IF NEW.reference_type IS DISTINCT FROM 'pos_sale' THEN RETURN NEW; END IF;
  IF NEW.status IS DISTINCT FROM 'computed' THEN RETURN NEW; END IF;
  IF COALESCE(NEW.commission_amount, 0) <= 0 THEN RETURN NEW; END IF;
  SELECT s.merchant_id, s.cashier_user_id, s.created_at
    INTO v_merchant, v_actor, v_sale_created
    FROM public.pos_sales s WHERE s.id = NEW.reference_id;
  IF v_merchant IS NULL THEN RETURN NEW; END IF;
  v_reason := 'pos sale ' || left(NEW.reference_id::text, 8)
              || ' of ' || to_char(COALESCE(v_sale_created, NEW.created_at), 'YYYY-MM-DD');
  IF COALESCE(v_sale_created, NEW.created_at) < COALESCE(NEW.created_at, now()) - interval '1 hour' THEN
    v_reason := v_reason || ' (commission priced late, after the sale was recorded)';
  END IF;
  PERFORM public._mwallet_post_pos(
    v_merchant, 'commission', -NEW.commission_amount, NEW.reference_id, v_reason, v_actor);
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._pos_commission_debit() FROM PUBLIC, anon, authenticated;
