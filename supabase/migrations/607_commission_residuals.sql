-- 607 (money path, commissions residuals N5/N6 + owner conflation + SAR default).
-- Re-runnable. No top-level BEGIN/COMMIT (applier wraps).
--
-- N5: 596 flags a cashier sale 'commission_missing' when no rule matches, but
--   NOTHING reads the flag: no Dart, C# (POS SyncClient) or SQL consumer exists
--   outside 596 itself, so flagged sales were never auto-backfilled and the
--   manual SQL in 596's header was the only path. This migration adds the
--   backfill path: admin_backfill_missing_commissions() recomputes the rate
--   from get_commission_rate at call time and inserts the missing
--   platform_commissions rows for flagged sales (audit_log
--   COMMISSION_MISSING rows with no platform row yet), plus an audit_log
--   COMMISSION_BACKFILLED row per sale. Gated on PLATFORM_REVENUE, the same
--   gate as set_commission_rate. Called with no argument it backfills every
--   outstanding flagged sale; called with explicit sale ids it backfills
--   just those (a sale is still skipped when its rate is still missing, when
--   it carries an explicit 0% rule — 596 records no row for 0% — or when it
--   was voided). Idempotent: a second call reports the rows as
--   already_present. It does NOT touch pos_create_sale sales (those RAISE
--   on a missing rate, so they are never flagged) and never records 0%.
-- N6: display readers ignored per-account overrides. get_member_ops_profile
--   (361, live) called get_commission_rate(u.user_type, NULL) — two args, so
--   p_user_id defaulted to NULL and the account override never applied to
--   the admin member drawer's 'financials' block (both 'commission_rate'
--   and 'commission_estimated'). get_my_financial_summary (baseline, live)
--   did the same for the caller's own rate. Both now pass the real id
--   (p_member_id / auth.uid()). my_commission_rate (590) was re-checked and
--   already passes v_uid — no change needed there; get_member_profile (460)
--   has no commission call at all. Fix is the 589 surgical pattern
--   (pg_get_functiondef + counted replace), so it applies cleanly whether
--   or not any other migration redefines these functions.
-- Owner conflation: merchant_complete_order (baseline body, only definition)
--   gates on is_merchant_owner, which at HEAD is the 361 body: owner OR
--   _admin_write_scope(region of the merchant). Any region-scoped admin
--   could therefore complete any merchant's order in their region and have
--   the commission recorded as that merchant. Fixed with the 589 pattern:
--   the one is_merchant_owner call becomes _is_merchant_owner_only (359),
--   which has no admin branch at all. Multi-store owners are unaffected
--   (the helper checks owner_user_id = auth.uid() per merchant row), and
--   no admin path breaks: the only Dart caller is the merchant dashboard
--   data source, and the admin orders page has no order-completion call.
--   The ownership fix is a one-call swap, NOT a wholesale redefinition, so
--   it composes with 600's N1 fail-loud whichever order they land in.
--   (Amended 2026-12-02: 600's N1 body now uses _is_merchant_owner_only
--   itself — commit cdd478c1 on fix/commissions-n1-n4 — so landing order
--   600/607 is FREE; the swap loop below skips an already-patched body.
--   Only 604-before-600 remains.) See ADR-141.
-- Currency: 600 flipped the SAR defaults on five money tables, but the
--   sixth — wallets.currency — is still DEFAULT 'SAR' (baseline, never
--   touched by 227/500/600). Every wallets writer passes 'EGP' explicitly,
--   so this is a latent fallback only, but 600's "no SAR default remains"
--   does not hold until it flips. 607 flips all six defaults (repeating
--   600's five so 607 is self-contained if 600 never lands) and rewrites
--   any stale 'SAR' rows in wallets / topup_requests to 'EGP' (500
--   precedent; no live SAR writer remains — the only 'SAR' literal in a
--   writer position is the baseline body of platform_commission_for_reference,
--   superseded by 500's EGP rewrite and dropped by 600; settlement
--   propagates the ride/order currency defaulting to EGP).
--   Number note: this was drafted as 606, but the EGP-only sweep area
--   already claims 606 (fix/egp-only-sweep: flips wallets + topup_requests
--   and adds CHECK (currency = 'EGP') on both). The currency section here
--   overlaps that 606 idempotently (same defaults, same relabelling, either
--   order) and 607 keeps the section so this migration stays self-contained.
-- Ordering vs 604: 600's N4 guard accepts the 604 body, so 604 -> 600
--   works; the reverse does NOT (604's A0 md5-pins the 533 body, so 604
--   aborts if 600 landed first). 604 must land before 600 or be re-guarded.
--   607 does not touch _direct_commission_post.
DO $a0$
DECLARE
  v_src text;
BEGIN
  -- merchant_complete_order must be the known baseline body (', 3)' fallback)
  -- or the 600 fail-loud body (or already 607-patched, which keeps one of those).
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.merchant_complete_order(uuid)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '607 A0: merchant_complete_order(uuid) is missing';
  END IF;
  IF position('COMMISSION_RATE_MISSING' IN v_src) = 0
     AND position(', 3)' IN v_src) = 0 THEN
    RAISE EXCEPTION '607 A0: merchant_complete_order changed since review; re-review before applying';
  END IF;
  IF to_regprocedure('public._is_merchant_owner_only(uuid)') IS NULL THEN
    RAISE EXCEPTION '607 A0: _is_merchant_owner_only(uuid) is missing (expected from 359)';
  END IF;
  IF to_regprocedure('public.get_commission_rate(text,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '607 A0: get_commission_rate(text,text,uuid) is missing';
  END IF;

  -- get_member_ops_profile must be the known 361 body (2-arg rate calls)
  -- or already 607-patched (3-arg calls with p_member_id).
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.get_member_ops_profile(uuid)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '607 A0: get_member_ops_profile(uuid) is missing';
  END IF;
  IF position('get_commission_rate(u.user_type::text, NULL::text)' IN v_src) = 0
     AND position('get_commission_rate(u.user_type::text, NULL::text, p_member_id)' IN v_src) = 0 THEN
    RAISE EXCEPTION '607 A0: get_member_ops_profile changed since review; re-review before applying';
  END IF;

  -- get_my_financial_summary must be the known baseline body (2-arg call)
  -- or already 607-patched (3-arg call with v_uid).
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.get_my_financial_summary()'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '607 A0: get_my_financial_summary() is missing';
  END IF;
  IF position('get_commission_rate(v_ut::text, NULL::text)' IN v_src) = 0
     AND position('get_commission_rate(v_ut::text, NULL::text, v_uid)' IN v_src) = 0 THEN
    RAISE EXCEPTION '607 A0: get_my_financial_summary changed since review; re-review before applying';
  END IF;
END $a0$;

-- ── Owner conflation + N6: surgical rewrites, 589 pattern ─────────────────
-- Each rewrite counts its target call in the live body: 0 + already-patched
-- marker present means "already applied" (skip); exactly the expected count
-- means "rewrite"; anything else aborts the migration.
DO $rw$
DECLARE
  v_oid regprocedure;
  v_def text;
  v_new text;
  v_cnt int;
BEGIN
  -- merchant_complete_order: is_merchant_owner -> _is_merchant_owner_only (1 call)
  FOR v_oid IN SELECT p.oid::regprocedure FROM pg_proc p
                WHERE p.pronamespace = 'public'::regnamespace
                  AND p.proname = 'merchant_complete_order' LOOP
    v_def := pg_get_functiondef(v_oid);
    v_cnt := (length(v_def) - length(replace(v_def, 'public.is_merchant_owner(', ''))) / length('public.is_merchant_owner(');
    IF v_cnt = 0 AND position('_is_merchant_owner_only(' in v_def) > 0 THEN
      CONTINUE; -- already patched
    ELSIF v_cnt <> 1 THEN
      RAISE EXCEPTION '607: % has % is_merchant_owner calls, expected 1', v_oid, v_cnt;
    END IF;
    v_new := replace(v_def, 'public.is_merchant_owner(', 'public._is_merchant_owner_only(');
    EXECUTE v_new;
  END LOOP;

  -- get_member_ops_profile: pass p_member_id so the account override applies (2 calls)
  FOR v_oid IN SELECT p.oid::regprocedure FROM pg_proc p
                WHERE p.pronamespace = 'public'::regnamespace
                  AND p.proname = 'get_member_ops_profile' LOOP
    v_def := pg_get_functiondef(v_oid);
    v_cnt := (length(v_def) - length(replace(v_def, 'public.get_commission_rate(u.user_type::text, NULL::text)', ''))) / length('public.get_commission_rate(u.user_type::text, NULL::text)');
    IF v_cnt = 0 AND position('public.get_commission_rate(u.user_type::text, NULL::text, p_member_id)' in v_def) > 0 THEN
      CONTINUE; -- already patched
    ELSIF v_cnt <> 2 THEN
      RAISE EXCEPTION '607: % has % unpatched rate calls, expected 2', v_oid, v_cnt;
    END IF;
    v_new := replace(v_def,
      'public.get_commission_rate(u.user_type::text, NULL::text)',
      'public.get_commission_rate(u.user_type::text, NULL::text, p_member_id)');
    EXECUTE v_new;
  END LOOP;

  -- get_my_financial_summary: pass v_uid so the caller's own override applies (1 call)
  FOR v_oid IN SELECT p.oid::regprocedure FROM pg_proc p
                WHERE p.pronamespace = 'public'::regnamespace
                  AND p.proname = 'get_my_financial_summary' LOOP
    v_def := pg_get_functiondef(v_oid);
    v_cnt := (length(v_def) - length(replace(v_def, 'public.get_commission_rate(v_ut::text, NULL::text)', ''))) / length('public.get_commission_rate(v_ut::text, NULL::text)');
    IF v_cnt = 0 AND position('public.get_commission_rate(v_ut::text, NULL::text, v_uid)' in v_def) > 0 THEN
      CONTINUE; -- already patched
    ELSIF v_cnt <> 1 THEN
      RAISE EXCEPTION '607: % has % unpatched rate calls, expected 1', v_oid, v_cnt;
    END IF;
    v_new := replace(v_def,
      'public.get_commission_rate(v_ut::text, NULL::text)',
      'public.get_commission_rate(v_ut::text, NULL::text, v_uid)');
    EXECUTE v_new;
  END LOOP;
END $rw$;

-- ── N5: backfill RPC for 596-flagged sales ────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_backfill_missing_commissions(p_sale_ids uuid[] DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_sale record;
  v_merchant public.merchants%ROWTYPE;
  v_rate numeric;
  v_comm numeric;
  v_n int;
  v_backfilled jsonb := '[]'::jsonb;
  v_missing jsonb := '[]'::jsonb;
  v_zero jsonb := '[]'::jsonb;
  v_present jsonb := '[]'::jsonb;
  v_void jsonb := '[]'::jsonb;
  v_unattributed jsonb := '[]'::jsonb;
BEGIN
  -- 607_COMMISSIONS_RESIDUALS
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF NOT public.has_permission('PLATFORM_REVENUE', NULL) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  FOR v_sale IN
    SELECT s.id, s.merchant_id, s.total_amount, s.status
      FROM public.pos_sales s
     WHERE (p_sale_ids IS NULL AND EXISTS (
              SELECT 1 FROM public.audit_log a
               WHERE a.action = 'COMMISSION_MISSING'
                 AND a.resource = 'pos_sale'
                 AND a.resource_id = s.id::text))
        OR (p_sale_ids IS NOT NULL AND s.id = ANY(p_sale_ids))
     ORDER BY s.created_at
     -- Lock the sale row: pos_void_sale locks the same row FOR UPDATE before
     -- reversing, so a void landing between the status check below and the
     -- INSERT cannot leave a live computed commission on a voided sale.
     FOR UPDATE OF s
  LOOP
    IF EXISTS (SELECT 1 FROM public.platform_commissions pc
                WHERE pc.reference_type = 'pos_sale'
                  AND pc.reference_id = v_sale.id) THEN
      v_present := v_present || to_jsonb(v_sale.id);
      CONTINUE;
    END IF;
    IF v_sale.status <> 'completed' THEN
      v_void := v_void || to_jsonb(v_sale.id);
      CONTINUE;
    END IF;
    SELECT * INTO v_merchant FROM public.merchants WHERE id = v_sale.merchant_id;
    IF NOT FOUND THEN
      v_unattributed := v_unattributed || to_jsonb(v_sale.id);
      CONTINUE;
    END IF;
    v_rate := public.get_commission_rate('merchant', v_merchant.type, v_merchant.owner_user_id);
    IF v_rate IS NULL THEN
      v_missing := v_missing || to_jsonb(v_sale.id);
      CONTINUE;
    END IF;
    IF v_rate = 0 THEN
      -- Explicit 0% rule: 596 records no row for 0%, so neither does the backfill.
      v_zero := v_zero || to_jsonb(v_sale.id);
      CONTINUE;
    END IF;
    v_comm := public.calculate_commission(v_sale.total_amount, v_rate);
    INSERT INTO public.platform_commissions
      (member_id, reference_type, reference_id, gross_amount, commission_rate,
       commission_amount, net_amount, currency, status)
    VALUES (v_merchant.owner_user_id, 'pos_sale', v_sale.id,
            v_sale.total_amount, v_rate, v_comm,
            v_sale.total_amount - v_comm, 'EGP', 'computed')
    ON CONFLICT (reference_type, reference_id) DO NOTHING;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    IF v_n = 0 THEN
      -- Lost a race with a concurrent backfill; the row exists now.
      v_present := v_present || to_jsonb(v_sale.id);
      CONTINUE;
    END IF;
    INSERT INTO public.audit_log (actor, actor_role, scope, action, resource, resource_id, after, reason)
    VALUES (v_uid,
            COALESCE((SELECT u.role FROM public.users u WHERE u.id = v_uid), 'unknown'),
            'GLOBAL',
            'COMMISSION_BACKFILLED',
            'pos_sale',
            v_sale.id::text,
            jsonb_build_object('merchant_id', v_sale.merchant_id, 'total', v_sale.total_amount,
                               'rate', v_rate, 'commission', v_comm),
            '607 backfill of 596 COMMISSION_MISSING sale; rate resolved after the rule was fixed');
    v_backfilled := v_backfilled || to_jsonb(v_sale.id);
  END LOOP;
  RETURN jsonb_build_object('ok', true,
    'backfilled', v_backfilled, 'still_missing', v_missing,
    'zero_rate', v_zero, 'already_present', v_present,
    'skipped_void', v_void, 'unattributed', v_unattributed);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_backfill_missing_commissions(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_backfill_missing_commissions(uuid[]) TO authenticated, service_role;

-- ── Currency: no SAR default remains in any money table ────────────────────
-- wallets was the last one (baseline 'SAR', never flipped by 227/500/600).
-- The other five repeat 600 so 607 is self-contained if 600 never lands;
-- SET DEFAULT to the same value is a no-op on repeat runs.
ALTER TABLE public.commission_rules ALTER COLUMN currency SET DEFAULT 'EGP';
ALTER TABLE public.platform_commissions ALTER COLUMN currency SET DEFAULT 'EGP';
ALTER TABLE public.platform_settlements ALTER COLUMN currency SET DEFAULT 'EGP';
ALTER TABLE public.regional_collections ALTER COLUMN currency SET DEFAULT 'EGP';
ALTER TABLE public.topup_requests ALTER COLUMN currency SET DEFAULT 'EGP';
ALTER TABLE public.wallets ALTER COLUMN currency SET DEFAULT 'EGP';
-- Any rows booked under the old SAR default are relabelled (500 precedent for
-- commission_rules); every live writer already passes 'EGP' explicitly, so
-- this should match zero rows.
UPDATE public.wallets SET currency = 'EGP' WHERE currency = 'SAR';
UPDATE public.topup_requests SET currency = 'EGP' WHERE currency = 'SAR';
