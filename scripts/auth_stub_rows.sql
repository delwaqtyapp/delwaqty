-- auth_stub_rows.sql - the stub rows. Run AFTER pg_restore --section=data and BEFORE
-- pg_restore --section=post-data. The 14 foreign keys from public into auth.users are
-- created in post-data and validated against rows already present, so this step cannot
-- move earlier or later without either failing or doing nothing useful.
--
-- Runs after pg_restore --section=data, so public.users is populated.
--
-- 37 rows on production today: all 37 carry an email, 13 carry a phone, and
-- every one of the 14 foreign keys from public into auth.users resolves to a
-- public.users row (measured: 0 orphans across all 14 columns).
--
-- email_confirmed_at is set from public.users.created_at because public holds
-- no confirmation timestamp. That is a reconstruction, not a fact: it says
-- "this address was confirmed when the account was made". Recorded in the run
-- book as an assumption.
insert into auth.users (id, email, phone, created_at, email_confirmed_at,
                        phone_confirmed_at, raw_app_meta_data)
select u.id,
       u.email,
       u.phone,
       u.created_at,
       u.created_at,
       u.phone_verified_at,
       jsonb_build_object('provider', case when u.phone is not null then 'phone' else 'email' end,
                          'providers', case when u.phone is not null then jsonb_build_array('email','phone')
                                            else jsonb_build_array('email') end)
from public.users u
where not exists (select 1 from auth.users a where a.id = u.id);
