-- Rollback for 527. Drops the radar functions and tables (thresholds, rules and their edits are lost).
DROP FUNCTION IF EXISTS public.radar_list_rules();
DROP FUNCTION IF EXISTS public.radar_set_rule(text, text, text, text, boolean, boolean);
DROP FUNCTION IF EXISTS public.radar_set_threshold(text, numeric, numeric, boolean);
DROP FUNCTION IF EXISTS public.radar_drilldown(text, integer, integer);
DROP FUNCTION IF EXISTS public.radar_overview(integer);
DROP FUNCTION IF EXISTS public._radar_values(timestamptz, timestamptz);
DROP TABLE IF EXISTS public.radar_rules;
DROP TABLE IF EXISTS public.radar_thresholds;
