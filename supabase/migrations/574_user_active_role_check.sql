-- 574: user_active_role.role gets the role-vocabulary CHECK.
--
-- The column was bare text. set_active_app_role validates the vocabulary and
-- 572 keeps the row aligned on role changes, but a service_role write or a
-- future RPC could store any string and the client app switch would render
-- garbage. Fail closed at the column.
--
-- The vocabulary is the full users_role_check list (12 roles): the 572
-- alignment trigger copies users.role here, so an admin-tier role
-- (super_admin / country_admin / governorate_admin / center_admin /
-- village_admin) must be storable or the sync fails closed on the user.
--
-- PRE-APPLY on prod (must return 0 rows, else do not apply):
--   SELECT user_id, role FROM public.user_active_role
--    WHERE role NOT IN ('customer','merchant','driver','provider','delivery','admin','owner',
--                       'super_admin','country_admin','governorate_admin','center_admin','village_admin');

ALTER TABLE public.user_active_role
  DROP CONSTRAINT IF EXISTS user_active_role_role_check;  -- idempotent re-apply

ALTER TABLE public.user_active_role
  ADD CONSTRAINT user_active_role_role_check
  CHECK (role IN ('customer','merchant','driver','provider','delivery','admin','owner',
                  'super_admin','country_admin','governorate_admin','center_admin','village_admin'));
