-- Rollback of 1407: the pharmacy directory view.
--
-- No table, column, grant or policy is touched by 1407, so dropping the view
-- restores the pre-image exactly. The customer app's pharmacy list stops
-- working, which is the intended state of a rolled-back feature: it had no
-- other read path.
DROP VIEW IF EXISTS public.pharmacies_public;
