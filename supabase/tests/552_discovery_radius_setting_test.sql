-- 552 pgTAP: discovery radius setting — column, default 15, sane bounds.
-- STAGING ONLY. Rolls everything back.
BEGIN;
DO $$ DECLARE v_bad boolean := false; BEGIN
  ASSERT EXISTS (SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'platform_settings'
      AND column_name = 'discovery_radius_km'),
    '552: platform_settings.discovery_radius_km must exist';
  ASSERT (SELECT column_default FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'platform_settings'
      AND column_name = 'discovery_radius_km') LIKE '%15%',
    '552: discovery_radius_km default must be 15';
  BEGIN
    INSERT INTO public.platform_settings(id, discovery_radius_km)
      VALUES ('zz552-test', 0);
  EXCEPTION WHEN check_violation THEN
    v_bad := true;
  END;
  ASSERT v_bad, '552: radius 0 must violate the bounds check';
  BEGIN
    INSERT INTO public.platform_settings(id, discovery_radius_km)
      VALUES ('zz552-test2', 501);
  EXCEPTION WHEN check_violation THEN
    v_bad := false;
  END;
  ASSERT NOT v_bad, '552: radius 501 must violate the bounds check';
END $$;
SELECT 'PASS552: discovery radius is bounded 0 < r <= 500, default 15' result;
ROLLBACK;
