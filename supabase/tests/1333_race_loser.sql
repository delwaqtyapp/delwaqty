-- Loser session of the 1333 lock-order race. It calls the admin door the way the app does and must
-- block on the obligation row the winner is holding.
--
-- Under 1333 it blocks on driver_obligations and never reaches the queue row until the winner
-- commits. Without 1333 (queue first) it takes cash_settlement_queue first and blocks there instead -
-- which is why the winner's NOWAIT probe is the assertion and this file's success is not: both
-- orders end with this call returning ok, and only the probe can tell them apart.
begin;
select set_config('request.jwt.claim.sub', '13330000-0000-0000-0000-000000000003', true);
select set_config('request.jwt.claims',
                  json_build_object('sub', '13330000-0000-0000-0000-000000000003',
                                    'role', 'authenticated')::text, true);
select set_config('role', 'authenticated', true);
select public.admin_settle_for_shop('13330000-0000-0000-0000-00000000000a', '1333 race harness') as result;
commit;
