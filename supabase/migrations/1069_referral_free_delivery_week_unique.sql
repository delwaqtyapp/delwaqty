-- 1069 is 942, renumbered. Production's registry high-water is 1023 and 942 has no
-- row there, so 942 can never run: the applier refuses at or below the mark and
-- writes nothing. This file is 942's body unchanged, so the work lands above the
-- mark instead of being rescued below it. The old file stays in the tree as the
-- record of what was written; it is never applied.
--
-- Order: 12 of 18 in the renumber block; see the plan.
-- 942: make "one free delivery per ISO week" a constraint instead of a convention.
--
-- Number 942, assigned by the CI lane: above master's high-water (917 at
-- 18e4699e) and clear of every number an open branch already carries (918,
-- 919, 920-928, 941, 943, 945, 948). The rest of this file is the security
-- reviewer's draft unchanged.
--
-- Why this exists. The referral feature enforces one waived delivery per
-- inviter per ISO week in application code: create_order takes
-- pg_advisory_xact_lock(hashtext('referral_free:' || uid)), re-checks
-- referral_weekly_free_available, and inserts the usage row in the same
-- transaction. That holds for create_order and only for create_order. The
-- table carries a NON-unique index on (inviter_id, week_start), so any other
-- writer - a backfill, an admin repair, a future RPC, a hand-run statement -
-- can insert a second waiver for the same week without taking that lock, and
-- the cap breaks silently: the inviter gets two free deliveries and nothing
-- records that the rule was ever violated.
--
-- A lock is a convention between cooperating callers. A unique index is the
-- invariant itself, and it holds against callers that have never read this
-- comment. This migration adds the second.
--
-- Ordering note: this file requires public.referral_free_deliveries to exist.
-- It aborts loudly if it does not, rather than skipping quietly, because a
-- migration that skips is the failure mode the 910 header describes.

-- ---------------------------------------------------------------- guards --
DO $g_refweek$
BEGIN
  IF to_regclass('public.referral_free_deliveries') IS NULL THEN
    RAISE EXCEPTION 'aborted: public.referral_free_deliveries does not exist - apply the referral migration first, then re-run this one';
  END IF;
END
$g_refweek$;

-- Duplicate pre-check: report the offending rows instead of letting CREATE
-- UNIQUE INDEX fail with a bare 23505 that names no inviter.
DO $d_refweek$
DECLARE
  v_dupes integer;
  v_sample text;
BEGIN
  SELECT count(*), string_agg(k, '; ') INTO v_dupes, v_sample
  FROM (
    SELECT inviter_id::text || '@' || week_start::text AS k
    FROM public.referral_free_deliveries
    GROUP BY inviter_id, week_start
    HAVING count(*) > 1
    ORDER BY 1
    LIMIT 5
  ) d;
  IF v_dupes > 0 THEN
    RAISE EXCEPTION 'aborted: % inviter/week pair(s) already carry more than one waived delivery (sample: %). Resolve the rows before adding the constraint - do not delete history to make a migration pass.',
      v_dupes, v_sample;
  END IF;
END
$d_refweek$;

-- ----------------------------------------------------------- the index --
-- The name states the rule so a reader who finds a 23505 knows what it means.
CREATE UNIQUE INDEX IF NOT EXISTS referral_free_deliveries_one_per_inviter_week
  ON public.referral_free_deliveries (inviter_id, week_start);

-- The pre-existing non-unique index on the same columns is now redundant.
-- Left in place deliberately: dropping it is a write-path change that belongs
-- to whoever owns the referral feature, not to a constraint migration.

-- -------------------------------------------------------------- verify --
DO $v_refweek$
DECLARE
  v_idx oid := to_regclass('public.referral_free_deliveries_one_per_inviter_week');
  v_def text;
  v_isuniq boolean;
BEGIN
  IF v_idx IS NULL THEN
    RAISE EXCEPTION 'verify: unique index missing after create';
  END IF;
  SELECT indexdef INTO v_def FROM pg_indexes
   WHERE schemaname = 'public' AND indexname = 'referral_free_deliveries_one_per_inviter_week';
  SELECT indisunique INTO v_isuniq FROM pg_index WHERE indexrelid = v_idx;
  IF NOT v_isuniq THEN
    RAISE EXCEPTION 'verify: index exists but is not unique (%)', v_def;
  END IF;
  IF position('(inviter_id, week_start)' in v_def) = 0 THEN
    RAISE EXCEPTION 'verify: index columns are not (inviter_id, week_start): %', v_def;
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.referral_free_deliveries'::regclass) THEN
    RAISE EXCEPTION 'verify: RLS is no longer enabled on referral_free_deliveries';
  END IF;
  IF has_table_privilege('authenticated', 'public.referral_free_deliveries', 'INSERT')
     OR has_table_privilege('authenticated', 'public.referral_free_deliveries', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.referral_free_deliveries', 'DELETE') THEN
    RAISE EXCEPTION 'verify: authenticated gained a write privilege on referral_free_deliveries';
  END IF;
END
$v_refweek$;
