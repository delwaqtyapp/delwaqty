#!/usr/bin/env python3
"""Known-answer tests for tool/restore_recipe.py's guard and its apply order.

Two defects this exists to keep fixed:

  1. The guard tested `rows[0][0] is True`. Nothing that crosses a wire is Python's
     True singleton - psql returns 't'/'f' and the API transport stringifies every
     value - so the guard refused a database whose registry IS present. It failed
     closed, which is the right way to be wrong, but a guard that always refuses is
     untestable and the next edit tends to be `return True`.

  2. The recipe handed the applier all three files at once, and the applier refuses
     anything that is not in ascending numeric order before it connects. The restore
     order is 1116, 1154, 1150 - a dependency order, not a numeric one - so the run
     could never start. The fix applies one file at a time, in the declared order,
     rather than sorting to satisfy the applier.

No database, no network, no subprocess: a fake transport answers the guard's reads
and the apply commands are built and inspected as lists.

  python3 tool/test_restore_recipe.py
"""
import importlib.util
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent


def _recipe():
    spec = importlib.util.spec_from_file_location("restore_recipe", HERE / "restore_recipe.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class FakeApplier:
    """The three reads guard() makes, answered without a database."""

    def __init__(self, ledger_value, water=1023, recorded=None):
        self.ledger_value = ledger_value
        self.water = water
        self.recorded_rows = recorded or {}

    def read(self, transport, sql, read_only=False):
        return [(self.ledger_value,)]

    def recorded(self, transport, versions, read_only=False):
        return self.recorded_rows

    def high_water(self, transport):
        return self.water


def main():
    recipe = _recipe()
    failures = []

    # 1. truthy: what the transports actually return.
    for value in ("t", "T", "true", "TRUE", "1", "yes", "on", True, 1):
        if not recipe.truthy(value):
            failures.append("truthy(%r) must be true - that is what a present registry looks like"
                            % (value,))
    for value in ("f", "F", "false", "0", "", None, False, 0):
        if recipe.truthy(value):
            failures.append("truthy(%r) must be false" % (value,))

    # 2. guard: a present registry must not be refused as absent.
    migrations = [type("M", (), {"version": v, "name": v, "md5": "", "digits": int(v)})()
                  for v in recipe.RESTORE_ORDER]
    for value in ("t", "true", True):
        recipe.am = FakeApplier(value, water=0)
        ok, message, pending = recipe.guard(object(), migrations)
        if "is absent on this target" in message:
            failures.append("guard refused a PRESENT registry answered with %r: %s"
                            % (value, message))
    for value in ("f", "false", False, None):
        recipe.am = FakeApplier(value)
        ok, message, pending = recipe.guard(object(), migrations)
        if "is absent on this target" not in message:
            failures.append("guard must refuse when the registry reads %r, got: %s"
                            % (value, message))

    # 2b. a restore must be runnable twice: a version recorded with this file's own
    # text is skipped, not refused. This is the half-applied case - a child that
    # committed and lost its response - and refusing it strands the restore.
    recipe.am = FakeApplier("t", water=0, recorded={"1116": ("1116_x", "")})
    ok, message, pending = recipe.guard(object(), migrations)
    if not ok or [m.version for m in pending] != ["1154", "1150"]:
        failures.append("a recorded 1116 must leave 1154,1150 pending and be allowed to run; "
                        "got ok=%r pending=%r message=%s"
                        % (ok, [m.version for m in pending], message))
    recipe.am = FakeApplier("t", water=0,
                            recorded={v: ("%s_x" % v, "") for v in recipe.RESTORE_ORDER})
    ok, message, pending = recipe.guard(object(), migrations)
    if not ok or pending:
        failures.append("all three recorded must be a completed restore, not a refusal: %s" % message)
    recipe.am = FakeApplier("t", water=0, recorded={"1116": ("1116_x", "deadbeef")})
    ok, message, pending = recipe.guard(object(), migrations)
    if ok or "different text" not in message:
        failures.append("a version recorded with other text must be refused: %s" % message)

    # 3. the apply order is the declared order, one applier run per file.
    resolved = [(v, Path("/tmp/%s_x.sql" % v)) for v in recipe.RESTORE_ORDER]
    commands = [recipe.apply_command(Path("/tmp/apply_migration.py"), p, "project:test", v)
                for v, p in resolved]
    confirmed = [c[c.index("--confirm") + 1] for c in commands]
    if confirmed != list(recipe.RESTORE_ORDER):
        failures.append("the apply order must be %s, got %s"
                        % (",".join(recipe.RESTORE_ORDER), ",".join(confirmed)))
    if len(commands) != len(recipe.RESTORE_ORDER):
        failures.append("each file must get its own applier run; got %d runs for %d files"
                        % (len(commands), len(recipe.RESTORE_ORDER)))
    for command, version in zip(commands, recipe.RESTORE_ORDER):
        if command[2].split("/")[-1].split("_")[0] != version:
            failures.append("run for %s names the wrong file: %s" % (version, command[2]))
        if "--apply" not in command:
            failures.append("run for %s must apply explicitly" % version)

    if failures:
        print("FAIL")
        for failure in failures:
            print("  - " + failure)
        return 1

    print("ok: guard reads a database boolean as a string, and the restore applies "
          "%s in that order, one applier run per file" % ",".join(recipe.RESTORE_ORDER))
    return 0


if __name__ == "__main__":
    sys.exit(main())
