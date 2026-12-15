-- Rollback for 1388 (re-cut of 1345's rollback; the inverse splices are unchanged
-- because the forward splices are unchanged - no file after 1328 writes the seven
-- spliced functions, so every patched form this file reverses is still the form the
-- forward file leaves): the carried shortfall and the closure attribution go away.
--
-- ORDER, and why. 1289's half goes back first: its thirteen splices are reversed, the nine-argument
-- primitive is dropped and the six-argument one restored, then its columns, constraints, functions
-- and index go. 1286's half follows, because 1289 removed 1286's carry insert from
-- captain_confirm_remittance_qr and 1289's rollback puts it back with the marker on it; only then
-- can that marker be taken off and the column dropped.
--
-- NEITHER HALF INSTALLS A WHOLE FUNCTION BODY. 1286's own rollback restored captain_confirm_delivery_code
-- from a pinned copy, which was right when 1286 was the last writer of that body. It is not any
-- more: 1344 changes two of its comparisons, and a rollback that reinstalled 896's body would take
-- those with it. Both reversals here are the exact inverse of the splice this carrier made, and each
-- one proves that putting the removed text back reproduces the body it found.
--
-- READ THIS BEFORE RUNNING IT. After it commits, a captain's delivery code can settle a carried
-- shortfall debt again, and a row can reach 'settled' with a difference nobody recorded. That is the
-- pre-1286 and pre-1289 state, deliberately, and it is the hole both files exist to close.
--
-- WHAT IS NOT REVERSED: the values 1289's census backfilled (category B's settled_amount and
-- category C's merchant_borne resolution) and the rows 1286's backfill marked. Neither file can tell
-- a row it repaired from one written after it, so undoing them would be a guess. The columns they
-- live in are dropped, and with them the values.
--
-- No top-level BEGIN/COMMIT. No psql meta-commands.

-- ═══════════════════════════ 1289's half, first ═══════════════════════════

DO $rb_fns$
DECLARE v_def text; v_a text; v_b text; v_n int; v_start int; v_stop int; v_tail text;
BEGIN
  -- (6) merchant_stop_remittance
  v_def := pg_get_functiondef('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'::regprocedure);

  v_b := $q$    v_audit := public.log_admin_action('OBLIGATION_SHORTFALL_CASH_AT_DOOR', 'driver_obligation',
      ob.id::text, NULL,
      jsonb_build_object('shortfall', v_short, 'received_now', round(p_actual_amount, 2), 'settled_amount', ob.amount),
      p_reason, 'GLOBAL');
    PERFORM public._749_settle_obligation(ob.id, 'stop_remittance_cash', round(p_actual_amount, 2), ob.amount, v_short, v_short,
      jsonb_build_object('kind', 'cash_declared', 'audit_id', v_audit));$q$;
  v_a := $q$    PERFORM public._749_settle_obligation(ob.id, 'stop_remittance_cash', round(p_actual_amount, 2), ob.amount, v_short, v_short);$q$;
  v_n := (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 rollback: the cash-at-door declaration does not appear exactly once in its patched form; nothing has been changed';
  END IF;
  v_def := replace(v_def, v_b, v_a);

  v_b := $q$    PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', round(p_actual_amount, 2), round(p_actual_amount, 2), v_short, 0,
      CASE WHEN v_excess > 0 THEN '{"kind":"merchant_borne"}'::jsonb ELSE '{"kind":"insurance"}'::jsonb END);$q$;
  v_a := $q$    PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', round(p_actual_amount, 2), round(p_actual_amount, 2), v_short, 0);$q$;
  v_n := (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 rollback: the merchant_stop_remittance insurance settlement does not appear exactly once in its patched form; nothing has been changed';
  END IF;
  v_def := replace(v_def, v_b, v_a);

  v_b := $q$  ob public.driver_obligations%ROWTYPE; v_m uuid; v_short numeric; v_audit uuid;$q$;
  v_a := $q$  ob public.driver_obligations%ROWTYPE; v_m uuid; v_short numeric;$q$;
  v_n := (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 rollback: the merchant_stop_remittance declaration line does not appear exactly once in its patched form; nothing has been changed';
  END IF;
  v_def := replace(v_def, v_b, v_a);
  EXECUTE v_def;

  -- (5) captain_confirm_remittance_qr
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  v_b := $q$      PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, v_short, 0,
        CASE WHEN v_ins_off THEN '{"kind":"carried"}'::jsonb
             WHEN v_excess > 0 THEN '{"kind":"merchant_borne"}'::jsonb
             ELSE '{"kind":"insurance"}'::jsonb END);$q$;
  v_a := $q$      PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, v_short, 0);$q$;
  v_n := (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 rollback: the QR shortfall settlement does not appear exactly once in its patched form; nothing has been changed';
  END IF;
  v_def := replace(v_def, v_b, v_a);

  -- (5b) the kill-switch branch of the same function, undone in the reverse of the order B5b
  -- applied it. B5b first took the 1286 carry insert out of this function and then rewrote the
  -- settlement beside it; undoing them the other way round would leave the branch with the
  -- accumulation in the wrong place. Each step anchors on the text the step before it produced,
  -- so a body that does not match raises here rather than leaving a function that calls the
  -- nine-argument primitive this file has already dropped.
  v_b := $q$        -- The carry is not written here any more: this call mints its id and hands it over
        -- with the amount, the primitive writes the carry, settles the row and then proves the row
        -- it named is there, open, on this order and holding v_short.
        PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, 0, 0,
          '{"kind":"carried"}'::jsonb, gen_random_uuid(), v_short);$q$;
  v_a := $q$        PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, 0, 0);$q$;
  v_n := (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 rollback: the kill-switch settlement does not appear exactly once in its patched form; nothing has been changed';
  END IF;
  v_def := replace(v_def, v_b, v_a);

  -- 1286 wrote the carry AFTER the settlement call and the accumulation last, and this anchor is
  -- on that order rather than on the order it would be tidier to have. The first version of this
  -- step anchored on accumulation-then-call, which matches nothing in the body: the rollback died
  -- on it the first time it was ever executed, and the guard that raised was right.
  v_b := $q$        PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, 0, 0);
        v_carry_total := v_carry_total + v_short;$q$;
  v_a := $q$        PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, 0, 0);
        IF ob.order_id IS NOT NULL THEN
          -- 1286: the marker. This row is a debt the delivery code must not settle:
          -- it holds cash that did not arrive, and only a cash route can close it.
          INSERT INTO public.driver_obligations (driver_id, order_id, merchant_id, kind, amount, owed_to, due_at, carried_at)
          SELECT v_d, ob.order_id, v_m, 'goods', v_short, 'merchant', now() + interval '24 hours', now()
           WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations d
                              WHERE d.order_id = ob.order_id AND d.kind = 'goods' AND d.status = 'open')
          ON CONFLICT DO NOTHING;
        END IF;
        v_carry_total := v_carry_total + v_short;$q$;
  v_n := (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 rollback: the kill-switch carry insert does not appear exactly once in its patched form; nothing has been changed';
  END IF;
  EXECUTE replace(v_def, v_b, v_a);

  -- (4) admin_settle_from_insurance
  v_def := pg_get_functiondef('public.admin_settle_from_insurance(uuid,text)'::regprocedure);
  v_b := $q$  PERFORM public._749_settle_obligation(ob.id, 'insurance_guarantee', 0, v_consumed, v_excess, 0,
    CASE WHEN v_excess > 0 THEN '{"kind":"merchant_borne"}'::jsonb END);$q$;
  v_a := $q$  PERFORM public._749_settle_obligation(ob.id, 'insurance_guarantee', 0, v_consumed, v_excess, 0);$q$;
  v_n := (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 rollback: the insurance settlement does not appear exactly once in its patched form; nothing has been changed';
  END IF;
  EXECUTE replace(v_def, v_b, v_a);

  -- (3) admin_resolve_cash_dispute: both branches
  v_def := pg_get_functiondef('public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure);
  v_b := $q$UPDATE public.driver_obligations
     SET status = 'settled', updated_at = now(),
         settled_at = COALESCE(settled_at, now()),
         settled_via = COALESCE(settled_via, 'admin_cash_dispute_upheld'),
         settled_amount = COALESCE(settled_amount, amount),
         actual_amount = COALESCE(actual_amount, settled_amount, amount),
         shortfall = COALESCE(shortfall, 0)
   WHERE id = v_ob.id;$q$;
  v_a := $q$UPDATE public.driver_obligations SET status = 'settled', updated_at = now() WHERE id = v_ob.id;$q$;
  v_n := (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 rollback: the uphold branch does not appear exactly once in its patched form; nothing has been changed';
  END IF;
  v_def := replace(v_def, v_b, v_a);

  -- The reopen branch: cut from the 1289 marker through the end of the block, and put the original
  -- statement back. The cut is positional and guarded, because the block this reverses is longer
  -- than an anchor would comfortably be.
  v_a := $q$UPDATE public.driver_obligations
     SET status = 'open', settled_at = NULL, settled_via = NULL,
         due_at = now() + interval '2 hours', updated_at = now()
   WHERE id = v_ob.id;$q$;
  v_start := position('-- 1289: reopening is legitimate' in v_def);
  IF v_start = 0 THEN
    RAISE EXCEPTION '1289 rollback: the reopen branch marker is not in admin_resolve_cash_dispute; nothing has been changed';
  END IF;
  v_tail := '         due_at = now() + interval ''2 hours'', updated_at = now()' || chr(10) || '   WHERE id = v_ob.id;';
  v_stop := position(v_tail in substring(v_def from v_start));
  IF v_stop = 0 THEN
    RAISE EXCEPTION '1289 rollback: the end of the reopen block is not where this file expects it; nothing has been changed';
  END IF;
  v_def := overlay(v_def placing v_a from v_start for (v_stop + length(v_tail) - 1));
  -- the declaration the reopen needed
  v_def := replace(v_def, $q$  v_ob public.driver_obligations%ROWTYPE;
  v_carry public.driver_obligations%ROWTYPE;
  v_satisfied numeric := 0;$q$, $q$  v_ob public.driver_obligations%ROWTYPE;$q$);
  -- and the captain's notice, which now quotes the reduced amount
  v_def := replace(v_def, $q$trim(to_char(v_ob.amount - v_satisfied, 'FM999990.##'))$q$,
                          $q$trim(to_char(v_ob.amount, 'FM999990.##'))$q$);
  EXECUTE v_def;

  -- (2) merchant_confirm_obligation_paid
  v_def := pg_get_functiondef('public.merchant_confirm_obligation_paid(uuid)'::regprocedure);
  v_b := $q$     SET status = 'settled', settled_at = now(), settled_via = 'merchant_confirm',
         settled_amount = v_ob.amount, actual_amount = v_ob.amount, shortfall = 0,
         updated_at = now()$q$;
  v_a := $q$     SET status = 'settled', settled_at = now(), settled_via = 'merchant_confirm',
         updated_at = now()$q$;
  v_n := (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 rollback: the merchant_confirm closure does not appear exactly once in its patched form; nothing has been changed';
  END IF;
  EXECUTE replace(v_def, v_b, v_a);

  -- (1) driver_confirm_settlement
  v_def := pg_get_functiondef('public.driver_confirm_settlement(uuid,text)'::regprocedure);
  v_b := $q$     SET status = 'settled', settled_at = now(), settled_via = 'admin_code',
         settled_amount = v_ob.amount, actual_amount = v_ob.amount, shortfall = 0,
         settlement_code = NULL, updated_at = now()$q$;
  v_a := $q$     SET status = 'settled', settled_at = now(), settled_via = 'admin_code',
         settlement_code = NULL, updated_at = now()$q$;
  v_n := (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1289 rollback: the driver_confirm closure does not appear exactly once in its patched form; nothing has been changed';
  END IF;
  EXECUTE replace(v_def, v_b, v_a);
END
$rb_fns$;

-- The primitive goes back to the 749 body, byte for byte. The pin is the same one the forward file
-- refuses to run against, so a rollback that lands on a drifted body is a rollback that says so.
-- The forward file creates a NINE-argument form: it takes the carry's id and the amount that row
-- must hold. Dropping only the seven-argument one would leave that overload installed beside the
-- restored six-argument 749 body, and every six-argument call would then be ambiguous - "function
-- is not unique" - which is the failure the forward file's own header cites from 907. Both
-- overloads are dropped, so a database rolled back from either head ends up with one primitive.
DROP FUNCTION IF EXISTS public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric,jsonb,uuid,numeric);
DROP FUNCTION IF EXISTS public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric,jsonb);

CREATE OR REPLACE FUNCTION public._749_settle_obligation(p_obligation_id uuid, p_settled_via text,
  p_actual_amount numeric, p_settled_amount numeric, p_shortfall numeric, p_cash_topup numeric)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE ob public.driver_obligations%ROWTYPE;
BEGIN
  UPDATE public.driver_obligations SET status = 'settled', settled_at = now(),
    settled_via = p_settled_via, actual_amount = p_actual_amount,
    settled_amount = p_settled_amount, shortfall = p_shortfall, cash_topup_amount = p_cash_topup,
    updated_at = now()
   WHERE id = p_obligation_id AND status = 'open'
  RETURNING * INTO ob;
  -- Only a row that actually transitioned, and only the goods leg: the sale
  -- completed, so both commissions post on the settled goods total.
  IF FOUND AND ob.kind = 'goods' AND ob.order_id IS NOT NULL THEN
    PERFORM public._749_post_remittance_commissions(ob.driver_id, ob.merchant_id, ob.order_id, ob.amount);
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public._749_settle_obligation(uuid, text, numeric, numeric, numeric, numeric) FROM PUBLIC, anon, authenticated;

DO $rb_pin$
DECLARE v_md5 text; v_len int; v_secdef boolean; v_cfg text[]; v_proacl aclitem[]; v_open int;
BEGIN
  SELECT md5(prosrc), length(prosrc), prosecdef, proconfig, proacl,
         -- NULL proacl is not "no grants": a function with a NULL acl carries the built-in default,
         -- which is EXECUTE to PUBLIC. So the absence of an entry is the widest grant there is, and
         -- an absence check over the array would pass on the one state that matters most.
         CASE WHEN proacl IS NULL THEN 1 ELSE (
           SELECT count(*) FROM aclexplode(proacl) a
            WHERE a.privilege_type = 'EXECUTE'
              AND (a.grantee = 0
                   OR a.grantee IN (SELECT r.oid FROM pg_roles r WHERE r.rolname IN ('anon', 'authenticated')))
         ) END
    INTO v_md5, v_len, v_secdef, v_cfg, v_proacl, v_open
    FROM pg_proc WHERE oid = 'public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)'::regprocedure;
  IF v_md5 <> '72bad96b07881d37b6d4238972f69f4c' OR v_len <> 726 THEN
    RAISE EXCEPTION '1289 rollback: the restored primitive is md5 % / length %, not the 749 body (72bad96b07881d37b6d4238972f69f4c, 726)', v_md5, v_len;
  END IF;

  -- The body hash proves the text. It does not prove the door.
  --
  -- This function is not CREATE OR REPLACE'd back into existence: the forward file DROPPED the
  -- six-argument form, so the statement above CREATES it, and a created function carries
  -- PostgreSQL's default privileges - EXECUTE to PUBLIC - until something revokes them. The REVOKE
  -- a few lines up does that, and a body hash cannot see whether it worked. A SECURITY DEFINER
  -- function that comes back executable by anon is a privileged door standing open in a file that
  -- reads as a clean restoration, and it is invisible to every hash check in this repository.
  --
  -- The privileges are read through aclexplode, not through the deparsed text of proacl: the array's
  -- text formatting is not a contract, and matching on it would be the same mistake as matching on
  -- punctuation elsewhere. The grantee lookup goes through pg_roles rather than 'anon'::regrole,
  -- because a rehearsal database without the Supabase roles must not fail this check for a reason
  -- that has nothing to do with the function.
  IF NOT v_secdef THEN
    RAISE EXCEPTION '1289 rollback: the restored primitive is not SECURITY DEFINER, so it no longer runs with the rights the forward migration gave it';
  END IF;
  IF v_cfg IS NULL OR NOT EXISTS (SELECT 1 FROM unnest(v_cfg) c WHERE split_part(c, '=', 1) = 'search_path') THEN
    RAISE EXCEPTION '1289 rollback: the restored primitive carries no search_path pin (proconfig %)', COALESCE(v_cfg::text, 'NULL');
  END IF;
  IF v_open <> 0 THEN
    RAISE EXCEPTION '1289 rollback: the restored primitive is executable by PUBLIC, anon or authenticated after the rollback (% open EXECUTE grants, proacl %)', v_open, COALESCE(v_proacl::text, 'NULL (default: EXECUTE to PUBLIC)');
  END IF;
END
$rb_pin$;

-- The constraints and the columns. Dropping the columns drops their foreign keys with them.
--
-- The census function goes first: it reads shortfall_resolution and the columns below, so a database
-- that keeps it would keep a function that fails the moment the columns go. A rollback leaves no
-- function behind that cannot run.
DROP FUNCTION IF EXISTS public._1289_closure_backfill();
DROP FUNCTION IF EXISTS public._1289_closure_census();
DROP INDEX IF EXISTS public.driver_obligations_carried_from_uidx;
ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_closure_attribution_check;
ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_shortfall_vocabulary_check;
ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_reopen_record_check;
ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_shortfall_audit_fkey;
ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_shortfall_ledger_fkey;
ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_shortfall_carry_fkey;
ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_carried_from_fkey;
ALTER TABLE public.driver_obligations
  DROP COLUMN IF EXISTS shortfall_resolution,
  DROP COLUMN IF EXISTS shortfall_audit_id,
  DROP COLUMN IF EXISTS shortfall_ledger_id,
  DROP COLUMN IF EXISTS shortfall_carry_id,
  DROP COLUMN IF EXISTS carried_from_obligation_id,
  DROP COLUMN IF EXISTS prior_settled_at,
  DROP COLUMN IF EXISTS prior_settled_via,
  DROP COLUMN IF EXISTS prior_settled_amount,
  DROP COLUMN IF EXISTS reopened_at,
  DROP COLUMN IF EXISTS reopened_satisfied_amount;

-- ═══════════════════════════ 1286's half, second ═══════════════════════════

-- ─────────── the delivery-code refusal comes out, by the inverse splice ───
DO $rb1388code$
DECLARE
  v_def   text;
  v_after text;
BEGIN
  v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
  IF position('CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE' in v_def) = 0 THEN
    RAISE NOTICE '1388 rollback: the delivery code carries no refusal, so there is nothing to remove';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, $n$  -- 1286: the code settles the obligation the delivery created. A row 1256 carried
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

$n$ || $o$  UPDATE public.orders
     SET delivery_code_used_at = now(), delivery_code_attempts = 0, delivery_code_locked_until = NULL
   WHERE id = p_order_id;$o$, '')))
       / length($n$  -- 1286: the code settles the obligation the delivery created. A row 1256 carried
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

$n$ || $o$  UPDATE public.orders
     SET delivery_code_used_at = now(), delivery_code_attempts = 0, delivery_code_locked_until = NULL
   WHERE id = p_order_id;$o$) <> 1 THEN
    RAISE EXCEPTION '1388 rollback: the refusal this carrier inserted does not appear exactly once in front of the statement that consumes the code, so this rollback will not guess at a body it did not write';
  END IF;
  v_after := replace(v_def, $n$  -- 1286: the code settles the obligation the delivery created. A row 1256 carried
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

$n$ || $o$  UPDATE public.orders
     SET delivery_code_used_at = now(), delivery_code_attempts = 0, delivery_code_locked_until = NULL
   WHERE id = p_order_id;$o$, $o$  UPDATE public.orders
     SET delivery_code_used_at = now(), delivery_code_attempts = 0, delivery_code_locked_until = NULL
   WHERE id = p_order_id;$o$);
  EXECUTE v_after;
  IF pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure) IS DISTINCT FROM v_after THEN
    RAISE EXCEPTION '1388 rollback: the delivery-code body stored after the reversal is not the text this rollback executed';
  END IF;
  IF position('CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE' in
              pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1388 rollback: the refusal is still in the delivery-code body';
  END IF;
  RAISE NOTICE '1388 rollback: the refusal is out, and every other line of the delivery code is the line it was, including any comparison a later migration fixed';
END
$rb1388code$;

-- ─────────── 1256's carry insert loses the marker ─────────────────────────
DO $rb1388carry$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, $n$        IF ob.order_id IS NOT NULL THEN
          -- 1286: the marker. This row is a debt the delivery code must not settle:
          -- it holds cash that did not arrive, and only a cash route can close it.
          INSERT INTO public.driver_obligations (driver_id, order_id, merchant_id, kind, amount, owed_to, due_at, carried_at)
          SELECT v_d, ob.order_id, v_m, 'goods', v_short, 'merchant', now() + interval '24 hours', now()
           WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations d
                              WHERE d.order_id = ob.order_id AND d.kind = 'goods' AND d.status = 'open')
          ON CONFLICT DO NOTHING;
        END IF;$n$, ''))) / length($n$        IF ob.order_id IS NOT NULL THEN
          -- 1286: the marker. This row is a debt the delivery code must not settle:
          -- it holds cash that did not arrive, and only a cash route can close it.
          INSERT INTO public.driver_obligations (driver_id, order_id, merchant_id, kind, amount, owed_to, due_at, carried_at)
          SELECT v_d, ob.order_id, v_m, 'goods', v_short, 'merchant', now() + interval '24 hours', now()
           WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations d
                              WHERE d.order_id = ob.order_id AND d.kind = 'goods' AND d.status = 'open')
          ON CONFLICT DO NOTHING;
        END IF;$n$) <> 1 THEN
    IF position('carried_at' in v_def) = 0 THEN
      RAISE NOTICE '1388 rollback: the carry insert does not stamp a marker, so there is nothing to reverse';
      RETURN;
    END IF;
    RAISE EXCEPTION '1388 rollback: the carry insert this carrier wrote does not appear exactly once in the live captain_confirm_remittance_qr; refusing to reverse a body it did not write';
  END IF;
  EXECUTE replace(v_def, $n$        IF ob.order_id IS NOT NULL THEN
          -- 1286: the marker. This row is a debt the delivery code must not settle:
          -- it holds cash that did not arrive, and only a cash route can close it.
          INSERT INTO public.driver_obligations (driver_id, order_id, merchant_id, kind, amount, owed_to, due_at, carried_at)
          SELECT v_d, ob.order_id, v_m, 'goods', v_short, 'merchant', now() + interval '24 hours', now()
           WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations d
                              WHERE d.order_id = ob.order_id AND d.kind = 'goods' AND d.status = 'open')
          ON CONFLICT DO NOTHING;
        END IF;$n$, $o$        IF ob.order_id IS NOT NULL THEN
          INSERT INTO public.driver_obligations (driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
          SELECT v_d, ob.order_id, v_m, 'goods', v_short, 'merchant', now() + interval '24 hours'
           WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations d
                              WHERE d.order_id = ob.order_id AND d.kind = 'goods' AND d.status = 'open')
          ON CONFLICT DO NOTHING;
        END IF;$o$);
END
$rb1388carry$;

DO $rb1388drop$
DECLARE
  v_marked int;
BEGIN
  SELECT count(*) INTO v_marked FROM public.driver_obligations WHERE carried_at IS NOT NULL;
  RAISE NOTICE '1388 rollback: % row(s) carry the marker and are about to lose it. The marker is the only record that those rows were carried rather than created by a delivery, and this rollback cannot tell them from rows written after this file', v_marked;
  ALTER TABLE public.driver_obligations DROP COLUMN IF EXISTS carried_at;
END
$rb1388drop$;

-- ─────────── the postcheck reads it back ─────────────────────────────────
DO $rb1388post$
BEGIN
  IF position('CARRIED_SHORTFALL' in (
       SELECT prosrc FROM pg_proc
        WHERE oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1388 rollback postcheck: the refusal is still in the delivery-code body';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'driver_obligations'
                AND column_name = 'carried_at') THEN
    RAISE EXCEPTION '1388 rollback postcheck: driver_obligations.carried_at is still there';
  END IF;
  IF position('carried_at' in pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1388 rollback postcheck: the carry insert still stamps a column that no longer exists';
  END IF;
  IF to_regprocedure('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)') IS NULL THEN
    RAISE EXCEPTION '1388 rollback postcheck: the six-argument settlement primitive did not come back, so every six-argument caller is now broken';
  END IF;
  RAISE WARNING '1388 rollback: a delivery code can settle a carried shortfall again, and a settled row can carry an unrecorded difference. This is the state before 1286 and 1289, deliberately.';
END
$rb1388post$;
