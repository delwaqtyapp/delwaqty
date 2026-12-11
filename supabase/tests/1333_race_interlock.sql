-- The interleaving check. Run by the driver while the winner holds the obligation and the loser is
-- inside admin_settle_for_shop.
--
-- This exists because a race harness that passes because the two sessions never actually overlapped
-- is the same defect as a probe that passes on the wrong body: the outcome looks right and nothing
-- was measured. So the driver fails unless this returns a session genuinely waiting on a lock while
-- running the settle call - that is the evidence the loser got as far as the obligation.
--
-- wait_event_type = 'Lock' is the database saying it, not the harness inferring it. A slow box makes
-- this check flaky in one direction only: it can miss the window and fail loudly, which is the
-- direction a harness should err in.
-- It is tied to THIS run, and that is the difference between evidence and a coincidence. Each
-- session the driver starts carries a per-run application_name (1333race_winner:<runid> /
-- 1333race_loser:<runid>), and the count below only accepts a backend that (a) is this run's loser,
-- (b) is waiting on a lock inside the settle call, and (c) is blocked BY this run's winner, checked
-- with pg_blocking_pids. A waiter from another session, a leftover from an earlier failed run, or a
-- settler blocked by something else in the same database cannot satisfy all three, so the earlier
-- version of this file - which counted any Lock-waiting backend whose query mentioned the function -
-- is gone. Run by the driver with -v runid=...
select count(*) as blocked_settlers
  from pg_stat_activity a
 where a.datname = current_database()
   and a.application_name = '1333race_loser:' || :'runid'
   and a.wait_event_type = 'Lock'
   and a.query ilike '%admin_settle_for_shop%'
   and exists (
     select 1
       from pg_stat_activity w
      where w.pid = any (pg_blocking_pids(a.pid))
        and w.application_name = '1333race_winner:' || :'runid');
