#!/usr/bin/env python3
"""Cron reschedule guard: a migration that unschedules a cron job by name and
then schedules the same name again gives that job a new jobid with an empty run
history on every re-apply.

Why this exists, in one line of evidence. 749_settlement_fix.sql:4268 runs
`PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'driver-wallet-notify-sweep';`
and then schedules the same name again. On production the job that came out of
that path was jobid 159: active, correct schedule, correct command, and zero rows
in cron.job_run_details across the 13:00 and 13:10 UTC ticks on 2026-12-06. It
looked healthy and had never run. Re-creating the identical job by hand at
15:13 EET produced jobid 160, which ran at 13:20 and 13:30 UTC, both succeeded.
Nothing about the schedule or the command was wrong; the job row was.

So a job's run history is not evidence it has been running, and an
unschedule-then-schedule of the same name is how a job loses its history while
looking fine. 521:739, 525:720, 530:20 and 749:4268 all do it. They are
grandfathered in tool/check_cron_reschedule_allowlist.txt: this guard is for new
files, not a reason to rewrite applied ones.

WHAT IT FLAGS

  * same file: an unschedule of job name N and a schedule of the same N later in
    the same file. unconditional (no IF / IF EXISTS guard around the unschedule)
    fails the build; guarded prints a warning and does not fail, because a
    guarded pair still resets the history but is not the shape this guard
    refuses.
  * cross-file: the unschedule names a job that another migration schedules, and
    this file does not schedule it again. That is the common shape in this tree -
    219, 222, 376, 487, 790 and 791 all create jobs by name - so the guard builds
    a name-to-creating-file index from the same scan and reports the file and
    line that created the job. Unconditional fails, guarded warns.
  * dead: the file schedules N and unschedules it with nothing after, so the job
    is gone when the file ends. Fails the build.

The unschedule forms it reads: cron.unschedule(jobid) ... jobname = 'N' (the four
real hits), cron.unschedule('N'), and DELETE FROM cron.job WHERE jobname = 'N'.
The schedule forms: cron.schedule('N', ...), cron.schedule_in_database('N', ...)
and INSERT INTO cron.job ... jobname = 'N'.

WHAT IT DOES NOT COVER - read this before trusting a green run

  * It is a text scan, not a PL/pgSQL parse. A job name built by concatenation
    or passed through a variable is not seen.
  * A guard more than four lines above the unschedule statement is not seen, so a
    pair inside a long IF body can be classified unconditional. That direction
    fails loudly (a question for a reviewer), which is the safe direction.
  * cron.alter_job, and a job renamed between the two statements, are out of
    scope.
  * The index only sees jobs scheduled inside supabase/migrations. A job created
    by hand on production is invisible to it.
  * Rollback files are not scanned. A rollback that unschedules is doing its job.
  * A green run means: no unconditional same-name unschedule-then-schedule pair
    and no unconditional cross-file reschedule in the files scanned. It does not
    mean a job is safe to re-apply.

ALLOWLIST

tool/check_cron_reschedule_allowlist.txt holds `path:sha1(normalised statement)`
entries, one per line, followed by a tab and the reason. A hit is cleared by
content, not by line number, so adding a line above an audited statement does not
break the entry and does not teach anyone to re-pin without looking. Each entry
clears one occurrence in that path: two identical statements need two entries, so
a copy of an audited statement in a new file is still reported. The entry is keyed
on the unschedule statement, so it clears that statement whichever way the guard
found it (same file, cross-file or dead).

USAGE

  python3 tool/check_cron_reschedule.py            # scan supabase/migrations
  python3 tool/check_cron_reschedule.py --root DIR # scan another tree
  python3 tool/check_cron_reschedule.py --self-test
"""

import argparse
import hashlib
import os
import re
import shutil
import sys
import tempfile

MIGRATIONS = os.path.join("supabase", "migrations")
ALLOWLIST = os.path.join("tool", "check_cron_reschedule_allowlist.txt")

# A job name is a single-quoted literal in every real case in this tree.
NAME = r"'([A-Za-z0-9_.:-]+)'"

UNSCHEDULE = [
    re.compile(r"cron\.unschedule\s*\(\s*" + NAME, re.I),
    re.compile(r"cron\.unschedule\s*\([^)]*?jobname\s*=\s*" + NAME, re.I),
    re.compile(r"cron\.unschedule\s*\([^)]*?\)[^;]*?jobname\s*=\s*" + NAME, re.I),
    re.compile(r"delete\s+from\s+cron\.job\b[^;]*?jobname\s*=\s*" + NAME, re.I),
]
SCHEDULE = [
    re.compile(r"cron\.schedule(?:_in_database)?\s*\(\s*" + NAME, re.I),
    re.compile(r"insert\s+into\s+cron\.job\b[^;]*?jobname\s*=\s*" + NAME, re.I),
]


def normalise(text):
    """Statement text with comments and layout removed, for the allowlist key."""
    out = []
    for line in text.splitlines():
        line = re.sub(r"--.*$", "", line)
        line = line.strip()
        if line:
            out.append(line)
    return re.sub(r"\s+", " ", " ".join(out)).strip()


def statement_bounds(lines, index):
    """Start and end line indexes of the statement containing lines[index]."""
    start = index
    while start > 0 and ";" not in lines[start - 1]:
        start -= 1
    end = index
    while end < len(lines) - 1 and ";" not in lines[end]:
        end += 1
    return start, end


def guarded(lines, index):
    """True when the unschedule sits behind an IF / IF EXISTS test."""
    start, _ = statement_bounds(lines, index)
    window = lines[max(0, start - 4):index + 1]
    return any(re.search(r"\bif\b", re.sub(r"--.*$", "", line), re.I) for line in window)


def migration_files(root):
    directory = os.path.join(root, MIGRATIONS)
    if not os.path.isdir(directory):
        raise SystemExit("cron reschedule guard: %s does not exist" % directory)
    for name in sorted(os.listdir(directory)):
        if name.endswith(".sql") and not name.endswith("_rollback.sql"):
            yield name, os.path.join(directory, name)


def index_schedules(root):
    """Maps every scheduled job name to the (file, line) pairs that schedule it."""
    index = {}
    for name, path in migration_files(root):
        with open(path, "r", encoding="utf-8", errors="replace") as handle:
            lines = handle.read().splitlines()
        for number, line in enumerate(lines, 1):
            bare = re.sub(r"--.*$", "", line)
            for pattern in SCHEDULE:
                for match in pattern.finditer(bare):
                    index.setdefault(match.group(1), []).append((name, number))
    return index


def scan_file(path, index=None):
    """Returns findings for one file, one per unschedule statement."""
    with open(path, "r", encoding="utf-8", errors="replace") as handle:
        lines = handle.read().splitlines()
    index = index or {}
    filename = os.path.basename(path)
    unschedules = {}
    schedules = {}
    for position, line in enumerate(lines):
        bare = re.sub(r"--.*$", "", line)
        for pattern in UNSCHEDULE:
            for match in pattern.finditer(bare):
                unschedules.setdefault(match.group(1), []).append(position)
        for pattern in SCHEDULE:
            for match in pattern.finditer(bare):
                schedules.setdefault(match.group(1), []).append(position)

    findings = []
    for name in sorted(unschedules):
        for position in unschedules[name]:
            start, end = statement_bounds(lines, position)
            statement = normalise("\n".join(lines[start:end + 1]))
            later = [i for i in schedules.get(name, []) if i > position]
            earlier = [i for i in schedules.get(name, []) if i < position]
            if later:
                findings.append(
                    {
                        "kind": "guarded" if guarded(lines, position) else "unconditional",
                        "name": name,
                        "line": position + 1,
                        "why": "unschedules '%s' at line %d and schedules the same name at line %d"
                        % (name, position + 1, later[0] + 1),
                        "statement": statement,
                    }
                )
                continue
            if earlier:
                findings.append(
                    {
                        "kind": "dead",
                        "name": name,
                        "line": position + 1,
                        "why": "schedules '%s' at line %d and unschedules it at line %d, "
                        "so the job is gone when the file ends" % (name, earlier[0] + 1, position + 1),
                        "statement": statement,
                    }
                )
                continue
            elsewhere = [(f, n) for f, n in index.get(name, []) if f != filename]
            if elsewhere:
                creator, created_at = elsewhere[0]
                findings.append(
                    {
                        "kind": "guarded" if guarded(lines, position) else "unconditional",
                        "name": name,
                        "line": position + 1,
                        "why": "unschedules '%s', which %s:%d schedules, and does not schedule it again"
                        % (name, creator, created_at),
                        "statement": statement,
                    }
                )
    return findings


def load_allowlist(path):
    entries = {}
    if not os.path.exists(path):
        return entries
    with open(path, "r", encoding="utf-8") as handle:
        for line in handle:
            line = line.rstrip("\n")
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            key = line.split("\t", 1)[0].strip()
            if ":" not in key:
                continue
            entries[key] = entries.get(key, 0) + 1
    return entries


def key_for(filename, statement):
    """Allowlist key: the migration's path plus the statement's sha1.

    Keyed on the file name under supabase/migrations, not on the path the scan was
    given, so the same entry holds whether the tree is scanned from its root, from
    a parent directory or from an absolute path.
    """
    digest = hashlib.sha1(statement.encode("utf-8")).hexdigest()
    return "%s:%s" % (MIGRATIONS.replace(os.sep, "/") + "/" + filename, digest)


def scan(root, allowlist_path):
    """Returns (failures, warnings, allowlisted_count, files_scanned)."""
    failures, warnings, cleared, scanned = [], [], 0, 0
    remaining = dict(load_allowlist(allowlist_path))
    index = index_schedules(root)
    for name, path in migration_files(root):
        scanned += 1
        for finding in scan_file(path, index):
            if finding["kind"] == "guarded":
                warnings.append((path, finding))
                continue
            key = key_for(name, finding["statement"])
            if remaining.get(key, 0) > 0:
                remaining[key] -= 1
                cleared += 1
                continue
            failures.append((path, finding))
    return failures, warnings, cleared, scanned


def report(failures, warnings, cleared, scanned):
    for path, finding in warnings:
        print(
            "WARNING %s:%d %s (guarded, still resets the run history on re-apply)"
            % (path, finding["line"], finding["why"])
        )
    for path, finding in failures:
        print("FAIL %s:%d %s" % (path, finding["line"], finding["why"]))
    print(
        "cron reschedule guard: %d files scanned, %d failure(s), %d warning(s), %d allowlisted"
        % (scanned, len(failures), len(warnings), cleared)
    )


def self_test():
    """Plants the shapes this guard exists for and asserts each is handled."""
    tmp = tempfile.mkdtemp(prefix="cron-reschedule-")
    try:
        migrations = os.path.join(tmp, MIGRATIONS)
        os.makedirs(migrations)
        allowlist = os.path.join(tmp, "allowlist.txt")

        def write(name, body):
            with open(os.path.join(migrations, name), "w", encoding="utf-8") as handle:
                handle.write(body)

        # The shape of the four real hits, verbatim in form.
        real = (
            "-- 900: a job re-scheduled under its own name.\n"
            "DO $c$\nBEGIN\n"
            "  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'wallet-sweep';\n"
            "  PERFORM cron.schedule('wallet-sweep', '*/10 * * * *', $q$SELECT 1$q$);\n"
            "END\n$c$;\n"
        )
        write("900_unconditional.sql", real)
        write(
            "901_guarded.sql",
            "-- 901: guarded reschedule.\n"
            "DO $c$\nBEGIN\n"
            "  IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'guarded-job') THEN\n"
            "    PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'guarded-job';\n"
            "  END IF;\n"
            "  PERFORM cron.schedule('guarded-job', '*/5 * * * *', $q$SELECT 1$q$);\n"
            "END\n$c$;\n",
        )
        write(
            "902_schedule_only.sql",
            "SELECT cron.schedule('fresh-job', '0 * * * *', 'SELECT 1');\n",
        )
        write(
            "903_unschedule_only.sql",
            "SELECT cron.unschedule('retired-job');\n",
        )
        write(
            "904_dead.sql",
            "SELECT cron.schedule('dead-job', '0 * * * *', 'SELECT 1');\n"
            "SELECT cron.unschedule('dead-job');\n",
        )
        # A copy of the audited statement in another file: the allowlist entry for
        # 900 must not clear this one.
        write(
            "905_copy.sql",
            "DO $c$\nBEGIN\n"
            "  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'wallet-sweep';\n"
            "  PERFORM cron.schedule('wallet-sweep', '*/10 * * * *', $q$SELECT 1$q$);\n"
            "END\n$c$;\n",
        )
        # The cross-file shape: 906 creates a job, 907 retires it by name without
        # scheduling it again. This is the common shape in the real tree.
        write(
            "906_creates.sql",
            "SELECT cron.schedule('legacy-job', '0 3 * * *', 'SELECT 1');\n",
        )
        write(
            "907_retires.sql",
            "DO $c$\nBEGIN\n"
            "  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'legacy-job';\n"
            "END\n$c$;\n",
        )

        failures, warnings, cleared, scanned = scan(tmp, allowlist)
        got = sorted((os.path.basename(p), f["kind"]) for p, f in failures)
        assert scanned == 8, "expected 8 files scanned, got %d" % scanned
        assert ("900_unconditional.sql", "unconditional") in got, (
            "the planted unconditional pair was not flagged: %r" % (got,)
        )
        assert ("904_dead.sql", "dead") in got, "the schedule-then-unschedule file was not flagged"
        assert ("905_copy.sql", "unconditional") in got, "a copy of an unlisted statement was not flagged"
        assert ("907_retires.sql", "unconditional") in got, (
            "the cross-file reschedule was not flagged: %r" % (got,)
        )
        cross = [f for p, f in failures if os.path.basename(p) == "907_retires.sql"][0]
        assert "906_creates.sql:1" in cross["why"], (
            "the cross-file finding does not name the creating file: %r" % (cross["why"],)
        )
        assert not any(
            name in ("901_guarded.sql", "902_schedule_only.sql", "903_unschedule_only.sql", "906_creates.sql")
            for name, _ in got
        ), "a guarded or single-sided file failed the guard: %r" % (got,)
        assert [os.path.basename(p) for p, _ in warnings] == ["901_guarded.sql"], (
            "the guarded pair was not reported as a warning: %r" % (warnings,)
        )

        # Allowlist the real statement and confirm it clears exactly one hit.
        real_statement = None
        for path, finding in failures:
            if os.path.basename(path) == "900_unconditional.sql":
                real_statement = finding["statement"]
        assert real_statement, "could not recover the planted statement for the allowlist test"
        with open(allowlist, "w", encoding="utf-8") as handle:
            handle.write("%s\t%s\n" % (key_for("900_unconditional.sql", real_statement), "self-test"))
        failures, warnings, cleared, scanned = scan(tmp, allowlist)
        got = sorted((os.path.basename(p), f["kind"]) for p, f in failures)
        assert cleared == 1, "the allowlist entry did not clear exactly one hit (cleared %d)" % cleared
        assert not any(name == "900_unconditional.sql" for name, _ in got), (
            "an allowlisted statement still failed: %r" % (got,)
        )
        assert ("905_copy.sql", "unconditional") in got, (
            "an allowlisted statement cleared a copy in another file: %r" % (got,)
        )

        # A modified allowlisted statement must fail again. The allowlist key is
        # the unschedule statement, so the edit has to reach that statement - a
        # changed schedule line alone leaves the audited act identical.
        write("900_unconditional.sql", real.replace("'wallet-sweep'", "'wallet-sweep-renamed'"))
        failures, _, _, _ = scan(tmp, allowlist)
        got = sorted((os.path.basename(p), f["kind"]) for p, f in failures)
        assert ("900_unconditional.sql", "unconditional") in got, (
            "editing an allowlisted statement did not fail the guard: %r" % (got,)
        )

        # A missing scan root must refuse, not report clean.
        try:
            scan(os.path.join(tmp, "no-such-tree"), allowlist)
        except SystemExit:
            pass
        else:
            raise AssertionError("a missing scan root reported clean")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    print("cron reschedule guard: self-test passed")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", default=".", help="repository root (default: .)")
    parser.add_argument("--allowlist", default=None, help="allowlist path (default: %s)" % ALLOWLIST)
    parser.add_argument("--self-test", action="store_true", help="run the built-in fixture test")
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return 0
    allowlist = args.allowlist or os.path.join(args.root, ALLOWLIST)
    failures, warnings, cleared, scanned = scan(args.root, allowlist)
    report(failures, warnings, cleared, scanned)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
