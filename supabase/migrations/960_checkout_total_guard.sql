-- 960: the checkout total is checked on the server, before the wallet is debited.
--
-- WHY. The client sends ids and quantities and computes the total itself
-- (lib/data/datasources/remote/supabase_order_data_source.dart:231-296), and the
-- screen passes the total it displayed to _placeOrder (checkout_page.dart:923)
-- without ever sending it. So a customer can be charged a total they were never
-- shown. Five different causes produce that one symptom - a stale price, a coupon
-- that expired between render and submit, a delivery fee that moved, a stock or
-- promo change, and a multi-store surcharge computed after the fact - so the fix
-- belongs at the one point all five pass through: the server, against the number
-- the customer saw.
--
-- WHAT. The client sends the total it displayed as p_expected_total. The function
-- compares it with the total it computed, after the platform credit has been spent
-- and before the wallet is debited, and raises TOTAL_MISMATCH if they differ by
-- anything at all. The raise happens before the debit, so the order row, the stock
-- decrement, the coupon redemption and the credit spend all roll back: a refused
-- checkout leaves nothing behind.
--
-- THE BODY IS NOT IN ANY FILE. 788 builds the twelve-argument body by string
-- surgery at apply time and 941 patches it in place; no literal file carries it.
-- So this migration does what 673 and 941 do: read the live definition, assert
-- every anchor matches exactly once BEFORE changing anything, transform the text,
-- drop the old signature, execute the new definition and re-issue the grants. A
-- full-body CREATE OR REPLACE would mean typing out a body that exists nowhere in
-- the tree.
--
-- THE PRE-IMAGE PIN IS MEASURED, NOT REPLAYED. The pin below is deliberately a
-- placeholder: the first run aborts in A0 and prints the live length and md5, and
-- the commit that follows carries the measured values. That is how 941 pinned its
-- own pre-image, and a byte pin is the only thing that catches anchors that moved.
--
-- EXPAND, THEN CONTRACT. p_expected_total is defaulted here so a client that still
-- sends twelve arguments keeps working during the rollout. 964 drops the default
-- once the app that sends it is out, which makes the guard mandatory; until then a
-- twelve-argument caller takes exactly today's path.
-- Rollback: supabase/rollback/960_checkout_total_guard_rollback.sql reverses the
-- same surgery, restores the twelve-argument signature and postchecks the pin.
-- Test: supabase/tests/960_checkout_total_guard_test.sql.

-- ─── A0: pre-image, measured ───────────────────────────────────────────────
DO $a0_960$
DECLARE
  v_prosrc text;
BEGIN
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric)') IS NOT NULL THEN
    RAISE NOTICE '960: already applied';
    RETURN;
  END IF;
  SELECT prosrc INTO v_prosrc FROM pg_proc
   WHERE oid = to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)');
  IF v_prosrc IS NULL THEN
    RAISE EXCEPTION '960: the twelve-argument create_order is missing - re-pin against a database built from every migration';
  END IF;
  IF md5(v_prosrc) <> 'MEASURE_ME_960' THEN
    RAISE EXCEPTION '960 A0: create_order pre-image is len %, md5 % - replace MEASURE_ME_960 with these measured values', length(v_prosrc), md5(v_prosrc);
  END IF;
  IF position('checkout_group:' in v_prosrc) = 0
     OR position('INSUFFICIENT_WALLET_BALANCE' in v_prosrc) = 0
     OR position('INVALID_IDEMPOTENCY_KEY' in v_prosrc) = 0 THEN
    RAISE EXCEPTION '960 A0: create_order lost a known marker - body drifted, re-pin from a database built from every migration';
  END IF;
  IF position('TOTAL_MISMATCH' in v_prosrc) > 0 THEN
    RAISE EXCEPTION '960 A0: create_order already carries the 960 guard';
  END IF;
END
$a0_960$;

-- ─── 1. the guard ──────────────────────────────────────────────────────────
DO $apply_960$
DECLARE
  v_oid oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)');
  v_def text;
  v_new text;
  v_acl aclitem[];
  v_sig_old text := 'p_recipient_phone text DEFAULT NULL::text)';
  v_sig_new text := 'p_recipient_phone text DEFAULT NULL::text, p_expected_total numeric DEFAULT NULL::numeric)';
  v_wallet_anchor text := E'  if p_payment_method = ''wallet'' then\n';
  v_guard text := $g$  -- 960: the total the customer was shown, checked before any money moves.
  -- The client computes the total it displays and sends it here; the server
  -- compares it with the total it just computed, after the platform credit has
  -- been spent. A difference of one piastre is a mismatch. NULL means the caller
  -- predates this parameter and takes the path it took before 960; 964 removes
  -- that allowance once the app sends the total.
  if p_expected_total is not null and v_total is distinct from p_expected_total then
    raise exception 'TOTAL_MISMATCH'
      using detail = format('the order total is %s, the client sent %s', v_total, p_expected_total);
  end if;

$g$;
  v_item record;
  v_role text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '960: already applied';
    RETURN;
  END IF;
  v_def := pg_get_functiondef(v_oid);

  -- Every anchor exactly once, before anything changes.
  IF (length(v_def) - length(replace(v_def, v_sig_old, ''))) / length(v_sig_old) <> 1 THEN
    RAISE EXCEPTION '960 A0: the signature anchor is not unique - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_wallet_anchor, ''))) / length(v_wallet_anchor) <> 1 THEN
    RAISE EXCEPTION '960 A0: the wallet-branch anchor is not unique - body drifted, re-pin';
  END IF;

  v_new := replace(v_def, v_sig_old, v_sig_new);
  v_new := replace(v_new, v_wallet_anchor, v_guard || v_wallet_anchor);

  SELECT proacl INTO v_acl FROM pg_proc WHERE oid = v_oid;

  EXECUTE 'DROP FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)';
  EXECUTE v_new;

  -- Grants do not survive the drop. Re-issue exactly the privileges the dropped
  -- function had, so the new signature is reachable by the same callers and no
  -- more.
  IF v_acl IS NOT NULL THEN
    FOR v_item IN SELECT grantee, privilege_type FROM aclexplode(v_acl) LOOP
      IF v_item.privilege_type <> 'EXECUTE' THEN
        CONTINUE;
      END IF;
      IF v_item.grantee = 0 THEN
        EXECUTE 'REVOKE EXECUTE ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric) FROM PUBLIC';
      ELSE
        SELECT rolname INTO v_role FROM pg_roles WHERE oid = v_item.grantee;
        IF v_role IS NOT NULL THEN
          EXECUTE format('GRANT EXECUTE ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric) TO %I', v_role);
        END IF;
      END IF;
    END LOOP;
  END IF;
  EXECUTE 'REVOKE ALL ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric) FROM PUBLIC, anon';

  -- Postchecks.
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION '960: the twelve-argument create_order survived the drop';
  END IF;
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric)') IS NULL THEN
    RAISE EXCEPTION '960: the thirteen-argument create_order was not created';
  END IF;
  SELECT prosrc INTO v_new FROM pg_proc
   WHERE oid = to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric)');
  IF (length(v_new) - length(replace(v_new, 'TOTAL_MISMATCH', ''))) / length('TOTAL_MISMATCH') <> 1 THEN
    RAISE EXCEPTION '960: the new body carries the guard % times, expected exactly 1', (length(v_new) - length(replace(v_new, 'TOTAL_MISMATCH', ''))) / length('TOTAL_MISMATCH');
  END IF;
  IF position('p_expected_total' in v_new) = 0 THEN
    RAISE EXCEPTION '960: the new body does not reference p_expected_total';
  END IF;
END
$apply_960$;
