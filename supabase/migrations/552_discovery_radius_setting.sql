-- 552: platform setting for the customer discovery radius (location filtering).
-- Adds platform_settings.discovery_radius_km, default 15 km, must be > 0 and <= 500.
-- The app reads it with the existing authenticated SELECT policy; guests use the same
-- 15 km as an app-side fallback. Writes keep going through the existing admin-only
-- UPDATE policy. No policy, grant or function change; no data written besides the
-- column default on the single existing row.
-- Pre-image: platform_settings has no discovery_radius_km column.

ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS discovery_radius_km numeric NOT NULL DEFAULT 15;

ALTER TABLE public.platform_settings
  DROP CONSTRAINT IF EXISTS platform_settings_discovery_radius_km_check;
ALTER TABLE public.platform_settings
  ADD CONSTRAINT platform_settings_discovery_radius_km_check
  CHECK (discovery_radius_km > 0 AND discovery_radius_km <= 500);

DO $guard$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.platform_settings WHERE id = 'default' AND discovery_radius_km = 15) THEN
    RAISE EXCEPTION 'platform_settings default row does not carry discovery_radius_km = 15';
  END IF;
END
$guard$;
