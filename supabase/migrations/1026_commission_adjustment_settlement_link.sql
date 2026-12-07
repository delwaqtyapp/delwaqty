-- 1026_commission_adjustment_settlement_link.sql
--
-- 1026 is the number this lane took for the column, and it was named to the coordinator before the
-- file existed. Nothing in the file depends on the number.
--
-- WHAT THIS IS
--   One nullable column on public.platform_commissions that lets a correcting row name the
--   settlement whose money it changes. It carries no behaviour of its own: no trigger, no
--   function, no change to any existing row.
--
-- WHY IT EXISTS
--   A commission credit that a payout has already netted is history. Correcting it must not
--   rewrite the payout, and must not delete the row that payout settled: the correction is a
--   second row, and the only way an owner can see it beside the cycle it corrects is a link from
--   the correction to that settlement. Without the link an adjustment is a negative row floating
--   in a member's ledger while the paid cycle reads as if nothing followed it.
--
--   The rule it serves: a settled payout record stays readable as it was when it settled, and
--   what changed after it is visible beside it rather than folded into it. This column is the
--   "beside it". The settlement row is never mutated by a correction, and this file gives nobody
--   a reason to mutate it.
--
--   The first writer is 1015, whose return-undo reversal sets it to the settlement_id of the
--   credit it reverses and leaves it NULL when that credit was never netted. Nothing here knows
--   about returns: any later correction links the same way.
--
-- SHAPE
--   uuid, nullable, no default, no backfill. Every row that exists today had no adjustment made
--   after a settled cycle, and NULL says exactly that; a default would invent a fact.
--   references public.platform_settlements(id) ON DELETE SET NULL, which is what
--   regional_collections_settlement_id_fkey already does for the same relationship: if the
--   settlement itself is ever removed the link is cleared rather than the deletion being blocked.
--   The default NO ACTION would have made a settlement undeletable because an adjustment mentions
--   it, which is the class of guard that trips over something unrelated.
--   A partial index for the one read this column exists for: "what changed after this settlement".
--   The index is partial because the column is NULL on every ordinary row, which is nearly all of
--   them.

DO $migration$
BEGIN
  IF to_regclass('public.platform_commissions') IS NULL OR to_regclass('public.platform_settlements') IS NULL THEN
    RAISE EXCEPTION '1026 aborted: platform_commissions or platform_settlements is missing, so this file is being applied to a database it was not written against';
  END IF;
END
$migration$;

ALTER TABLE public.platform_commissions
  ADD COLUMN IF NOT EXISTS adjusts_settlement_id uuid;

DO $constraint$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'platform_commissions_adjusts_settlement_fkey'
                    AND conrelid = 'public.platform_commissions'::regclass) THEN
    ALTER TABLE public.platform_commissions
      ADD CONSTRAINT platform_commissions_adjusts_settlement_fkey
      FOREIGN KEY (adjusts_settlement_id) REFERENCES public.platform_settlements(id)
      ON DELETE SET NULL;
  END IF;
END
$constraint$;

CREATE INDEX IF NOT EXISTS platform_commissions_adjusts_settlement_idx
  ON public.platform_commissions (adjusts_settlement_id)
  WHERE adjusts_settlement_id IS NOT NULL;

COMMENT ON COLUMN public.platform_commissions.adjusts_settlement_id IS
  'On a correcting row: the settlement whose money this row changes. NULL on an ordinary row, and on a correction whose original row was never netted. The settlement it names is never mutated; the correction sits beside it.';

DO $postcheck$
DECLARE
  v_type text;
  v_notnull boolean;
  v_default text;
BEGIN
  SELECT format_type(a.atttypid, a.atttypmod), a.attnotnull,
         COALESCE(pg_get_expr(d.adbin, d.adrelid), '')
    INTO v_type, v_notnull, v_default
    FROM pg_attribute a
    LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
   WHERE a.attrelid = 'public.platform_commissions'::regclass
     AND a.attname = 'adjusts_settlement_id'
     AND a.attnum > 0 AND NOT a.attisdropped;
  IF v_type IS NULL THEN
    RAISE EXCEPTION '1026: platform_commissions.adjusts_settlement_id was not created';
  END IF;
  IF v_type <> 'uuid' THEN
    RAISE EXCEPTION '1026: the column is %, expected uuid', v_type;
  END IF;
  IF v_notnull THEN
    RAISE EXCEPTION '1026: the column is NOT NULL, so no existing row could exist without a settlement to name';
  END IF;
  IF v_default <> '' THEN
    RAISE EXCEPTION '1026: the column has a default (%), which would invent a settlement nobody chose', v_default;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'platform_commissions_adjusts_settlement_fkey'
                    AND conrelid = 'public.platform_commissions'::regclass
                    AND contype = 'f') THEN
    RAISE EXCEPTION '1026: the foreign key to platform_settlements is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_indexes
                  WHERE schemaname = 'public'
                    AND indexname = 'platform_commissions_adjusts_settlement_idx') THEN
    RAISE EXCEPTION '1026: the partial index is missing';
  END IF;
END
$postcheck$;
