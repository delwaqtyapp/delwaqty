-- 443 pgTAP: WhatsApp OTP uses the dedicated number, not support_phone.
-- STAGING ONLY. Rolls everything back.
--
-- Re-pinned 2026-12-06. The file used to assert on the 443-era body text:
-- `position('support_phone' in prosrc) = 0` and
-- `position('whatsapp_otp_number' in prosrc) > 0`. Two later migrations moved
-- what it was reading:
--   473_whatsapp_otp_request_limits rewrote the body (per-destination 3/hour
--     and 10/day, per-IP budget, INVALID_PURPOSE). Its destination read is
--     still the 443 override, and its comment explaining that the support_phone
--     fallback was removed NAMES support_phone - so the old text check failed on
--     a comment, not on a fallback.
--   550_definer_search_path_pg_temp added `SET search_path = public, pg_temp`,
--     which is part of pg_get_functiondef and therefore part of the pin.
-- The pin below is the body those two installed (md5 of pg_get_functiondef,
-- which covers the signature, SECURITY DEFINER, the search_path and the body),
-- and it is the same body production runs: md5(pg_get_functiondef) and
-- md5(prosrc) both match prod (118efc7a... / cbb6d95a...) as measured
-- 2026-12-06. The support_phone assertion strips comments first, so it is about
-- code and stays meaningful.
BEGIN;
DO $$ DECLARE v_src text; BEGIN
  ASSERT EXISTS (SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'platform_settings'
      AND column_name = 'whatsapp_otp_number'),
    '443: platform_settings.whatsapp_otp_number must exist';
  ASSERT md5(pg_get_functiondef('public.request_whatsapp_otp(text,text)'::regprocedure))
    = '118efc7ab7d34201df0c23e44e55fc01',
    '443: request_whatsapp_otp body is not the 473/550 body this pin records';
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.request_whatsapp_otp(text,text)'::regprocedure;
  ASSERT position('whatsapp_otp_number' in v_src) > 0,
    '443: request_whatsapp_otp must use the dedicated number';
  ASSERT position('support_phone' in regexp_replace(v_src, '--[^' || chr(10) || ']*', '', 'g')) = 0,
    '443: request_whatsapp_otp must not read support_phone (a comment may name it)';
  ASSERT EXISTS (SELECT 1 FROM pg_proc
    WHERE pronamespace = 'public'::regnamespace
      AND proname = 'guard_platform_settings_owner_fields'),
    '443: settings owner-fields guard must exist';
END $$;
SELECT 'PASS443: WhatsApp OTP rebased to the dedicated number' result;
ROLLBACK;
