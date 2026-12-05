-- Rollback for 770: a POS sale stops charging the merchant commission wallet,
-- and a void stops crediting it back.
--
-- WARNING - read before running. This reopens the defect 770 fixes: a till sale
-- records its commission in platform_commissions and the merchant's wallet does
-- not move, so a merchant can sell all day and owe commission that is never
-- collected. Charges and credits already made are NOT undone: the ledger rows
-- are real money movements and the evidence for them, and reversing them from a
-- rollback would be a second, silent set of postings. If a merchant must be
-- refunded, that is a deliberate owner action, not a side effect of this file.
--
-- Run this BEFORE 749's rollback: 749's P-MWALLET2 patch looks _mwallet_post up
-- by the 6-argument signature, which this restores, so 749 can be rolled back
-- afterwards. In the other order 749's rollback cannot find what it wants.
--
-- What it keeps, and why:
--  * merchant_commission_ledger.pos_sale_id and the rows that carry it. The
--    column is how those rows say which sale they belong to; dropping it would
--    leave charged money with no link to the till sale that caused it. It is
--    inert once the triggers are gone.
--  * The reference check stays WIDE (order OR sale key) when any till-keyed row
--    exists. The pre-770 rule ("a commission row must carry an order") would
--    reject every one of those rows, and a CHECK cannot be added over data that
--    violates it - the rollback would fail halfway. With no such rows, the old
--    rule is put back exactly.
--
-- What it removes: the two triggers on platform_commissions, their functions,
-- the (pos_sale_id, kind) unique index, the sale key on _mwallet_post (back to
-- the 6-argument signature, exactly one function again), and the late-pricing
-- patch on admin_backfill_missing_commissions.
--
-- No top-level BEGIN/COMMIT.

-- ─── 1. the triggers first, so nothing posts while the functions go ──────
DROP TRIGGER IF EXISTS platform_commissions_a_pos_debit ON public.platform_commissions;
DROP TRIGGER IF EXISTS platform_commissions_a_pos_reverse ON public.platform_commissions;

DROP TRIGGER IF EXISTS pos_sales_a_void_credit ON public.pos_sales;

DROP FUNCTION IF EXISTS public._pos_commission_debit();
DROP FUNCTION IF EXISTS public._pos_commission_reverse();
DROP FUNCTION IF EXISTS public._pos_sale_void_credit();
DROP FUNCTION IF EXISTS public._pos_sale_credit_back(uuid);

-- ─── 2. _mwallet_post goes back to its single 6-argument shape ───────────
-- The 7-argument body is the installed one with four edits; reversing them
-- restores the body that 749 left, grace snapshot and all.
DO $rb_mwallet$
DECLARE
  v_def text;
  v_new text;
  v_n   integer;
  v_r1 constant text := $q$p_order uuid, p_reason text, p_actor uuid, p_pos_sale uuid DEFAULT NULL)$q$;
  v_a1 constant text := $q$p_order uuid, p_reason text, p_actor uuid)$q$;
  v_r2 constant text := $q$(merchant_id, kind, order_id, pos_sale_id, amount, balance_after, reason, actor_id)$q$;
  v_a2 constant text := $q$(merchant_id, kind, order_id, amount, balance_after, reason, actor_id)$q$;
  v_r3 constant text := $q$VALUES (p_merchant, p_kind, p_order, p_pos_sale, p_amount, v_new, p_reason, p_actor)$q$;
  v_a3 constant text := $q$VALUES (p_merchant, p_kind, p_order, p_amount, v_new, p_reason, p_actor)$q$;
  v_r4 constant text := $q$ON CONFLICT DO NOTHING$q$;
  v_a4 constant text := $q$ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING$q$;
BEGIN
  IF to_regprocedure('public._mwallet_post(uuid, text, numeric, uuid, text, uuid, uuid)') IS NULL THEN
    RAISE NOTICE '770 rollback: _mwallet_post does not carry the sale key';
    RETURN;
  END IF;

  v_def := pg_get_functiondef('public._mwallet_post(uuid, text, numeric, uuid, text, uuid, uuid)'::regprocedure);
  v_new := v_def;

  v_n := (length(v_new) - length(replace(v_new, v_r1, ''))) / length(v_r1);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '770 rollback aborted: the _mwallet_post signature anchor is present % times, expected once', v_n;
  END IF;
  v_new := replace(v_new, v_r1, v_a1);

  v_n := (length(v_new) - length(replace(v_new, v_r2, ''))) / length(v_r2);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '770 rollback aborted: the ledger column anchor is present % times, expected once', v_n;
  END IF;
  v_new := replace(v_new, v_r2, v_a2);

  v_n := (length(v_new) - length(replace(v_new, v_r3, ''))) / length(v_r3);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '770 rollback aborted: the ledger values anchor is present % times, expected once', v_n;
  END IF;
  v_new := replace(v_new, v_r3, v_a3);

  v_n := (length(v_new) - length(replace(v_new, v_r4, ''))) / length(v_r4);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '770 rollback aborted: the conflict anchor is present % times, expected once', v_n;
  END IF;
  v_new := replace(v_new, v_r4, v_a4);

  -- Create the 6-argument function first, then drop the 7-argument one: no
  -- caller is ever without a _mwallet_post.
  EXECUTE v_new;
  REVOKE ALL ON FUNCTION public._mwallet_post(uuid, text, numeric, uuid, text, uuid)
    FROM PUBLIC, anon, authenticated;
  DROP FUNCTION public._mwallet_post(uuid, text, numeric, uuid, text, uuid, uuid);
END
$rb_mwallet$;

-- ─── 3. the ledger key goes, the rows that carry it stay ─────────────────
DROP INDEX IF EXISTS public.merchant_commission_ledger_pos_sale_kind_uidx;

DO $rb_chk$
DECLARE v_n bigint;
BEGIN
  SELECT count(*) INTO v_n FROM public.merchant_commission_ledger WHERE pos_sale_id IS NOT NULL;

  ALTER TABLE public.merchant_commission_ledger
    DROP CONSTRAINT IF EXISTS merchant_commission_ledger_reference_check;

  IF v_n = 0 THEN
    ALTER TABLE public.merchant_commission_ledger
      ADD CONSTRAINT merchant_commission_ledger_reference_check
      CHECK (kind IN ('topup', 'adjust') OR order_id IS NOT NULL);
  ELSE
    ALTER TABLE public.merchant_commission_ledger
      ADD CONSTRAINT merchant_commission_ledger_reference_check
      CHECK (kind IN ('topup', 'adjust')
             OR order_id IS NOT NULL
             OR pos_sale_id IS NOT NULL);
    RAISE NOTICE '770 rollback: % ledger rows carry a till sale key, so the old "a commission needs an order" check would reject them; it stays wide on purpose', v_n;
  END IF;
END
$rb_chk$;

-- ─── 4. the backfill stops claiming the charge was priced late ───────────
-- Reverses the four edits 770 makes to admin_backfill_missing_commissions:
-- the two declared variables, the resolver call (with its no-rate skip), the
-- audit payload, and the extra key in the returned jsonb. The body comes back
-- byte-identical to the one 607 installs.
DO $rb_late$
DECLARE
  v_def text;
  v_r1 constant text := $q$ v_unattributed jsonb := '[]'::jsonb;
 v_no_rate jsonb := '[]'::jsonb;
 v_rate_failed boolean := false;$q$;
  v_a1 constant text := $q$ v_unattributed jsonb := '[]'::jsonb;$q$;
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
  v_a2 constant text := $q$ v_rate := public.get_commission_rate('merchant', v_merchant.type, v_merchant.owner_user_id);$q$;
  v_r3 constant text := $q$'rate', v_rate, 'commission', v_comm, 'priced_late', true, 'priced_at', now()),$q$;
  v_a3 constant text := $q$'rate', v_rate, 'commission', v_comm),$q$;
  v_r4 constant text := $q$ 'skipped_void', v_void, 'unattributed', v_unattributed,
 'no_platform_rate', v_no_rate);$q$;
  v_a4 constant text := $q$ 'skipped_void', v_void, 'unattributed', v_unattributed);$q$;
BEGIN
  v_def := pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure);
  IF position('priced_late' in v_def) = 0 AND position('no_platform_rate' in v_def) = 0 THEN
    RAISE NOTICE '770 rollback: the backfill does not carry the late-pricing record';
    RETURN;
  END IF;

  IF (length(v_def) - length(replace(v_def, v_r1, ''))) / length(v_r1) <> 1 THEN
    RAISE EXCEPTION '770 rollback aborted: the backfill declare anchor is not present exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r2, ''))) / length(v_r2) <> 1 THEN
    RAISE EXCEPTION '770 rollback aborted: the backfill rate anchor is not present exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r3, ''))) / length(v_r3) <> 1 THEN
    RAISE EXCEPTION '770 rollback aborted: the backfill audit anchor is not present exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r4, ''))) / length(v_r4) <> 1 THEN
    RAISE EXCEPTION '770 rollback aborted: the backfill return anchor is not present exactly once (body drifted)';
  END IF;
  v_def := replace(v_def, v_r1, v_a1);
  v_def := replace(v_def, v_r2, v_a2);
  v_def := replace(v_def, v_r3, v_a3);
  v_def := replace(v_def, v_r4, v_a4);
  EXECUTE v_def;
END
$rb_late$;

-- ─── 5. the statement goes back to order references only ─────────────────
DO $rb_stmt$
DECLARE
  v_def text;
  v_r1 constant text := $q$ 'ledger', COALESCE((SELECT jsonb_agg(jsonb_build_object('kind', kind, 'order_ref', left(COALESCE(order_id, pos_sale_id)::text, 8), 'reason', reason,$q$;
  v_a1 constant text := $q$ 'ledger', COALESCE((SELECT jsonb_agg(jsonb_build_object('kind', kind, 'order_ref', left(order_id::text, 8),$q$;
BEGIN
  v_def := pg_get_functiondef('public.merchant_wallet_status(uuid)'::regprocedure);
  IF position('pos_sale_id' in v_def) = 0 THEN
    RAISE NOTICE '770 rollback: the merchant statement does not name the sale';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r1, ''))) / length(v_r1) <> 1 THEN
    RAISE EXCEPTION '770 rollback aborted: the statement ledger anchor is not present exactly once (body drifted)';
  END IF;
  v_def := replace(v_def, v_r1, v_a1);
  EXECUTE v_def;
END
$rb_stmt$;

-- ─── 6. final state ──────────────────────────────────────────────────────
DO $rb_final$
BEGIN
  IF to_regprocedure('public._pos_commission_debit()') IS NOT NULL
     OR to_regprocedure('public._pos_commission_reverse()') IS NOT NULL
     OR to_regprocedure('public._pos_sale_void_credit()') IS NOT NULL
     OR to_regprocedure('public._pos_sale_credit_back(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '770 rollback postcheck: a trigger function survived';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger
              WHERE tgname IN ('platform_commissions_a_pos_debit','platform_commissions_a_pos_reverse',
                               'pos_sales_a_void_credit')
                AND NOT tgisinternal) THEN
    RAISE EXCEPTION '770 rollback postcheck: a trigger survived';
  END IF;
  IF position('pos_sale_id' in pg_get_functiondef('public.merchant_wallet_status(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '770 rollback postcheck: the merchant statement still names the sale';
  END IF;
  IF to_regprocedure('public._mwallet_post(uuid, text, numeric, uuid, text, uuid, uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '770 rollback postcheck: _mwallet_post still carries the sale key';
  END IF;
  IF to_regprocedure('public._mwallet_post(uuid, text, numeric, uuid, text, uuid)') IS NULL THEN
    RAISE EXCEPTION '770 rollback postcheck: the 6-argument _mwallet_post is missing';
  END IF;
  IF to_regclass('public.merchant_commission_ledger_pos_sale_kind_uidx') IS NOT NULL THEN
    RAISE EXCEPTION '770 rollback postcheck: the (pos_sale_id, kind) index survived';
  END IF;
  IF position('priced_late' in pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '770 rollback postcheck: the backfill still records late pricing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'merchant_commission_ledger'
                    AND column_name = 'pos_sale_id') THEN
    RAISE EXCEPTION '770 rollback postcheck: the sale key column was dropped; the rows it keys are now unattributable';
  END IF;
END
$rb_final$;
