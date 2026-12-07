-- 000_check_asserts_control_test.sql
-- A control for the runner, not a test of the schema.
--
-- plpgsql.check_asserts is a session setting. With it off, every ASSERT in a
-- plpgsql block is skipped silently and the file reports success, so a suite of
-- assertions can pass while asserting nothing. The pgTAP step forces it on with
-- PGOPTIONS; this file is what proves the forcing took.
--
-- It fails in three different ways, each naming which one:
--   1. the ambient session does not already carry check_asserts = on, which means
--      the runner's PGOPTIONS did not reach this connection;
--   2. the setting reads on but an ASSERT still does not fire, which would mean
--      the setting is not the mechanism we think it is;
--   3. an ASSERT fires with the setting explicitly off, which would mean the
--      control proves nothing and the whole argument is wrong.
--
-- All three are RAISE, never ASSERT: a control written with ASSERT is silenced by
-- exactly the condition it exists to detect.
--
-- The handlers name assert_failure and do not use WHEN OTHERS to catch it.
-- OTHERS looks like "catch anything" and is not: PostgreSQL excludes
-- ASSERT_FAILURE and QUERY_CANCELED from it, so a probe wrapped in OTHERS is
-- not caught at all when assertions are on - the exception escapes, the block
-- fails, and the control goes red exactly when the thing it tests is working.
-- Anything that is not assert_failure is re-raised, so the inversion cannot
-- come back through a handler that swallows a different error instead.

do $control$
declare
  v_ambient text;
  v_fired boolean;
  v_state text;
begin
  -- 1. the ambient setting, before this file changes anything
  v_ambient := current_setting('plpgsql.check_asserts', true);
  if v_ambient is distinct from 'on' then
    raise exception 'check_asserts control: the runner did not force plpgsql.check_asserts on. Ambient value is %. Every ASSERT in this suite is a comment until this is fixed.', coalesce(v_ambient, '<unset>')
      using errcode = 'raise_exception';
  end if;

  -- 2. an ASSERT in this session must actually execute and raise
  v_fired := false;
  v_state := null;
  begin
    assert false, 'check_asserts control: this assertion must fire';
  exception
    when assert_failure then
      v_fired := true;
      v_state := sqlstate;
    when others then
      raise;
  end;
  if not v_fired or v_state is distinct from 'P0004' then
    raise exception 'check_asserts control: current_setting says on but ASSERT did not fire, so the setting is not what silences assertions and this control proves nothing'
      using errcode = 'raise_exception';
  end if;

  -- 3. and with the setting off it must not fire, or the control is measuring nothing
  perform set_config('plpgsql.check_asserts', 'off', true);
  v_fired := false;
  begin
    assert false, 'check_asserts control: with the setting off this must NOT fire';
  exception
    when assert_failure then
      v_fired := true;
    when others then
      raise;
  end;
  if v_fired then
    raise exception 'check_asserts control: ASSERT fired with plpgsql.check_asserts off, so the setting does not silence assertions and this control is worthless'
      using errcode = 'raise_exception';
  end if;

  perform set_config('plpgsql.check_asserts', 'on', true);
  raise notice 'check_asserts control: enforced on, ASSERT fires, off silences it - all three proved';
end
$control$;
