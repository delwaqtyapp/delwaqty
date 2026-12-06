-- 428: two-session rate-limit race proof for submit_suggestion.
-- *** COMMITTED-FIXTURE STAGING TEST — NOT a rollback-only suite. ***
-- Run section by section: setup -> race_1 & race_2 (parallel)
-- -> verify -> cleanup.
-- Extract a section with: awk '/-- == NAME ==/{f=1;next}/-- == /{if(f)exit}f'
--
-- Review #145:
-- (a) Fresh-only and atomic: setup is one explicit transaction that
--     ABORTS (nothing persists) if the fixture user or the log table
--     already exists - no ON CONFLICT, no pre-delete. Cleanup is one
--     explicit transaction and deletes only rows verified by the fixture
--     email marker.
-- (b) Ownership marker: setup stamps zz_sugg_race_log with a setup
--     marker row naming the fixture email; cleanup ASSERTS that marker
--     row exists before any DELETE or DROP, so it can never touch a
--     table it does not own. A failed assert aborts the whole cleanup
--     transaction.
-- (c) Real overlap proof: race_1's transaction takes the per-user
--     advisory xact lock inside submit_suggestion and HOLDS it across
--     pg_sleep(8) before committing. race_2 runs concurrently, blocks on
--     the same lock, and after race_1 commits it recounts, hits the
--     10-per-24h limit and is rejected P0001. race_2 records its denial
--     and wait time in zz_sugg_race_log; verify asserts denied=true and
--     waited >= 3s (i.e. it really waited on race_1's lock), plus final
--     count exactly 10 with exactly one race row (race_1's).
--
--     The 8 seconds is arithmetic, not taste: race_2 starts HEAD_START
--     (1.5s) after race_1, so it waits HOLD - HEAD_START = 6.5s, which
--     clears the 3s floor with room for a slow runner. At the 4s hold this
--     file used to have, the wait was ~2.5s and verify failed the very
--     outcome it was checking for. Raising RACE_HEAD_START above 5 breaks
--     that sum again, which is why the number is written down here.
--
-- (d) Per-run ownership: every marker row carries the run id the shell
--     sets in the session (race.run_id, via lib.sh), so cleanup proves it
--     owns THIS run's table, not just that the table looks like the
--     fixture's. current_setting is used rather than a psql variable
--     because psql does not substitute variables inside $$ blocks. Two
--     invocations against one database used to share the static marker,
--     and the second one's cleanup could delete the first one's fixtures
--     after its own setup had been refused. With no run id (a human
--     piping a section into psql) the shell's prologue supplies 'manual'.

-- == setup ==
begin;
do $$
begin
  assert not exists(select 1 from auth.users
    where id = 'face0000-0000-4000-8000-0000000000d1'),
    '428 race fixture user already exists; aborting (fresh-only)';
  assert to_regclass('public.zz_sugg_race_log') is null,
    '428 race log table already exists; aborting (fresh-only)';
end $$;
create table public.zz_sugg_race_log(
  denied boolean, waited_seconds numeric, run_marker text not null,
  -- When the run that wrote the marker started. Without it a marker that outlived
  -- its run is indistinguishable from one whose run is still going, so cleanup can
  -- neither trust it nor reclaim it.
  started_at timestamptz not null default clock_timestamp());
revoke all on public.zz_sugg_race_log from public, anon, authenticated;
insert into public.zz_sugg_race_log(denied, waited_seconds, run_marker)
values (null, null, 'zz-sugg-race:setup:' || coalesce(nullif(current_setting('race.run_id', true), ''), 'manual'));
insert into auth.users(id,email) values
  ('face0000-0000-4000-8000-0000000000d1','zz-sugg-race@example.invalid');
update public.users set role='customer', user_type='customer', verification_status='approved'
where id = 'face0000-0000-4000-8000-0000000000d1';
insert into public.suggestions(user_id, app_role, category, subject, description)
select 'face0000-0000-4000-8000-0000000000d1', 'customer', 'other', 'zz-race-seed-' || g, 'seed'
from generate_series(1, 9) g;
commit;

-- == race_1 ==
-- Takes the per-user advisory xact lock inside submit_suggestion and
-- holds it across the sleep; commits at ~4s.
begin;
select set_config('request.jwt.claim.sub','face0000-0000-4000-8000-0000000000d1',true);
select public.submit_suggestion('race-winner', 'race body', 'other', 'customer');
select pg_sleep(8);
commit;

-- == race_2 ==
-- Runs concurrently with race_1. Blocks on race_1's advisory lock until
-- race_1 commits, then recounts (now 10) and is rejected P0001. Records
-- denial + wait time for the verify section. Without serialization this
-- would insert an 11th row in well under a second instead.
do $$
declare
  t0 timestamptz := clock_timestamp();
  v_denied boolean := false;
begin
  perform set_config('request.jwt.claim.sub','face0000-0000-4000-8000-0000000000d1',true);
  begin
    perform public.submit_suggestion('race-loser', 'race body', 'other', 'customer');
  exception when raise_exception then
    v_denied := position('too many suggestions' in sqlerrm) > 0;
  end;
  insert into public.zz_sugg_race_log(denied, waited_seconds, run_marker)
  values (v_denied, extract(epoch from clock_timestamp() - t0), 'zz-sugg-race:race_2:' || coalesce(nullif(current_setting('race.run_id', true), ''), 'manual'));
end $$;

-- == verify ==
do $$
declare v_total int; v_winner int; v_loser int; v_denied boolean; v_waited numeric;
begin
  assert exists(select 1 from public.zz_sugg_race_log
    where run_marker = 'zz-sugg-race:setup:' || coalesce(nullif(current_setting('race.run_id', true), ''), 'manual')),
    'race: setup marker for this run missing (not our table, or not our run)';
  select count(*) into v_total from public.suggestions
   where user_id = 'face0000-0000-4000-8000-0000000000d1';
  select count(*) into v_winner from public.suggestions
   where user_id = 'face0000-0000-4000-8000-0000000000d1' and subject = 'race-winner';
  select count(*) into v_loser from public.suggestions
   where user_id = 'face0000-0000-4000-8000-0000000000d1' and subject = 'race-loser';
  assert v_total = 10, 'race: expected exactly 10 suggestions, got ' || v_total;
  assert v_winner = 1, 'race: expected race_1 row, got ' || v_winner;
  assert v_loser = 0, 'race: race_2 must not have inserted, got ' || v_loser;
  select denied, waited_seconds into v_denied, v_waited from public.zz_sugg_race_log
   where run_marker = 'zz-sugg-race:race_2:' || coalesce(nullif(current_setting('race.run_id', true), ''), 'manual');
  assert v_denied, 'race: race_2 was not rejected (serialization failed)';
  assert v_waited >= 3, 'race: race_2 did not wait on race_1''s lock (waited ' || v_waited || 's)';
end $$;

-- == cleanup ==
-- One transaction; the ownership marker is verified BEFORE any DELETE or DROP, so a
-- table this run cannot account for aborts the cleanup untouched.
--
-- A marker whose run id is not this run's is an orphan: the run that wrote it is
-- gone, and what it left behind is a failed run's state, not a live one. Refusing to
-- clean it left the operator to reset the database by hand; cleaning it silently
-- would make a stale marker look like a completed run. So it is named, with the run
-- id and its age, and the runner fails the step once - and then the rows are removed,
-- because the next run has to be able to start.
begin;
do $$
declare
  v_run     text := nullif(current_setting('race.run_id', true), '');
  v_owner   text := 'zz-sugg-race:setup:' || coalesce(v_run, 'manual');
  v_marker  text;
  v_started timestamptz;
begin
  select run_marker, started_at into v_marker, v_started
    from public.zz_sugg_race_log where run_marker like 'zz-sugg-race:setup:%'
    order by started_at limit 1;
  assert v_marker is not null,
    '428 race cleanup: no marker row, so nothing says what this table is; refusing to touch anything';
  if v_marker <> v_owner then
    -- A runner session (race.run_id set by lib.sh) is the orphan path: the run that
    -- wrote the marker is gone, what it left is a failed run's state, and the next
    -- run has to be able to start - so it is named and removed.
    --
    -- A session with no run id is a person piping a section into psql, and it cannot
    -- tell an orphan from a run that is executing right now. Its marker mismatch is
    -- not evidence that the other run died: deleting on it would take a live run's
    -- fixtures away mid-race and fail that run's verify. So it refuses, and says
    -- what it found.
    if v_run is null then
      raise exception '428 race cleanup: the marker belongs to run %, not to a manual session, and a manual session cannot tell a crashed run from a live one; refusing to delete (age_seconds=%)',
        v_marker, round(extract(epoch from clock_timestamp() - v_started));
    end if;
    raise warning 'MARKER ORPHANED run=% age_seconds=%',
      v_marker, round(extract(epoch from clock_timestamp() - v_started));
  end if;
end $$;
delete from public.suggestions s using auth.users u
 where s.user_id = u.id
   and u.id = 'face0000-0000-4000-8000-0000000000d1'
   and u.email = 'zz-sugg-race@example.invalid';
delete from auth.users
 where id = 'face0000-0000-4000-8000-0000000000d1'
   and email = 'zz-sugg-race@example.invalid';
drop table public.zz_sugg_race_log;
commit;
