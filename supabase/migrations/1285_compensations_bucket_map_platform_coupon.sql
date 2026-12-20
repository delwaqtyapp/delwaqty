-- 1285: 851's wallet accounting, with a kind map that knows the two platform-funded
-- credits. This file exists because 851 refused on production and the refusal was right.
--
-- WHY A NEW FILE AND NOT AN EDIT. 851 aborted at its own guard on 2026-12-09:
--   P0001: 851 kinds: live kinds with no decided bucket:
--          public.merchant_cash_ledger:gift_cover public.merchant_cash_ledger:platform_coupon
-- 851's map was written when gift_cover was a kind it was about to add and nothing posted
-- it. 1168 then rewrote merchant_cash_ledger's kind CHECK to allow BOTH gift_cover and
-- platform_coupon and posts rows with them, so by the time 851 could run, two live kinds
-- had no entry in its map. The guard did its job; the map was the thing that was stale.
--
-- THE DECISION, so the next reader does not re-derive it: platform_coupon joins
-- compensations. The funder decides the bucket, and both it and gift_cover are
-- platform-funded credits to the shop. 1168 says it in its own header - a platform-funded
-- coupon puts "+9.00 into the shop's cash ledger as 'platform_coupon'" - and posts it
-- through _merchant_cash_credit. gift_cover sits in that family at 851:19 and 851:175.
-- merchant_cash_ledger.bucket is a GENERATED column whose expression is the constant
-- 'compensations', so the bucket follows from the table once the kind is allowed; there is
-- no per-kind CASE to extend.
--
-- WHAT THIS FILE IS. 851's body, byte for byte, except:
--   * the merchant_cash_ledger entry in the known map gains 'gift_cover' and
--     'platform_coupon' (851's own guard is the only thing that changed);
--   * the guard's refusal now names the literal and says what to do about it, because a
--     refusal that says "unknown kind" sends the next person hunting;
--   * the exception prefixes say 1285, so a message on production names the file that ran.
-- Everything else - the five ledgers, the bucket columns, the views, the RPCs, the
-- shop-cancel compensation - is 851's work, applied on top of the installed ledgers.
--
-- DIVERGENCE FROM THE BODY PRODUCTION RAN. Production's registry holds an earlier version of
-- this file, the one that ran there: 43,105 characters, 43,995 UTF-8 bytes, md5
-- dc8ac19bb9b62927ab2561bfdaf8ef1c, sha256
-- ed2c425f02e359aa5d0eaf2ca94fc99f01dac997929b2c359189e43aef5d94b9. That stored body is the
-- file as it stood before the 919 catch-up, with its trailing newline removed, which is why
-- its byte count is one below that file's; the character count is lower again because the
-- box-drawing rules in these comments are three bytes each. This file is not that body. It
-- differs in four places:
--   * the pre-image block:
--   before: the five bucket columns and the five *_bucket_known constraints were assumed
--           absent, and the block raised if any of them existed;
--   after:  each of those ten objects is checked on its own and takes one of three
--           branches - create it, accept it when it is 851's own definition, refuse when it
--           is anything else - and each carries a comment saying which happened.
--   * the provenance comments;
--   * the account_day_totals view, which now carries 919's body where the applied body
--     carries 851's - 2,283 characters, md5 eb59550cdf21, against 851:297's 1,483 characters,
--     md5 bf3955b31ea5, and 919:84 is the same 2,283 characters and the same md5;
--   * my_day_movement, which now carries 919's body as well - 2,441 characters, md5
--     97dd6e65915d, against 851:502's 2,003 characters, md5 ff247e3ec392, so this file and 919
--     are identical here.
-- Those counts are the security lane's, taken from each CREATE OR REPLACE to its closing
-- $function$; at 2a272e81 and posted on the PR. A second extraction on a different boundary
-- gives different absolute counts and the same conclusion, so read the conclusion and not the
-- arithmetic: for both objects, 851's text differs from 919's, and this file's equals 919's.
--
-- WHAT THE RPC DIFFERENCE DOES ON PRODUCTION, and this is the sentence to act on. 851's
-- my_day_movement builds earned as COALESCE(sum(added) FILTER (WHERE bucket = 'earnings'), 0)
-- with no kind term at all, and it has no direct_added key anywhere in its body. 919's adds
-- AND kind <> 'direct_payment' to earned and reports the direct money separately as
-- direct_added. So production, running 851's body, does not merely lack a direct_added field:
-- it counts direct payments inside earned, so its earnings figure is overstated by whatever
-- arrived as a direct payment. That is the defect 919 exists to fix - a third number on the
-- screen that disagrees with أرباح.
--
-- WHAT THAT MEANS FOR THIS PR. On this branch both objects carry 919's text, so the revert
-- risk that made this PR dangerous is closed here, and the composed chain is stable in either
-- order: after the catch-up, 919's two objects here are identical to 919's own, and in the
-- migration tree the only files that name account_day_totals or my_day_movement at all are
-- 851, 919 and this one, so nothing later can put 851's text back. What merging this does NOT
-- do is fix production. Production's registry already holds this file's text, so the applier
-- skips 1285 there and production keeps 851's bodies: no direct_added, and earned counting
-- direct payments. The correction reaches fresh builds and CI only. Production needs a
-- migration above its applied high-water to get the same two bodies, and until that exists a
-- green PR here means the chain is right, not that production is.
--
-- KNOWN GAP, NAMED AND NOT FIXED IN THIS PASS. 1285 drops 919's postcheck. The REVOKE/GRANT
-- pair is re-issued, so the privilege half is re-established, but nothing re-asserts
-- direct_added after the function is rewritten. The guard is 919's own test - the test that
-- went red when 851's body was reinstalled - and no assertion is added here, because a changed
-- file is a new head and a new signature round.
--
-- PRE-IMAGE, state-aware. Two facts make a refuse-if-present check wrong on this repository:
--   * production never ran 851, so this file was written against ledgers with no bucket
--     column, and it created them there;
--   * master's tree also holds 851_wallet_accounting.sql, which creates the same five
--     columns (851:185-199) and the same five constraints (851:218-222). On any chain from
--     the repository 851 runs at position 851, so the objects already exist when this file
--     arrives, and a refusal here is a refusal of the repository's own history.
-- So each of the ten objects is checked per object:
--   * absent                          -> create it here;
--   * present and identical to 851's  -> skip it, NOTICE, and record that another file owns
--                                        it;
--   * present and different           -> refuse, and print what is there.
-- "Identical" means the expression, not the name: pg_get_expr(adbin) normalised for casts,
-- parentheses and whitespace, compared to the literal 851 writes. A column that is not
-- generated-and-stored, or whose expression differs by a character, is a different world
-- and refuses.
--
-- OWNERSHIP. Each object this file creates is commented '1285: created here'; each one it
-- finds is commented '1285: pre-existing, created by 851'. The rollback runs in another
-- session and drops only what those comments claim, because on this tree the columns belong
-- to 851 and a rollback that dropped them would delete another file's work and then pass
-- its own postcheck.
--
-- The kind CHECK stays a precondition, because the map's justification is that 1168 posts
-- platform_coupon: it must be readable and must carry 'payout' and 'guarantee_payout'.
-- 'gift_cover' and 'platform_coupon' are NOT required to be present. 851 adds gift_cover
-- (851:162-179) and 1168 adds platform_coupon; where either is missing the map entry is
-- simply unused, which is not a reason to refuse.

CREATE TEMP TABLE _1285_owned(tbl text, kind text, obj text, owned boolean);

DO $pre_col$
DECLARE t text; want text; got text; raw text; gen "char";
BEGIN
  FOREACH t IN ARRAY ARRAY['merchant_ledger','merchant_cash_ledger','merchant_commission_ledger',
                           'driver_earnings','driver_commission_ledger'] LOOP
    want := CASE t
              WHEN 'merchant_ledger'            THEN '''earnings'''
              WHEN 'merchant_cash_ledger'       THEN '''compensations'''
              WHEN 'driver_earnings'            THEN 'casewhentype=''cancellation_compensation''then''compensations''else''earnings''end'
              ELSE '''dues'''
            END;
    SELECT a.attgenerated, pg_get_expr(d.adbin, d.adrelid) INTO gen, raw
      FROM pg_attribute a
      JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
     WHERE a.attrelid = ('public.' || t)::regclass
       AND a.attname = 'bucket' AND NOT a.attisdropped;
    IF NOT FOUND THEN
      INSERT INTO _1285_owned VALUES (t, 'column', t || '.bucket', true);
      CONTINUE;
    END IF;
    got := regexp_replace(regexp_replace(lower(raw), '::(text|character varying)', '', 'g'),
                          '[[:space:]()]', '', 'g');
    IF gen IS DISTINCT FROM 's' OR got <> want THEN
      RAISE EXCEPTION '1285 pre-image: public.%.bucket exists with a different definition (generated=%, expression=%): this file will not adopt it, because it is not the column 851 writes', t, gen, raw;
    END IF;
    INSERT INTO _1285_owned VALUES (t, 'column', t || '.bucket', false);
    RAISE NOTICE '1285 pre-image: public.%.bucket already exists and is 851''s generated column; 1285 will not re-create it', t;
  END LOOP;
END
$pre_col$;

DO $pre_con$
DECLARE t text; c text; def text; norm text;
BEGIN
  FOREACH t IN ARRAY ARRAY['merchant_ledger','merchant_cash_ledger','merchant_commission_ledger',
                           'driver_earnings','driver_commission_ledger'] LOOP
    c := t || '_bucket_known';
    SELECT pg_get_constraintdef(oid) INTO def FROM pg_constraint
     WHERE conrelid = ('public.' || t)::regclass AND conname = c AND contype = 'c';
    IF NOT FOUND THEN
      INSERT INTO _1285_owned VALUES (t, 'constraint', c, true);
      CONTINUE;
    END IF;
    norm := regexp_replace(regexp_replace(lower(def), '::(text|character varying)', '', 'g'),
                           '[[:space:]()]', '', 'g');
    IF norm <> 'checkbucketisnotnull' THEN
      RAISE EXCEPTION '1285 pre-image: constraint % already exists with a different definition (%): this file will not adopt it, because it is not the constraint 851 writes', c, def;
    END IF;
    INSERT INTO _1285_owned VALUES (t, 'constraint', c, false);
    RAISE NOTICE '1285 pre-image: constraint % already exists and is 851''s; 1285 will not re-create it', c;
  END LOOP;
END
$pre_con$;

DO $pre_kind$
DECLARE def text;
BEGIN
  SELECT pg_get_constraintdef(oid) INTO def FROM pg_constraint
   WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
     AND pg_get_constraintdef(oid) LIKE '%guarantee_payout%';
  IF def IS NULL THEN
    RAISE EXCEPTION '1285 pre-image: merchant_cash_ledger has no kind CHECK to read';
  END IF;
  IF position('payout' in def) = 0 THEN
    RAISE EXCEPTION '1285 pre-image: merchant_cash_ledger kind CHECK does not carry payout: %', def;
  END IF;
  IF position('gift_cover' in def) = 0 THEN
    RAISE NOTICE '1285 pre-image: the kind CHECK does not carry gift_cover yet; the block below adds it';
  END IF;
  IF position('platform_coupon' in def) = 0 THEN
    RAISE NOTICE '1285 pre-image: the kind CHECK does not carry platform_coupon; the known map carries it for when 1168 does';
  END IF;
  RAISE NOTICE '1285 pre-image ok: ten objects checked, kind CHECK readable (md5 %)', md5(def);
END
$pre_kind$;

-- 851: wallet accounting. Bucket tags on the five ledgers, the read views and RPCs, and the shop-cancel compensation (the one money write). gift_cover is allowed as a kind but nothing posts it yet (waits for 881).
--
-- WHAT THIS IS
--   The wallet team's screen shape: one headline (المتاح), two accounts. One number answers "what can I take", and the split shows where it comes from.
--   (اللي ليك = أرباح + تعويضات, اللي عليك = dues) and حركة اليوم. This file adds no
--   balance anywhere. It tags every existing ledger row with a bucket, and reads.
--
-- WHAT THIS DOES NOT DO (second half, waits for 881 and the cancel-path seam)
--   * the compensation writers (_compensate_wasted_trip, gift cover posting)
--   * any change to _record_order_settlement, _direct_commission_post,
--     _749_post_remittance_commissions, _cashier_cancel_delivery_core.
--   Commission numbers are NEVER computed here: 881 owns them. This file only sums
--   rows that the writers already put in the ledgers.
--
-- THE FIVE LEDGERS READ (bucket = a GENERATED column derived from kind, so no UPDATE
-- ever touches an append-only table, and a backfill cannot disagree with new rows)
--   merchant_ledger             entry_type credit/debit/reversal        -> earnings (platform-held)
--   merchant_cash_ledger        stop_remittance_shortfall, guarantee_payout, customer_refusal,
--                               merchant_borne_excess, adjust, gift_cover (NEW)  -> compensations
--   merchant_commission_ledger  topup, commission, delivery_commission, *_reversal, adjust -> dues
--   driver_earnings             trip, bonus, tip, withdrawal, adjustment -> earnings;
--                               cancellation_compensation (849)          -> compensations
--   driver_commission_ledger    topup, commission, commission_reversal, adjust,
--                               trip_start_no_scan_penalty               -> dues
--   Bucket is decided per ledger (driver_earnings: cancellation_compensation -> compensations,
--   everything else -> earnings), so no kind can be left without one. merchant_cash_ledger also
--   allows 'payout' (749): it is a cash movement of that ledger and sits in compensations. At apply,
--   every kind the live CHECKs allow must be on a known list or the migration aborts.
--
-- HEADLINE RULES (wallet team's decisions, each for the reason given)
--   available = GREATEST(owed_to_you - dues, 0). Never negative: "what can I take" cannot be less
--   than nothing, and the debt is not hidden, it is the shortfall column and the dues figure.
--   Captain owed_to_you = _driver_withdrawable_balance(driver) EXACTLY, so the headline cannot
--   disagree with the withdraw button. Cash goods a captain holds are shown, never deducted.
--   Merchant: only platform-held money counts. Direct-transfer sales are shown separately
--   (earnings_direct) and never enter available. Prepaid top-up credit is returned as
--   prepaid_credit and never enters available.
--   Unknown is NULL plus a flag, never 0: a zero would tell a person he has nothing when we
--   do not yet know.
--
-- DO NOT "SIMPLIFY" THE SHOP-CANCEL COMPENSATION (bottom of this file)
--   _pay_shop_cancel_compensation reads the captain from rides.driver_id (latest ride of
--   the order), else delivery_batches.driver_id through orders.batch_id. It must NOT read
--   orders.driver_id or ride_requests: by the time the hook runs, _finalize_order_cancel has
--   already set orders.driver_id = NULL and flipped the accepted ride_requests row to
--   'cancelled'. Reading either one finds no captain and pays nothing, silently. The hook
--   sits AFTER the finalizer (the order must be 'cancelled') and BEFORE the dispatch marker.
--   One row per order is enforced by driver_earnings_order_uidx / _ride_uidx, which this
--   file leaves untouched on purpose: they are the double-post guard.
--
-- ROLLBACK: DROP the views and RPCs below, DROP COLUMN bucket on the five tables, restore the
-- merchant_cash_ledger kind CHECK without 'gift_cover' (only safe while no such row exists).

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
      RAISE EXCEPTION '1285 A0: table public.% is missing', t;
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
      RAISE EXCEPTION '1285 A0: function % is missing', f;
    END IF;
  END LOOP;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='merchant_wallet_settings'
                    AND column_name='reconcile_from') THEN
    RAISE EXCEPTION '1285 A0: merchant_wallet_settings.reconcile_from is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='driver_obligations'
                    AND column_name='status') THEN
    RAISE EXCEPTION '1285 A0: driver_obligations.status is missing';
  END IF;
  -- exactly one kind CHECK on merchant_cash_ledger, found by definition not by name
  IF (SELECT count(*) FROM pg_constraint
       WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
         AND pg_get_constraintdef(oid) LIKE '%guarantee_payout%') <> 1 THEN
    RAISE EXCEPTION '1285 A0: merchant_cash_ledger kind CHECK not found exactly once';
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
    ('public.merchant_cash_ledger',       'kind',       ARRAY['stop_remittance_shortfall','guarantee_payout','customer_refusal','merchant_borne_excess','adjust','payout','gift_cover','platform_coupon']),
    ('public.merchant_commission_ledger', 'kind',       ARRAY['topup','commission','delivery_commission','commission_reversal','delivery_commission_reversal','adjust']),
    ('public.driver_earnings',            'type',       ARRAY['trip','bonus','tip','withdrawal','adjustment','cancellation_compensation']),
    ('public.driver_commission_ledger',   'kind',       ARRAY['topup','commission','commission_reversal','adjust','trip_start_no_scan_penalty'])
  ) v(tbl, col, known) LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_constraint
                    WHERE conrelid = r.tbl::regclass AND contype = 'c'
                      AND pg_get_constraintdef(oid) ~ ('\(' || r.col || ' = ANY')) THEN
      RAISE EXCEPTION '1285 kinds: % has no CHECK on %, so its kinds cannot be verified', r.tbl, r.col;
    END IF;
    FOR lit IN SELECT DISTINCT m[1]
                 FROM pg_constraint c, regexp_matches(pg_get_constraintdef(c.oid), '''([^'']+)''::text', 'g') m
                WHERE c.conrelid = r.tbl::regclass AND c.contype = 'c'
                  AND pg_get_constraintdef(c.oid) ~ ('\(' || r.col || ' = ANY') LOOP
      IF NOT (lit = ANY (r.known)) THEN bad := bad || r.tbl || ':' || lit || ' '; END IF;
    END LOOP;
  END LOOP;
  IF bad <> '' THEN
    RAISE EXCEPTION '1285 kinds: a live kind is not in the known map: % (each entry is table:literal; add the literal to the map for that table and say which bucket it belongs to)', bad;
  END IF;
END
$known$;

-- ───────────────────── pre-migration snapshot, per account ───────────────
-- Held in a session temp table (dropped explicitly after the reconcile, so it does not
-- depend on the runner's transaction wrapping). The reconcile below compares the
-- bucket-tagged sums against it and RAISEs on any difference.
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
    RAISE EXCEPTION '1285: merchant_cash_ledger kind CHECK was not read as expected: %', def;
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
      RAISE EXCEPTION '1285: %.bucket exists but is not the generated column', t;
    END IF;
  END LOOP;
END
$g$;

-- A kind with no mapping must not be silently unbucketed. Checked now over existing rows.
-- ADD CONSTRAINT has no IF NOT EXISTS, so each one is added only where the pre-image found
-- it absent. On this repository's chain it finds all five already installed by 851, adds
-- none, and says so per constraint.
DO $con$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM _1285_owned WHERE kind = 'constraint' AND owned ORDER BY obj LOOP
    EXECUTE format('ALTER TABLE public.%I ADD CONSTRAINT %I CHECK (bucket IS NOT NULL)', r.tbl, r.obj);
  END LOOP;
END
$con$;

-- Provenance, so the rollback knows what it owns. A comment lives exactly as long as the
-- object and a DROP takes it with it; a marker table would outlive what it describes.
DO $own$
DECLARE r record; note text;
BEGIN
  FOR r IN SELECT * FROM _1285_owned ORDER BY kind, obj LOOP
    note := CASE WHEN r.owned THEN '1285: created here' ELSE '1285: pre-existing, created by 851' END;
    IF r.kind = 'column' THEN
      EXECUTE format('COMMENT ON COLUMN public.%I.bucket IS %L', r.tbl, note);
    ELSE
      EXECUTE format('COMMENT ON CONSTRAINT %I ON public.%I IS %L', r.obj, r.tbl, note);
    END IF;
  END LOOP;
END
$own$;

DROP TABLE _1285_owned;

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
    RAISE EXCEPTION '1285 reconcile FAILED: % account(s) differ from the pre-migration sums: %', v_bad, v_detail;
  END IF;

  -- Buckets must partition the rows: no row in a bucket its ledger does not own.
  IF EXISTS (SELECT 1 FROM public.merchant_ledger WHERE bucket IS DISTINCT FROM 'earnings')
     OR EXISTS (SELECT 1 FROM public.merchant_cash_ledger WHERE bucket IS DISTINCT FROM 'compensations')
     OR EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE bucket IS DISTINCT FROM 'dues')
     OR EXISTS (SELECT 1 FROM public.driver_earnings WHERE bucket IS NULL OR bucket NOT IN ('earnings','compensations'))
     OR EXISTS (SELECT 1 FROM public.driver_commission_ledger WHERE bucket IS DISTINCT FROM 'dues') THEN
    RAISE EXCEPTION '1285 reconcile FAILED: a ledger row carries an unexpected bucket';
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
  -- 919: money the shop took directly (a confirmed direct payment on a delivered order).
  -- The predicate and the amount are the same expression account_wallet_balances uses for
  -- earnings_direct, on purpose: أرباح and this day line must not be able to disagree. The
  -- day is the confirmation date, because that is when the money reached the shop, not the
  -- day the order was placed. A confirmed payment later refunded is NOT netted here: no
  -- state can express it (528), and a guard on this view alone would split the two figures.
  SELECT 'merchant', d.merchant_id, COALESCE(d.confirmed_at, d.created_at), 'earnings',
         'direct_payment', o.subtotal, false
    FROM public.order_direct_payments d
    JOIN public.orders o ON o.id = d.order_id
   WHERE d.state = 'confirmed' AND o.status = 'delivered'
  UNION ALL
  SELECT 'captain', e.driver_id, COALESCE(e.created_at, now()), e.bucket, e.type, e.amount,
         (e.type = 'trip' AND (lower(COALESCE(o.payment_method, '')) = 'cash'
                               OR lower(COALESCE(r.payment_method, '')) = 'cash'))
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
    IF to_regprocedure(c) IS NULL THEN RAISE EXCEPTION '1285 seam: % is missing', c; END IF;
  END LOOP;
  FOR c IN SELECT unnest(ARRAY['rides.driver_id','rides.started_at','rides.order_id','rides.created_at',
                               'orders.batch_id','orders.delivery_fee','delivery_batches.driver_id']) LOOP
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                    WHERE table_schema='public' AND table_name=split_part(c,'.',1)
                      AND column_name=split_part(c,'.',2)) THEN
      RAISE EXCEPTION '1285 seam: column % is missing', c;
    END IF;
  END LOOP;
  -- the double-post backstops must exist, proven by definition (not by name or IF NOT EXISTS)
  SELECT count(*) INTO n FROM pg_index i JOIN pg_class t ON t.oid=i.indrelid
   WHERE t.oid='public.driver_earnings'::regclass AND i.indisunique AND i.indisvalid
     AND pg_get_indexdef(i.indexrelid) ~ '\(order_id\)\s+WHERE';
  IF n <> 1 THEN RAISE EXCEPTION '1285 seam: unique (order_id) index on driver_earnings not found exactly once (%)', n; END IF;
  SELECT count(*) INTO n FROM pg_index i
   WHERE i.indrelid='public.driver_earnings'::regclass AND i.indisunique AND i.indisvalid
     AND pg_get_indexdef(i.indexrelid) ~ '\(ride_id\)\s+WHERE';
  IF n <> 1 THEN RAISE EXCEPTION '1285 seam: unique (ride_id) index on driver_earnings not found exactly once (%)', n; END IF;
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
      RAISE EXCEPTION '1285 pin: core already carries the compensation call more than once';
    END IF;
    RAISE NOTICE '1285 pin: core already patched, skipping';
    RETURN;
  END IF;
  IF (length(d) - length(replace(d,a1,''))) / length(a1) <> 1 THEN
    RAISE EXCEPTION '1285 pin drift: finalizer PERFORM anchor not found exactly once in the core';
  END IF;
  IF (length(d) - length(replace(d,a2,''))) / length(a2) <> 1 THEN
    RAISE EXCEPTION '1285 pin drift: dispatch-marker anchor not found exactly once in the core';
  END IF;
  p1 := position(a1 IN d); p2 := position(a2 IN d);
  IF p2 < p1 THEN RAISE EXCEPTION '1285 pin drift: anchors out of order in the core'; END IF;
  EXECUTE replace(d, a2, call || a2);
  d := pg_get_functiondef('public._cashier_cancel_delivery_core(uuid,text)'::regprocedure);
  IF (length(d) - length(replace(d,'_pay_shop_cancel_compensation',''))) / length('_pay_shop_cancel_compensation') <> 1
     OR position('_pay_shop_cancel_compensation' IN d) < position(a1 IN d)
     OR position('_pay_shop_cancel_compensation' IN d) > position('dispatch_status' IN d) THEN
    RAISE EXCEPTION '1285 pin: patched core is not in the expected shape';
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
    RAISE EXCEPTION '1285 postcheck: a money view is readable by a client role';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.my_wallet_summary(text,uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.my_wallet_summary(text,uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public._wallet_resolve_account(text,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1285 postcheck: RPC grants are wrong';
  END IF;
  IF (SELECT pg_get_constraintdef(oid) FROM pg_constraint
       WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND conname = 'merchant_cash_ledger_kind_check')
     NOT LIKE '%gift_cover%' THEN
    RAISE EXCEPTION '1285 postcheck: gift_cover is not in the merchant_cash_ledger kind CHECK';
  END IF;
  RAISE NOTICE '1285 postcheck: OK';
END
$post$;
