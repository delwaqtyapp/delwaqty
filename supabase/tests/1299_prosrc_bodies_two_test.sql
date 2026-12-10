-- The two unexplained bodies, made to print by failing on purpose.
--
-- 1297 found six functions whose tree-applied body differs from production's; four traced to the
-- unapplied 1286 and 1289. These two trace to nothing above 1285: update_updated_at_column is
-- defined only by 000_baseline.sql and whatsapp_webhook_mark_verified only by 386.
--
-- The previous attempt at printing them passed all six of its assertions, and the harness prints a
-- file's captured output only when that file FAILS - so the bodies went to a captured file on a
-- runner that no longer exists. A report that passes carries no evidence. This file asserts the
-- md5 production recorded, which must fail for both, so the harness dumps the captured output and
-- the diag lines carrying the tree-applied bodies come with it.
--
-- A red here is the expected result and is not a regression: it is the report.
--
-- PRODUCED BY: money chain lane
begin;
select plan(2);

select diag('BODY-HEAD update_updated_at_column md5=' || md5(p.prosrc) || ' len=' || length(p.prosrc))
  from pg_proc p
 where p.pronamespace = 'public'::regnamespace and p.proname = 'update_updated_at_column'
   and pg_get_function_identity_arguments(p.oid) = '';
select diag('BODY-BEGIN');
select diag(p.prosrc) from pg_proc p
 where p.pronamespace = 'public'::regnamespace and p.proname = 'update_updated_at_column'
   and pg_get_function_identity_arguments(p.oid) = '';
select diag('BODY-END');
select is((select md5(p.prosrc) from pg_proc p
            where p.pronamespace = 'public'::regnamespace and p.proname = 'update_updated_at_column'
              and pg_get_function_identity_arguments(p.oid) = ''),
          '10ff09e0d1433006b865e7959e736c46',
          'production bytes: update_updated_at_column()');

select diag('BODY-HEAD whatsapp_webhook_mark_verified md5=' || md5(p.prosrc) || ' len=' || length(p.prosrc))
  from pg_proc p
 where p.pronamespace = 'public'::regnamespace and p.proname = 'whatsapp_webhook_mark_verified'
   and pg_get_function_identity_arguments(p.oid) = 'p_phone text, p_otp_code text, p_message_id text';
select diag('BODY-BEGIN');
select diag(p.prosrc) from pg_proc p
 where p.pronamespace = 'public'::regnamespace and p.proname = 'whatsapp_webhook_mark_verified'
   and pg_get_function_identity_arguments(p.oid) = 'p_phone text, p_otp_code text, p_message_id text';
select diag('BODY-END');
select is((select md5(p.prosrc) from pg_proc p
            where p.pronamespace = 'public'::regnamespace and p.proname = 'whatsapp_webhook_mark_verified'
              and pg_get_function_identity_arguments(p.oid) = 'p_phone text, p_otp_code text, p_message_id text'),
          '4de0eade1b7cf5e0320eb2d28fea350c',
          'production bytes: whatsapp_webhook_mark_verified(p_phone text, p_otp_code text, p_message_id text)');

select * from finish();
rollback;
