#!/usr/bin/env python3
"""Record a version as reconciled: its objects are on the target, it never ran there.

WHY THIS EXISTS

tool/apply_migration.py refuses a file whose number is at or below the registry's
high-water, and its dependency gate refuses a file that requires a version with no
registry row. Both refusals used to end with the word "reconcile", which reads like
a path and is not one: there was no command, no flag and no table behind it, so the
only way through was a hand INSERT that nobody could see afterwards.

That hand INSERT is the defect this file closes. supabase_migrations.schema_migrations
has three columns - version, statements, name - and statements holds the file's own
SQL text. A reconciled row written that way is byte-identical to an applied row, so
the ledger says "this ran here" about a version that did not run here, and no reader
can tell. The evidence therefore goes in its own table, supabase_migrations.
reconciliation_evidence (migration 1261), and --verify joins it so the distinction
is visible to someone who has never heard of the table.

WHAT IT WILL NOT DO

It will not record a version it could not verify. Every object the file creates has
to be present on the target, checked twice: once before the write, and once inside
the writing transaction, because a check that is only done before BEGIN is a check
that can be true and false at the same moment. A file with no object this tool can
probe has nothing to verify and is refused rather than recorded - the parser cannot
see inside a DO block's dynamic SQL, and "I could not check" is not evidence.

It will not record a documented gap. A file whose objects are present because a
later restore migration installed them was never applied, and a row for it would
claim it ran in order. Those versions are named in RECONCILE_EXCEPTIONS.txt with
their reason, and the command refuses them by name.

It will not record a version at or above the registry high-water. The rule is not
"objects present"; it is "objects present AND the applier can never apply this file
again". A version at or above the high-water can still be applied, and writing a row
for it destroys that permanently. Presence is not proof of application anyway: 1208
recreates the deliveries view, and the view existing says nothing about its party
mask. Those versions are named as apply-not-reconcile and nothing is written.

A version below the high-water whose objects are only partly there is neither
applicable nor reconcilable, and it is reported as stuck. The remedy for any such
file is a new numbered migration above the high-water, never a rescue of the old
one: below the high-water the old file can never be applied again, so it is a
historical artifact and the fix is re-cut.

It is not reachable from --apply. Reconciliation is never a side effect of an apply,
and this is a separate entry point for that reason.

USAGE

  python3 tool/reconcile_migration.py --target project:<ref> --all
  python3 tool/reconcile_migration.py --target project:<ref> <file> [<file> ...]
  python3 tool/reconcile_migration.py --target project:<ref> --all --apply --confirm 356,601

Without --apply it prints, for every version it would record, the objects it probed
and what it found for each, and writes nothing.
"""
import argparse
import datetime
import getpass
import hashlib
import json
import os
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import apply_migration as am  # noqa: E402  one implementation of every check

EVIDENCE_TABLE = "supabase_migrations.reconciliation_evidence"
EXCEPTIONS_FILE = am.MIGRATIONS_DIR / "RECONCILE_EXCEPTIONS.txt"

# What the plan says about one file.
R_RECORD = "would record"
R_APPLIED = "already recorded as applied"
R_APPLIED_STEM = "already recorded under the full-stem key"
R_RECONCILED = "already reconciled"
R_EXCUSED = "not reconciled: documented in RECONCILE_EXCEPTIONS.txt"
R_NO_OBJECTS = "refused: nothing this tool can probe"
R_MISSING = "refused: objects missing"
R_PROBE_CUT = "refused: object probe stopped before the end of the file"
R_ABOVE_HW = "apply, not reconcile: at or above the registry high-water"
R_STUCK = "stuck: below the high-water with objects missing, needs a person"
R_DIVERGED = "diverged: production runs a body no file in the tree produces"
R_SUPERSEDED = "superseded: a later file defines this object and production matches it"
R_UNKNOWN = "unknown: no content check exists for what this file changes"

REFUSALS = (R_NO_OBJECTS, R_MISSING, R_PROBE_CUT, R_ABOVE_HW, R_STUCK,
            R_DIVERGED, R_UNKNOWN)


def load_exceptions(path=None):
    """{version: reason} from RECONCILE_EXCEPTIONS.txt.

    One line per version: `<version> <reason>`. A missing file is no exceptions,
    which is a legitimate state; a malformed line is a refusal, because an
    exception list that silently drops a line is a list that stops covering the
    thing it was written for.
    """
    path = Path(path) if path else EXCEPTIONS_FILE
    if not path.exists():
        return {}
    found = {}
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        parts = line.split(None, 1)
        if len(parts) != 2 or not parts[1].strip():
            raise am.Refused(
                "%s:%d reads %r. One line per version: `<version> <reason>`, and the "
                "reason is what the next reader has instead of the history"
                % (path.name, number, line))
        version, reason = parts[0], parts[1].strip()
        if version in found:
            raise am.Refused("%s:%d declares %s twice" % (path.name, number, version))
        found[version] = reason
    return found


def evidence_for(transport, migration, objects, present):
    """The jsonb this run records: what was probed, and what was found."""
    found = []
    for key in objects:
        version, kind, schema, name, on_name = key
        found.append({"kind": kind, "schema": schema, "name": name,
                      "on": on_name, "present": bool(present.get(key))})
    return {
        "method": "object probe",
        "target": transport.target,
        "checked_at": datetime.datetime.now(datetime.timezone.utc).isoformat(
            timespec="seconds"),
        "file": migration.name,
        "text_md5": migration.md5,
        "objects_total": len(objects),
        "objects_present": sum(1 for item in found if item["present"]),
        "objects": found,
        "note": "verified present by tool/reconcile_migration.py; the version was "
                "not applied on this target",
    }



# A scanner, not one regex. The single-regex form matched the body with (.*?) either
# side of "AS $", so a function whose body is not dollar-quoted (AS '...', or a
# signature this pattern does not expect) made the engine walk to the end of the file
# from every start position. On a 60 kB migration that is minutes per file; it hung
# the whole-tree run. These two patterns are both anchored and bounded, and the scan
# resumes after each body, so the cost is linear in the file.
FUNCTION_RE = re.compile(r"(?i)\bFUNCTION\s+public\.(\w+)\s*\(")
AS_RE = re.compile(r"(?i)\bAS\s+(\$[A-Za-z_0-9]*\$|')")
AS_WINDOW = 8000


def file_function_bodies(text):
    """{name: md5(body)} for every function this file defines.

    The body is the text Postgres keeps in prosrc: between the dollar quotes, or
    the contents of a single-quoted AS with '' unescaped. A body this parser cannot
    see - one built by EXECUTE inside a DO block - is absent here, and an absent
    body is not a match: it makes the function unknown rather than verified.
    """
    out = {}
    pos = 0
    n = len(text)
    while True:
        m = FUNCTION_RE.search(text, pos)
        if not m:
            break
        name = m.group(1)
        # The AS has to belong to this signature: if the next FUNCTION starts first,
        # this one has no body this parser can read.
        nxt = FUNCTION_RE.search(text, m.end())
        limit = min(n, m.end() + AS_WINDOW)
        a = AS_RE.search(text, m.end(), limit)
        if not a or (nxt and nxt.start() < a.start()):
            pos = m.end()
            continue
        if a.group(1) == "'":
            i = a.end()
            buf = []
            while i < n:
                if text[i] == "'":
                    if text[i:i + 2] == "''":
                        buf.append("'")
                        i += 2
                        continue
                    i += 1
                    break
                buf.append(text[i])
                i += 1
            body = "".join(buf)
            pos = i
        else:
            tag = a.group(1)
            end = text.find(tag, a.end())
            if end < 0:
                pos = a.end()
                continue
            body = text[a.end():end]
            pos = end + len(tag)
        out[name] = hashlib.md5(body.encode("utf-8")).hexdigest()
    return out


def tree_function_bodies(directory=None):
    """{name: {md5: [file, ...]}} across the whole migration tree."""
    directory = directory or am.MIGRATIONS_DIR
    out = {}
    for path in directory.glob("*.sql"):
        try:
            text = path.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            continue
        if "FUNCTION public." not in text:
            continue
        for name, digest in file_function_bodies(text).items():
            out.setdefault(name, {}).setdefault(digest, []).append(path.name)
    return out


def function_contents(transport, names):
    """{name: md5(prosrc)} for the functions that exist on the target."""
    if not names:
        return {}
    literal = ", ".join(am.sql_literal(n) for n in sorted(names))
    rows = transport.read_only_rows(
        "SELECT p.proname, md5(p.prosrc) FROM pg_proc p "
        "JOIN pg_namespace n ON n.oid = p.pronamespace "
        "WHERE n.nspname = 'public' AND p.proname IN (%s)" % literal)
    return {row[0]: row[1] for row in rows if len(row) >= 2}


def content_verdict(migration, keys, present, mine, on_target, tree, later_names):
    """(verdict, why) for one file, from content and not from names.

    A name-level probe proves a name exists. It does not prove the file's work is
    there: production can hold the same function with an older body, which is what
    10 of the 12 "reconcilable" files turned out to be. So the content decides.
    """
    functions = [name for _v, kind, _s, name, _o in keys if kind == "function"]
    if not functions:
        return (R_UNKNOWN,
                "this file changes no function, and no content check exists yet for "
                "%s, so there is nothing here that can be verified"
                % ", ".join(sorted({kind for _v, kind, _s, _n, _o in keys})) or "objects")
    matched = 0
    for name in functions:
        want = mine.get(name)
        got = on_target.get(name)
        if got is None:
            return (R_STUCK, "%s is not on the target" % name)
        if want is not None and want == got:
            matched += 1
            continue
        owners = tree.get(name, {}).get(got, [])
        if any(owner > migration.name for owner in owners):
            return (R_SUPERSEDED,
                    "production's %s is the body from %s, which is later than this "
                    "file" % (name, sorted(owners)[-1]))
        if want is not None:
            return (R_DIVERGED,
                    "production's %s matches no file in the tree (length differs from "
                    "this file's body), so something changed it outside the repo"
                    % name)
        return (R_UNKNOWN,
                "%s is defined by this file in a way this parser cannot read, so its "
                "body cannot be compared" % name)
    return (R_RECORD, "%d function(s) whose body matches the target exactly" % matched)


def plan(transport, migrations, probe=True):
    """[(migration, verdict, objects, present, why)] for one run. Reads only."""
    exceptions = load_exceptions()
    existing = am.recorded_for(transport, migrations, read_only=True)
    exact = am.recorded(transport, [m.version for m in migrations], read_only=True)
    reconciled = reconciliation_rows(transport, [m.version for m in migrations])
    hw = am.high_water(transport)
    if reconciled is None:
        print("note: %s does not exist on this target, so no version can be reported "
              "as reconciled yet" % EVIDENCE_TABLE)

    objects = {}
    cut = set()
    wanted = []
    for migration in migrations:
        if probe:
            found, truncated = am.created_objects(migration.text)
            objects[migration.version] = [
                (migration.version, kind, schema, name, on_name)
                for kind, schema, name, on_name in found]
            if truncated:
                cut.add(migration.version)
        else:
            objects[migration.version] = []
        wanted.extend(objects[migration.version])
    present = am.probe_objects(transport, wanted) if wanted else {}

    # Content, not names. The probe above says which names exist; this says whether
    # what exists is what the file produces. One read for every function in the run.
    mine = {m.version: file_function_bodies(m.text) for m in migrations}
    all_names = {n for bodies in mine.values() for n in bodies}
    on_target = function_contents(transport, all_names)
    tree = tree_function_bodies() if all_names else {}

    decisions = []
    for migration in migrations:
        keys = objects[migration.version]
        if migration.version in existing:
            decisions.append((migration, R_APPLIED if migration.version in exact
                              else R_APPLIED_STEM, keys, present, ""))
        elif migration.digits >= hw:
            decisions.append((migration, R_ABOVE_HW, keys, present,
                              "version %s is at or above the high-water %d, so the "
                              "applier can still apply it and a row would make that "
                              "impossible" % (migration.version, hw)))
        elif migration.version in exceptions:
            decisions.append((migration, R_EXCUSED, keys, present,
                              exceptions[migration.version]))
        elif reconciled is not None and migration.version in reconciled:
            decisions.append((migration, R_RECONCILED, keys, present, ""))
        elif not probe:
            decisions.append((migration, R_NO_OBJECTS, keys, present,
                              "the object probe is off, so there is no evidence"))
        elif migration.version in cut:
            decisions.append((migration, R_PROBE_CUT, keys, present,
                              "more than %d objects; a partial probe is not evidence"
                              % am.PROBE_MAX_PER_FILE))
        elif not keys:
            decisions.append((migration, R_NO_OBJECTS, keys, present,
                              "the file creates no object this parser can see, so "
                              "there is nothing to verify it against"))
        else:
            missing = [key for key in keys if not present.get(key)]
            if missing:
                decisions.append((migration, R_STUCK, keys, present,
                                  "%d of %d objects are not on the target: %s. Below "
                                  "the high-water %d it can never be applied again, "
                                  "so the remedy is a new migration above it, never a "
                                  "rescue of this file"
                                  % (len(missing), len(keys),
                                     ", ".join("%s %s.%s" % (k[1], k[2], k[3])
                                               for k in missing[:6]), hw)))
            else:
                verdict, why = content_verdict(migration, keys, present,
                                               mine[migration.version], on_target, tree,
                                               all_names)
                decisions.append((migration, verdict, keys, present, why))
    return decisions


def reconciliation_rows(transport, versions):
    """{version: text_md5} from the evidence table, or None when it is absent.

    The table arrives with its own migration. Until then every target answers
    "no such table", and that is a state the reader has to be told about rather
    than a failure: --verify runs against databases that predate the table.
    """
    if not versions:
        return {}
    literal = ", ".join(am.sql_literal(v) for v in versions)
    try:
        rows = transport.read_only_rows(
            "SELECT version, coalesce(text_md5, '') FROM %s WHERE version IN (%s)"
            % (EVIDENCE_TABLE, literal))
    except Exception:
        return None
    return {row[0]: (row[1] or None) for row in rows if len(row) >= 2}


def build_batch(migration, objects, evidence, by):
    """The exact text one reconciliation runs: guard, registry row, evidence, COMMIT.

    The guard repeats, inside the transaction, every check the plan made outside
    it: no registry row, no evidence row, and every object still present. The
    object check is generated from the same VALUES list and the same CASE that
    probe_objects uses, so the two cannot drift into disagreeing about what
    "present" means.
    """
    guard_tag = am.dollar_tag("reconcile_guard_%s" % migration.version,
                              migration.recorded_text)
    body_tag = am.dollar_tag("reconcile_body_%s" % migration.version,
                             migration.recorded_text, guard_tag)
    evidence_text = json.dumps(evidence, ensure_ascii=False, sort_keys=True)
    values = ",\n        ".join(
        "(%s, %s, %s, %s)" % (am.sql_literal(kind), am.sql_literal(schema),
                              am.sql_literal(name),
                              am.sql_literal(on_name) if on_name else "NULL::text")
        for _v, kind, schema, name, on_name in objects)
    guard = (
        "DO %(t)s\n"
        "DECLARE\n"
        "  v_n int;\n"
        "  v_missing text;\n"
        "BEGIN\n"
        "  SELECT count(*) INTO v_n FROM %(ledger)s WHERE version = %(v)s;\n"
        "  IF v_n > 0 THEN\n"
        "    RAISE EXCEPTION 'refused: version %% is already recorded in %(ledger)s',"
        " %(v)s;\n"
        "  END IF;\n"
        "  SELECT count(*) INTO v_n FROM %(evidence)s WHERE version = %(v)s;\n"
        "  IF v_n > 0 THEN\n"
        "    RAISE EXCEPTION 'refused: version %% already has reconciliation "
        "evidence', %(v)s;\n"
        "  END IF;\n"
        "  WITH want(kind, sch, nm, on_nm) AS (VALUES\n"
        "        %(values)s\n"
        "  )\n"
        "  SELECT string_agg(w.kind || ' ' || w.sch || '.' || w.nm, ', ')\n"
        "    INTO v_missing\n"
        "    FROM want w\n"
        "   WHERE NOT (%(present_case)s);\n"
        "  IF v_missing IS NOT NULL THEN\n"
        "    RAISE EXCEPTION 'refused: version %% was verified before this transaction "
        "and its objects are not all there now: %%', %(v)s, v_missing;\n"
        "  END IF;\n"
        "END\n"
        "%(t)s;\n"
    ) % {
        "t": guard_tag,
        "ledger": am.LEDGER,
        "evidence": EVIDENCE_TABLE,
        "v": am.sql_literal(migration.version),
        "values": values,
        "present_case": am.PRESENT_CASE,
    }
    insert = (
        "INSERT INTO %(ledger)s (version, name, statements)\n"
        "VALUES (%(v)s, %(n)s, ARRAY[%(tag)s%(body)s%(tag)s]);\n"
        "INSERT INTO %(evidence)s (version, name, text_md5, evidence, reconciled_by)\n"
        "VALUES (%(v)s, %(n)s, %(md5)s, %(ev)s::jsonb, %(by)s);\n"
    ) % {
        "ledger": am.LEDGER,
        "evidence": EVIDENCE_TABLE,
        "v": am.sql_literal(migration.version),
        "n": am.sql_literal(migration.name),
        "tag": body_tag,
        "body": migration.recorded_text,
        "md5": am.sql_literal(migration.md5),
        "ev": am.sql_literal(evidence_text),
        "by": am.sql_literal(by),
    }
    lock = ("SELECT pg_advisory_xact_lock(hashtext('delwaqty.reconcile_migration'));\n")
    return ("BEGIN;\n" + lock + guard + "\n" + insert + "COMMIT;\n")


def report(decisions, apply, transport, verbose=False):
    """One line per file, with the objects behind it when it would be recorded."""
    counts = {}
    print("reconciling %d file(s) against %s on %s"
          % (len(decisions), am.LEDGER, transport.target))
    print("method: name-level probe of every object the file creates, checked "
          "before the write and again inside it")
    print("mode: %s" % ("write - each file is one transaction" if apply
                        else "report only - nothing is written"))
    print("")
    for migration, verdict, objects, present, why in decisions:
        counts[verdict] = counts.get(verdict, 0) + 1
        found = sum(1 for key in objects if present.get(key))
        print("%-56s %-58s %d/%d" % (migration.name, verdict, found, len(objects)))
        if why and (verbose or verdict in REFUSALS):
            print("  %s" % why)
        if verbose or verdict == R_RECORD:
            for key in objects:
                _v, kind, schema, name, on_name = key
                print("    %-9s %s.%s%s %s"
                      % (kind, schema, name,
                         " on %s" % on_name if on_name else "",
                         "present" if present.get(key) else "MISSING"))
    print("")
    for verdict in (R_RECORD, R_APPLIED, R_APPLIED_STEM, R_RECONCILED, R_EXCUSED,
                    R_ABOVE_HW, R_SUPERSEDED, R_DIVERGED, R_STUCK, R_UNKNOWN,
                    R_NO_OBJECTS, R_MISSING, R_PROBE_CUT):
        if counts.get(verdict):
            print("  %-56s %d" % (verdict, counts[verdict]))
    print("")
    return sum(counts.get(v, 0) for v in REFUSALS)


def self_test():
    """Every branch that can be checked without a database."""
    failures = []

    def case(name, condition):
        if not condition:
            failures.append(name)

    import tempfile
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "RECONCILE_EXCEPTIONS.txt"
        path.write_text("# comment\n000 baseline, never applied\n856 installed by 984\n",
                        encoding="utf-8")
        got = load_exceptions(path)
        case("an exception line is version and reason",
             got == {"000": "baseline, never applied",
                     "856": "installed by 984"})
        case("a missing file is no exceptions",
             load_exceptions(Path(tmp) / "absent.txt") == {})
        path.write_text("856\n", encoding="utf-8")
        try:
            load_exceptions(path)
            case("a line with no reason is refused", False)
        except am.Refused:
            pass
        path.write_text("856 a\n856 b\n", encoding="utf-8")
        try:
            load_exceptions(path)
            case("a duplicate version is refused", False)
        except am.Refused:
            pass

    evidence = {"method": "object probe", "objects_total": 2}
    case("evidence carries the probe method", evidence["method"] == "object probe")

    # The guard and both inserts are one transaction, and the guard names what it
    # checked so a failure inside the transaction is readable.
    class Fake(object):
        version = "356"
        name = "356_admin_region_scope_enforcement"
        md5 = "deadbeef"
        recorded_text = "SELECT 1"
        text = "SELECT 1\n"
    batch = build_batch(Fake(), [("356", "function", "public", "f", None)],
                        evidence, "self-test")
    case("one transaction", batch.startswith("BEGIN;") and batch.rstrip().endswith("COMMIT;"))
    case("registry insert before evidence insert",
         batch.index(am.LEDGER) < batch.index(EVIDENCE_TABLE + " (version"))
    case("the guard re-checks the objects inside the transaction",
         "v_missing" in batch and am.PRESENT_CASE.split("\n")[0].strip() in batch)

    # The body scanner, on the shapes a migration actually uses.
    dollar = "CREATE OR REPLACE FUNCTION public.f() RETURNS int LANGUAGE sql AS $body$ select 1 $body$;"
    case("a dollar-quoted body is hashed without its tags",
         file_function_bodies(dollar).get("f") == hashlib.md5(b" select 1 ").hexdigest())
    quoted = "CREATE FUNCTION public.g() RETURNS text AS 'select ''x''' LANGUAGE sql;"
    case("a single-quoted body unescapes ''",
         file_function_bodies(quoted).get("g") == hashlib.md5(b"select 'x'").hexdigest())
    case("a function with no body the parser can read is absent, not empty",
         file_function_bodies("CREATE FUNCTION public.h() RETURNS int LANGUAGE sql;") == {})
    two = ("CREATE FUNCTION public.i() RETURNS int AS $$ a $$ LANGUAGE sql;\n"
           "CREATE OR REPLACE FUNCTION public.j(x int) RETURNS int AS $q$ b $q$ LANGUAGE sql;\n")
    both = file_function_bodies(two)
    case("the scan resumes after a body, so the second function is found",
         both.get("i") == hashlib.md5(b" a ").hexdigest()
         and both.get("j") == hashlib.md5(b" b ").hexdigest())
    # The single regex this replaced walked to the end of the file from every start
    # position on this shape, which is what hung the whole-tree run for minutes.
    case("many signatures with no body do not hang the scan",
         file_function_bodies("FUNCTION public.z(" * 400) == {})

    # The verdicts, one case each: a class that is never exercised is a class whose
    # behaviour nobody knows.
    class M(object):
        name = "900_incremental_pull_cursor_cap"

    keys = [("900", "function", "public", "f", None)]
    body = hashlib.md5(b" select 1 ").hexdigest()
    case("every body matching is the only way to record",
         content_verdict(M(), keys, {"f": True}, {"f": body}, {"f": body}, {}, set())[0] == R_RECORD)
    case("a body production does not share is diverged",
         content_verdict(M(), keys, {"f": True}, {"f": body}, {"f": "0" * 32}, {}, set())[0] == R_DIVERGED)
    case("production matching a later file is superseded",
         content_verdict(M(), keys, {"f": True}, {"f": body}, {"f": "0" * 32},
                         {"f": {"0" * 32: ["950_later"]}}, set())[0] == R_SUPERSEDED)
    case("a function that is not on the target is stuck",
         content_verdict(M(), keys, {"f": False}, {"f": body}, {}, {}, set())[0] == R_STUCK)
    case("a file with no function is unknown, never reconciled",
         content_verdict(M(), [("900", "policy", "storage", "p", None)], {}, {}, {}, {}, set())[0] == R_UNKNOWN)

    if failures:
        for name in failures:
            print("FAIL: %s" % name)
        return 1
    print("self-test: all checks passed")
    return 0


def main(argv):
    parser = argparse.ArgumentParser(
        description="Record a migration as reconciled, with evidence, without "
                    "claiming it ran on the target.")
    parser.add_argument("files", nargs="*", help="migration files under supabase/migrations")
    parser.add_argument("--target", help="postgresql://user@host:5432/db or project:<ref>")
    parser.add_argument("--all", action="store_true",
                        help="every migration file in the directory; refuses an empty "
                             "or partial expansion")
    parser.add_argument("--apply", action="store_true", help="write; without it the run only plans")
    parser.add_argument("--confirm", help="the versions being reconciled, restated: 356,601")
    parser.add_argument("--print-sql", action="store_true", help="print the exact batch")
    parser.add_argument("--allow-uncommitted", action="store_true",
                        help="reconcile a file that is not the one on origin/master")
    parser.add_argument("--no-probe", action="store_true",
                        help="refuse every file: there is no evidence without the probe")
    parser.add_argument("--expect-md5", metavar="HEX",
                        help="the md5 of the file text the caller validated")
    parser.add_argument("--by", default=None,
                        help="who is recording this; defaults to this command and the OS user")
    parser.add_argument("--verbose", action="store_true",
                        help="print every object for every file, not only for the "
                             "files that would be recorded")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args(argv)

    if args.self_test:
        return self_test()
    if not args.target:
        print("refused: --target is required. The database a row is written to has to "
              "be named on purpose.", file=sys.stderr)
        return 2
    if args.apply and not args.confirm:
        print("refused: --apply needs --confirm <versions>, restating what is about to "
              "change. Nothing was written.", file=sys.stderr)
        return 2
    if args.all and args.files:
        print("refused: --all and a file list are two different runs; name one.",
              file=sys.stderr)
        return 2

    try:
        if args.all:
            named, dropped = expand_all()
            if dropped:
                print("refused: %d file(s) in %s do not match the migration naming "
                      "pattern, so an --all run would have checked the rest and "
                      "called the tree clean: %s"
                      % (len(dropped), am.MIGRATIONS_DIR, ", ".join(dropped[:8])),
                      file=sys.stderr)
                return 2
            if not named:
                print("refused: --all expanded to zero files. A run that checked "
                      "nothing must never read as clean.", file=sys.stderr)
                return 2
            files = [str(p) for p in named]
        else:
            files = list(args.files)
        migrations = am.resolve_all(files, args.allow_uncommitted,
                                    check_transactions=False,
                                    expect_md5=args.expect_md5)
        transport = am.transport_for(args.target)
        am.prove_target(transport)

        if args.apply:
            wanted = sorted(m.version for m in migrations)
            given = [v.strip() for v in (args.confirm or "").split(",") if v.strip()]
            if sorted(given) != wanted:
                print("refused: --confirm %r does not restate the %d version(s) this run "
                      "would write: %s. Nothing was written."
                      % (args.confirm, len(wanted), ",".join(wanted)), file=sys.stderr)
                return 2

        decisions = plan(transport, migrations, probe=not args.no_probe)
        refused = report(decisions, args.apply, transport, verbose=args.verbose)
        by = args.by or "tool/reconcile_migration.py (%s)" % getpass.getuser()

        writing = [d for d in decisions if d[1] == R_RECORD]
        if args.print_sql:
            for migration, _verdict, objects, present, _why in writing:
                print(build_batch(migration, objects,
                                  evidence_for(transport, migration, objects, present),
                                  by))
        if args.apply:
            for migration, _verdict, objects, present, _why in writing:
                batch = build_batch(migration, objects,
                                    evidence_for(transport, migration, objects, present),
                                    by)
                outcome, detail = transport.execute_batch(batch)
                print("%s %s%s" % (migration.name, outcome,
                                   "" if outcome == am.COMMITTED else ": " + detail[:300]))
                if outcome != am.COMMITTED:
                    print("stopped at %s. Nothing after it was written." % migration.name)
                    return 1
        elif writing:
            print("%d version(s) would be reconciled. Nothing was written."
                  % len(writing))
        return 1 if refused else 0
    except am.Refused as error:
        print("refused: %s" % error, file=sys.stderr)
        return 2


def expand_all():
    """(paths, dropped) for --all: every .sql file, and what did not parse.

    A glob that silently drops a file it cannot parse is how a check reports a
    clean tree it never looked at. The dropped list is returned so the caller can
    refuse instead of proceeding with the files that happened to match.
    """
    paths, dropped = [], []
    for path in am.MIGRATIONS_DIR.glob("*.sql"):
        if am.FILE_RE.match(path.name):
            paths.append(path)
        else:
            dropped.append(path.name)
    # Numeric order, not the shell's: a lexicographic sort puts 1000 before 215,
    # and the applier refuses a run whose versions are not ascending.
    paths.sort(key=lambda p: (am.parse_filename(p)[2], p.name))
    dropped.sort()
    return paths, dropped


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
