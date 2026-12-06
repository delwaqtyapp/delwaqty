-- Rollback for 941: the invite-code referral goes away and create_order is
-- restored byte-identical to its pre-941 12-arg body (prosrc length 15741,
-- md5 7f210adc14f659b4d2179427c7d0269d; measured on a database built by
-- applying every migration in order, because 788 rebuilt create_order as a
-- twelve-argument body by string surgery and no file carries that text).
--
-- The three removed fragments below MUST stay byte-identical to the blocks
-- the 941 migration inserted; the postcheck verifies the restored body by
-- md5, so a drifted fragment fails loudly instead of corrupting checkout.
-- Referral rows created while 941 was live are lost with the tables (the
-- benefit is a launch mechanic, not money history; orders already placed
-- keep their waived delivery fee — the orders rows are untouched).
-- Re-runnable: already-rolled-back is a NOTICE, not an error.

DO $rollback941$
DECLARE
  v_oid oid := 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure;
  v_def text;
  v_new text;
  v_prosrc text;
  v_decl_add text := E'  v_referral_free boolean := false;\n';
  v_waiver text := $w941$  -- 941: referral free weekly delivery — one order per ISO week, first 50
  -- inviters, every invitee ordered within their first month, 30-day window.
  -- Checked twice (once before the lock, once under it) so two concurrent
  -- checkouts cannot both spend the same week. Silent: the inviter is never
  -- told why the benefit is off.
  if v_delivery_fee > 0 and public.referral_weekly_free_available(v_uid) then
    perform pg_advisory_xact_lock(hashtext('referral_free:' || v_uid::text));
    if public.referral_weekly_free_available(v_uid) then
      v_delivery_fee := 0;
      v_referral_free := true;
    end if;
  end if;

$w941$;
  v_usage text := $u941$    if v_referral_free then
      insert into public.referral_free_deliveries (inviter_id, order_id, week_start)
      values (v_uid, v_order_id, date_trunc('week', now())::date);
    end if;
$u941$;
BEGIN
  v_def := pg_get_functiondef(v_oid);
  IF position('941: referral free weekly delivery' in v_def) = 0 THEN
    RAISE NOTICE '941 rollback: create_order already rolled back';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_decl_add, ''))) / length(v_decl_add) <> 1 THEN
      RAISE EXCEPTION '941 rollback: declare fragment not found exactly once - review by hand';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_waiver, ''))) / length(v_waiver) <> 1 THEN
      RAISE EXCEPTION '941 rollback: waiver fragment not found exactly once - review by hand';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_usage, ''))) / length(v_usage) <> 1 THEN
      RAISE EXCEPTION '941 rollback: usage fragment not found exactly once - review by hand';
    END IF;
    v_new := replace(v_def, v_decl_add, '');
    v_new := replace(v_new, v_waiver, '');
    v_new := replace(v_new, v_usage, '');
    EXECUTE v_new;
    SELECT prosrc INTO v_prosrc FROM pg_proc WHERE oid = v_oid;
    IF length(v_prosrc) <> 15741
       OR md5(v_prosrc) <> '7f210adc14f659b4d2179427c7d0269d' THEN
      RAISE EXCEPTION '941 rollback: restored create_order body (md5 %, length %) is not the 941 pre-image - review by hand',
        md5(v_prosrc), length(v_prosrc);
    END IF;
  END IF;

  DROP FUNCTION IF EXISTS public.referral_status();
  DROP FUNCTION IF EXISTS public.register_referral(text);
  DROP FUNCTION IF EXISTS public.get_or_create_referral_code();
  DROP FUNCTION IF EXISTS public.referral_weekly_free_available(uuid);
  DROP FUNCTION IF EXISTS public.referral_inviter_rank(uuid);
  DROP FUNCTION IF EXISTS public.referral_free_delivery_enabled();
  DROP TABLE IF EXISTS public.referral_waiver_arm;
  DROP TABLE IF EXISTS public.referral_free_deliveries;
  DROP TABLE IF EXISTS public.referrals;
  DROP TABLE IF EXISTS public.referral_codes;
  ALTER TABLE public.platform_settings
    DROP COLUMN IF EXISTS referral_free_delivery_enabled;
END
$rollback941$;
