#!/usr/bin/env python3
"""Refuse a held-file assertion registry that cannot answer for every held file.

`.github/workflows/returns-gap-chain.yml` applies the returns chain to a scratch
database and then certifies it: for every file the run held out, a SQL expression
is evaluated and the run fails when the object it names is not there. The mapping
from file to expression lives in a shell `case` inside the workflow, `registry_obj()`.

Two failures tonight, twenty minutes apart, were both caught first by that loop,
and both at CI, on a head, after a review:

  * 1135 had no entry at all. It was renamed to add a column and the entry stayed
    under the old stem: the old name resolved to nothing, the new name resolved to
    the object, and nothing complained until the chain ran.
  * 1142 had no entry because nobody added one.

The loop's refusal is right and it is late. This is the same question asked of the
tree, with no database and no CI run: for every file the derivation says is held,
is there an entry, and is its expression non-empty? And in the other direction,
does every entry name a file that exists?

THE REQUIRED SET COMES FROM THE DERIVATION, NOT FROM THE DIRECTORY. The workflow's
own comment says the registry is not a second list: the held set is the closure of
the returns roots under DEPENDENCIES.txt, computed by tool/derive_chain_holdout.py.
A check that demanded an entry for every file in supabase/migrations would demand
about nine hundred of them and rebuild the hand-kept list that comment replaced.

A KEY WITH NO FILE IS NOT ALWAYS A DEFECT, which is why there is a pending table
instead of a blanket refusal. At 89c4d196 five keys (1134, 1136, 1137, 1138, 1139)
name files that exist only on a branch, because the commit that added them quotes a
CI run on a tree that had them. A guard that reds that on its first run, for a
reason nobody intends to fix, is a guard people learn to scroll past. So an entry
with no file is allowed only when tool/data/chain_registry_pending.tsv names it,
with the PR that will bring the file and the date the entry was made. The table
fails in both directions: an entry whose file has arrived must be deleted in the
same commit, and an entry older than MAX_PENDING_DAYS with no file fails on its
own. An exemption table that only ever absorbs is where stale keys go to live.

It refuses to pass having examined nothing: zero parsed entries, or fewer entries
than the derivation names, is a failure and not a clean tree, because a reflow of
the YAML that breaks the parse would otherwise report success.

An arm is judged on what the shell would evaluate, not on what the line contains. A comment ends
the line, so `echo "" # to_regclass(...)` names no assertion; and a label that appears twice has no
single meaning, because the shell runs the first arm while a last-wins parse reads the second, so
duplicates are a failure rather than a merge.

Two warnings, neither judgeable without the database: two entries carrying an
identical expression (the signature of a copy-paste), and an entry whose expression
names a different migration number than its own file.

    python3 tool/check_chain_registry.py --self-test
    python3 tool/check_chain_registry.py
"""

import argparse
import datetime
import re
import subprocess
import sys
import tempfile
from pathlib import Path

WORKFLOW = Path(".github/workflows/returns-gap-chain.yml")
PENDING = Path("tool/data/chain_registry_pending.tsv")
DERIVE = Path("tool/derive_chain_holdout.py")
MIGRATIONS = Path("supabase/migrations")

MAX_PENDING_DAYS = 30

LABEL = re.compile(r"^\s+([0-9]{3,4}_[A-Za-z0-9_.-]+\.sql)\)\s*$")
FILENAME_IN_EXPR = re.compile(r"\b([0-9]{3,4})_[A-Za-z0-9_.-]+\.sql\b")


def strip_shell_comment(expr):
    """Cut the line where the shell would stop reading it: an unquoted `#` starting a word.

    A comment is the same defect as an empty string one character to the right. `echo "" # nothing
    here` is a non-empty line that prints nothing, and `echo "x" # to_regclass(...)` is a line whose
    text mentions an object it never evaluates. Both read as a live assertion to anything that only
    strips whitespace, so the comment goes first and the `echo` and the quoting are judged on what
    is left. `#` inside quotes is data and survives; `#` at the start of a word ends the line.
    """
    out = []
    quote = None
    prev = ""
    for ch in expr:
        if quote is not None:
            out.append(ch)
            if ch == quote:
                quote = None
            prev = ch
            continue
        if ch in "'\"":
            quote = ch
            out.append(ch)
            prev = ch
            continue
        if ch == "#" and (prev == "" or prev.isspace() or prev in ";|&()"):
            break
        out.append(ch)
        prev = ch
    return "".join(out)


def assertion_body(expr):
    """What the entry actually says, with the comment, the `echo` and its quoting removed.

    `echo ""` is a non-empty line that prints nothing, and the runtime check fails on an
    empty result. Statically it has to be treated as an entry that names no assertion,
    or a file whose entry was emptied reads as certified.
    """
    text = strip_shell_comment(expr).strip()
    if text.startswith("echo"):
        text = text[4:].strip()
    while len(text) >= 2 and text[0] == text[-1] and text[0] in "'\"":
        text = text[1:-1].strip()
    return text


def parse_registry(text):
    """Return {filename: expression} from the registry_obj() case statement."""
    lines = text.split("\n")
    start = None
    for i, line in enumerate(lines):
        if line.strip().startswith("registry_obj()"):
            start = i
            break
    if start is None:
        raise SystemExit("check_chain_registry: no registry_obj() in %s" % WORKFLOW)

    entries = {}
    order = []
    duplicates = []
    first_line = {}
    i = start
    in_case = False
    while i < len(lines):
        stripped = lines[i].strip()
        if not in_case:
            if stripped.startswith("case "):
                in_case = True
            i += 1
            continue
        if stripped == "esac":
            break
        match = LABEL.match(lines[i])
        if match:
            name = match.group(1)
            body = []
            i += 1
            while i < len(lines) and ";;" not in lines[i]:
                body.append(lines[i].strip())
                i += 1
            if i < len(lines):
                tail = lines[i].strip().split(";;")[0].strip()
                if tail:
                    body.append(tail)
            if name in entries:
                duplicates.append(
                    "%s: labelled twice in registry_obj(), at lines %d and %d. A duplicate label has no "
                    "single meaning - the shell runs the first arm and a parse that keeps the last one "
                    "certifies a body that never executes - so it is a failure and not a merge"
                    % (name, first_line[name], i + 1)
                )
            else:
                first_line[name] = i + 1
            entries[name] = " ".join(part for part in body if part)
            order.append(name)
        i += 1
    return entries, order, duplicates


def derived_set(root, derived_file=None):
    """The files the chain job must certify, from the derivation itself."""
    if derived_file is not None:
        raw = Path(derived_file).read_text(encoding="utf-8")
    else:
        script = root / DERIVE
        if not script.exists():
            raise SystemExit("check_chain_registry: %s is missing; cannot ask the derivation" % DERIVE)
        done = subprocess.run(
            [sys.executable, str(script), "--allow-absent-roots", "--paths-only"],
            cwd=str(root), capture_output=True, text=True,
        )
        if done.returncode != 0:
            raise SystemExit(
                "check_chain_registry: the derivation refused (exit %d):\n%s"
                % (done.returncode, (done.stderr or done.stdout).strip())
            )
        raw = done.stdout
    names = []
    for line in raw.split("\n"):
        line = line.strip()
        if line:
            names.append(line.rsplit("/", 1)[-1])
    return names


def read_pending(root):
    """[(filename, pr, date)] from the pending table; blank lines and # ignored."""
    path = root / PENDING
    if not path.exists():
        return []
    out = []
    for number, line in enumerate(path.read_text(encoding="utf-8").split("\n"), start=1):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        fields = line.split("\t")
        if len(fields) != 3:
            raise SystemExit(
                "check_chain_registry: %s line %d is not filename<TAB>PR<TAB>date" % (PENDING, number)
            )
        name, pr, added = (f.strip() for f in fields)
        try:
            when = datetime.date.fromisoformat(added)
        except ValueError:
            raise SystemExit(
                "check_chain_registry: %s line %d has a date that is not YYYY-MM-DD: %r"
                % (PENDING, number, added)
            )
        out.append((name, pr, when))
    return out


def check(root, derived, today):
    failures = []
    warnings = []
    workflow = root / WORKFLOW
    if not workflow.exists():
        raise SystemExit("check_chain_registry: %s is missing" % WORKFLOW)
    entries, order, duplicates = parse_registry(workflow.read_text(encoding="utf-8"))
    failures.extend(duplicates)

    if not entries:
        failures.append(
            "the registry parsed as empty: zero entries in registry_obj(). A check that "
            "examines nothing must not pass, so this is a failure rather than a clean tree"
        )
    if len(entries) < len(derived):
        failures.append(
            "the registry has %d entries and the derivation names %d held files: fewer entries "
            "than held files means the parse or the registry lost something" % (len(entries), len(derived))
        )

    for name in derived:
        if name not in entries:
            failures.append(
                "%s: held and applied but there is no entry in registry_obj(), so the run would "
                "certify nothing for it" % name
            )
        elif not assertion_body(entries[name]):
            failures.append(
                "%s: the entry exists and names no assertion, which reads as certified and is not" % name
            )

    tree = {p.name for p in (root / MIGRATIONS).glob("*.sql")}
    pending = read_pending(root)
    pending_names = {name for name, _pr, _when in pending}

    for name in order:
        if name in tree:
            continue
        if name not in pending_names:
            failures.append(
                "%s: the entry names a file that is not in %s and is not in %s. Either the file was "
                "renamed (the entry is stale) or the file is not written yet (add the entry to the "
                "pending table with the PR that will bring it)" % (name, MIGRATIONS, PENDING)
            )

    for name, pr, when in pending:
        if name in tree:
            failures.append(
                "%s: listed as pending but the file is in the tree now; delete the entry in the same "
                "commit that brings the file" % name
            )
        if not pr.strip():
            failures.append("%s: the pending entry names no PR, so nothing will ever arrive" % name)
        age = (today - when).days
        if age > MAX_PENDING_DAYS:
            failures.append(
                "%s: pending for %d days with no file, past the %d-day limit; the entry is not "
                "pending any more, it is stale" % (name, age, MAX_PENDING_DAYS)
            )
        if name not in entries:
            warnings.append("%s: pending, but there is no registry entry under that name either" % name)

    seen = {}
    for name in order:
        expr = " ".join(assertion_body(entries[name]).split())
        if not expr:
            continue
        if expr in seen:
            warnings.append(
                "%s and %s carry the same expression (%s): one of them is probably a copy-paste"
                % (seen[expr], name, expr[:70])
            )
        else:
            seen[expr] = name
        own = name.split("_", 1)[0]
        for other in FILENAME_IN_EXPR.findall(expr):
            if other != own:
                warnings.append(
                    "%s names migration %s in its expression; if that is deliberate, say so, and if "
                    "it is not, the assertion belongs to the other file" % (name, other)
                )

    return failures, warnings, len(entries), len(derived), len(pending)


def self_test():
    base_workflow = """jobs:
  chain:
    steps:
      - name: The held-file assertion registry names every gap
        run: |
          registry_obj() {
            case "$1" in
%s
              *)
                echo "" ;;
            esac
          }
"""

    def label(name, expr):
        return '              %s)\n                echo "%s" ;;' % (name, expr)

    def raw(name, body_lines):
        return '              %s)\n%s ;;' % (name, "\n".join("                " + line for line in body_lines))

    cases = []

    def case(name, labels, tree, derived, pending, expect_code, expect_text):
        cases.append((name, labels, tree, derived, pending, expect_code, expect_text))

    ok_labels = [label("984_a.sql", "to_regclass('public.x')"),
                 label("985_b.sql", "to_regprocedure('public.y()')")]
    case("clean tree passes", ok_labels, ["984_a.sql", "985_b.sql"], ["984_a.sql", "985_b.sql"],
         [], 0, "every held file has a non-empty assertion")

    case("a held file with no entry fails",
         [label("984_a.sql", "to_regclass('public.x')")],
         ["984_a.sql", "985_b.sql"], ["984_a.sql", "985_b.sql"],
         [], 1, "985_b.sql: held and applied but there is no entry")

    case("an entry naming a missing file fails",
         ok_labels + [label("1134_c.sql", "to_regclass('public.z')")],
         ["984_a.sql", "985_b.sql"], ["984_a.sql", "985_b.sql"],
         [], 1, "1134_c.sql: the entry names a file that is not in")

    case("a pending entry with no file passes",
         ok_labels + [label("1134_c.sql", "to_regclass('public.z')")],
         ["984_a.sql", "985_b.sql"], ["984_a.sql", "985_b.sql"],
         [("1134_c.sql", "#1251", "2026-12-08")], 0, "1 pending")

    case("a pending entry whose file arrived fails",
         ok_labels + [label("1134_c.sql", "to_regclass('public.z')")],
         ["984_a.sql", "985_b.sql", "1134_c.sql"], ["984_a.sql", "985_b.sql"],
         [("1134_c.sql", "#1251", "2026-12-08")], 1, "delete the entry in the same commit")

    case("a pending entry past the age limit fails",
         ok_labels + [label("1134_c.sql", "to_regclass('public.z')")],
         ["984_a.sql", "985_b.sql"], ["984_a.sql", "985_b.sql"],
         [("1134_c.sql", "#1251", "2026-10-01")], 1, "past the 30-day limit")

    case("a pending entry with no PR fails",
         ok_labels + [label("1134_c.sql", "to_regclass('public.z')")],
         ["984_a.sql", "985_b.sql"], ["984_a.sql", "985_b.sql"],
         [("1134_c.sql", "", "2026-12-08")], 1, "names no PR")

    case("an entry that names no assertion fails",
         [label("984_a.sql", "to_regclass('public.x')"), label("985_b.sql", "")],
         ["984_a.sql", "985_b.sql"], ["984_a.sql", "985_b.sql"],
         [], 1, "names no assertion")

    case("an arm emptied by a shell comment fails",
         [label("984_a.sql", "to_regclass('public.x')"),
          raw("985_b.sql", ['echo "" # to_regclass(\'public.y()\')'])],
         ["984_a.sql", "985_b.sql"], ["984_a.sql", "985_b.sql"],
         [], 1, "985_b.sql: the entry exists and names no assertion")

    case("the same label twice fails instead of keeping the last body",
         [label("984_a.sql", "to_regclass('public.x')"),
          raw("985_b.sql", ['echo ""']),
          raw("985_b.sql", ['echo "to_regclass(\'public.y()\')"'])],
         ["984_a.sql", "985_b.sql"], ["984_a.sql", "985_b.sql"],
         [], 1, "985_b.sql: labelled twice in registry_obj()")

    case("an unparseable registry fails rather than passing",
         [], ["984_a.sql"], ["984_a.sql"], [], 1, "parsed as empty")

    case("a copy-pasted expression warns and passes",
         [label("984_a.sql", "to_regclass('public.x')"),
          label("985_b.sql", "to_regclass('public.x')")],
         ["984_a.sql", "985_b.sql"], ["984_a.sql", "985_b.sql"],
         [], 0, "carry the same expression")

    case("an expression naming another migration warns and passes",
         [label("984_a.sql", "case when position('985_b.sql' in '') > 0 then 'x' end"),
          label("985_b.sql", "to_regclass('public.x')")],
         ["984_a.sql", "985_b.sql"], ["984_a.sql", "985_b.sql"],
         [], 0, "names migration 985 in its expression")

    failures = 0
    for name, labels, tree, derived, pending, expect_code, expect_text in cases:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / WORKFLOW).parent.mkdir(parents=True, exist_ok=True)
            (root / WORKFLOW).write_text(base_workflow % "\n".join(labels), encoding="utf-8")
            (root / MIGRATIONS).mkdir(parents=True, exist_ok=True)
            for f in tree:
                (root / MIGRATIONS / f).write_text("-- x\n", encoding="utf-8")
            (root / PENDING).parent.mkdir(parents=True, exist_ok=True)
            rows = ["# filename\tPR\tdate added"] + ["\t".join(p) for p in pending]
            (root / PENDING).write_text("\n".join(rows) + "\n", encoding="utf-8")
            derived_file = root / "derived.txt"
            derived_file.write_text("\n".join("supabase/migrations/" + d for d in derived) + "\n",
                                    encoding="utf-8")
            done = subprocess.run(
                [sys.executable, str(Path(__file__).resolve()), "--repo-root", str(root),
                 "--derived-file", str(derived_file), "--today", "2026-12-08"],
                capture_output=True, text=True,
            )
            blob = done.stdout + done.stderr
            good = done.returncode == expect_code and expect_text in blob
            if not good:
                failures += 1
                print("self-test %s: FAILED (expected exit %d and %r, got exit %d)"
                      % (name, expect_code, expect_text, done.returncode))
                print(blob.strip())
            else:
                print("self-test %s: ok" % name)
    print("self-test: %d of %d cases wrong" % (failures, len(cases)) if failures
          else "self-test: %d cases ok" % len(cases))
    return 1 if failures else 0


def main():
    parser = argparse.ArgumentParser(description="Check the chain's held-file assertion registry.")
    parser.add_argument("--repo-root", default=None)
    parser.add_argument("--derived-file", default=None,
                        help="read the required set from a file instead of running the derivation")
    parser.add_argument("--today", default=None, help="YYYY-MM-DD, for the pending age limit")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()

    if args.self_test:
        return self_test()

    root = Path(args.repo_root).resolve() if args.repo_root else Path(__file__).resolve().parent.parent
    today = datetime.date.fromisoformat(args.today) if args.today else datetime.date.today()
    derived = derived_set(root, args.derived_file)
    failures, warnings, entries, held, pending = check(root, derived, today)

    for warning in warnings:
        print("WARN  " + warning)
    for failure in failures:
        print("FAIL  " + failure)
    if failures:
        print("check_chain_registry: %d failure(s), %d warning(s); %d held file(s) derived, %d entries, "
              "%d pending" % (len(failures), len(warnings), held, entries, pending))
        return 1
    print("check_chain_registry: %d held file(s) derived, %d entries, %d pending; every held file has a "
          "non-empty assertion and every entry names a file%s"
          % (held, entries, pending, "" if not warnings else " (%d warning(s))" % len(warnings)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
