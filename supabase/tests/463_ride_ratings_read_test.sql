-- 463 pgTAP: ride ratings are not publicly readable.
-- STAGING ONLY. Rolls everything back.
BEGIN;
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'ride_ratings'
      AND policyname = 'ratings public read'),
    '463: public read policy on ride_ratings must be gone';
  ASSERT EXISTS (SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'ride_ratings'
      AND policyname = 'ratings admin read'),
    '463: admin read policy on ride_ratings must exist';
  ASSERT NOT has_table_privilege('anon', 'public.ride_ratings', 'SELECT'),
    '463: anon must have no SELECT on ride_ratings';
END $$;
SELECT 'PASS463: ride ratings are not publicly readable' result;
ROLLBACK;
