-- The six drifted bodies, printed.
--
-- 1297_prosrc_drift_vs_production_test.sql says which functions differ between a database built
-- from the tree in order and production. It cannot say what the difference is. This file prints
-- the tree-applied body of each of the six, md5 and length first, so the text can be diffed
-- against the dump's recorded body. It asserts only that each function was found: the content is
-- the diag lines, and a run of this file is read, not trusted.
--
-- PRODUCED BY: money chain lane
begin;
select plan(6);

select diag('BODY-HEAD ' || p.proname || ' md5=' || md5(p.prosrc) || ' len=' || length(p.prosrc) || ' identity=' || pg_get_function_identity_arguments(p.oid)) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'admin_settle_from_insurance' and pg_get_function_identity_arguments(p.oid) = 'p_obligation_id uuid, p_reason text';
select diag('BODY-BEGIN');
select diag(p.prosrc) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'admin_settle_from_insurance' and pg_get_function_identity_arguments(p.oid) = 'p_obligation_id uuid, p_reason text';
select diag('BODY-END');
select ok(p.oid IS NOT NULL, 'found: admin_settle_from_insurance') from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'admin_settle_from_insurance' and pg_get_function_identity_arguments(p.oid) = 'p_obligation_id uuid, p_reason text';
select diag('BODY-HEAD ' || p.proname || ' md5=' || md5(p.prosrc) || ' len=' || length(p.prosrc) || ' identity=' || pg_get_function_identity_arguments(p.oid)) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'captain_confirm_remittance_qr' and pg_get_function_identity_arguments(p.oid) = 'p_token text';
select diag('BODY-BEGIN');
select diag(p.prosrc) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'captain_confirm_remittance_qr' and pg_get_function_identity_arguments(p.oid) = 'p_token text';
select diag('BODY-END');
select ok(p.oid IS NOT NULL, 'found: captain_confirm_remittance_qr') from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'captain_confirm_remittance_qr' and pg_get_function_identity_arguments(p.oid) = 'p_token text';
select diag('BODY-HEAD ' || p.proname || ' md5=' || md5(p.prosrc) || ' len=' || length(p.prosrc) || ' identity=' || pg_get_function_identity_arguments(p.oid)) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'driver_confirm_settlement' and pg_get_function_identity_arguments(p.oid) = 'p_obligation_id uuid, p_code text';
select diag('BODY-BEGIN');
select diag(p.prosrc) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'driver_confirm_settlement' and pg_get_function_identity_arguments(p.oid) = 'p_obligation_id uuid, p_code text';
select diag('BODY-END');
select ok(p.oid IS NOT NULL, 'found: driver_confirm_settlement') from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'driver_confirm_settlement' and pg_get_function_identity_arguments(p.oid) = 'p_obligation_id uuid, p_code text';
select diag('BODY-HEAD ' || p.proname || ' md5=' || md5(p.prosrc) || ' len=' || length(p.prosrc) || ' identity=' || pg_get_function_identity_arguments(p.oid)) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'merchant_stop_remittance' and pg_get_function_identity_arguments(p.oid) = 'p_obligation_id uuid, p_actual_amount numeric, p_reason text, p_mode text, p_expected_driver_id uuid';
select diag('BODY-BEGIN');
select diag(p.prosrc) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'merchant_stop_remittance' and pg_get_function_identity_arguments(p.oid) = 'p_obligation_id uuid, p_actual_amount numeric, p_reason text, p_mode text, p_expected_driver_id uuid';
select diag('BODY-END');
select ok(p.oid IS NOT NULL, 'found: merchant_stop_remittance') from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'merchant_stop_remittance' and pg_get_function_identity_arguments(p.oid) = 'p_obligation_id uuid, p_actual_amount numeric, p_reason text, p_mode text, p_expected_driver_id uuid';
select diag('BODY-HEAD ' || p.proname || ' md5=' || md5(p.prosrc) || ' len=' || length(p.prosrc) || ' identity=' || pg_get_function_identity_arguments(p.oid)) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'update_updated_at_column' and pg_get_function_identity_arguments(p.oid) = '';
select diag('BODY-BEGIN');
select diag(p.prosrc) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'update_updated_at_column' and pg_get_function_identity_arguments(p.oid) = '';
select diag('BODY-END');
select ok(p.oid IS NOT NULL, 'found: update_updated_at_column') from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'update_updated_at_column' and pg_get_function_identity_arguments(p.oid) = '';
select diag('BODY-HEAD ' || p.proname || ' md5=' || md5(p.prosrc) || ' len=' || length(p.prosrc) || ' identity=' || pg_get_function_identity_arguments(p.oid)) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'whatsapp_webhook_mark_verified' and pg_get_function_identity_arguments(p.oid) = 'p_phone text, p_otp_code text, p_message_id text';
select diag('BODY-BEGIN');
select diag(p.prosrc) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'whatsapp_webhook_mark_verified' and pg_get_function_identity_arguments(p.oid) = 'p_phone text, p_otp_code text, p_message_id text';
select diag('BODY-END');
select ok(p.oid IS NOT NULL, 'found: whatsapp_webhook_mark_verified') from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'whatsapp_webhook_mark_verified' and pg_get_function_identity_arguments(p.oid) = 'p_phone text, p_otp_code text, p_message_id text';
select * from finish();
rollback;