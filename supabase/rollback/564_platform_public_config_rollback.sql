-- Rollback for 564: restore the open authenticated read policy, drop the view.
-- Roll the app back first (or keep both): the old build reads the base table.
DROP POLICY IF EXISTS platform_settings_select_admin ON public.platform_settings;
DROP POLICY IF EXISTS "Settings readable by signed-in users" ON public.platform_settings;
CREATE POLICY "Settings readable by signed-in users" ON public.platform_settings
  AS PERMISSIVE FOR SELECT TO authenticated USING (true);
DROP VIEW IF EXISTS public.platform_public_config;
