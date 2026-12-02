-- 609: residuals of the 2026-12-01 full-platform review (HEAD bca3a2c, 25 items),
-- re-verified at HEAD 1da91534. Items already closed by migrations 556-598 or
-- covered by open draft PRs (#387-#393) are NOT re-done here; this file only
-- closes what was still open in the repo at HEAD:
--
--   Item 6  -- 551 kept lookup_email_by_phone/username executable by
--             authenticated (anon only was revoked). Any signed-in account
--             could harvest emails by guessing phone/username. Revoke from
--             authenticated; service_role only (the app logs in through the
--             auth-login-identifier edge function, per 551).
--   Item 15 -- create_order replays under an advisory lock (526/395) and
--             ALREADY had the DB backstop the review asked for: baseline
--             000 carries both orders_user_idempotency_uniq UNIQUE
--             (user_id, idempotency_key) WHERE idempotency_key IS NOT NULL
--             (:788) and idx_orders_idempotency_key UNIQUE
--             (idempotency_key) WHERE idempotency_key IS NOT NULL (:779).
--             The review's "no DB backstop" premise was wrong at HEAD, so
--             609 adds no index here; the 609 pgTAP test §2 only asserts
--             orders_user_idempotency_uniq exists and that a duplicate
--             (user_id, idempotency_key) is rejected. The client-side part
--             of item 15 (durable checkout key) is fixed in Dart instead:
--             see checkout_page.dart (content-hash key:
--             'checkout-<cart id>-<sha256(items + address + coupon)>').
--   Item 4  -- driver_earnings double-accrual is already impossible via the
--             unique indexes (baseline order_uidx + 560 ride_uidx), but the
--             two settlement inserts still use check-then-insert, so a true
--             race fails loud with unique_violation instead of degrading to
--             a no-op. Add the ON CONFLICT DO NOTHING the review asked for,
--             PLUS a GET DIAGNOSTICS ROW_COUNT early return: without it a
--             race loser would still run the notification/subsidy/audit
--             code below, including a settlement-notification INSERT ...
--             WHERE NOT EXISTS with no unique constraint — a duplicate
--             push to the driver (pre-609 the loser aborted at the insert).
--   Item 24 -- drivers.earnings_balance is a mirror of SUM(driver_earnings)
--             that only request_withdrawal maintained; settlement credits
--             never updated it, so it drifted after the 225 one-time
--             backfill (the driver app still reads the column as
--             totalEarnings). Maintain it with a trigger on driver_earnings
--             and resync once here. The resync is backup-first (review
--             note 1183): public.drivers_earnings_balance_609_backup
--             captures every changed driver id + old balance before the
--             UPDATE, and the 609 rollback restores from it.
--   Item 20 -- 448/449 sweeps revoked from anon/authenticated, not PUBLIC;
--             a PUBLIC write grant would survive them and the 448 test §6
--             (grantee='anon') would not see it. Revoke write-class
--             privileges FROM PUBLIC on every public base table. Coverage:
--             the 609 pgTAP test §5 asserts no PUBLIC write-class grants
--             remain.
--
-- Method: in-place patches (566/567 style) for the two 595 function bodies,
-- so every other line of the prod body stays as it is. A0 requires each
-- anchor exactly once and the patch absent, AND pins each function's live
-- md5(prosrc) (review note 1182); a drifted body aborts the apply loudly
-- instead of being patched blindly.
-- No top-level BEGIN/COMMIT here: migration_txn_lint requires it, and the
-- applier already wraps this file in one transaction, so the apply stays
-- abort-whole.
-- Rollback: rollback/609_platform_review_residuals_rollback.sql

-- ─── §1 item 6: email lookup is service_role-only ──────────────────────
REVOKE EXECUTE ON FUNCTION public.lookup_email_by_phone(text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.lookup_email_by_username(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.lookup_email_by_phone(text) TO service_role;
GRANT EXECUTE ON FUNCTION public.lookup_email_by_username(text) TO service_role;

DO $guard$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['public.lookup_email_by_phone(text)', 'public.lookup_email_by_username(text)'] LOOP
    IF has_function_privilege('anon', f, 'EXECUTE')
       OR has_function_privilege('authenticated', f, 'EXECUTE') THEN
      RAISE EXCEPTION '609: % still executable by anon/authenticated', f;
    END IF;
    IF NOT has_function_privilege('service_role', f, 'EXECUTE') THEN
      RAISE EXCEPTION '609: service_role lost EXECUTE on %', f;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                WHERE p.oid = f::regprocedure AND a.grantee = 0) THEN
      RAISE EXCEPTION '609: PUBLIC still has EXECUTE on %', f;
    END IF;
  END LOOP;
END
$guard$;

-- ─── §2 item 15: NO DDL — the unique backstop already exists ─────────────
-- CORRECTION (NO-GO review of 695fbd60): the index 609 first added here
-- (orders_user_idempotency_key_uidx) duplicated baseline 000 exactly:
-- orders_user_idempotency_uniq UNIQUE (user_id, idempotency_key) WHERE
-- idempotency_key IS NOT NULL (:788), plus idx_orders_idempotency_key
-- UNIQUE (idempotency_key) WHERE idempotency_key IS NOT NULL (:779).
-- The pre-check + CREATE UNIQUE INDEX + index guard were deleted; the
-- 609 pgTAP test §2 now asserts orders_user_idempotency_uniq exists and
-- still proves a duplicate (user_id, idempotency_key) is rejected. This
-- section is intentionally a no-op so §3/§4/§5 numbering stays stable.

-- ─── §3 item 4: settlement earnings inserts degrade to no-op on race ────
DO $do$
DECLARE
  v_oid oid := 'public._record_delivery_earnings(uuid)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_a1 text := E'          \'Delivery fare \' || v_gross::text || \' less \' || v_rate::text || \'% platform commission\');';
  v_n1 text := E'          \'Delivery fare \' || v_gross::text || \' less \' || v_rate::text || \'% platform commission\')\n  ON CONFLICT (ride_id) WHERE ride_id IS NOT NULL DO NOTHING;\n  -- 609 (review item 4, race loser): the ON CONFLICT above makes the\n  -- loser a no-op for the ledger, but without an early return it would\n  -- still run the notification/subsidy/audit code below, including a\n  -- settlement-notification INSERT ... WHERE NOT EXISTS with no unique\n  -- constraint, i.e. a duplicate push to the driver. A loser returns.\n  GET DIAGNOSTICS v_rows = ROW_COUNT;\n  IF v_rows = 0 THEN\n    RETURN;\n  END IF;';
  v_d1 text := E'  v_is_cash boolean;\nBEGIN';
  v_d2 text := E'  v_is_cash boolean;\n  v_rows integer;\nBEGIN';
  v_e1 text := E'  ON CONFLICT (ride_id) WHERE ride_id IS NOT NULL DO NOTHING;';
  v_e2 text := E'  ON CONFLICT (ride_id) WHERE ride_id IS NOT NULL DO NOTHING;\n  -- 609 (review item 4, race loser): the ON CONFLICT above makes the\n  -- loser a no-op for the ledger, but without an early return it would\n  -- still run the notification/subsidy/audit code below, including a\n  -- settlement-notification INSERT ... WHERE NOT EXISTS with no unique\n  -- constraint, i.e. a duplicate push to the driver. A loser returns.\n  GET DIAGNOSTICS v_rows = ROW_COUNT;\n  IF v_rows = 0 THEN\n    RETURN;\n  END IF;';
BEGIN
  IF position('GET DIAGNOSTICS v_rows = ROW_COUNT' in v_def) > 0 THEN
    RAISE NOTICE '609: _record_delivery_earnings already patched';
    RETURN;
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_oid) THEN
    RAISE EXCEPTION '609 A0: _record_delivery_earnings is not SECURITY DEFINER';
  END IF;
  -- 609 A0 pin (review note 1182): live md5(prosrc) of this function,
  -- supplied by the security team 2026-12-02. The patch fails loudly if
  -- the live body has drifted from the pinned one — re-pin from the live
  -- body before applying; never guess a value.
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid)) <> 'dc9b4459dccf9ca54d3181af8ab5994d' THEN
    RAISE EXCEPTION '609 A0: _record_delivery_earnings body drifted; expected md5(prosrc)=dc9b4459dccf9ca54d3181af8ab5994d, got % — re-pin from the live body before applying',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  -- Declare the row-count variable (exactly once: v_is_cash closes the
  -- DECLARE block in the 595 body; verified against 595, the last
  -- redefinition before 609).
  IF (length(v_def) - length(replace(v_def, v_d1, ''))) / length(v_d1) <> 1 THEN
    RAISE EXCEPTION '609 A0: _record_delivery_earnings DECLARE anchor not found exactly once (body drifted); md5(prosrc)=%',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  v_def := replace(v_def, v_d1, v_d2);
  IF position('ON CONFLICT (ride_id) WHERE ride_id IS NOT NULL DO NOTHING' in v_def) > 0 THEN
    -- A previous 609 run already added the backstop; only the early return is missing.
    IF (length(v_def) - length(replace(v_def, v_e1, ''))) / length(v_e1) <> 1 THEN
      RAISE EXCEPTION '609 A0: _record_delivery_earnings ON CONFLICT anchor not found exactly once (body drifted); md5(prosrc)=%',
        md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
    END IF;
    v_def := replace(v_def, v_e1, v_e2);
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
      RAISE EXCEPTION '609 A0: _record_delivery_earnings anchor not found exactly once (body drifted); md5(prosrc)=%',
        md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
    END IF;
    v_def := replace(v_def, v_a1, v_n1);
  END IF;
  EXECUTE v_def;
  IF position('ON CONFLICT (ride_id) WHERE ride_id IS NOT NULL DO NOTHING' in pg_get_functiondef(v_oid)) = 0
     OR position('GET DIAGNOSTICS v_rows = ROW_COUNT' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '609: _record_delivery_earnings patch did not land';
  END IF;
END $do$;

DO $do$
DECLARE
  v_oid oid := 'public._record_order_settlement(uuid)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_a1 text := E'          \'Order delivery fee \' || v_gross::text || \' less \' || v_rate::text || \'% platform commission\');';
  v_n1 text := E'          \'Order delivery fee \' || v_gross::text || \' less \' || v_rate::text || \'% platform commission\')\n  ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING;\n  -- 609 (review item 4, race loser): the ON CONFLICT above makes the\n  -- loser a no-op for the ledger, but without an early return it would\n  -- still run the notification/subsidy/audit code below, including a\n  -- settlement-notification INSERT ... WHERE NOT EXISTS with no unique\n  -- constraint, i.e. a duplicate push to the driver. A loser returns.\n  GET DIAGNOSTICS v_rows = ROW_COUNT;\n  IF v_rows = 0 THEN\n    RETURN;\n  END IF;';
  v_d1 text := E'  v_is_cash boolean;\nBEGIN';
  v_d2 text := E'  v_is_cash boolean;\n  v_rows integer;\nBEGIN';
  v_e1 text := E'  ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING;';
  v_e2 text := E'  ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING;\n  -- 609 (review item 4, race loser): the ON CONFLICT above makes the\n  -- loser a no-op for the ledger, but without an early return it would\n  -- still run the notification/subsidy/audit code below, including a\n  -- settlement-notification INSERT ... WHERE NOT EXISTS with no unique\n  -- constraint, i.e. a duplicate push to the driver. A loser returns.\n  GET DIAGNOSTICS v_rows = ROW_COUNT;\n  IF v_rows = 0 THEN\n    RETURN;\n  END IF;';
BEGIN
  IF position('GET DIAGNOSTICS v_rows = ROW_COUNT' in v_def) > 0 THEN
    RAISE NOTICE '609: _record_order_settlement already patched';
    RETURN;
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_oid) THEN
    RAISE EXCEPTION '609 A0: _record_order_settlement is not SECURITY DEFINER';
  END IF;
  -- 609 A0 pin (review note 1182): live md5(prosrc) of this function,
  -- supplied by the security team 2026-12-02. The patch fails loudly if
  -- the live body has drifted from the pinned one — re-pin from the live
  -- body before applying; never guess a value.
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid)) <> '597ed8e1686b2ec19f637489352a11de' THEN
    RAISE EXCEPTION '609 A0: _record_order_settlement body drifted; expected md5(prosrc)=597ed8e1686b2ec19f637489352a11de, got % — re-pin from the live body before applying',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  -- Declare the row-count variable (exactly once: v_is_cash closes the
  -- DECLARE block in the 595 body; verified against 595, the last
  -- redefinition before 609).
  IF (length(v_def) - length(replace(v_def, v_d1, ''))) / length(v_d1) <> 1 THEN
    RAISE EXCEPTION '609 A0: _record_order_settlement DECLARE anchor not found exactly once (body drifted); md5(prosrc)=%',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  v_def := replace(v_def, v_d1, v_d2);
  IF position('ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING' in v_def) > 0 THEN
    -- A previous 609 run already added the backstop; only the early return is missing.
    IF (length(v_def) - length(replace(v_def, v_e1, ''))) / length(v_e1) <> 1 THEN
      RAISE EXCEPTION '609 A0: _record_order_settlement ON CONFLICT anchor not found exactly once (body drifted); md5(prosrc)=%',
        md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
    END IF;
    v_def := replace(v_def, v_e1, v_e2);
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
      RAISE EXCEPTION '609 A0: _record_order_settlement anchor not found exactly once (body drifted); md5(prosrc)=%',
        md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
    END IF;
    v_def := replace(v_def, v_a1, v_n1);
  END IF;
  EXECUTE v_def;
  IF position('ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING' in pg_get_functiondef(v_oid)) = 0
     OR position('GET DIAGNOSTICS v_rows = ROW_COUNT' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '609: _record_order_settlement patch did not land';
  END IF;
END $do$;

-- ─── §4 item 24: drivers.earnings_balance mirrors SUM(driver_earnings) ───
CREATE OR REPLACE FUNCTION public._sync_driver_earnings_balance()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 609 (review item 24): the counter is a mirror of the ledger. Recompute
  -- it from SUM(driver_earnings.amount) for every affected driver on any
  -- earnings write. SECURITY DEFINER as postgres, so the
  -- drivers_guard_sensitive_fields trigger (authenticated/anon only) does
  -- not block the maintenance update.
  -- Lock the drivers row FIRST (review note 1206): two concurrent earnings
  -- writes for the same driver serialize on that row lock, so the second
  -- trigger's SUM sees the first write's committed row and cannot store a
  -- stale total. The SUM itself runs in its own statement after the lock.
  IF TG_OP = 'DELETE' THEN
    PERFORM 1 FROM public.drivers WHERE id = OLD.driver_id FOR UPDATE;
    UPDATE public.drivers d
       SET earnings_balance = (SELECT COALESCE(SUM(e.amount), 0)
                                 FROM public.driver_earnings e
                                WHERE e.driver_id = OLD.driver_id)
     WHERE d.id = OLD.driver_id;
    RETURN OLD;
  END IF;
  PERFORM 1 FROM public.drivers WHERE id = NEW.driver_id FOR UPDATE;
  UPDATE public.drivers d
     SET earnings_balance = (SELECT COALESCE(SUM(e.amount), 0)
                               FROM public.driver_earnings e
                              WHERE e.driver_id = NEW.driver_id)
   WHERE d.id = NEW.driver_id;
  IF TG_OP = 'UPDATE' AND OLD.driver_id IS DISTINCT FROM NEW.driver_id THEN
    PERFORM 1 FROM public.drivers WHERE id = OLD.driver_id FOR UPDATE;
    UPDATE public.drivers d
       SET earnings_balance = (SELECT COALESCE(SUM(e.amount), 0)
                                 FROM public.driver_earnings e
                                WHERE e.driver_id = OLD.driver_id)
     WHERE d.id = OLD.driver_id;
  END IF;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public._sync_driver_earnings_balance() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_sync_driver_earnings_balance ON public.driver_earnings;
CREATE TRIGGER trg_sync_driver_earnings_balance
  AFTER INSERT OR UPDATE OR DELETE ON public.driver_earnings
  FOR EACH ROW EXECUTE FUNCTION public._sync_driver_earnings_balance();

-- One-time backup (606 pattern, review note 1183): capture every row the
-- resync below is about to change — driver id + old balance — BEFORE the
-- UPDATE, so the 609 rollback can restore exactly those rows. The table
-- is created by 609 itself at apply time and kept afterwards as an audit
-- trail; no other migration writes to it. The reconcile joins
-- driver_earnings.driver_id to drivers.id (NOT user_id). Prod check
-- 2026-12-02: 0 differing rows (4 drivers, 2 earnings rows) — the backup
-- may legitimately be empty.
CREATE TABLE IF NOT EXISTS public.drivers_earnings_balance_609_backup (
  driver_id uuid NOT NULL PRIMARY KEY,
  old_earnings_balance numeric NOT NULL,
  backed_up_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.drivers_earnings_balance_609_backup ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.drivers_earnings_balance_609_backup FROM anon, authenticated;

INSERT INTO public.drivers_earnings_balance_609_backup (driver_id, old_earnings_balance)
SELECT d.id, COALESCE(d.earnings_balance, 0)
  FROM public.drivers d
 WHERE d.earnings_balance IS DISTINCT FROM
       (SELECT COALESCE(SUM(e.amount), 0)
          FROM public.driver_earnings e
         WHERE e.driver_id = d.id)
ON CONFLICT DO NOTHING;

-- One-time resync, same shape as the 225 backfill: settlement credits
-- written before this trigger existed left the counter behind the ledger.
UPDATE public.drivers d
   SET earnings_balance = s.earn
  FROM (SELECT d2.id,
               (SELECT COALESCE(SUM(amount), 0)
                  FROM public.driver_earnings e
                 WHERE e.driver_id = d2.id) AS earn
          FROM public.drivers d2) s
 WHERE d.id = s.id
   AND d.earnings_balance IS DISTINCT FROM s.earn;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'trg_sync_driver_earnings_balance'
                    AND tgrelid = 'public.driver_earnings'::regclass) THEN
    RAISE EXCEPTION '609: trg_sync_driver_earnings_balance missing';
  END IF;
  IF EXISTS (SELECT 1 FROM public.drivers d
              WHERE d.earnings_balance IS DISTINCT FROM
                    (SELECT COALESCE(SUM(e.amount), 0)
                       FROM public.driver_earnings e
                      WHERE e.driver_id = d.id)) THEN
    RAISE EXCEPTION '609: drivers.earnings_balance still drifts from SUM(driver_earnings)';
  END IF;
END $$;

-- ─── §5 item 20: no PUBLIC write-class grants on public base tables ─────
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT table_schema, table_name FROM information_schema.tables
            WHERE table_schema = 'public' AND table_type = 'BASE TABLE' LOOP
    EXECUTE format('REVOKE INSERT, UPDATE, DELETE, TRUNCATE, TRIGGER ON %I.%I FROM PUBLIC',
                   r.table_schema, r.table_name);
  END LOOP;
  IF EXISTS (SELECT 1 FROM information_schema.role_table_grants
              WHERE table_schema = 'public' AND grantee = 'PUBLIC'
                AND privilege_type IN ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'TRIGGER')) THEN
    RAISE EXCEPTION '609: PUBLIC still holds write-class grants on public tables';
  END IF;
END $$;
