-- 405 pgTAP: storage region scope — admin access needs region scope.
-- STAGING ONLY. Rolls everything back.
BEGIN;
DO $$ DECLARE r record; v_scoped boolean := false; BEGIN
  FOR r IN SELECT policyname, qual FROM pg_policies
            WHERE schemaname = 'storage' AND tablename = 'objects'
              AND (qual LIKE '%identity-documents%'
                OR qual LIKE '%driver-documents%'
                OR qual LIKE '%service-audio-logs%') LOOP
    IF position('_admin_write_scope' in COALESCE(r.qual, '')) > 0 THEN
      v_scoped := true;
    END IF;
    ASSERT position('_is_active_admin_uid' in COALESCE(r.qual, '')) = 0
        OR position('_admin_write_scope' in COALESCE(r.qual, '')) > 0,
      format('405: %s must pair any admin check with region scope', r.policyname);
  END LOOP;
  ASSERT v_scoped, '405: at least one identity/driver/audio policy must be region-scoped';
END $$;
SELECT 'PASS405: storage admin access is region-scoped' result;
ROLLBACK;
