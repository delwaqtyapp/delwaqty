-- 1390: the wallet bucket tags, carried from 851, and the 837 state check.
-- Re-cut of 1347 (PR #1787) on master cd19c6d5. Production's high-water moved to 1386
-- under 1347, so the carrier rides a new number. One recomposition, found by re-reading
-- the chain for this re-cut: 1347 installed 851's my_day_movement body and 851's
-- account_day_totals view, but 919 rewrote both to carry direct payments and 1285
-- re-stated 919's finals, and 1339 then taught the day view that a collected
-- refusal_fee is cash in hand - so 1347 as written would have regressed the day figures on
-- the chain while delivering them to production. This file installs the 919/1285/1339 final
-- bodies verbatim (order_direct_payments and the refusal_fee in_hand rule in the view,
-- direct_added in the movement).
-- Everything else was re-verified unchanged at cd19c6d5: _wallet_resolve_account,
-- my_wallet_summary, account_wallet_balances and _pay_shop_cancel_compensation already
-- match the chain finals byte for byte; the five bucket expressions match 1285's; the
-- $known$ lists are the chain-end sets (platform_coupon included; 1384 writes
-- cancellation_compensation, which the driver_earnings CASE already maps); the cancel-core
-- splice anchors still occur exactly once in 633's body; and the 837 assertions still
-- hold in 1363's cashier_sync_push body.

--
-- WHY THIS FILE EXISTS. 851 is on master and has never run on production: production's registry
-- high-water is 1290 and 851 has no row there, so the applier will never select it again. The
-- keeper measured the objects, not the filenames: the five `bucket` columns are absent, and so are
-- their five CHECK constraints. The five ledgers themselves exist, from 749 and the baseline, so
-- nothing above the high-water reads a bucket and nothing fails for want of it. The absence is
-- silent, which is the same shape as the rest of the eight.
--
-- WHAT IS ABSENT ON PRODUCTION: the five generated `bucket` columns, the five NOT NULL checks on
-- them, 'gift_cover' in the merchant_cash_ledger kind CHECK, the two read views, the three RPCs
-- (my_wallet_summary, my_day_movement, _wallet_resolve_account), the shop-cancel compensation
-- function, and the one-line call 851 splices into _cashier_cancel_delivery_core.
--
-- THE EDITS TO 851'S BODY, all of them idempotence:
--   * DROP TABLE IF EXISTS _851_pre before the snapshot, so a replay in the same session cannot
--     collide with the temp table the previous run left before its own drop.
--   * the five ADD CONSTRAINT ... CHECK (bucket IS NOT NULL) become one guarded block, because ADD
--     CONSTRAINT has no IF NOT EXISTS. The constraint names are 851's, so a database where 851
--     applied finds them and adds nothing.
--   * the $known$ list for merchant_cash_ledger gains 'gift_cover' and 'platform_coupon'. 851 adds
--     gift_cover itself, just below that block, so on a replay it is already live and the guard
--     would refuse the body it wrote; platform_coupon is 1168's, added after 851, and 1168 has a
--     production row, so the live CHECK there already allows it. The list has to be the CHECK's
--     set at the moment this runs, not 851's set at its own A0. The other four lists are already
--     the final sets: driver_earnings' six kinds are the baseline's five plus 849's
--     cancellation_compensation, and no file after 851 alters either commission ledger's kinds.
--
-- THE RULE, for the next carrier that re-runs a file's own guard: hand the guard the list the
-- CHAIN ends with, never the list the guard held at the point it was written. 851's A0 was correct
-- on the database 851 ran against and is wrong on the database this carrier runs against, because
-- the interval between them contains the very rows 851 and 1168 went on to add. A guard that
-- re-runs a list from the point the list was written, rather than the list the chain ends with,
-- refuses the exact state it is meant to accept. That is not a reason to weaken the guard: it is
-- the reason to read every list it carries forward against the live definition first. Every other statement in 851 is replay-safe as written: ADD COLUMN
--     IF NOT EXISTS, the kind CHECK read from the live definition and re-added, CREATE OR REPLACE on
--     the views and functions, and the core splice's own "already patched, skipping" branch.
--
-- TWO THINGS I CHECKED RATHER THAN ASSUMED. No other file in the tree adds a column named `bucket`
-- to any of these five tables, so the carrier cannot create a second set beside 851's. And 851 is
-- the only file that adds these constraints: `merchant_cash_ledger_kind_check` is rewritten by 749,
-- 851 and 1168 and by nothing else, and the other four checks are untouched after their own file.
--
-- WHAT IT DOES NOT DO: it does not change 851's logic. The bucket mapping, the reconcile, the
-- headline rules and the compensation hook are 851's, and the reconcile still fails the file if any
-- account's sums move.
--
-- THE 837 HALF OF THIS CARRIER IS A CHECK, NOT AN INSTALL. 837 was carried to production by
-- 881_carries_837_shift_float_correction.sql, which exists for the same reason this file does, and
-- 881 has a production row: at its turn production's cashier_sync_push was 837's pre-image and its
-- five-argument close was present, so 881 installed both. 1000, 1115, 1242, 1243, 1245 and 1252
-- then patched cashier_sync_push forward from that body (1115 re-emits the shift_open arm and keeps
-- 837's ON CONFLICT DO UPDATE verbatim), and 984 installed the returns-aware close. So both of
-- 837's changes are live there, and installing 837's own body from this file would replace 1252's
-- with an older one. This block asserts the two behaviours instead, by what the bodies do and not
-- by their hashes: a hash answers "is this exact body installed", which is the right question for a
-- pin and the wrong one for whether a change landed.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint). Rollback:
-- supabase/rollback/1390_wallet_accounting_rollback.sql

-- ───────────────────────────── A0: preconditions ─────────────────────────
-- Every object this file depends on is proved to exist. A guard clause that is
-- silently skipped is how a migration "applies" and then fails at the first INSERT.
DO $a0$
DECLARE
  t text;
  f text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'merchant_ledger','merchant_cash_ledger','merchant_cash_balances',
    'merchant_commission_ledger','merchant_commission_accounts',
    'driver_earnings','driver_commission_ledger','driver_commission_accounts',
    'driver_obligations','merchants','drivers','orders','rides',
    'order_direct_payments','merchant_wallet_settings'
  ] LOOP
    IF to_regclass('public.' || t) IS NULL THEN
      RAISE EXCEPTION '851 A0: table public.% is missing', t;
    END IF;
  END LOOP;
  FOREACH f IN ARRAY ARRAY[
    'public._driver_withdrawable_balance(uuid)',
    'public._merchant_cash_credit(uuid,numeric,uuid,text,text,uuid)',
    'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)',
    'public._dwallet_post(uuid,text,numeric,uuid,text,uuid)',
    'public._is_owner_uid(uuid)'
  ] LOOP
    IF to_regprocedure(f) IS NULL THEN
      RAISE EXCEPTION '851 A0: function % is missing', f;
    END IF;
  END LOOP;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='merchant_wallet_settings'
                    AND column_name='reconcile_from') THEN
    RAISE EXCEPTION '851 A0: merchant_wallet_settings.reconcile_from is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='driver_obligations'
                    AND column_name='status') THEN
    RAISE EXCEPTION '851 A0: driver_obligations.status is missing';
  END IF;
  -- exactly one kind CHECK on merchant_cash_ledger, found by definition not by name
  IF (SELECT count(*) FROM pg_constraint
       WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
         AND pg_get_constraintdef(oid) LIKE '%guarantee_payout%') <> 1 THEN
    RAISE EXCEPTION '851 A0: merchant_cash_ledger kind CHECK not found exactly once';
  END IF;
END
$a0$;

-- ───────────────────── every live kind must be a known one ──────────────
-- The bucket of each ledger is decided per ledger (a driver_earnings row is
-- 'compensations' only for cancellation_compensation; every other row of every other
-- ledger has its ledger's single bucket). That mapping is complete by construction, but a
-- NEW kind should still be looked at by a person. So: read every kind the live CHECKs
-- allow and abort if one is not in the list below. Add the kind, decide its bucket, rerun.
DO $known$
DECLARE r record; lit text; bad text := '';
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('public.merchant_ledger',            'entry_type', ARRAY['credit','debit','reversal']),
    -- 1390: the list has to be the CHECK's set at the moment this runs, not 851's set at its own
    -- A0. 'gift_cover' is 851's own, added below this block, so on a replay it is already live.
    -- 'platform_coupon' is 1168's, added after 851, and 1168 has a production row, so the live
    -- CHECK there allows it. Without both, this guard refuses a database it could fix.
    ('public.merchant_cash_ledger',       'kind',       ARRAY['stop_remittance_shortfall','guarantee_payout','customer_refusal','merchant_borne_excess','adjust','payout','gift_cover','platform_coupon']),
    -- 1398: 'refusal_delivery_fee' and its reversal are 1398's merchant kinds, added to
    -- the kind CHECK after this list was written; 1398 decided their bucket itself - a
    -- refusal fee is merchant dues, which is this ledger's constant bucket below.
    ('public.merchant_commission_ledger', 'kind',       ARRAY['topup','commission','delivery_commission','commission_reversal','delivery_commission_reversal','adjust','refusal_delivery_fee','refusal_delivery_fee_reversal']),
    -- 1390: 'refusal_fee' is 1339's, added to the type CHECK after 1285's list was written;
    -- 1339 decided its bucket itself - the captain holds the cash, so it lands in 'earnings'
    -- through the generated column's ELSE branch below, which is the branch 851 wrote.
    ('public.driver_earnings',            'type',       ARRAY['trip','bonus','tip','withdrawal','adjustment','cancellation_compensation','refusal_fee']),
    ('public.driver_commission_ledger',   'kind',       ARRAY['topup','commission','commission_reversal','adjust','trip_start_no_scan_penalty'])
  ) v(tbl, col, known) LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_constraint
                    WHERE conrelid = r.tbl::regclass AND contype = 'c'
                      AND pg_get_constraintdef(oid) ~ ('\(' || r.col || ' = ANY')) THEN
      RAISE EXCEPTION '851 kinds: % has no CHECK on %, so its kinds cannot be verified', r.tbl, r.col;
    END IF;
    FOR lit IN SELECT DISTINCT m[1]
                 FROM pg_constraint c, regexp_matches(pg_get_constraintdef(c.oid), '''([^'']+)''::text', 'g') m
                WHERE c.conrelid = r.tbl::regclass AND c.contype = 'c'
                  AND pg_get_constraintdef(c.oid) ~ ('\(' || r.col || ' = ANY') LOOP
      IF NOT (lit = ANY (r.known)) THEN bad := bad || r.tbl || ':' || lit || ' '; END IF;
    END LOOP;
  END LOOP;
  IF bad <> '' THEN
    RAISE EXCEPTION '851 kinds: live kinds with no decided bucket: %', bad;
  END IF;
END
$known$;

-- ───────────────────── pre-migration snapshot, per account ───────────────
-- Held in a session temp table (dropped explicitly after the reconcile, so it does not
-- depend on the runner's transaction wrapping). The reconcile below compares the
-- bucket-tagged sums against it and RAISEs on any difference.
DROP TABLE IF EXISTS _851_pre;
CREATE TEMP TABLE _851_pre AS
  SELECT 'merchant_ledger'::text AS src, merchant_id AS acct,
         sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END)::numeric AS total,
         count(*)::bigint AS n
    FROM public.merchant_ledger GROUP BY merchant_id
  UNION ALL
  SELECT 'merchant_cash_ledger', merchant_id, sum(amount)::numeric, count(*)
    FROM public.merchant_cash_ledger GROUP BY merchant_id
  UNION ALL
  SELECT 'merchant_commission_ledger', merchant_id, sum(amount)::numeric, count(*)
    FROM public.merchant_commission_ledger GROUP BY merchant_id
  UNION ALL
  SELECT 'driver_earnings', driver_id, sum(amount)::numeric, count(*)
    FROM public.driver_earnings GROUP BY driver_id
  UNION ALL
  SELECT 'driver_commission_ledger', driver_id, sum(amount)::numeric, count(*)
    FROM public.driver_commission_ledger GROUP BY driver_id;

-- ───────────────────── gift_cover joins the merchant cash kinds ──────────
-- Platform-paid credit to the merchant for a customer gift credit on an order.
-- Written by the money path only (second half), never by a person.
DO $k$
DECLARE c text; def text; kinds text[];
BEGIN
  SELECT conname, pg_get_constraintdef(oid) INTO STRICT c, def FROM pg_constraint
   WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
     AND pg_get_constraintdef(oid) LIKE '%guarantee_payout%';
  -- The list is read from the live CHECK, never retyped, so a kind added after the
  -- original table (749 added 'payout') cannot be dropped by this rewrite.
  SELECT array_agg(t.m[1] ORDER BY t.ord) INTO kinds
    FROM regexp_matches(def, '''([^'']+)''::text', 'g') WITH ORDINALITY AS t(m, ord);
  IF kinds IS NULL OR NOT ('payout' = ANY(kinds)) OR NOT ('guarantee_payout' = ANY(kinds)) THEN
    RAISE EXCEPTION '851: merchant_cash_ledger kind CHECK was not read as expected: %', def;
  END IF;
  IF NOT ('gift_cover' = ANY(kinds)) THEN kinds := kinds || 'gift_cover'::text; END IF;
  EXECUTE format('ALTER TABLE public.merchant_cash_ledger DROP CONSTRAINT %I', c);
  EXECUTE format('ALTER TABLE public.merchant_cash_ledger ADD CONSTRAINT merchant_cash_ledger_kind_check CHECK (kind IN (%s))',
                 (SELECT string_agg(quote_literal(k), ',') FROM unnest(kinds) k));
END
$k$;

-- ───────────────────── bucket columns (generated, stored) ────────────────
-- A generated column is computed by the table rewrite, so the append-only triggers
-- on these tables (they block UPDATE and DELETE) are never involved.
ALTER TABLE public.merchant_ledger
  ADD COLUMN IF NOT EXISTS bucket text GENERATED ALWAYS AS (
    'earnings'::text) STORED;
ALTER TABLE public.merchant_cash_ledger
  ADD COLUMN IF NOT EXISTS bucket text GENERATED ALWAYS AS (
    'compensations'::text) STORED;
ALTER TABLE public.merchant_commission_ledger
  ADD COLUMN IF NOT EXISTS bucket text GENERATED ALWAYS AS (
    'dues'::text) STORED;
ALTER TABLE public.driver_earnings
  ADD COLUMN IF NOT EXISTS bucket text GENERATED ALWAYS AS (
    CASE WHEN type = 'cancellation_compensation' THEN 'compensations' ELSE 'earnings' END) STORED;
ALTER TABLE public.driver_commission_ledger
  ADD COLUMN IF NOT EXISTS bucket text GENERATED ALWAYS AS (
    'dues'::text) STORED;

-- ADD COLUMN IF NOT EXISTS skips silently when a column of that name already exists.
-- Prove each one is OURS: generated, stored.
DO $g$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['merchant_ledger','merchant_cash_ledger','merchant_commission_ledger',
                           'driver_earnings','driver_commission_ledger'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_attribute
                    WHERE attrelid = ('public.' || t)::regclass AND attname = 'bucket'
                      AND NOT attisdropped AND attgenerated = 's') THEN
      RAISE EXCEPTION '851: %.bucket exists but is not the generated column', t;
    END IF;
  END LOOP;
END
$g$;

-- A kind with no mapping must not be silently unbucketed. Checked now over existing rows.
-- 1390: the same five constraints, each added only when it is not there. ADD CONSTRAINT has no
-- IF NOT EXISTS, so this is the guard that makes the statement replay-safe; the constraint names
-- are 851's, unchanged, because a database where 851 applied already carries these five by name.
DO $bk$
DECLARE
  t text;
  c text;
BEGIN
  FOREACH t IN ARRAY ARRAY['merchant_ledger','merchant_cash_ledger','merchant_commission_ledger',
                           'driver_earnings','driver_commission_ledger'] LOOP
    c := t || '_bucket_known';
    IF NOT EXISTS (SELECT 1 FROM pg_constraint
                    WHERE conrelid = ('public.' || t)::regclass AND conname = c) THEN
      EXECUTE format('ALTER TABLE public.%I ADD CONSTRAINT %I CHECK (bucket IS NOT NULL)', t, c);
    END IF;
  END LOOP;
END
$bk$;

-- ───────────────────── reconcile, or the migration fails ─────────────────
-- Per account and per ledger: the sum over all buckets and the row count must equal the
-- snapshot taken before any change.
DO $r$
DECLARE v_bad integer; v_detail text;
BEGIN
  WITH post AS (
    SELECT 'merchant_ledger'::text AS src, merchant_id AS acct,
           sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END)::numeric AS total,
           count(*)::bigint AS n
      FROM public.merchant_ledger GROUP BY merchant_id
    UNION ALL SELECT 'merchant_cash_ledger', merchant_id, sum(amount)::numeric, count(*)
      FROM public.merchant_cash_ledger GROUP BY merchant_id
    UNION ALL SELECT 'merchant_commission_ledger', merchant_id, sum(amount)::numeric, count(*)
      FROM public.merchant_commission_ledger GROUP BY merchant_id
    UNION ALL SELECT 'driver_earnings', driver_id, sum(amount)::numeric, count(*)
      FROM public.driver_earnings GROUP BY driver_id
    UNION ALL SELECT 'driver_commission_ledger', driver_id, sum(amount)::numeric, count(*)
      FROM public.driver_commission_ledger GROUP BY driver_id
  ), diff AS (
    SELECT COALESCE(a.src, b.src) AS src, COALESCE(a.acct, b.acct) AS acct
      FROM _851_pre a FULL JOIN post b ON a.src = b.src AND a.acct = b.acct
     WHERE a.total IS DISTINCT FROM b.total OR a.n IS DISTINCT FROM b.n
  )
  SELECT count(*), string_agg(src || ':' || acct::text, ', ' ORDER BY src, acct)
    INTO v_bad, v_detail FROM (SELECT * FROM diff LIMIT 20) d;
  IF v_bad > 0 THEN
    RAISE EXCEPTION '851 reconcile FAILED: % account(s) differ from the pre-migration sums: %', v_bad, v_detail;
  END IF;

  -- Buckets must partition the rows: no row in a bucket its ledger does not own.
  IF EXISTS (SELECT 1 FROM public.merchant_ledger WHERE bucket IS DISTINCT FROM 'earnings')
     OR EXISTS (SELECT 1 FROM public.merchant_cash_ledger WHERE bucket IS DISTINCT FROM 'compensations')
     OR EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE bucket IS DISTINCT FROM 'dues')
     OR EXISTS (SELECT 1 FROM public.driver_earnings WHERE bucket IS NULL OR bucket NOT IN ('earnings','compensations'))
     OR EXISTS (SELECT 1 FROM public.driver_commission_ledger WHERE bucket IS DISTINCT FROM 'dues') THEN
    RAISE EXCEPTION '851 reconcile FAILED: a ledger row carries an unexpected bucket';
  END IF;

  -- Pre-existing drift between a stored balance and its ledger is NOT caused by this file and is
  -- not fixed by it. It is reported, because a headline built on a drifted balance is wrong.
  FOR v_detail IN
    SELECT 'merchant_commission_accounts ' || a.merchant_id::text || ' balance ' || a.balance::text
           || ' ledger ' || COALESCE(l.s, 0)::text
      FROM public.merchant_commission_accounts a
      LEFT JOIN (SELECT merchant_id, sum(amount) s FROM public.merchant_commission_ledger GROUP BY 1) l
        ON l.merchant_id = a.merchant_id
     WHERE a.balance IS DISTINCT FROM COALESCE(l.s, 0)
    UNION ALL
    SELECT 'driver_commission_accounts ' || a.driver_id::text || ' balance ' || a.balance::text
           || ' ledger ' || COALESCE(l.s, 0)::text
      FROM public.driver_commission_accounts a
      LEFT JOIN (SELECT driver_id, sum(amount) s FROM public.driver_commission_ledger GROUP BY 1) l
        ON l.driver_id = a.driver_id
     WHERE a.balance IS DISTINCT FROM COALESCE(l.s, 0)
    UNION ALL
    SELECT 'merchant_cash_balances ' || a.merchant_id::text || ' balance ' || a.balance::text
           || ' ledger ' || COALESCE(l.s, 0)::text
      FROM public.merchant_cash_balances a
      LEFT JOIN (SELECT merchant_id, sum(amount) s FROM public.merchant_cash_ledger GROUP BY 1) l
        ON l.merchant_id = a.merchant_id
     WHERE a.balance IS DISTINCT FROM COALESCE(l.s, 0)
  LOOP
    RAISE WARNING '851 pre-existing balance/ledger drift: %', v_detail;
  END LOOP;
END
$r$;

DROP TABLE IF EXISTS _851_pre;

-- ───────────────────── views (no client grants) ──────────────────────────
-- Clients never read these. They read the RPCs below, which resolve the caller to his own
-- account. A direct SELECT on a money view with no row filter is a leak.
CREATE OR REPLACE VIEW public.account_day_totals AS
WITH rows_ AS (
  SELECT 'merchant'::text AS account_type, l.merchant_id AS account_id, l.created_at, l.bucket,
         l.entry_type AS kind,
         CASE WHEN l.entry_type = 'credit' THEN l.amount ELSE -l.amount END AS amt,
         false AS in_hand
    FROM public.merchant_ledger l
  UNION ALL
  SELECT 'merchant', l.merchant_id, l.created_at, l.bucket, l.kind, l.amount, false
    FROM public.merchant_cash_ledger l
  UNION ALL
  SELECT 'merchant', l.merchant_id, l.created_at, l.bucket, l.kind, l.amount, false
    FROM public.merchant_commission_ledger l
  UNION ALL
  -- 919's sixth branch, carried verbatim: a confirmed direct payment on a
  -- delivered order, the same predicate and amount earnings_direct uses.
  SELECT 'merchant', d.merchant_id, COALESCE(d.confirmed_at, d.created_at), 'earnings',
         'direct_payment', o.subtotal, false
    FROM public.order_direct_payments d
    JOIN public.orders o ON o.id = d.order_id
   WHERE d.state = 'confirmed' AND o.status = 'delivered'
  UNION ALL
  -- 1339: a refusal_fee row exists only when the captain collected the fee in
  -- cash at the door, so it is in hand unconditionally, like a cash trip.
  SELECT 'captain', e.driver_id, COALESCE(e.created_at, now()), e.bucket, e.type, e.amount,
         (e.type = 'refusal_fee'
          OR (e.type = 'trip' AND (lower(COALESCE(o.payment_method, '')) = 'cash'
                               OR lower(COALESCE(r.payment_method, '')) = 'cash')))
    FROM public.driver_earnings e
    LEFT JOIN public.orders o ON o.id = e.order_id
    LEFT JOIN public.rides  r ON r.id = e.ride_id
  UNION ALL
  SELECT 'captain', l.driver_id, l.created_at, l.bucket, l.kind, l.amount, false
    FROM public.driver_commission_ledger l
)
SELECT account_type,
       account_id,
       (created_at AT TIME ZONE 'Africa/Cairo')::date AS day,
       bucket,
       kind,
       in_hand,
       COALESCE(sum(amt) FILTER (WHERE amt > 0), 0)::numeric(14,2)  AS added,
       COALESCE(-sum(amt) FILTER (WHERE amt < 0), 0)::numeric(14,2) AS deducted,
       COALESCE(sum(amt), 0)::numeric(14,2)                         AS net,
       count(*)::integer                                            AS entries
  FROM rows_
 GROUP BY account_type, account_id, (created_at AT TIME ZONE 'Africa/Cairo')::date, bucket, kind, in_hand;

CREATE OR REPLACE VIEW public.account_wallet_balances AS
SELECT 'merchant'::text AS account_type,
       m.id AS account_id,
       m.owner_user_id,
       COALESCE(el.s, 0)::numeric(14,2)                                  AS earnings,
       COALESCE(cl.s, 0)::numeric(14,2)                                  AS compensations,
       (COALESCE(el.s, 0) + COALESCE(cl.s, 0))::numeric(14,2)            AS owed_to_you,
       GREATEST(-COALESCE(ca.balance, 0), 0)::numeric(14,2)              AS dues,
       CASE WHEN COALESCE(pend.n, 0) = 0
            THEN GREATEST(COALESCE(el.s, 0) + COALESCE(cl.s, 0)
                          - GREATEST(-COALESCE(ca.balance, 0), 0), 0)::numeric(14,2)
       END                                                               AS available,
       CASE WHEN COALESCE(pend.n, 0) = 0
            THEN GREATEST(GREATEST(-COALESCE(ca.balance, 0), 0)
                          - (COALESCE(el.s, 0) + COALESCE(cl.s, 0)), 0)::numeric(14,2)
       END                                                               AS shortfall,
       GREATEST(COALESCE(ca.balance, 0), 0)::numeric(14,2)               AS prepaid_credit,
       COALESCE(dr.s, 0)::numeric(14,2)                                  AS earnings_direct,
       NULL::numeric(14,2)                                               AS cash_goods_held,
       NULL::timestamptz                                                 AS cash_goods_due_at,
       COALESCE(pend.n, 0)::integer                                      AS pending_commission_orders,
       (COALESCE(pend.n, 0) = 0)                                         AS dues_known,
       (el.s IS NOT NULL OR cl.s IS NOT NULL OR ca.merchant_id IS NOT NULL
        OR dr.s IS NOT NULL)                                             AS has_activity,
       now()                                                             AS as_of,
       COALESCE(po.s, 0)::numeric(14,2)                                  AS payouts
  FROM public.merchants m
  LEFT JOIN (SELECT merchant_id,
                    sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END) AS s
               FROM public.merchant_ledger GROUP BY merchant_id) el ON el.merchant_id = m.id
  LEFT JOIN (SELECT merchant_id, sum(amount) AS s
               FROM public.merchant_cash_ledger GROUP BY merchant_id) cl ON cl.merchant_id = m.id
  -- Cash already paid out (kind = payout, a negative row of the same ledger), shown as its
  -- own figure so a merchant sees why compensations dropped. Same rows, no new table.
  LEFT JOIN (SELECT merchant_id, sum(-amount) AS s
               FROM public.merchant_cash_ledger WHERE kind = 'payout' GROUP BY merchant_id) po ON po.merchant_id = m.id
  LEFT JOIN public.merchant_commission_accounts ca ON ca.merchant_id = m.id
  LEFT JOIN (SELECT o.merchant_id, sum(o.subtotal) AS s
               FROM public.orders o
               JOIN public.order_direct_payments d ON d.order_id = o.id
              WHERE o.status = 'delivered' AND d.state = 'confirmed'
              GROUP BY o.merchant_id) dr ON dr.merchant_id = m.id
  -- A delivered cash or direct-transfer order since the reconcile date with no commission row
  -- yet: the merchant's dues are not final, so the headline is unknown, not a number.
  LEFT JOIN (SELECT o.merchant_id, count(*) AS n
               FROM public.orders o
              WHERE o.status = 'delivered'
                AND o.merchant_id IS NOT NULL
                AND o.created_at >= (SELECT reconcile_from FROM public.merchant_wallet_settings WHERE id = 1)
                AND (lower(COALESCE(o.payment_method, '')) = 'cash'
                     OR EXISTS (SELECT 1 FROM public.order_direct_payments d WHERE d.order_id = o.id))
                AND NOT EXISTS (SELECT 1 FROM public.order_direct_payments d
                                 WHERE d.order_id = o.id AND d.state IN ('cancelled', 'closed_unpaid'))
                AND NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger l
                                 WHERE l.order_id = o.id AND l.kind = 'commission')
              GROUP BY o.merchant_id) pend ON pend.merchant_id = m.id
UNION ALL
SELECT 'captain'::text,
       d.id,
       d.user_id,
       (w.bal - COALESCE(c.s, 0))::numeric(14,2)                         AS earnings,
       COALESCE(c.s, 0)::numeric(14,2)                                   AS compensations,
       w.bal::numeric(14,2)                                              AS owed_to_you,
       GREATEST(-COALESCE(da.balance, 0), 0)::numeric(14,2)              AS dues,
       GREATEST(w.bal - GREATEST(-COALESCE(da.balance, 0), 0), 0)::numeric(14,2) AS available,
       GREATEST(GREATEST(-COALESCE(da.balance, 0), 0) - w.bal, 0)::numeric(14,2) AS shortfall,
       GREATEST(COALESCE(da.balance, 0), 0)::numeric(14,2)               AS prepaid_credit,
       0::numeric(14,2)                                                  AS earnings_direct,
       COALESCE(ob.s, 0)::numeric(14,2)                                  AS cash_goods_held,
       ob.due                                                            AS cash_goods_due_at,
       0                                                                 AS pending_commission_orders,
       true                                                              AS dues_known,
       (e.n IS NOT NULL OR da.driver_id IS NOT NULL OR ob.s IS NOT NULL) AS has_activity,
       now()                                                             AS as_of,
       NULL::numeric(14,2)                                               AS payouts
  FROM public.drivers d
  CROSS JOIN LATERAL (SELECT COALESCE(public._driver_withdrawable_balance(d.id), 0) AS bal) w
  LEFT JOIN (SELECT driver_id, sum(amount) AS s FROM public.driver_earnings
              WHERE bucket = 'compensations' GROUP BY driver_id) c ON c.driver_id = d.id
  LEFT JOIN (SELECT driver_id, count(*) AS n FROM public.driver_earnings GROUP BY driver_id) e ON e.driver_id = d.id
  LEFT JOIN public.driver_commission_accounts da ON da.driver_id = d.id
  LEFT JOIN (SELECT driver_id, sum(amount) AS s, min(due_at) AS due
               FROM public.driver_obligations
              WHERE kind = 'goods' AND status IN ('open', 'disputed')
              GROUP BY driver_id) ob ON ob.driver_id = d.id;

REVOKE ALL ON public.account_day_totals      FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.account_wallet_balances FROM PUBLIC, anon, authenticated;

-- ───────────────────── read RPCs ─────────────────────────────────────────
-- Resolve the caller to his own account. owner sees any account by id. A caller who owns
-- more than one merchant must say which (same rule as 749's AMBIGUOUS_MERCHANT).
CREATE OR REPLACE FUNCTION public._wallet_resolve_account(p_type text, p_id uuid,
                                                          OUT o_type text, OUT o_id uuid, OUT o_code text)
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid := auth.uid(); v_nd integer; v_nm integer;
BEGIN
  IF v_uid IS NULL THEN o_code := 'UNAUTHENTICATED'; RETURN; END IF;
  IF p_type IS NOT NULL AND p_type NOT IN ('merchant', 'captain') THEN o_code := 'INVALID_TYPE'; RETURN; END IF;
  IF p_id IS NOT NULL THEN
    IF p_type IS NULL THEN o_code := 'INVALID_TYPE'; RETURN; END IF;
    IF public._is_owner_uid(v_uid) THEN o_type := p_type; o_id := p_id; o_code := 'OK'; RETURN; END IF;
    IF p_type = 'merchant' AND EXISTS (SELECT 1 FROM public.merchants WHERE id = p_id AND owner_user_id = v_uid) THEN
      o_type := p_type; o_id := p_id; o_code := 'OK'; RETURN;
    END IF;
    IF p_type = 'captain' AND EXISTS (SELECT 1 FROM public.drivers WHERE id = p_id AND user_id = v_uid) THEN
      o_type := p_type; o_id := p_id; o_code := 'OK'; RETURN;
    END IF;
    -- unknown account and someone else's account answer the same, so this is not an id oracle
    o_code := 'NOT_ALLOWED'; RETURN;
  END IF;
  SELECT count(*) INTO v_nd FROM public.drivers WHERE user_id = v_uid;
  SELECT count(*) INTO v_nm FROM public.merchants WHERE owner_user_id = v_uid;
  IF p_type = 'captain' OR (p_type IS NULL AND v_nm = 0) THEN
    IF v_nd = 1 THEN
      SELECT 'captain', id INTO o_type, o_id FROM public.drivers WHERE user_id = v_uid;
      o_code := 'OK'; RETURN;
    END IF;
    o_code := CASE WHEN v_nd > 1 THEN 'AMBIGUOUS_ACCOUNT' ELSE 'NOT_FOUND' END; RETURN;
  END IF;
  IF p_type = 'merchant' OR (p_type IS NULL AND v_nd = 0) THEN
    IF v_nm = 1 THEN
      SELECT 'merchant', id INTO o_type, o_id FROM public.merchants WHERE owner_user_id = v_uid;
      o_code := 'OK'; RETURN;
    END IF;
    o_code := CASE WHEN v_nm > 1 THEN 'AMBIGUOUS_ACCOUNT' ELSE 'NOT_FOUND' END; RETURN;
  END IF;
  -- a caller who is both a captain and a merchant must say which
  o_code := 'AMBIGUOUS_ACCOUNT';
END;
$function$;
REVOKE ALL ON FUNCTION public._wallet_resolve_account(text, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.my_wallet_summary(p_account_type text DEFAULT NULL, p_account_id uuid DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r record; v public.account_wallet_balances%ROWTYPE;
BEGIN
  SELECT * INTO r FROM public._wallet_resolve_account(p_account_type, p_account_id);
  IF r.o_code IS DISTINCT FROM 'OK' THEN
    RETURN jsonb_build_object('ok', false, 'code', COALESCE(r.o_code, 'NOT_FOUND'));
  END IF;
  SELECT * INTO v FROM public.account_wallet_balances WHERE account_type = r.o_type AND account_id = r.o_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK',
    'account_type', v.account_type, 'account_id', v.account_id,
    'available', v.available,
    'shortfall', v.shortfall,
    'owed_to_you', v.owed_to_you,
    'earnings', v.earnings,
    'compensations', v.compensations,
    'dues', v.dues,
    'prepaid_credit', v.prepaid_credit,
    'payouts', v.payouts,
    'earnings_direct', v.earnings_direct,
    'cash_goods_held', v.cash_goods_held,
    'cash_goods_due_at', v.cash_goods_due_at,
    'dues_known', v.dues_known,
    'has_activity', v.has_activity,
    'currency', 'EGP',
    'as_of', v.as_of);
END;
$function$;

CREATE OR REPLACE FUNCTION public.my_day_movement(p_account_type text DEFAULT NULL, p_account_id uuid DEFAULT NULL,
                                                  p_day date DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r record; v_day date; v_lines jsonb; v_t record;
BEGIN
  SELECT * INTO r FROM public._wallet_resolve_account(p_account_type, p_account_id);
  IF r.o_code IS DISTINCT FROM 'OK' THEN
    RETURN jsonb_build_object('ok', false, 'code', COALESCE(r.o_code, 'NOT_FOUND'));
  END IF;
  v_day := COALESCE(p_day, (now() AT TIME ZONE 'Africa/Cairo')::date);
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'bucket', bucket, 'kind', kind, 'in_hand', in_hand,
           'added', added, 'deducted', deducted, 'net', net, 'entries', entries)
           ORDER BY bucket, kind), '[]'::jsonb)
    INTO v_lines
    FROM public.account_day_totals
   WHERE account_type = r.o_type AND account_id = r.o_id AND day = v_day;
  -- earned stays the day's slice of أرباح (the ledger); the direct money is reported as
  -- direct_added instead. Counting it in both would put a third number on the screen that
  -- disagrees with أرباح by exactly the direct sales of the day.
  SELECT COALESCE(sum(added) FILTER (WHERE bucket = 'earnings'
                                       AND kind <> 'direct_payment'), 0)  AS earned,
         COALESCE(sum(added) FILTER (WHERE bucket = 'compensations'), 0)  AS comp_added,
         COALESCE(sum(added) FILTER (WHERE kind = 'direct_payment'), 0)   AS direct_added,
         COALESCE(sum(added), 0)                                          AS added,
         COALESCE(sum(deducted), 0)                                       AS deducted,
         COALESCE(sum(net), 0)                                            AS net,
         COALESCE(sum(entries), 0)                                        AS entries
    INTO v_t
    FROM public.account_day_totals
   WHERE account_type = r.o_type AND account_id = r.o_id AND day = v_day;
  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'account_type', r.o_type, 'account_id', r.o_id, 'day', v_day,
    'has_movement', v_t.entries > 0,
    'earned', v_t.earned, 'compensations_added', v_t.comp_added,
    'direct_added', v_t.direct_added,
    'added', v_t.added, 'deducted', v_t.deducted, 'net', v_t.net,
    'lines', v_lines, 'currency', 'EGP');
END;
$function$;

REVOKE ALL ON FUNCTION public.my_wallet_summary(text, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.my_day_movement(text, uuid, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_wallet_summary(text, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.my_day_movement(text, uuid, date) TO authenticated;

-- ───────────────────── shop-cancel compensation (the money path writes it) ─
-- A shop cancels a delivery after a captain accepted and before the trip started: the
-- captain is paid the FULL delivery_fee by the platform, as the same
-- 'cancellation_compensation' row type 849 uses. Written here, by the money path, never
-- by hand. One row per order: driver_earnings_order_uidx and driver_earnings_ride_uidx
-- stay as they are and are what stops a double-post (ON CONFLICT DO NOTHING).
--
-- WHO IS THE CAPTAIN: not orders.driver_id (the finalizer clears it before this runs).
-- rides.driver_id of the order's latest ride, else delivery_batches.driver_id through
-- orders.batch_id. WINDOW: a captain exists and the ride has not started
-- (started_at IS NULL); the core already refuses IN_CUSTODY once the ride is inTrip.
DO $s0$
DECLARE c text; n int;
BEGIN
  FOREACH c IN ARRAY ARRAY['public._cashier_cancel_delivery_core(uuid,text)',
                           'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)'] LOOP
    IF to_regprocedure(c) IS NULL THEN RAISE EXCEPTION '851 seam: % is missing', c; END IF;
  END LOOP;
  FOR c IN SELECT unnest(ARRAY['rides.driver_id','rides.started_at','rides.order_id','rides.created_at',
                               'orders.batch_id','orders.delivery_fee','delivery_batches.driver_id']) LOOP
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                    WHERE table_schema='public' AND table_name=split_part(c,'.',1)
                      AND column_name=split_part(c,'.',2)) THEN
      RAISE EXCEPTION '851 seam: column % is missing', c;
    END IF;
  END LOOP;
  -- the double-post backstops must exist, proven by definition (not by name or IF NOT EXISTS)
  SELECT count(*) INTO n FROM pg_index i JOIN pg_class t ON t.oid=i.indrelid
   WHERE t.oid='public.driver_earnings'::regclass AND i.indisunique AND i.indisvalid
     AND pg_get_indexdef(i.indexrelid) ~ '\(order_id\)\s+WHERE';
  IF n <> 1 THEN RAISE EXCEPTION '851 seam: unique (order_id) index on driver_earnings not found exactly once (%)', n; END IF;
  SELECT count(*) INTO n FROM pg_index i
   WHERE i.indrelid='public.driver_earnings'::regclass AND i.indisunique AND i.indisvalid
     AND pg_get_indexdef(i.indexrelid) ~ '\(ride_id\)\s+WHERE';
  IF n <> 1 THEN RAISE EXCEPTION '851 seam: unique (ride_id) index on driver_earnings not found exactly once (%)', n; END IF;
END
$s0$;

CREATE OR REPLACE FUNCTION public._pay_shop_cancel_compensation(p_order_id uuid)
RETURNS numeric
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_fee numeric; v_batch uuid; v_ride uuid; v_ride_driver uuid; v_started timestamptz;
  v_driver uuid; v_rows int;
BEGIN
  SELECT greatest(coalesce(o.delivery_fee,0),0), o.batch_id INTO v_fee, v_batch
    FROM public.orders o WHERE o.id = p_order_id AND o.status = 'cancelled';
  IF NOT FOUND OR v_fee <= 0 THEN RETURN 0; END IF;

  SELECT r.id, r.driver_id, r.started_at INTO v_ride, v_ride_driver, v_started
    FROM public.rides r WHERE r.order_id = p_order_id
   ORDER BY r.created_at DESC LIMIT 1;
  IF v_ride IS NULL OR v_started IS NOT NULL THEN RETURN 0; END IF;

  v_driver := v_ride_driver;
  IF v_driver IS NULL AND v_batch IS NOT NULL THEN
    SELECT b.driver_id INTO v_driver FROM public.delivery_batches b WHERE b.id = v_batch;
  END IF;
  IF v_driver IS NULL THEN RETURN 0; END IF;   -- nobody had accepted: nobody wasted a trip

  INSERT INTO public.driver_earnings (driver_id, ride_id, order_id, type, amount, currency, description)
  VALUES (v_driver, v_ride, p_order_id, 'cancellation_compensation', v_fee, 'EGP',
          'Platform-borne trip compensation: the shop cancelled the delivery (order '
          || left(p_order_id::text, 8) || ')')
  ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RETURN CASE WHEN v_rows = 1 THEN v_fee ELSE 0 END;
END;
$f$;
REVOKE ALL ON FUNCTION public._pay_shop_cancel_compensation(uuid) FROM PUBLIC, anon, authenticated;

-- One added line in the core, read from the live definition at apply time.
DO $pin$
DECLARE
  d text; a1 constant text := 'PERFORM public._finalize_order_cancel(';
  a2 constant text := E'  -- The dispatch marker is not part of the finalizer; a cancelled order must';
  call constant text := E'  PERFORM public._pay_shop_cancel_compensation(p_order_id);\n\n';
  p1 int; p2 int;
BEGIN
  d := pg_get_functiondef('public._cashier_cancel_delivery_core(uuid,text)'::regprocedure);
  IF position('_pay_shop_cancel_compensation' IN d) > 0 THEN
    IF (length(d) - length(replace(d,'_pay_shop_cancel_compensation',''))) / length('_pay_shop_cancel_compensation') <> 1 THEN
      RAISE EXCEPTION '851 pin: core already carries the compensation call more than once';
    END IF;
    RAISE NOTICE '851 pin: core already patched, skipping';
    RETURN;
  END IF;
  IF (length(d) - length(replace(d,a1,''))) / length(a1) <> 1 THEN
    RAISE EXCEPTION '851 pin drift: finalizer PERFORM anchor not found exactly once in the core';
  END IF;
  IF (length(d) - length(replace(d,a2,''))) / length(a2) <> 1 THEN
    RAISE EXCEPTION '851 pin drift: dispatch-marker anchor not found exactly once in the core';
  END IF;
  p1 := position(a1 IN d); p2 := position(a2 IN d);
  IF p2 < p1 THEN RAISE EXCEPTION '851 pin drift: anchors out of order in the core'; END IF;
  EXECUTE replace(d, a2, call || a2);
  d := pg_get_functiondef('public._cashier_cancel_delivery_core(uuid,text)'::regprocedure);
  IF (length(d) - length(replace(d,'_pay_shop_cancel_compensation',''))) / length('_pay_shop_cancel_compensation') <> 1
     OR position('_pay_shop_cancel_compensation' IN d) < position(a1 IN d)
     OR position('_pay_shop_cancel_compensation' IN d) > position('dispatch_status' IN d) THEN
    RAISE EXCEPTION '851 pin: patched core is not in the expected shape';
  END IF;
END
$pin$;

-- ───────────────────── postcheck ─────────────────────────────────────────
DO $post$
BEGIN
  IF has_table_privilege('authenticated', 'public.account_wallet_balances', 'SELECT')
     OR has_table_privilege('anon', 'public.account_wallet_balances', 'SELECT')
     OR has_table_privilege('authenticated', 'public.account_day_totals', 'SELECT')
     OR has_table_privilege('anon', 'public.account_day_totals', 'SELECT') THEN
    RAISE EXCEPTION '851 postcheck: a money view is readable by a client role';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.my_wallet_summary(text,uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.my_wallet_summary(text,uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public._wallet_resolve_account(text,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '851 postcheck: RPC grants are wrong';
  END IF;
  IF (SELECT pg_get_constraintdef(oid) FROM pg_constraint
       WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND conname = 'merchant_cash_ledger_kind_check')
     NOT LIKE '%gift_cover%' THEN
    RAISE EXCEPTION '851 postcheck: gift_cover is not in the merchant_cash_ledger kind CHECK';
  END IF;
  RAISE NOTICE '851 postcheck: OK';
END
$post$;

-- ─────────── 837: the two behaviours, asserted and not installed ──────────
-- Both are live on production through 881 and the files above it (see the header). This block
-- refuses only if one of them is genuinely missing, which would mean the chain is not the chain
-- this file was written for. This block is a precondition on prior state, not a postcheck on
-- this file's work: it installs nothing for 837, so its refusals name the missing predecessor
-- and abort, the way a precondition does.
DO $check837$
DECLARE
  v_push   text;
  v_close5 text;
  v_close6 text;
BEGIN
  SELECT prosrc INTO v_push FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)');
  IF v_push IS NULL THEN
    RAISE EXCEPTION '1390 aborted: cashier_sync_push(uuid,jsonb,uuid,text) is missing, so the chain this carrier was written against is not installed here; apply 837 first, or re-review the chain';
  END IF;
  -- 837's first change: a replayed shift_open corrects the opening float while the shift is open.
  IF position('SET opening_float = EXCLUDED.opening_float' in v_push) = 0 THEN
    RAISE EXCEPTION '1390 aborted: cashier_sync_push does not correct a replayed shift opening float, so 837''s first change is not installed on this database; this carrier asserts that prior state and does not carry it - apply 837 first, or re-review the chain';
  END IF;
  IF position('pos_shifts.opening_float IS DISTINCT FROM EXCLUDED.opening_float' in v_push) = 0 THEN
    RAISE EXCEPTION '1390 aborted: cashier_sync_push updates the opening float without the open-shift and changed-value conditions, so 837''s first change is not the body installed here; apply 837 first, or re-review the drift';
  END IF;

  SELECT prosrc INTO v_close5 FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text)');
  SELECT prosrc INTO v_close6 FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)');
  IF v_close6 IS NULL THEN
    RAISE EXCEPTION '1390 aborted: cashier_daily_close has no six-argument form, so 837''s second change is not installed on this database; apply 837 first, or re-review the chain';
  END IF;
  IF v_close5 IS NOT NULL THEN
    RAISE EXCEPTION '1390 aborted: both closes exist, which is not a state 837 leaves - it drops the five-argument one and no later file re-creates it; re-review the chain before this carrier runs';
  END IF;
  IF position('p_opening_float' in v_close6) = 0 THEN
    RAISE EXCEPTION '1390 aborted: the six-argument close does not take p_opening_float, so 837''s second change is not the body installed here; apply 837 first, or re-review the drift';
  END IF;
  RAISE NOTICE '1390: 837''s two changes are live (the shift_open correction and the six-argument close); this file installs nothing for them';
END
$check837$;
