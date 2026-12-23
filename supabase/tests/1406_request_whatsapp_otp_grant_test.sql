-- 1406_request_whatsapp_otp_grant_test.sql
--
-- Run after 1406. Assertions only; rolled back.
--
-- Two different questions, kept apart on purpose. A1-A7 ask the catalog: who holds execute on
-- public.request_whatsapp_otp(text,text) and public.whatsapp_otp_status(text,text,uuid). B1-B4 ask
-- the executor: an anon session tries to call each and is refused. The catalog answer and the
-- control in force are not the same question - a grant can be absent from a function's ACL and
-- still reachable through a role's memberships, and a revoke can be written and silently not
-- applied - so the file asserts both, and the probes are the ones that would catch a revoke that
-- did nothing.
--
-- C1-C3 ask the question the revoke must not answer: service_role still works. C1 and C3 prove the
-- calls reach the bodies at all and come back with the functions' own jsonb; C2, where the target
-- has a WhatsApp number configured, proves request_whatsapp_otp still succeeds end to end rather
-- than merely not raising 42501. A target with no number configured gets a skip rather than a
-- failure there, because WHATSAPP_NOT_CONFIGURED is the function's own answer and not a grant
-- outcome, and the plan count stays fixed either way.
--
-- The probes switch role, so they live in DO blocks; pgTAP prints a TAP line as the RETURN VALUE
-- of ok() and skip(), and an assertion called with PERFORM inside a block is computed and
-- discarded - the run plans for it and never prints it, and finish() then fails on a plan
-- mismatch. Each probe records its answer in a GUC and the assertion is made at top level.

begin;

select plan(14);

-- ---------- A. the catalog ----------
select ok(
  not has_function_privilege('anon', 'public.request_whatsapp_otp(text,text)', 'EXECUTE'),
  'A1: anon holds no execute on request_whatsapp_otp');

select ok(
  not has_function_privilege('authenticated', 'public.request_whatsapp_otp(text,text)', 'EXECUTE'),
  'A2: authenticated holds no execute on request_whatsapp_otp');

select ok(
  has_function_privilege('service_role', 'public.request_whatsapp_otp(text,text)', 'EXECUTE'),
  'A3: service_role keeps execute on request_whatsapp_otp - the webhook and the edge functions call it');

select ok(
  has_function_privilege('postgres', 'public.request_whatsapp_otp(text,text)', 'EXECUTE'),
  'A4: postgres keeps the grant 387:82 gave it; the revoke names two roles and no more');

select ok(
  not has_function_privilege('anon', 'public.whatsapp_otp_status(text,text,uuid)', 'EXECUTE'),
  'A5: anon holds no execute on whatsapp_otp_status');

select ok(
  not has_function_privilege('authenticated', 'public.whatsapp_otp_status(text,text,uuid)', 'EXECUTE'),
  'A6: authenticated holds no execute on whatsapp_otp_status');

select ok(
  has_function_privilege('service_role', 'public.whatsapp_otp_status(text,text,uuid)', 'EXECUTE'),
  'A7: service_role keeps execute on whatsapp_otp_status');

-- ---------- B. the control in force, probed as anon ----------
do $probe_1406_anon$
declare
  v_rwo_refused boolean := false;
  v_status_refused boolean := false;
begin
  perform set_config('role', 'anon', true);
  begin
    perform public.request_whatsapp_otp('+201000000000'::text, 'register'::text);
  exception
    when insufficient_privilege then v_rwo_refused := true;
  end;
  begin
    perform public.whatsapp_otp_status('+201000000000'::text, 'register'::text, gen_random_uuid());
  exception
    when insufficient_privilege then v_status_refused := true;
  end;
  perform set_config('role', 'none', true);
  perform set_config('delwaqty.otp_1406_anon_rwo',
    case when v_rwo_refused then 'refused' else 'allowed' end, true);
  perform set_config('delwaqty.otp_1406_anon_status',
    case when v_status_refused then 'refused' else 'allowed' end, true);
end
$probe_1406_anon$;

select is(
  current_setting('delwaqty.otp_1406_anon_rwo', true),
  'refused',
  'B1: an anon session is refused request_whatsapp_otp by the executor, which is the control and not merely the ACL row');

select is(
  current_setting('delwaqty.otp_1406_anon_status', true),
  'refused',
  'B2: an anon session is refused whatsapp_otp_status by the executor');

-- ---------- B3-B4. the same control probed as authenticated ----------
-- 1406 revoked from anon AND authenticated, and the proof for anon lived here while the proof for
-- authenticated lived in 434, a different migration's test file. A proof belongs in the file that
-- owns the change: the two probes below are B1 and B2 with the role swapped, so the executor-level
-- answer is recorded for both roles 1406 names, in the file 1406 shipped.
do $probe_1406_authenticated$
declare
  v_rwo_refused boolean := false;
  v_status_refused boolean := false;
begin
  perform set_config('role', 'authenticated', true);
  begin
    perform public.request_whatsapp_otp('+201000000000'::text, 'register'::text);
  exception
    when insufficient_privilege then v_rwo_refused := true;
  end;
  begin
    perform public.whatsapp_otp_status('+201000000000'::text, 'register'::text, gen_random_uuid());
  exception
    when insufficient_privilege then v_status_refused := true;
  end;
  perform set_config('role', 'none', true);
  perform set_config('delwaqty.otp_1406_authenticated_rwo',
    case when v_rwo_refused then 'refused' else 'allowed' end, true);
  perform set_config('delwaqty.otp_1406_authenticated_status',
    case when v_status_refused then 'refused' else 'allowed' end, true);
end
$probe_1406_authenticated$;

select is(
  current_setting('delwaqty.otp_1406_authenticated_rwo', true),
  'refused',
  'B3: an authenticated session is refused request_whatsapp_otp by the executor, the second role 1406 revoked');

select is(
  current_setting('delwaqty.otp_1406_authenticated_status', true),
  'refused',
  'B4: an authenticated session is refused whatsapp_otp_status by the executor, the second role 1406 revoked');

-- ---------- C. service_role still works ----------
do $probe_1406_service_role$
declare
  v_rwo jsonb;
  v_status jsonb;
  v_rwo_refused boolean := false;
  v_status_refused boolean := false;
begin
  perform set_config('role', 'service_role', true);
  begin
    v_rwo := public.request_whatsapp_otp('+201000000000'::text, 'register'::text);
  exception
    when insufficient_privilege then v_rwo_refused := true;
  end;
  begin
    v_status := public.whatsapp_otp_status('+201000000000'::text, 'register'::text, gen_random_uuid());
  exception
    when insufficient_privilege then v_status_refused := true;
  end;
  perform set_config('role', 'none', true);
  perform set_config('delwaqty.otp_1406_svc_rwo',
    case
      when v_rwo_refused then 'refused'
      when v_rwo ? 'ok' then coalesce(v_rwo ->> 'ok', 'null')
      else 'no-ok-key'
    end, true);
  perform set_config('delwaqty.otp_1406_svc_status',
    case
      when v_status_refused then 'refused'
      when v_status ? 'status' then coalesce(v_status ->> 'status', 'null')
      else 'no-status-key'
    end, true);
end
$probe_1406_service_role$;

select ok(
  current_setting('delwaqty.otp_1406_svc_rwo', true) in ('true', 'false'),
  'C1: a service_role call reaches request_whatsapp_otp and returns the function''s own jsonb answer');

select case
         when (select nullif(btrim(coalesce(whatsapp_otp_number, '')), '')
                 from public.platform_settings where id = 'default') is null
           then skip('no WhatsApp number configured on this target', 1)
         else is(current_setting('delwaqty.otp_1406_svc_rwo', true), 'true',
                 'C2: with a number configured, the service_role call still succeeds end to end')
       end;

select is(
  current_setting('delwaqty.otp_1406_svc_status', true),
  'none',
  'C3: a service_role call to whatsapp_otp_status still answers, and answers none for a challenge that was never issued');

select * from finish(true);
rollback;
