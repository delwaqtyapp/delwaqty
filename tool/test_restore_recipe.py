#!/usr/bin/env python3
"""Tests for tool/restore_recipe.py: the guard's decisions, and what a run does.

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

SECTIONS 1 AND 2 test pure functions: truthy() against the values the transports
really return, and guard() against a stub that answers its three reads. No
database, no network, no subprocess.

SECTION 3 runs main() - the tool, not a helper - against a scratch target: a
temporary migrations directory holding three fixture files, a fake applier
binary beside a copy of the recipe, and a stub transport. It asserts the recorded
state afterwards, which is the thing an operator relies on: after a run, the
registry holds exactly the files that were applied, with the text that was
applied.

That section exists because of how this file went wrong. It used to build command
lists from apply_command() and inspect them: the shape of a list, not the
behaviour of the tool. It stayed green with main() deleted from the module,
because the lists were still built by the test itself. The mutation that must
fail here is deleting main(); section 3 then has nothing to run and this file
exits non-zero. The applier is a real subprocess, so the rows the assertions read
were written by a child process, not by the test.

The fake applies the applier's own rule: it refuses a file at or below the
registry high-water and raises that high-water as it records, because a fake that
cannot fail the way the real thing fails proves nothing about the real thing. That
rule is what forces the chain to ascend, and the case that runs a non-ascending
chain shows main() refusing before it writes anything.

  python3 tool/test_restore_recipe.py
"""
import contextlib
import hashlib
import importlib.util
import io
import json
import os
import re
import shutil
import sys
import tempfile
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


# ---------------------------------------------------------------------------
# 3. main(), run against a scratch target.
# ---------------------------------------------------------------------------

# The fake stands in for tool/apply_migration.py, and it has to be one file with
# two roles because the real one is: restore_recipe imports it as `am` for the
# transport reads and runs it as a subprocess for the apply. Both roles go
# through $RESTORE_TEST_REGISTRY, a JSON file, so the parent's postcheck reads
# rows that the child process wrote.
FAKE_APPLIER = r'''#!/usr/bin/env python3
"""Fake tool/apply_migration.py: a transport for the reads, an applier for the run.

Imported by the recipe under test for the three reads, and executed by it as the
applier subprocess. Nothing here talks to a database: every row it reports was
written by the other role, through the JSON file named by $RESTORE_TEST_REGISTRY.

  RESTORE_TEST_FAIL_ON=<version>      exit non-zero for that version, record no row
  RESTORE_TEST_FAIL_CODE=<n>          the exit code it uses (default 7)
  RESTORE_TEST_CORRUPT_MD5=<version>  record a row whose md5 is not the file's text
"""
import hashlib
import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MIGRATIONS_DIR = ROOT / "supabase" / "migrations"


class Refused(Exception):
    """A decision not to proceed, with the reason."""


def _path():
    value = os.environ.get("RESTORE_TEST_REGISTRY", "")
    if not value:
        raise Refused("RESTORE_TEST_REGISTRY is not set: the fake has nowhere to read or write")
    return Path(value)


def _load():
    path = _path()
    if not path.exists():
        return {"ledger": True, "high_water": 0, "rows": {}, "calls": []}
    return json.loads(path.read_text(encoding="utf-8"))


def _save(state):
    _path().write_text(json.dumps(state, indent=2, sort_keys=True), encoding="utf-8")


def recorded_text(text):
    return text[:-1] if text.endswith("\n") else text


def checksum(text):
    return hashlib.md5(recorded_text(text).encode("utf-8")).hexdigest()


def high_water(state):
    """The registry's high-water, computed the way tool/apply_migration.py computes it."""
    digits = [int(re.match(r"[0-9]+", version).group(0)) for version in state["rows"]]
    return max(digits or [0])


class Migration:
    def __init__(self, path):
        self.path = path
        self.version = path.name.split("_", 1)[0]
        self.name = path.name[:-4]
        self.digits = int(self.version)
        # Read once, as the real applier does: this text is what gets hashed, and it
        # is what the recipe's log line has to describe.
        self.text = path.read_text(encoding="utf-8")
        self.md5 = checksum(self.text)


def resolve_input(arg, allow_uncommitted=False, check_transactions=True):
    path = Path(arg)
    if not path.exists():
        raise Refused("no such file: %s" % arg)
    if not path.name.endswith(".sql"):
        raise Refused("%s is not a .sql file" % arg)
    return Migration(path)


class StubTransport:
    def __init__(self, target):
        self.target = target
        self.name = "stub"


def transport_for(target):
    if not (target.startswith("project:") or target.startswith("postgresql://")):
        raise Refused("--target must be postgresql://... or project:<ref>")
    return StubTransport(target)


def prove_target(transport):
    return "database restore_fixture on stub as restore_fixture (%s)" % transport.target


def read(transport, sql, read_only=False):
    return [("t",)] if _load()["ledger"] else []


def high_water(transport):
    return int(_load()["high_water"])


def recorded(transport, versions, read_only=False):
    rows = _load()["rows"]
    return {version: tuple(rows[version]) for version in versions if version in rows}


def registry_check(version):
    return ("SELECT version, name, md5(statements[1]) FROM supabase_migrations.schema_migrations "
            "WHERE version = '%s';" % version)


def _applier(argv):
    path = Path(argv[0])
    version = path.name.split("_", 1)[0]
    state = _load()
    expected = argv[argv.index("--expect-md5") + 1] if "--expect-md5" in argv else ""
    state["calls"].append({
        "version": version,
        "file": path.name,
        "target": argv[argv.index("--target") + 1] if "--target" in argv else "",
        "confirm": argv[argv.index("--confirm") + 1] if "--confirm" in argv else "",
        "expect_md5": expected,
        "apply": "--apply" in argv,
    })
    if os.environ.get("RESTORE_TEST_DRIFT", "") == version:
        # The checkout moved after the caller resolved this file: the bytes on disk
        # are no longer the bytes the caller validated.
        path.write_text(path.read_text(encoding="utf-8") + "-- drifted\n", encoding="utf-8")
    if expected and expected != checksum(path.read_text(encoding="utf-8")):
        # The real applier refuses this in resolve_all, before a transport exists.
        state["calls"][-1]["refused_digest"] = True
        _save(state)
        return 1
    if version == os.environ.get("RESTORE_TEST_FAIL_ON", ""):
        state["calls"][-1]["failed"] = True
        _save(state)
        return int(os.environ.get("RESTORE_TEST_FAIL_CODE", "7"))
    if int(re.match(r"[0-9]+", version).group(0)) <= high_water(state):
        # The real applier refuses a file at or below the high-water before it
        # writes anything, and exits 1. A fake that accepted it would let an order
        # the real applier cannot run pass this suite.
        state["calls"][-1]["refused_high_water"] = True
        _save(state)
        return 1
    md5 = checksum(path.read_text(encoding="utf-8"))
    if version == os.environ.get("RESTORE_TEST_CORRUPT_MD5", ""):
        md5 = "0" * 32
    state["rows"][version] = [path.name[:-4], md5]
    _save(state)
    return 0


if __name__ == "__main__":
    sys.exit(_applier(sys.argv[1:]))
'''

TARGET = "project:restore-fixture"
# The order the suite pins: ascending, because the applier refuses a file at or
# below the registry high-water and each file raises that high-water to its own
# number. 1154 before 1150 commits 1154 and then refuses 1150.
ORDER = ("1116", "1150", "1154")
FIXTURES = {
    "1116": "1116_restore_fixture_first.sql",
    "1154": "1154_restore_fixture_second.sql",
    "1150": "1150_restore_fixture_last.sql",
}
# The fake applier records the version and the text, never the SQL, so a fixture
# only has to be a .sql file whose bytes differ from its neighbours'.
FIXTURE_SQL = "-- fixture for %s. The fake applier records this file's text.\nSELECT %s;\n"

CONFIRM = ",".join(ORDER)


class Scratch:
    """A target to run against: the recipe, a fake applier beside it, three files, a registry."""

    def __init__(self, rows=None, high_water=0, ledger=True, drop=()):
        self.root = Path(tempfile.mkdtemp(prefix="restore-recipe-"))
        self.tool = self.root / "tool"
        self.migrations = self.root / "supabase" / "migrations"
        self.tool.mkdir()
        self.migrations.mkdir(parents=True)
        # A copy, so the module under test imports the fake applier that sits
        # beside it instead of the repository's own tool/apply_migration.py.
        shutil.copy2(HERE / "restore_recipe.py", self.tool / "restore_recipe.py")
        (self.tool / "apply_migration.py").write_text(FAKE_APPLIER, encoding="utf-8")
        for version, filename in FIXTURES.items():
            if version in drop:
                continue
            (self.migrations / filename).write_text(FIXTURE_SQL % (version, version),
                                                    encoding="utf-8")
        self.registry = self.root / "registry.json"
        self.write_state({"ledger": ledger, "high_water": high_water,
                          "rows": rows or {}, "calls": []})

    def close(self):
        sys.path[:] = [entry for entry in sys.path if entry != str(self.tool)]
        shutil.rmtree(self.root, ignore_errors=True)

    def write_state(self, state):
        self.registry.write_text(json.dumps(state, indent=2, sort_keys=True), encoding="utf-8")

    def state(self):
        return json.loads(self.registry.read_text(encoding="utf-8"))

    def versions_called(self):
        return [call["version"] for call in self.state()["calls"]]

    def recorded_versions(self):
        return sorted(self.state()["rows"])

    def fixture_md5(self, version):
        text = (self.migrations / FIXTURES[version]).read_text(encoding="utf-8")
        if text.endswith("\n"):
            text = text[:-1]
        return hashlib.md5(text.encode("utf-8")).hexdigest()

    def seed(self, version, md5=None):
        """Record a version as if an earlier run had applied it."""
        state = self.state()
        state["rows"][version] = [FIXTURES[version][:-4],
                                  self.fixture_md5(version) if md5 is None else md5]
        self.write_state(state)

    def argv(self, *extra):
        return ["--target", TARGET, "--dir", str(self.migrations)] + list(extra)


def run(scratch, argv, env=None, order=None, cwd=None):
    """Run the scratch copy's main(). Returns (exit code, stdout, stderr)."""
    for name in ("apply_migration", "restore_recipe_under_test"):
        sys.modules.pop(name, None)
    os.environ["RESTORE_TEST_REGISTRY"] = str(scratch.registry)
    for key in ("RESTORE_TEST_FAIL_ON", "RESTORE_TEST_FAIL_CODE", "RESTORE_TEST_CORRUPT_MD5",
                "RESTORE_TEST_DRIFT"):
        os.environ.pop(key, None)
    os.environ.update(env or {})

    spec = importlib.util.spec_from_file_location(
        "restore_recipe_under_test", scratch.tool / "restore_recipe.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules["restore_recipe_under_test"] = module
    spec.loader.exec_module(module)
    if order is not None:
        # A future edit that puts the chain back in dependency order: main() has to
        # refuse before it writes, not at the third file.
        module.RESTORE_ORDER = order

    out, err = io.StringIO(), io.StringIO()
    previous = os.getcwd()
    if cwd is not None:
        os.chdir(str(cwd))
    try:
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = module.main(argv)
    finally:
        if cwd is not None:
            os.chdir(previous)
    return code, out.getvalue(), err.getvalue()


def want(failures, condition, message):
    if not condition:
        failures.append(message)


def case_plan_only(failures):
    scratch = Scratch()
    try:
        code, out, err = run(scratch, scratch.argv())
        want(failures, code == 0,
             "a plan-only run must exit 0, it exited %r (stdout: %s)" % (code, out.strip()))
        want(failures, scratch.versions_called() == [],
             "a plan-only run must not run the applier; it ran for %s" % scratch.versions_called())
        want(failures, scratch.recorded_versions() == [],
             "a plan-only run must write nothing; the registry holds %s" % scratch.recorded_versions())
        want(failures, "plan only" in out,
             "a plan-only run must say so; stdout was: %s" % out)
    finally:
        scratch.close()


def case_full_run(failures):
    scratch = Scratch()
    try:
        code, out, err = run(scratch, scratch.argv("--apply", "--confirm", CONFIRM))
        want(failures, code == 0,
             "a full run must exit 0, it exited %r (stdout: %s / stderr: %s)"
             % (code, out.strip(), err.strip()))

        calls = scratch.state()["calls"]
        want(failures, [call["version"] for call in calls] == list(ORDER),
             "the applier must run once per file in the declared order %s; the child recorded %s"
             % (",".join(ORDER), [call["version"] for call in calls]))
        want(failures, not any(call.get("refused_high_water") for call in calls),
             "no file may be refused for being at or below the high-water; the child refused %s"
             % [call["version"] for call in calls if call.get("refused_high_water")])
        for call in calls:
            version = call["version"]
            want(failures, call["file"] == FIXTURES[version],
                 "the run for %s must name %s; it named %r"
                 % (version, FIXTURES[version], call["file"]))
            want(failures, call["target"] == TARGET,
                 "the run for %s must carry --target %s; it carried %r"
                 % (version, TARGET, call["target"]))
            want(failures, call["confirm"] == version,
                 "the run for %s must restate --confirm %s; it restated %r"
                 % (version, version, call["confirm"]))
            want(failures, call["apply"] is True,
                 "the run for %s must carry --apply; it did not" % version)
            want(failures, call["expect_md5"] == scratch.fixture_md5(version),
                 "the run for %s must carry the digest this run accepted (%s); it carried %r - "
                 "the child reopens the file and would otherwise apply SQL nobody checked"
                 % (version, scratch.fixture_md5(version), call["expect_md5"]))

        rows = scratch.state()["rows"]
        want(failures, sorted(rows) == sorted(ORDER),
             "after a full run the registry must hold %s; it holds %s"
             % (",".join(ORDER), sorted(rows)))
        for version in ORDER:
            want(failures, rows.get(version, [None, None])[1] == scratch.fixture_md5(version),
                 "%s must be recorded with the md5 of the file that was applied (%s); it was "
                 "recorded with %r" % (version, scratch.fixture_md5(version), rows.get(version)))
        want(failures, "postcheck ok" in out,
             "a full run must report its postcheck; stdout was: %s" % out)
        want(failures, "REQUIRED NEXT STEP" in out,
             "a full run must print the PostGIS revoke as the next step; stdout was: %s" % out)
        # The revoke's own notices are emitted before its COMMIT, so the recipe has to
        # point the operator at the block the file reads back afterwards.
        want(failures, "postgis-acl after:" in out,
             "the next step must name the lines the revoke prints after its COMMIT; stdout "
             "was: %s" % out)
        want(failures, "did not commit" in out,
             "the next step must say what it means when those lines are absent; stdout was: %s"
             % out)
    finally:
        scratch.close()


def case_resume_after_a_lost_response(failures):
    scratch = Scratch()
    try:
        # A child that committed and lost its response: 1116 is recorded with this
        # file's own text, so it is done and the run must carry on with the rest.
        scratch.seed("1116")
        code, out, err = run(scratch, scratch.argv("--apply", "--confirm", CONFIRM))
        want(failures, code == 0,
             "a resume must exit 0, it exited %r (stdout: %s / stderr: %s)"
             % (code, out.strip(), err.strip()))
        want(failures, scratch.versions_called() == ["1150", "1154"],
             "a version recorded with the file's own text must be skipped, not re-run; the "
             "applier was run for %s" % scratch.versions_called())
        want(failures, scratch.recorded_versions() == sorted(ORDER),
             "a resume must leave all three recorded; the registry holds %s"
             % scratch.recorded_versions())
    finally:
        scratch.close()


def case_complete_restore(failures):
    scratch = Scratch()
    try:
        for version in ORDER:
            scratch.seed(version)
        code, out, err = run(scratch, scratch.argv("--apply", "--confirm", CONFIRM))
        want(failures, code == 0,
             "a completed restore must exit 0, it exited %r (stdout: %s / stderr: %s)"
             % (code, out.strip(), err.strip()))
        want(failures, scratch.versions_called() == [],
             "a completed restore must not run the applier again; it ran for %s"
             % scratch.versions_called())
        want(failures, "already run to completion" in out,
             "a completed restore must say so; stdout was: %s" % out)
        want(failures, "nothing to apply" in out,
             "a run that applied nothing must not claim it applied three files; stdout was: %s"
             % out)
    finally:
        scratch.close()


def case_conflict_refused(failures):
    scratch = Scratch()
    try:
        # A database carrying someone else's body under our number.
        scratch.seed("1116", md5="0" * 32)
        code, out, err = run(scratch, scratch.argv("--apply", "--confirm", CONFIRM))
        want(failures, code == 2,
             "a version recorded with different text must be refused with 2, it exited %r "
             "(stdout: %s)" % (code, out.strip()))
        want(failures, scratch.versions_called() == [],
             "a refusal must run nothing; the applier ran for %s" % scratch.versions_called())
        want(failures, scratch.state()["rows"]["1116"][1] == "0" * 32,
             "a refusal must leave the registry untouched; 1116 is recorded as %r"
             % (scratch.state()["rows"]["1116"],))
        want(failures, "different text" in out,
             "the refusal must name the conflict; stdout was: %s" % out)
    finally:
        scratch.close()


def case_applier_stops_at_the_first_failure(failures):
    scratch = Scratch()
    try:
        code, out, err = run(scratch, scratch.argv("--apply", "--confirm", CONFIRM),
                             env={"RESTORE_TEST_FAIL_ON": "1150", "RESTORE_TEST_FAIL_CODE": "7"})
        want(failures, code == 7,
             "the applier's own exit code must come back out of main(), it returned %r "
             "(stdout: %s / stderr: %s)" % (code, out.strip(), err.strip()))
        want(failures, scratch.versions_called() == ["1116", "1150"],
             "a failure at 1150 must stop the chain there; the applier ran for %s"
             % scratch.versions_called())
        want(failures, scratch.recorded_versions() == ["1116"],
             "only what applied before the failure may be recorded; the registry holds %s"
             % scratch.recorded_versions())
        calls = scratch.state()["calls"]
        want(failures, calls and calls[-1].get("failed") is True,
             "the applier must be the one that refused 1150; the child recorded %s" % calls)
        want(failures, "nothing later in the order was attempted" in err,
             "the failure must say the rest was not attempted; stderr was: %s" % err)
        # Each file is its own transaction in its own process, so a stop leaves a
        # prefix applied. The message has to say which prefix, and how a second run
        # picks up - an operator who reads a stop as a rollback does the wrong thing.
        want(failures, "recorded: 1116" in err,
             "the failure must name what is already recorded; stderr was: %s" % err)
        want(failures, "part-way through the chain" in err,
             "the failure must say the database is part-way through, not rolled back; "
             "stderr was: %s" % err)
        want(failures, "resumes at 1150" in err,
             "the failure must say where a second run resumes; stderr was: %s" % err)
    finally:
        scratch.close()


def case_postcheck_catches_foreign_text(failures):
    scratch = Scratch()
    try:
        # The applier reports success, but the registry ends up holding text this
        # file does not produce. The postcheck is the only thing that notices.
        code, out, err = run(scratch, scratch.argv("--apply", "--confirm", CONFIRM),
                             env={"RESTORE_TEST_CORRUPT_MD5": "1154"})
        want(failures, code == 3,
             "a registry that does not hold the applied text is an unknown outcome (3), it "
             "exited %r (stdout: %s)" % (code, out.strip()))
        want(failures, len(scratch.state()["calls"]) == 3,
             "the postcheck runs after all three applies; the applier ran %d time(s)"
             % len(scratch.state()["calls"]))
        want(failures, "postcheck FAILED" in out,
             "the postcheck must report the mismatch; stdout was: %s" % out)
    finally:
        scratch.close()


def case_missing_fixture_refused(failures):
    scratch = Scratch(drop=("1150",))
    try:
        code, out, err = run(scratch, scratch.argv("--apply", "--confirm", CONFIRM))
        want(failures, code == 2,
             "a missing migration file must be refused with 2, it exited %r (stderr: %s)"
             % (code, err.strip()))
        want(failures, scratch.versions_called() == [],
             "nothing may run when a file is missing; the applier ran for %s"
             % scratch.versions_called())
        want(failures, "1150: no file" in err,
             "the refusal must name the version with no file; stderr was: %s" % err)
    finally:
        scratch.close()


def case_bad_confirm_refused(failures):
    scratch = Scratch()
    try:
        code, out, err = run(scratch, scratch.argv("--apply", "--confirm", "1116,1154"))
        want(failures, code == 2,
             "a --confirm that does not restate all three must be refused with 2, it exited %r "
             "(stderr: %s)" % (code, err.strip()))
        want(failures, scratch.versions_called() == [],
             "nothing may run when --confirm disagrees; the applier ran for %s"
             % scratch.versions_called())
        want(failures, "--confirm" in err,
             "the refusal must name --confirm; stderr was: %s" % err)
    finally:
        scratch.close()


def case_absent_ledger_refused(failures):
    scratch = Scratch(ledger=False)
    try:
        code, out, err = run(scratch, scratch.argv("--apply", "--confirm", CONFIRM))
        want(failures, code == 2,
             "a target with no registry table must be refused with 2, it exited %r (stdout: %s)"
             % (code, out.strip()))
        want(failures, scratch.versions_called() == [],
             "nothing may run against a target with no registry; the applier ran for %s"
             % scratch.versions_called())
        want(failures, "is absent on this target" in out,
             "the refusal must say the registry is absent; stdout was: %s" % out)
    finally:
        scratch.close()


def case_behind_high_water_refused(failures):
    scratch = Scratch(high_water=1200)
    try:
        code, out, err = run(scratch, scratch.argv("--apply", "--confirm", CONFIRM))
        want(failures, code == 2,
             "a database past the three versions must be refused with 2, it exited %r "
             "(stdout: %s)" % (code, out.strip()))
        want(failures, scratch.versions_called() == [],
             "nothing may run past the high-water; the applier ran for %s"
             % scratch.versions_called())
        want(failures, "at or below the registry high-water" in out,
             "the refusal must name the high-water; stdout was: %s" % out)
    finally:
        scratch.close()


def case_a_file_that_changed_between_the_two_reads_is_refused(failures):
    """The digest this run accepted must be the one the applier checks."""
    scratch = Scratch()
    try:
        accepted = scratch.fixture_md5("1116")
        # The checkout moves after this run resolved 1116 and before the applier opens
        # it. Without the accepted digest the child applies the new text under the
        # version this run validated, and only the postcheck would notice - after the
        # commit.
        code, out, err = run(scratch, scratch.argv("--apply", "--confirm", CONFIRM),
                             env={"RESTORE_TEST_DRIFT": "1116"})
        want(failures, code != 0,
             "a file that changed between the two reads must stop the run; it exited 0 "
             "(stdout: %s)" % out.strip())
        calls = scratch.state()["calls"]
        want(failures, len(calls) == 1,
             "the run must stop at the file that changed; the applier ran for %s"
             % [call["version"] for call in calls])
        want(failures, calls and calls[0].get("refused_digest") is True,
             "the applier must be the one that refused the changed file; the child recorded %s"
             % calls)
        want(failures, calls and calls[0].get("expect_md5") == accepted,
             "the applier must be given the digest this run accepted (%s); it was given %r"
             % (accepted, calls[0].get("expect_md5") if calls else None))
        want(failures, scratch.fixture_md5("1116") != accepted,
             "the fixture must have changed, or this case proves nothing")
        want(failures, scratch.recorded_versions() == [],
             "nothing may be recorded from a file that changed; the registry holds %s"
             % scratch.recorded_versions())
        want(failures, "the applier stopped at 1116" in err,
             "the failure must name the file it stopped at; stderr was: %s" % err)
    finally:
        scratch.close()


def case_a_relative_dir_reaches_the_applier(failures):
    """--dir is resolved here and the applier runs with its cwd at the repo root."""
    scratch = Scratch()
    try:
        relative = os.path.relpath(scratch.migrations, scratch.root.parent)
        code, out, err = run(scratch,
                             ["--target", TARGET, "--dir", relative,
                              "--apply", "--confirm", CONFIRM],
                             cwd=scratch.root.parent)
        want(failures, code == 0,
             "a relative --dir must work from any working directory, it exited %r "
             "(stdout: %s / stderr: %s)" % (code, out.strip(), err.strip()))
        want(failures, scratch.recorded_versions() == sorted(ORDER),
             "all three must be recorded; the registry holds %s" % scratch.recorded_versions())
    finally:
        scratch.close()


def case_the_logged_digest_describes_the_validated_text(failures):
    """The sha256 in the log must describe the text that will be applied."""
    scratch = Scratch()
    try:
        # A checkout with CRLF line endings: the bytes on disk and the text the applier
        # validated are two different things, so a log line that re-reads the file can
        # print a digest of bytes that are not the ones being applied.
        path = scratch.migrations / FIXTURES["1150"]
        validated = path.read_text(encoding="utf-8")
        path.write_bytes(validated.replace("\n", "\r\n").encode("utf-8"))
        on_disk = hashlib.sha256(path.read_bytes()).hexdigest()
        logged = hashlib.sha256(validated.encode("utf-8")).hexdigest()
        want(failures, on_disk != logged,
             "the fixture must differ on disk from its normalised text, or this case proves "
             "nothing")
        code, out, err = run(scratch, scratch.argv("--apply", "--confirm", CONFIRM))
        want(failures, code == 0,
             "a CRLF checkout must still apply, it exited %r (stdout: %s / stderr: %s)"
             % (code, out.strip(), err.strip()))
        want(failures, logged in out,
             "the log must print the sha256 of the text that was validated and pinned (%s); "
             "stdout was: %s" % (logged, out))
        want(failures, on_disk not in out,
             "the log must not describe a second read of the file (%s): that digest belongs to "
             "bytes that are not what the applier was told to apply" % on_disk)
    finally:
        scratch.close()


def case_the_acl_evidence_is_read_after_the_commit(failures):
    """The recipe's last instruction is only true if the SQL file reads back after COMMIT."""
    sql = (HERE / "prod_postgis_acl_revoke.sql").read_text(encoding="utf-8")
    commit = sql.index("\nCOMMIT;")
    want(failures, sql.index("RAISE NOTICE 'postgis-acl after:") > commit,
         "the `postgis-acl after:` lines must be read after the COMMIT. Inside the transaction "
         "they are evidence of a revoke a dropped connection can still roll back, and the "
         "recipe tells the operator to read them as proof it landed")
    want(failures, sql.index("RAISE NOTICE 'postgis-acl: verified") < commit,
         "the verification notice must stay inside the transaction: it is what decides the "
         "COMMIT, and moving it after would make a failing check run after the revoke landed")
    want(failures, "did not commit" in sql,
         "the file must say what it means when the after lines are absent")


def case_order_is_one_the_applier_can_run(failures):
    """The chain must ascend, and the reason is the applier's own rule."""
    order = _recipe().RESTORE_ORDER
    digits = [int(re.match(r"[0-9]+", version).group(0)) for version in order]
    want(failures, digits == sorted(digits),
         "RESTORE_ORDER %s must be numerically ascending. The applier refuses a file at or "
         "below the registry high-water and every file it applies raises that high-water to "
         "its own number, so a descending pair commits the first and then has the second "
         "refused, with the earlier files already written" % (",".join(order),))


def case_a_row_without_stored_text_is_unknown(failures):
    scratch = Scratch()
    try:
        # A row with no stored text: recorded, but nothing to compare the file
        # against. Not done - skipping it would claim a completion nothing can show,
        # and applying it again would be the double apply this tool prevents.
        scratch.seed("1116", md5="")
        code, out, err = run(scratch, scratch.argv("--apply", "--confirm", CONFIRM))
        want(failures, code == 2,
             "a row with no stored text must be refused with 2, it exited %r (stdout: %s)"
             % (code, out.strip()))
        want(failures, scratch.versions_called() == [],
             "nothing may run while a row's text is unknown; the applier ran for %s"
             % scratch.versions_called())
        want(failures, "no stored text" in out,
             "the refusal must say the registry holds no text; stdout was: %s" % out)
    finally:
        scratch.close()


def case_order_refused_before_anything_runs(failures):
    """A chain the applier cannot run one file at a time is refused up front."""
    scratch = Scratch()
    try:
        code, out, err = run(scratch, scratch.argv("--apply", "--confirm", "1116,1154,1150"),
                             order=("1116", "1154", "1150"))
        want(failures, code == 2,
             "a non-ascending chain must be refused with 2 before anything is written, it "
             "exited %r (stdout: %s / stderr: %s)" % (code, out.strip(), err.strip()))
        want(failures, scratch.versions_called() == [],
             "nothing may be applied when the order cannot work; the applier ran for %s"
             % scratch.versions_called())
        want(failures, "not numerically ascending" in err,
             "the refusal must say the chain is not ascending; stderr was: %s" % err)
    finally:
        scratch.close()


CASES = (
    case_order_is_one_the_applier_can_run,
    case_order_refused_before_anything_runs,
    case_plan_only,
    case_full_run,
    case_resume_after_a_lost_response,
    case_complete_restore,
    case_conflict_refused,
    case_a_row_without_stored_text_is_unknown,
    case_applier_stops_at_the_first_failure,
    case_postcheck_catches_foreign_text,
    case_missing_fixture_refused,
    case_bad_confirm_refused,
    case_absent_ledger_refused,
    case_behind_high_water_refused,
    case_a_file_that_changed_between_the_two_reads_is_refused,
    case_a_relative_dir_reaches_the_applier,
    case_the_logged_digest_describes_the_validated_text,
    case_the_acl_evidence_is_read_after_the_commit,
)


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
    migrations = [type("M", (), {"version": v, "name": v, "md5": "%s-md5" % v, "digits": int(v)})()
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
    recipe.am = FakeApplier("t", water=0, recorded={"1116": ("1116_x", "1116-md5")})
    ok, message, pending = recipe.guard(object(), migrations)
    if not ok or [m.version for m in pending] != ["1150", "1154"]:
        failures.append("a recorded 1116 must leave 1150,1154 pending and be allowed to run; "
                        "got ok=%r pending=%r message=%s"
                        % (ok, [m.version for m in pending], message))
    recipe.am = FakeApplier("t", water=0,
                            recorded={v: ("%s_x" % v, "%s-md5" % v) for v in recipe.RESTORE_ORDER})
    ok, message, pending = recipe.guard(object(), migrations)
    if not ok or pending:
        failures.append("all three recorded must be a completed restore, not a refusal: %s" % message)
    recipe.am = FakeApplier("t", water=0, recorded={"1116": ("1116_x", "deadbeef")})
    ok, message, pending = recipe.guard(object(), migrations)
    if ok or "different text" not in message:
        failures.append("a version recorded with other text must be refused: %s" % message)
    # 2c. a row with no stored text is unknown, not done. The guard and the
    # postcheck read one predicate, so "unknown" has to be one of its answers.
    recipe.am = FakeApplier("t", water=0, recorded={"1116": ("1116_x", "")})
    ok, message, pending = recipe.guard(object(), migrations)
    if ok or "no stored text" not in message:
        failures.append("a version recorded with no stored text must be refused as unknown, "
                        "not skipped as done: %s" % message)

    # 3. main(): the run itself, one case per behaviour an operator depends on.
    for case in CASES:
        try:
            case(failures)
        except Exception as exc:
            failures.append("%s could not run: %s: %s" % (case.__name__, type(exc).__name__, exc))
        finally:
            os.environ.pop("RESTORE_TEST_REGISTRY", None)
            for key in ("RESTORE_TEST_FAIL_ON", "RESTORE_TEST_FAIL_CODE",
                        "RESTORE_TEST_CORRUPT_MD5", "RESTORE_TEST_DRIFT"):
                os.environ.pop(key, None)
            # The last case's fake is a module whose scratch directory is gone.
            sys.modules.pop("apply_migration", None)

    if failures:
        print("FAIL")
        for failure in failures:
            print("  - " + failure)
        return 1

    print("ok: guard reads a database boolean as a string, and main() applies %s in that order "
          "through the applier, recording each file with its own text"
          % ",".join(recipe.RESTORE_ORDER))
    return 0


if __name__ == "__main__":
    sys.exit(main())
