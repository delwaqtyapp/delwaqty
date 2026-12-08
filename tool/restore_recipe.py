#!/usr/bin/env python3
"""Completes a restored database: applies the three pending migrations in order, or refuses.

WHAT THIS IS FOR

  A restore is a copy of production's history taken at some point. It is not a
  migration run: the database it produces already carries every version that was
  applied when the dump was taken, and the only work left is the handful of
  files that were not in it. Running those by hand, in a terminal, one command
  at a time, is how a restore ends up with a version applied twice, or applied
  in the wrong order, or applied to a database that had already moved past it.

  This tool is that handful, in the one order that is correct, with the refusal
  that matters stated as a first step rather than discovered at the end.

THE ORDER, AND WHY IT IS NOT COMPUTED HERE

  1116, then 1154, then 1150.

  1154's pins read function bodies that 1116 installs, so 1154 cannot go first:
  applied before 1116, its own preflight refuses and the applier rolls that file
  back, which is a safe failure but a wasted run. 1150 is last.

  1116 itself needs 1007 - 1007_ops_scope_region_single_root.sql, on
  sec/1007-ops-scope-single-root, PR #1071 - which is not on master. So the chain
  as an operator should read it runs 1007, then 1116, then 1154, then 1150. A
  restored database that carries 1007 needs nothing here; one that does not stops
  on 1116 with 1116's own refusal, and that refusal means 1007 is missing rather
  than that this tool is wrong. It is the one edge this recipe cannot resolve for
  you, so it is named here instead of being discovered at 3am.

  The order is a constant, not a sort. A tool that computed an order from the
  numbers would be asserting that number order is dependency order, which is
  false in this repository - it is false by 1116's own existence. If the chain
  changes, this constant changes, and that is a review, not a runtime guess.

THE REFUSAL THAT MATTERS

  If any of the three is already recorded, this tool refuses before writing
  anything. A restore run against a half-migrated database is how a "restore"
  becomes a second migration: the file that already ran does not run again
  cleanly, and the one that did not run may run against a shape it was not
  written for. So the guard is the first thing that touches the target, and it
  is read-only.

  It also refuses when:

    * the registry table is absent. A database with no
      supabase_migrations.schema_migrations is not a restored Delwaqty database,
      or the dump is incomplete. "None of the three is applied" would be
      vacuously true there, and a guard that passes for lack of a table is the
      shape of a scan that checked nothing.
    * any of the three sits at or below the registry high-water. That is a
      database that has moved past them without them, and applying them would
      insert history rather than extend it. The applier refuses this too; this
      tool refuses it before connecting for a write, so the operator sees it as
      a precondition rather than as a failure half way through a run.
    * a version matches zero or more than one file in the migrations directory.
      A count of two is an ambiguity and a count of zero is a typo; both would
      otherwise be discovered by applying the wrong file.

  Every refusal exits non-zero and writes nothing.

WHAT A RUN DOES

  1. resolves the three files and prints each version, name and sha256, so the
     log names exactly what ran;
  2. runs the guard above (read-only);
  3. applies the pending ones through tool/apply_migration.py - the same batch,
     the same registry row, the same in-transaction re-check production gets -
     with --confirm restated, in this order, stopping at the first failure. A
     version the guard found already recorded with this file's own text is not
     among them: it is skipped, so a restore whose response was lost can be run
     again without executing a file twice;
  4. re-reads the registry and requires exactly three rows, each with the md5 of
     the file that was applied. Anything else is reported as an unknown outcome
     with the registry query to run, never as a success and never retried.

WHAT IT DOES NOT DO

  * It does not run the PostGIS ACL revoke. That is a different operation on a
    different clock and it lives in tool/prod_postgis_acl_revoke.sql, which is
    run on its own and verified on its own. A recipe that did both is one where
    a partial failure leaves you unsure which half ran.
    What it does do is refuse to let that go unsaid: every successful run ends
    by printing that file as a required next step, because a restore built from
    000_baseline.sql (23188-23211) grants the PostGIS write privileges back and
    therefore undoes the revoke by construction. A restore that silently
    reinstates a grant is a regression nobody notices until an audit.
  * It does not restore anything. The dump is the operator's.
  * It does not run the test suite. supabase/tests/* prove what they prove; this
    tool's postcheck proves only that the three files are recorded with the text
    that was applied.

USAGE

  python3 tool/restore_recipe.py --target project:<ref>
  python3 tool/restore_recipe.py --target project:<ref> --apply --confirm 1116,1154,1150

  There is no default target and no fallback to DATABASE_URL: a restore
  completes one named database, and a tool that guesses which one is a tool that
  completes the wrong one.
"""

import argparse
import hashlib
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import apply_migration as am

# The chain, fixed by review. See the module docstring: this is a constant
# because number order is not dependency order.
RESTORE_ORDER = ("1116", "1154", "1150")

LEDGER_EXISTS_SQL = ("SELECT to_regclass('supabase_migrations.schema_migrations') IS NOT NULL")


def refuse(message):
    print("restore: refusing - %s" % message, file=sys.stderr)
    return 2


def resolve_order(directory):
    """[(version, Path)] in RESTORE_ORDER, or a refusal naming what was found."""
    directory = Path(directory)
    resolved = []
    problems = []
    for version in RESTORE_ORDER:
        matches = sorted(p for p in directory.glob("%s_*.sql" % version)
                         if re.match(r"^%s_[^/]*\.sql$" % version, p.name))
        if len(matches) == 1:
            resolved.append((version, matches[0]))
        elif not matches:
            problems.append("%s: no file in %s" % (version, directory))
        else:
            problems.append("%s: %d files claim it (%s)"
                            % (version, len(matches),
                               ", ".join(p.name for p in matches)))
    if problems:
        return None, problems
    return resolved, []


def truthy(value):
    """Read a database boolean without trusting its identity.

    psql returns 't'/'f' and the API transport stringifies every value, so nothing
    that crossed a wire is Python's True singleton: `value is True` is false for a
    registry that IS present, and the guard refuses a perfectly good database. It
    fails closed, which is the right way to be wrong, but a guard that always
    refuses is a guard nobody can test and the next edit tends to be `return True`.
    """
    if isinstance(value, bool):
        return value
    if value is None:
        return False
    return str(value).strip().lower() in ("t", "true", "1", "yes", "on")


def guard(transport, migrations):
    """Read-only. Returns (ok, message, pending). Nothing here writes.

    A restore must be runnable twice. If a child commits and its success response is
    lost - a dropped connection, a killed process, a timeout after the commit - the
    next run finds the version recorded and must carry on with the rest rather than
    refuse. So a version recorded with the file's own text is skipped as done, and
    only a version recorded with DIFFERENT text is a conflict worth refusing: that
    is a database carrying someone else's body under our number.
    """
    rows = am.read(transport, LEDGER_EXISTS_SQL, read_only=True)
    if not rows or not truthy(rows[0][0]):
        return False, ("supabase_migrations.schema_migrations is absent on this target. "
                       "That is not a restored Delwaqty database, or the dump is incomplete; "
                       "'none of the three is applied' would be true here for the wrong reason."), []

    high_water = am.high_water(transport)
    existing = am.recorded(transport, [m.version for m in migrations], read_only=True)

    conflicts, done = [], []
    for migration in migrations:
        if migration.version in existing:
            name, md5 = existing[migration.version]
            if md5 and md5 != migration.md5:
                conflicts.append("%s recorded as %r with different text"
                                 % (migration.version, name or migration.name))
            else:
                done.append(migration.version)
    if conflicts:
        return False, ("recorded with text this file does not produce: %s. Nothing was written."
                       % "; ".join(conflicts)), []
    pending = [m for m in migrations if m.version not in done]
    if not pending:
        return True, ("all of %s already recorded - the restore has already run to completion. "
                      "Nothing to do." % ", ".join(RESTORE_ORDER)), []

    behind = [m.version for m in pending if m.digits <= high_water]
    if behind:
        return False, ("%s at or below the registry high-water %d. This database has moved "
                       "past %s without them, and applying them would insert history rather "
                       "than extend it. Nothing was written."
                       % (", ".join(behind), high_water, "it" if len(behind) == 1 else "them")), []

    return True, ("registry high-water %d; %s recorded and skipped, %s to apply"
                  % (high_water, ", ".join(done) or "none",
                     ", ".join(m.version for m in pending))), pending


def apply_command(applier, path, target, version):
    """One applier run per file, in RESTORE_ORDER.

    The applier refuses files that are not in ascending numeric order, and this
    order is a dependency order rather than a numeric one (1116, then 1154, then
    1150). Applying them one at a time keeps the declared order exactly as written
    instead of sorting it to satisfy the applier, and it makes a failure name the
    file it stopped at rather than the chain.
    """
    return [sys.executable, str(applier), str(path),
            "--target", target, "--apply", "--confirm", version]


def postcheck(transport, migrations):
    """Exactly three rows, each with the md5 of the file that was applied."""
    existing = am.recorded(transport, [m.version for m in migrations], read_only=True)
    missing = [m.version for m in migrations if m.version not in existing]
    if missing:
        return False, ("%d of 3 version(s) are not in the registry after the run: %s. This is "
                       "an unknown outcome, not a failure to retry. Run this and read the "
                       "answer first: %s"
                       % (len(missing), ", ".join(missing),
                          " ".join(am.registry_check(v) for v in missing)))

    wrong = []
    for migration in migrations:
        name, md5 = existing[migration.version]
        if md5 != migration.md5:
            wrong.append("%s recorded with %r, file is %s"
                         % (migration.version, md5 or "no stored text", migration.md5))
    if wrong:
        return False, ("the registry does not hold the text that was applied: %s. Do not re-run "
                       "the file; compare the registry row with the file on origin/master first."
                       % "; ".join(wrong))

    return True, ", ".join("%s=%s" % (m.version, m.md5) for m in migrations)


def main(argv):
    parser = argparse.ArgumentParser(
        description="Apply the three pending migrations to a restored database, in order, "
                    "or refuse and write nothing.")
    parser.add_argument("--target", required=True,
                        help="postgresql://user@host:5432/db or project:<ref>. No default.")
    parser.add_argument("--dir", default=str(am.MIGRATIONS_DIR),
                        help="migrations directory (default: the repository's)")
    parser.add_argument("--apply", action="store_true",
                        help="write. Without it the run stops after the guard.")
    parser.add_argument("--confirm", help="the three versions, restated: 1116,1154,1150")
    args = parser.parse_args(argv)

    resolved, problems = resolve_order(args.dir)
    if problems:
        return refuse("; ".join(problems))

    try:
        migrations = [am.resolve_input(str(path), allow_uncommitted=False)
                      for _, path in resolved]
    except am.Refused as exc:
        return refuse(str(exc))

    versions = [m.version for m in migrations]
    if tuple(versions) != RESTORE_ORDER:
        return refuse("resolved %s, expected %s" % (",".join(versions), ",".join(RESTORE_ORDER)))

    for (version, path), migration in zip(resolved, migrations):
        print("restore: %s %s sha256=%s"
              % (version, migration.name,
                 hashlib.sha256(path.read_bytes()).hexdigest()))

    try:
        transport = am.transport_for(args.target)
        proved = am.prove_target(transport)
    except am.Refused as exc:
        return refuse(str(exc))
    print("restore: connected - %s" % (proved,))

    try:
        ok, message, pending = guard(transport, migrations)
    except am.Refused as exc:
        return refuse(str(exc))
    print("restore: guard %s - %s" % ("ok" if ok else "refused", message))
    if not ok:
        return 2

    if not args.apply:
        print("\nplan only: nothing was written. Add --apply --confirm %s to apply."
              % ",".join(RESTORE_ORDER))
        return 0

    confirmed = {v.strip() for v in (args.confirm or "").split(",") if v.strip()}
    if confirmed != set(RESTORE_ORDER):
        return refuse("--confirm %r does not match %s. Nothing was applied."
                      % (args.confirm, ",".join(RESTORE_ORDER)))

    applier = Path(__file__).resolve().with_name("apply_migration.py")
    paths = {version: path for version, path in resolved}
    # pending, not resolved: a version the guard found recorded with this file's
    # own text has already run, and running it again is the double apply this tool
    # exists to prevent - the applier would execute the file's SQL a second time,
    # and if that file is not idempotent the resumed run stops on a version that
    # was already done. The guard decides what is pending; this loop obeys it.
    for migration in pending:
        version, path = migration.version, paths[migration.version]
        command = apply_command(applier, path, args.target, version)
        print("restore: applying %s (%s)" % (version, path.name))
        completed = subprocess.run(command, cwd=str(applier.parent.parent))
        if completed.returncode != 0:
            print("restore: the applier stopped at %s with %d. It reports its own state for that "
                  "file; nothing later in the order was attempted and this tool will not retry "
                  "it." % (version, completed.returncode), file=sys.stderr)
            return completed.returncode

    ok, message = postcheck(transport, migrations)
    print("restore: postcheck %s - %s" % ("ok" if ok else "FAILED", message))
    if not ok:
        return 3

    if pending:
        print("restore: 3 of 3 applied and recorded: %s" % message)
    else:
        # A resumed run that found everything recorded applied nothing, and its log
        # must say that rather than claim three files were applied.
        print("restore: nothing to apply - all 3 were already recorded with this file's own "
              "text: %s" % message)

    # Required, not advisory, and printed on every successful run rather than
    # written down once in a docstring. A restore is built from 000_baseline.sql,
    # which grants the PostGIS write privileges back (23188-23211), so this run
    # has reinstated a grant production revoked. The person who finishes a
    # restore at 3am reads the last line of its output, not the file's header.
    print("")
    print("restore: REQUIRED NEXT STEP - THIS DATABASE IS NOT READY YET.")
    print("restore:   A database built from 000_baseline.sql carries the PostGIS write")
    print("restore:   grants again (000_baseline.sql:23188-23211), so this restore has")
    print("restore:   reinstated a privilege that was revoked on production. Before this")
    print("restore:   database is used, promoted or audited, run:")
    print("restore:")
    print("restore:       tool/prod_postgis_acl_revoke.sql")
    print("restore:")
    print("restore:   as a role that owns public.geography_columns, public.geometry_columns")
    print("restore:   and public.spatial_ref_sys, and read its verification block's output.")
    print("restore:   Until that runs, this database holds the write-class privileges on")
    print("restore:   those three relations that the revoke removes.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
