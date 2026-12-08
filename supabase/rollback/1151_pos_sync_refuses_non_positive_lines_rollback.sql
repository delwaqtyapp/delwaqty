-- Rollback for 1151: NOT USABLE. This file refuses.
--
-- 1151's body cannot be rolled back to 837's, because 1115's body has no finite-price
-- guard. 1151's own comment (:407-412) says what that body did with a NaN price: it booked
-- a sale whose total is NaN, and NaN propagates through every sum the shop reads
-- afterwards. A rollback that restores that path is a rollback written as though the file
-- above it did not exist - the defect the 1055 rollback was rejected for - and shipping it
-- next to the fix would ship the fix and its undo together.
--
-- So this file pins the body it would have removed (82d1d4f0302e461403505ce3e5df472a /
-- 46719) and then refuses unconditionally. It installs nothing and restores nothing on
-- purpose: the way back from 1151 is a forward migration above it that restores 837's
-- behaviour WITH the finite-price guard, not a restore of the unguarded body. There is no
-- override: an acknowledgement cannot repair a body.
--
-- It still refuses differently on a target where 1151 was not applied, so the message says
-- which state it is refusing from. No top-level BEGIN/COMMIT.
DO $guard$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1151 rollback: cashier_sync_push(uuid,jsonb,uuid,text) is missing - this rollback is only for a target where 1151 was applied';
  END IF;
  IF md5(v_src) <> '82d1d4f0302e461403505ce3e5df472a' OR length(v_src) <> 46719 THEN
    RAISE EXCEPTION '1151 rollback: this is not the body 1151 installed (md5 %, length %) - refusing', md5(v_src), length(v_src);
  END IF;

  -- The refusal itself, unconditional and before anything is changed.
  RAISE EXCEPTION '1151 rollback refuses: the body it would restore (1115, pinned 96bd192dcf027a7e07e33eb1ffd9032c / 39744) has no finite-price guard, so a queued sale carrying a NaN or infinite price would be booked with a NaN total, which is what 1151 exists to stop. The way back is a forward migration above 1151 that restores 1115''s behaviour WITH the finite-price guard.';
END
$guard$;
