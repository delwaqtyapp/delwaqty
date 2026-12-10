-- 965: the merchant fulfillment-type setter honours the grant's region (the 652/655 rule).
--
-- Measured on production 2026-12-06, read by position from pg_proc.prosrc (prod
-- high-water 877, so 673_multi_store_cart.sql is not evidence of what prod runs):
--   public.admin_set_merchant_fulfillment_type(uuid,text,text)
--   prosrc length 1358, md5 68d11fb9319c27e6bc3a7e233654123f
-- The live body gates on admin_has_permission('MERCHANT_EDIT') with no region,
-- which by 648's own note counts ANY grant row, and then on
-- _admin_write_scope(_merchant_region_id(p_merchant_id)). Those two answer
-- different questions: the write scope comes from the admin's region assignment,
-- the permission from their grant row. An admin assigned to a governorate and
-- holding MERCHANT_EDIT for one city inside it passes both checks for a store in
-- another city of the same governorate, and flips that store's fulfillment type.
-- 652 and 655 closed the same pair on admin_update_merchant_delivery_policy by
-- pairing the scope check with admin_has_row_permission('MERCHANT_EDIT', region).
-- This migration puts that same expression into the fulfillment setter.
--
-- In-place surgery, not a re-emitted body: the definition is read from the live
-- catalog with pg_get_functiondef and one full statement is replaced, so every
-- attribute the function carries today (SECURITY DEFINER, search_path, the
-- parameter default, the ACL) survives. A CREATE OR REPLACE written from a
-- repository copy would reset whatever that copy does not restate.
-- The pre-image is pinned by length and md5 and the anchor must occur exactly
-- once, both checked before anything is executed; a body that is not the measured
-- one aborts here instead of being rewritten. Re-runnable: with the corrected
-- line already in place the file reports and returns.
-- Depends on public.admin_has_row_permission(text,uuid,uuid), which migration 655
-- creates. That dependency is checked below and aborts here rather than producing a
-- setter whose every authorised call fails at runtime. The other helpers this body
-- calls (_admin_write_scope, _merchant_region_id, admin_has_permission) come from 356
-- and no rollback in the tree drops them.
-- Rollback order: 655's rollback drops the row helper, and PostgreSQL does not track
-- a function body's dependency on another function, so the drop would leave this
-- setter calling a function that no longer exists. supabase/rollback/655_..._rollback.sql
-- therefore refuses to drop while a body still calls the helper and names this
-- migration's rollback as the file that has to run first.
-- Rollback: supabase/rollback/965_admin_fulfillment_type_grant_region_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $m965$
DECLARE
  v_sig     constant text := 'public.admin_set_merchant_fulfillment_type(uuid,text,text)';
  v_pre_len constant int  := 1358;
  v_pre_md5 constant text := '68d11fb9319c27e6bc3a7e233654123f';
  v_anchor  constant text := $a$  IF NOT public._admin_write_scope(public._merchant_region_id(p_merchant_id)) THEN$a$;
  v_fixed   constant text := $a$  IF NOT (public._admin_write_scope(public._merchant_region_id(p_merchant_id))
          AND public.admin_has_row_permission('MERCHANT_EDIT', public._merchant_region_id(p_merchant_id))) THEN /* 965 */$a$;
  v_oid     regprocedure := to_regprocedure(v_sig);
  v_prosrc  text;
  v_def     text;
  n         int;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '965 aborted: % is missing', v_sig;
  END IF;

  -- the dependency, named: 655 owns the row helper, and 655's rollback drops it.
  IF to_regprocedure('public.admin_has_row_permission(text,uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '965 aborted: public.admin_has_row_permission(text,uuid,uuid) is missing (created by 655); the setter would call a function that does not exist';
  END IF;

  SELECT p.prosrc INTO v_prosrc FROM pg_proc p WHERE p.oid = v_oid;
  v_def := pg_get_functiondef(v_oid);

  -- already applied: the corrected line is present and the pre-image line is gone
  IF position(v_fixed in v_def) > 0 AND position(v_anchor in v_def) = 0 THEN
    RAISE NOTICE '965: already applied to %', v_sig;
    RETURN;
  END IF;

  -- the pre-image this file was written against, by length and md5
  IF length(v_prosrc) <> v_pre_len OR md5(v_prosrc) <> v_pre_md5 THEN
    RAISE EXCEPTION '965 aborted: % is not the measured pre-image (length % md5 %, expected % / %)',
      v_sig, length(v_prosrc), md5(v_prosrc), v_pre_len, v_pre_md5;
  END IF;

  n := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF n <> 1 THEN
    RAISE EXCEPTION '965 aborted: anchor found % times (expected 1) in %', n, v_sig;
  END IF;

  EXECUTE replace(v_def, v_anchor, v_fixed);

  SELECT p.prosrc INTO v_prosrc FROM pg_proc p WHERE p.oid = v_oid;
  IF position('/* 965 */' in v_prosrc) = 0
     OR position('admin_has_row_permission(''MERCHANT_EDIT''' in v_prosrc) = 0 THEN
    RAISE EXCEPTION '965: postcheck failed, the corrected line is not in %', v_sig;
  END IF;
  RAISE NOTICE '965: % now checks MERCHANT_EDIT against the store region', v_sig;
END
$m965$;
