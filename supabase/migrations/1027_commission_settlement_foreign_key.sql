-- 1027_commission_settlement_foreign_key.sql
--
-- WHAT THIS IS
--   public.platform_commissions.settlement_id has never had a foreign key. A commission row can name
--   a settlement that does not exist, and deleting a settlement leaves every commission row it paid
--   pointing at nothing, silently. This file adds the missing constraint:
--   settlement_id -> platform_settlements(id) ON DELETE RESTRICT.
--
-- WHY RESTRICT AND NOT SET NULL
--   regional_collections_settlement_id_fkey uses SET NULL for the same relationship, and SET NULL is
--   right there because a collection can outlive a settlement. A commission row cannot: it is the
--   record of money a settlement paid, and clearing its link turns a paid row into an unlinked row
--   that the finalizer will pay again. RESTRICT is the only delete behaviour that cannot produce that
--   state. 1028 refuses the delete outright with a named trigger; this constraint is what makes the
--   refusal true for a role that bypasses the trigger, and the two are written so that either one
--   alone is sufficient.
--
-- MEASURED BEFORE WRITING
--   Production, read-only, at 07:57 UTC: platform_commissions holds 54 rows, 0 of them with a
--   non-null settlement_id, and platform_settlements holds 0 rows. So the repair is zero rows and
--   the constraint lands on a clean column. That is production today; the next database will not be
--   production, so the preflight below counts orphans and refuses by name rather than assuming zero.
--
-- THE PREFLIGHT
--   It counts the rows whose settlement_id names no settlement, and it refuses with the count and a
--   sample of the ids if that number is not zero. A repair this file cannot perform is not something
--   it should attempt silently: an orphan commission row is a row whose payout cannot be identified,
--   and inventing a settlement to hold it would be inventing money. It reports the total number of
--   links as a NOTICE either way, so the operator sees the size of the change and not only its
--   success.
--
-- THE CONSTRAINT IS ADDED NOT VALID AND VALIDATED AFTERWARDS
--   Adding a foreign key in one statement scans every row inside the transaction that holds ACCESS
--   EXCLUSIVE, so commission inserts wait for the scan; 1026 measured that window at 2.6 ms on 54
--   rows and the shape is the reason to avoid it, not the size. NOT VALID takes the constraint
--   without the scan; VALIDATE CONSTRAINT runs the scan under SHARE UPDATE EXCLUSIVE, which does not
--   conflict with inserts. The postcheck refuses a constraint left unvalidated, because NOT VALID is
--   a step in this file and not a resting state.
--
-- DEPENDENCIES
--   None declared: 000_baseline creates both tables. 1015 tolerates a dangling settlement_id through
--   a LEFT JOIN on purpose, and that tolerance stays until this file is applied and observed; its
--   removal is a separate change made after that, not part of this one.

DO $preflight$
DECLARE
  v_links   bigint := 0;
  v_orphans bigint := 0;
  v_sample  text;
BEGIN
  IF to_regclass('public.platform_commissions') IS NULL OR to_regclass('public.platform_settlements') IS NULL THEN
    RAISE EXCEPTION '1027 aborted: platform_commissions or platform_settlements is missing, so this file is being applied to a database it was not written against';
  END IF;

  EXECUTE 'SELECT count(*) FROM public.platform_commissions WHERE settlement_id IS NOT NULL'
    INTO v_links;
  EXECUTE 'SELECT count(*), string_agg(DISTINCT settlement_id::text, '', '')
             FROM public.platform_commissions pc
            WHERE pc.settlement_id IS NOT NULL
              AND NOT EXISTS (SELECT 1 FROM public.platform_settlements s WHERE s.id = pc.settlement_id)'
    INTO v_orphans, v_sample;

  RAISE NOTICE '1027: % commission row(s) name a settlement; % of them name a settlement that does not exist', v_links, v_orphans;

  IF v_orphans > 0 THEN
    RAISE EXCEPTION '1027 refused: % commission row(s) name a settlement that does not exist (%), so the foreign key cannot be validated. Resolve those rows first: either they belong to a settlement that is missing and must be restored, or their settlement_id is wrong and must be corrected. This file will not invent a settlement to hold them.', v_orphans, v_sample;
  END IF;
END
$preflight$;

DO $constraint$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'platform_commissions_settlement_id_fkey'
                    AND conrelid = 'public.platform_commissions'::regclass) THEN
    ALTER TABLE public.platform_commissions
      ADD CONSTRAINT platform_commissions_settlement_id_fkey
      FOREIGN KEY (settlement_id) REFERENCES public.platform_settlements(id)
      ON DELETE RESTRICT
      NOT VALID;
  END IF;
END
$constraint$;

DO $validate$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conname = 'platform_commissions_settlement_id_fkey'
                AND conrelid = 'public.platform_commissions'::regclass
                AND NOT convalidated) THEN
    ALTER TABLE public.platform_commissions
      VALIDATE CONSTRAINT platform_commissions_settlement_id_fkey;
  END IF;
END
$validate$;

DO $postcheck$
DECLARE
  v_del "char";
  v_validated boolean;
BEGIN
  SELECT confdeltype, convalidated INTO v_del, v_validated
    FROM pg_constraint
   WHERE conname = 'platform_commissions_settlement_id_fkey'
     AND conrelid = 'public.platform_commissions'::regclass;
  IF v_del IS NULL THEN
    RAISE EXCEPTION '1027: platform_commissions_settlement_id_fkey was not created';
  END IF;
  IF NOT v_validated THEN
    RAISE EXCEPTION '1027: the foreign key is present but NOT VALID, so VALIDATE CONSTRAINT did not run or did not finish';
  END IF;
  IF v_del <> 'r' THEN
    RAISE EXCEPTION '1027: the foreign key delete behaviour is %, expected r (RESTRICT)', v_del;
  END IF;
END
$postcheck$;
