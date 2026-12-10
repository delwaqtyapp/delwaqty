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
select count(*) as blocked_settlers
  from pg_stat_activity
 where datname = current_database()
   and pid <> pg_backend_pid()
   and wait_event_type = 'Lock'
   and query ilike '%admin_settle_for_shop%';
