-- 443 pgTAP: WhatsApp OTP uses the dedicated number, not support_phone.
-- STAGING ONLY. Rolls everything back.
BEGIN;
DO $$ BEGIN
  ASSERT EXISTS (SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'platform_settings'
      AND column_name = 'whatsapp_otp_number'),
    '443: platform_settings.whatsapp_otp_number must exist';
  -- 473 re-created the function and kept a comment recording the rule ("no fallback
  -- to support_phone: that line is the customer support contact and must never
  -- receive OTP codes"). A raw prosrc check counts that comment as a reference, so
  -- strip line comments first: what matters is that no executable line reads it.
  ASSERT position('support_phone' in
    regexp_replace((SELECT prosrc FROM pg_proc WHERE oid = 'public.request_whatsapp_otp(text,text)'::regprocedure),
                   '--[^' || chr(10) || ']*', '', 'g')) = 0,
    '443: request_whatsapp_otp must not reference support_phone in code';
  ASSERT position('whatsapp_otp_number' in
    (SELECT prosrc FROM pg_proc WHERE oid = 'public.request_whatsapp_otp(text,text)'::regprocedure)) > 0,
    '443: request_whatsapp_otp must use the dedicated number';
  ASSERT EXISTS (SELECT 1 FROM pg_proc
    WHERE pronamespace = 'public'::regnamespace
      AND proname = 'guard_platform_settings_owner_fields'),
    '443: settings owner-fields guard must exist';
END $$;
SELECT 'PASS443: WhatsApp OTP rebased to the dedicated number' result;
ROLLBACK;
