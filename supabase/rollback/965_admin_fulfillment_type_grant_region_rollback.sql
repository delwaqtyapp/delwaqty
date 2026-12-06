-- Rollback for 965: restores the region-less scope gate in the merchant
-- fulfillment-type setter, byte for byte the body 965 found.
-- Every state this file accepts is a fingerprint, not a marker. The pre-image
-- (length 1358, md5 68d11fb9319c27e6bc3a7e233654123f) means "already restored";
-- the post-image (length 1476, md5 728c2712eaf9299c2423c50e6b0b9134) means
-- "there is something to undo". A body that is neither is refused with both
-- hashes printed, so a body edited by something else cannot pass as a successful
-- rollback by merely carrying the right shape.
-- Run it through scripts/run_rollback.sh. This file never writes
-- supabase_migrations.schema_migrations: the ledger is the applier's, so every path
-- that can commit points the operator at the 965 row instead of guessing its state
-- from the function body (docs/migration-deployment.md).
-- This file must run BEFORE supabase/rollback/655_row_permission_requires_unscoped_grant_rollback.sql:
-- 965 is the one caller of 655's admin_has_row_permission that 655's rollback does
-- not un-patch, and that rollback refuses to drop the helper while a body still
-- calls it. Restoring this body removes the last reference, so the order is safe,
-- not merely permitted.
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $r965$
DECLARE
  v_sig      constant text := 'public.admin_set_merchant_fulfillment_type(uuid,text,text)';
  v_pre_len  constant int  := 1358;
  v_pre_md5  constant text := '68d11fb9319c27e6bc3a7e233654123f';
  v_post_len constant int  := 1476;
  v_post_md5 constant text := '728c2712eaf9299c2423c50e6b0b9134';
  v_anchor   constant text := $a$  IF NOT public._admin_write_scope(public._merchant_region_id(p_merchant_id)) THEN$a$;
  v_fixed    constant text := $a$  IF NOT (public._admin_write_scope(public._merchant_region_id(p_merchant_id))
          AND public.admin_has_row_permission('MERCHANT_EDIT', public._merchant_region_id(p_merchant_id))) THEN /* 965 */$a$;
  v_oid      regprocedure := to_regprocedure(v_sig);
  v_prosrc   text;
  v_def      text;
  n          int;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '965 rollback aborted: % is missing', v_sig;
  END IF;

  SELECT p.prosrc INTO v_prosrc FROM pg_proc p WHERE p.oid = v_oid;

  -- already restored: accepted only on the full pre-image fingerprint
  IF length(v_prosrc) = v_pre_len AND md5(v_prosrc) = v_pre_md5 THEN
    RAISE NOTICE '965 rollback: already restored on % (prosrc md5 %)', v_sig, md5(v_prosrc);
    RAISE NOTICE 'ACTION REQUIRED: the body on % is already the pre-965 one, and this file did NOT touch '
      'supabase_migrations.schema_migrations. Whether the 965 row is still recorded there is the ledger''s fact, not this '
      'file''s: read the row before your next deployment and decide what to do with it.', v_sig;
    RETURN;
  END IF;

  -- the body this rollback undoes, by the same kind of fingerprint
  IF length(v_prosrc) <> v_post_len OR md5(v_prosrc) <> v_post_md5 THEN
    RAISE EXCEPTION '965 rollback aborted: % is neither the 965 post-image (length % / md5 %) nor the pre-965 body (length % / md5 %); it is length % / md5 %',
      v_sig, v_post_len, v_post_md5, v_pre_len, v_pre_md5, length(v_prosrc), md5(v_prosrc);
  END IF;

  v_def := pg_get_functiondef(v_oid);
  n := (length(v_def) - length(replace(v_def, v_fixed, ''))) / length(v_fixed);
  IF n <> 1 THEN
    RAISE EXCEPTION '965 rollback aborted: the 965 line found % times (expected 1) in %', n, v_sig;
  END IF;

  EXECUTE replace(v_def, v_fixed, v_anchor);

  SELECT p.prosrc INTO v_prosrc FROM pg_proc p WHERE p.oid = v_oid;
  IF length(v_prosrc) <> v_pre_len OR md5(v_prosrc) <> v_pre_md5 THEN
    RAISE EXCEPTION '965 rollback: postcheck failed, the body is length % / md5 %, not the pre-965 one (% / %)',
      length(v_prosrc), md5(v_prosrc), v_pre_len, v_pre_md5;
  END IF;
  RAISE NOTICE '965 rollback: % restored to the pre-965 body', v_sig;
  RAISE NOTICE 'ACTION REQUIRED: this file restored the pre-965 body on % and did NOT touch '
    'supabase_migrations.schema_migrations. Whether the 965 row is still recorded there is the ledger''s fact, not this '
    'file''s: read the row before your next deployment and decide what to do with it.', v_sig;
END
$r965$;
