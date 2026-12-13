-- Rollback for 796: cashier_create_shop leaves the schema again.
--
-- A rollback pins the body the migration installs. The PR that changes a body
-- re-pins that body's rollback in the same commit. No child PR re-pins an
-- ancestor's rollback; it inherits the re-pinned file.
--
-- The guard pin below is the 796 body (md5 4d431d7a1ef120029ee7a5127b4af2ef,
-- length 2570), computed from the migration file's own text with the same
-- extraction the 690/693 rollbacks use (bytes between AS $function$ and
-- $function$;). A database holding a different body refuses this rollback: the
-- function was revised somewhere, and the revision needs its own rollback.
--
-- 796's body gained the cashier_shop advisory lock in the same PR that added
-- this file; the pin below is that locked body, which is the only 796 body that
-- has ever shipped.
--
-- Nothing else changes: 796 creates one function and touches no table, policy,
-- grant or ACL on an existing object. Shops that were created through it stay
-- exactly as they are (pending merchants, invisible to customers); dropping the
-- function does not delete them, and the owner can remove any that should not
-- exist from the admin panel.
--
-- After this rollback a cashier account with no merchant cannot name its shop
-- from the app again, so the till falls back to the pre-796 behaviour: it runs
-- local-only and says so (the gap 1 client change reports it instead of
-- pretending to be synced).
--
-- No top-level BEGIN/COMMIT (the applier wraps the batch).

--
-- Every refusal in this file is RAISE EXCEPTION, never ASSERT: plpgsql.check_asserts is a
-- session setting, and a refusal that a session setting can disable is not a refusal. The
-- message is passed as a parameter to a bare '%' rather than written as the format string,
-- so a message that later gains a percent sign still raises the sentence it means to.

DO $rollback$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_create_shop(text, text)');
  v_src text;
  c_body_md5 constant text := '4d431d7a1ef120029ee7a5127b4af2ef';
  c_body_len constant integer := 2570;
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '796 rollback: cashier_create_shop is already absent';
    RETURN;
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid;
  IF v_src IS NULL THEN
    RETURN;
  END IF;
  IF NOT (md5(v_src) = c_body_md5 AND length(v_src) = c_body_len) THEN
    RAISE EXCEPTION '%', '796 rollback: cashier_create_shop body drifted; this rollback was written for the 796 body only';
  END IF;

  DROP FUNCTION public.cashier_create_shop(text, text);
END $rollback$;
