-- Winner session of the 1333 lock-order race. It holds the obligation row open, then probes the
-- queue row from inside that same still-open transaction with FOR UPDATE NOWAIT.
--
-- The probe is the assertion, and it is the whole point of the harness:
--   * obligation taken first (1333 applied): the loser is blocked on the obligation and has not
--     touched the queue row, so NOWAIT succeeds. That is a POSITIVE result printed as PROBE ok.
--   * queue taken first (1333 absent or reversed): the loser already holds the queue row, so NOWAIT
--     raises 55P03 lock_not_available and this file exits non-zero. That is the failure the harness
--     exists to be able to produce, and the driver reports it as the reversed-order case.
--
-- This session deliberately does NOT switch to the `authenticated` role. It asserts nothing about
-- RLS or authority - the loser's call does that - and it only needs to hold a row lock, which the
-- connecting role can do on a table `authenticated` cannot read. Setting the role here was the first
-- version of this file and it failed with "permission denied for table driver_obligations", which is
-- the harness telling us the two sessions are not testing the same thing.
--
-- The sleep is 6s against the driver's 1.5s start delay for the loser: long enough that the loser is
-- certainly blocked before the probe runs, short enough that a wedged harness does not hang CI.
--
-- No EXCEPTION block anywhere: a probe that catches its own failure reports a pass. 1190 is the
-- precedent for how not to write this, and the reason the driver reads this session's exit code.
begin;
-- the obligation row first: this is the lock the loser must queue behind
select id as obligation_held
  from public.driver_obligations
 where id = '13330000-0000-0000-0000-000000000009'
   for update;
select pg_sleep(6);
-- the probe: from this transaction, is the queue row still free?
-- A plain SELECT ... FOR UPDATE NOWAIT, not count(*): FOR UPDATE is refused with an aggregate, and the
-- first version of this file used count(*) and failed with "FOR UPDATE is not allowed with aggregate
-- functions" - which the driver reported as a winner failure rather than a pass, as it should.
select 'PROBE ok' as result, id as queue_row_locked
  from public.cash_settlement_queue
 where id = '13330000-0000-0000-0000-00000000000a'
   for update nowait;
commit;
