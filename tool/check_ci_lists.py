#!/usr/bin/env python3
"""CI list guard: a list that other people fold into must not drift silently.

Two shapes, and they fail for the same reason - a list several people append to
by hand, with nothing checking the result:

  * a bash array inside a workflow (`.github/workflows/*.yml`). Folds append a
    line to these. The admin audit folded master four times in one night and
    appended its pgTAP line to the same array each time; the file ended up
    listing that test four times. Harmless in effect - it would have run four
    times - but nothing in CI would have said a word.
  * the rollback gate in tool/check_rollback_coverage.py. That file used to hold
    an opt-in ENFORCED list, and this guard checked it for duplicates and for a
    line dropped against the base branch. It now gates every migration by
    default and keeps an EXEMPT dict whose entries carry their reasons, so the
    guard checks that shape instead: gated_stems() exists, every exemption
    carries a reason, and the list fits under EXEMPT_CEILING. A file that still
    has an ENFORCED list is read the old way, which is how the base branch is
    compared.

It also closes the other direction of the rollback gate: a migration that was
gated on the base branch and is not gated any more. That is the 749 failure in
its cheapest form - the rollback is there, it parses, it is no longer checked,
and it leaves a cron job pointing at a dropped function. The comparison is
between the two effective gated sets, not between an old list and a new policy:
the base ref is checked out into a detached worktree and its own
tool/check_rollback_coverage.py is asked which migrations it gates. Reading an
ENFORCED list off the base only answers that while the base is on the opt-in
policy; once the base gates by default and carries EXEMPT entries, a new
exemption on this branch removes a migration from the gate and an empty
comparison set says nothing about it.

The guard reports:
  * a name assigned as an array more than once in one workflow file, and
  * any entry listed twice in the same array, with both line numbers.

It does not care what the entries are, so it survives the arrays being renamed
or replaced - #720 drops the hand-written files= array for a glob and adds
quarantine= and exclusions= in its place, and this check reads whichever arrays
the file has.
"""

import argparse
import ast
import importlib.util
import shlex
import shutil
import subprocess
import re
import sys
import tempfile
from pathlib import Path

ARRAY_START = re.compile(r"^(\s*)([A-Za-z_][A-Za-z0-9_]*)=\((.*)$")


def strip_shell_comment(text):
    """Drop a trailing # comment that bash would treat as one.

    Inside double quotes a backslash escapes the next character, so `"a\" # b"`
    is one entry containing a quote and a hash, not a string that ends at the
    escaped quote followed by a comment. Reading it the second way truncated the
    rest of the line and hid every entry on it.
    """
    out = []
    quote = None
    i = 0
    while i < len(text):
        ch = text[i]
        if quote == '"' and ch == "\\" and i + 1 < len(text):
            out.append(ch)
            out.append(text[i + 1])
            i += 2
            continue
        if quote:
            if ch == quote:
                quote = None
        elif ch in ("'", '"'):
            quote = ch
        elif ch == "#" and (i == 0 or text[i - 1].isspace()):
            break
        out.append(ch)
        i += 1
    return "".join(out)


def split_words(line):
    """Shell-style word split, so a quoted entry with spaces stays one entry."""
    try:
        return shlex.split(line, comments=False, posix=True)
    except ValueError:
        return line.split()


def split_array_line(body):
    """Split one line of an array body into (words, closed).

    `closed` says whether the array's closing parenthesis is on this line. It is
    found by scanning rather than by looking for a trailing ")", because a
    quoted entry can contain one: "a)" is an entry, not the terminator. Getting
    that wrong either ate the paren and swallowed the rest of the file, or left
    the last entry of the array unread.
    """
    quote = None
    close_at = None
    i = 0
    while i < len(body):
        ch = body[i]
        if quote != "'" and ch == "\\" and i + 1 < len(body):
            # A backslash escapes the next character outside quotes and inside
            # double quotes, so an escaped paren is an entry character and not
            # the terminator. Inside single quotes it is a literal character:
            # 'a\\' is an entry ending in a backslash, and skipping the closing
            # quote there left the string open, so the array's closing paren was
            # read as text and every entry after it went unread.
            i += 2
            continue
        if quote:
            if ch == quote:
                quote = None
        elif ch in ("'", '"'):
            quote = ch
        elif ch == ")":
            close_at = i
        i += 1
    if close_at is None:
        return split_words(body), False
    return split_words(body[:close_at]), True


def parse_arrays(text):
    """Return ({name: [(line, [entry, ...]), ...]}, [unterminated start lines])."""
    found = {}
    unterminated = []
    lines = text.splitlines()
    i = 0
    while i < len(lines):
        m = ARRAY_START.match(lines[i])
        if not m:
            i += 1
            continue
        name = m.group(2)
        line_no = i + 1
        entries = []
        closed = False
        # Entries on the opening line: `files=(a.sql` and `files=(a.sql b.sql)`
        # both put real entries there, and skipping them undercounted the list.
        rest = strip_shell_comment(m.group(3)).strip()
        if rest:
            words, closed = split_array_line(rest)
            entries.extend(words)
        i += 1
        while not closed and i < len(lines):
            body = strip_shell_comment(lines[i]).strip()
            if not body:
                i += 1
                continue
            if body == ")":
                closed = True
            else:
                words, closed = split_array_line(body)
                entries.extend(words)
            i += 1
        if not closed:
            # An array that never closes swallowed the rest of the file, and the
            # checks below then reported the arrays they did read as if that were
            # all of them. A guard that cannot tell "nothing to check" from "the
            # check stopped early" has to say so.
            unterminated.append(line_no)
        found.setdefault(name, []).append((line_no, entries))
    return found, unterminated


def duplicates(entries):
    """Return {entry: [index, ...]} for entries appearing more than once."""
    seen = {}
    for index, entry in enumerate(entries):
        seen.setdefault(entry, []).append(index)
    return {k: v for k, v in seen.items() if len(v) > 1}


def check_workflow(path, out=sys.stdout):
    text = Path(path).read_text(encoding="utf-8")
    arrays, unterminated = parse_arrays(text)
    problems = 0
    for line_no in unterminated:
        print(
            "%s:%d: an array is never closed, so every entry after this line was "
            "read as part of it and nothing below was checked" % (path, line_no),
            file=out,
        )
        problems += 1
    for name in sorted(arrays):
        blocks = arrays[name]
        if len(blocks) > 1:
            where = ", ".join(str(line) for line, _ in blocks)
            print(
                "%s: array %s= is assigned %d times (lines %s)"
                % (path, name, len(blocks), where),
                file=out,
            )
            problems += 1
        for line_no, entries in blocks:
            for entry, indexes in sorted(duplicates(entries).items()):
                print(
                    "%s:%d: array %s= lists %s twice (entries %s)"
                    % (
                        path,
                        line_no,
                        name,
                        entry,
                        ", ".join(str(i + 1) for i in indexes),
                    ),
                    file=out,
                )
                problems += 1
    return problems


def enforced_assignments(tree):
    """Every top-level ENFORCED assignment, in source order."""
    return [
        node
        for node in tree.body
        if isinstance(node, ast.Assign)
        and any(isinstance(t, ast.Name) and t.id == "ENFORCED" for t in node.targets)
    ]


def enforced_items(node):
    """The literal strings of one ENFORCED assignment, or None if not a literal."""
    try:
        return [str(ast.literal_eval(elt)) for elt in node.value.elts]
    except (AttributeError, ValueError):
        return None


def effective_enforced(tree):
    """ENFORCED as Python runs it, and the changes this cannot follow.

    Returns (items, problems). `items` is the list Python ends up with - the
    assignments and every `+=` extension, in source order - or None when it
    cannot be read statically.

    This has to match what the coverage check sees. That check imports the
    module, so it enforces the list Python builds; a reader that stopped at the
    last plain assignment would compare a shorter list against the base branch
    and call the difference a dropped enforcement. Anything that changes the
    name in a way this cannot follow is a problem rather than something to skip
    quietly.
    """
    items = None
    problems = []
    for node in tree.body:
        is_assign = isinstance(node, ast.Assign) and any(
            isinstance(t, ast.Name) and t.id == "ENFORCED" for t in node.targets
        )
        is_augment = (
            isinstance(node, ast.AugAssign)
            and isinstance(node.target, ast.Name)
            and node.target.id == "ENFORCED"
        )
        if is_assign:
            values = enforced_items(node)
            if values is None:
                problems.append(
                    "ENFORCED is not a literal list of strings (line %d)" % node.lineno
                )
                items = None
                continue
            items = list(values)
            continue
        if is_augment:
            values = enforced_items(node)
            if items is None or not isinstance(node.op, ast.Add) or values is None:
                problems.append(
                    "ENFORCED is changed at line %d in a way this check cannot read "
                    "as a list of strings" % node.lineno
                )
                items = None
                continue
            items.extend(values)
            continue
        if (
            isinstance(node, ast.Expr)
            and isinstance(node.value, ast.Call)
            and isinstance(node.value.func, ast.Attribute)
            and isinstance(node.value.func.value, ast.Name)
            and node.value.func.value.id == "ENFORCED"
        ):
            problems.append(
                "ENFORCED is changed by .%s() at line %d; the coverage check "
                "imports the module and enforces that change, so this reader "
                "would compare a different list - write ENFORCED as literal "
                "assignments or +=" % (node.value.func.attr, node.lineno)
            )
            items = None
    return items, problems


def check_exempt_entry(stem, value, out=sys.stdout, path="?"):
    """One EXEMPT entry: a reason, and the exact gaps it excuses.

    An entry that excused a whole migration would let a second, unrelated gap in
    the same file pass under the first one's reason, so the gaps are part of the
    shape this guard checks.
    """
    if not isinstance(value, ast.Dict):
        print("%s: the EXEMPT entry %r is not a dict with a reason and its gaps"
              % (path, stem), file=out)
        return 1
    fields = {getattr(k, "value", None): v for k, v in zip(value.keys, value.values)}
    problems = 0
    reason = fields.get("reason")
    if not (isinstance(reason, ast.Constant) and isinstance(reason.value, str)
            and reason.value.strip()):
        print("%s: the EXEMPT entry %r carries no reason" % (path, stem), file=out)
        problems += 1
    gaps = fields.get("gaps")
    if not (isinstance(gaps, ast.List) and gaps.elts):
        print("%s: the EXEMPT entry %r names no gaps, so it excuses the whole "
              "migration" % (path, stem), file=out)
        problems += 1
    else:
        for element in gaps.elts:
            if not (isinstance(element, ast.Constant) and isinstance(element.value, str)
                    and element.value.strip()):
                print("%s: the EXEMPT entry %r has a gap that is not a "
                      "non-empty string" % (path, stem), file=out)
                problems += 1
    return problems


def check_gate_shape(path, tree, out=sys.stdout):
    """The inverted gate: gated_stems(), EXEMPT with reasons, EXEMPT_CEILING.

    A gate whose exemptions are silent is the same defect as an opt-in list: it
    reads as coverage. Every exemption has to say why it is there, and the list
    has to fit under a ceiling that only goes down.
    """
    problems = 0
    functions = {n.name for n in tree.body if isinstance(n, ast.FunctionDef)}
    if "gated_stems" not in functions:
        print("%s: no ENFORCED list and no gated_stems(); the gate cannot be read"
              % path, file=out)
        return 1
    ceiling = None
    exempt_count = 0
    for node in tree.body:
        if not (isinstance(node, ast.Assign) and len(node.targets) == 1
                and isinstance(node.targets[0], ast.Name)):
            continue
        name = node.targets[0].id
        if name == "EXEMPT_CEILING":
            try:
                ceiling = ast.literal_eval(node.value)
            except ValueError:
                ceiling = None
        elif name == "EXEMPT" and isinstance(node.value, ast.Dict):
            exempt_count = len(node.value.keys)
            for key, value in zip(node.value.keys, node.value.values):
                problems += check_exempt_entry(
                    getattr(key, "value", "?"), value, out=out, path=path)
    if not isinstance(ceiling, int):
        print("%s: EXEMPT_CEILING is not a literal int, so the exemption list "
              "cannot be held to it" % path, file=out)
        problems += 1
    elif exempt_count > ceiling:
        print("%s: EXEMPT has %d entries but EXEMPT_CEILING is %d; delete a fixed "
              "entry and lower the ceiling in the same commit"
              % (path, exempt_count, ceiling), file=out)
        problems += 1
    return problems


def gate_stems(path, out=sys.stdout):
    """The migrations the rollback gate covers on this branch, or None."""
    if not Path(path).exists():
        print("%s: the rollback gate file is missing" % path, file=out)
        return None
    tree = ast.parse(Path(path).read_text(encoding="utf-8"))
    if enforced_assignments(tree):
        return enforced_stems(path, out=out)
    try:
        spec = importlib.util.spec_from_file_location("_rollback_coverage", path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        gated = module.gated_stems()
    except Exception as exc:  # a gate that cannot be read is not a pass
        print("%s: gated_stems() could not be read (%s)" % (path, exc), file=out)
        return None
    return set(gated)


def base_has_enforced(base_ref, path):
    """True/False for an ENFORCED list on base_ref, None when unreadable."""
    try:
        source = subprocess.run(
            ["git", "show", "%s:%s" % (base_ref, path)],
            capture_output=True, text=True, check=True,
        ).stdout
    except (OSError, subprocess.CalledProcessError):
        return None
    try:
        return bool(enforced_assignments(ast.parse(source)))
    except SyntaxError:
        return None


def check_enforced(path, out=sys.stdout):
    """One ENFORCED, with no duplicate entries (a plain list of strings)."""
    source = Path(path).read_text(encoding="utf-8")
    tree = ast.parse(source)
    nodes = enforced_assignments(tree)
    if not nodes:
        # The inverted shape: no opt-in list, every migration gated, exemptions
        # carrying their reasons. Check that shape rather than failing for the
        # list that was deliberately removed.
        return check_gate_shape(path, tree, out=out)
    problems = 0
    if len(nodes) > 1:
        # Python runs the last assignment, so the rollback check would read a
        # list that never runs while the effective one went unchecked. Same
        # shape as a check anchored on a label another change renamed.
        print(
            "%s: ENFORCED is assigned %d times (lines %s); Python runs the last "
            "one, so the check would read a list that does not run"
            % (path, len(nodes), ", ".join(str(n.lineno) for n in nodes)),
            file=out,
        )
        problems += 1
    items, unreadable = effective_enforced(tree)
    for problem in unreadable:
        print("%s: %s" % (path, problem), file=out)
    problems += len(unreadable)
    if items is None:
        if not unreadable:
            print("%s: ENFORCED is not a literal list of strings" % path, file=out)
            problems += 1
        return problems
    for entry, indexes in sorted(duplicates(items).items()):
        print(
            "%s:%d: ENFORCED lists %s twice (entries %s)"
            % (path, nodes[-1].lineno, entry, ", ".join(str(i + 1) for i in indexes)),
            file=out,
        )
        problems += 1
    return problems


def rollback_reverse_issues(on_disk, enforced, base_enforced):
    """Compare the rollback list against the base branch.

    Returns (problems, stats). A problem is a dropped enforcement or an ENFORCED
    entry with no rollback file on disk. Adding a rollback without enforcing it
    is not a problem here; it shows up in stats.
    """
    problems = []
    for stem in sorted(base_enforced - enforced):
        problems.append(
            "%s was enforced on the base branch and is not enforced here - a "
            "rollback that nothing checks is how 749 shipped a rollback that "
            "left a cron job pointing at a dropped function" % stem
        )
    for stem in sorted(enforced - on_disk):
        problems.append("ENFORCED names %s but there is no rollback file for it" % stem)
    stats = {
        "on_disk": len(on_disk),
        "enforced": len(on_disk & enforced),
        "unenforced": len(on_disk - enforced),
        "base_enforced": len(base_enforced),
    }
    return problems, stats


def base_gate_stems(base_ref, path, out=sys.stdout):
    """The base branch's effective gated set, asked of the base's own checker.

    A detached worktree of base_ref, and its tool/check_rollback_coverage.py run
    against its own tree. Returns None when that cannot be done; the caller fails
    on None, because a comparison that could not run must not report that it
    passed. An old base whose checker has no gated_stems() returns None too, and
    the ENFORCED comparison answers it instead.
    """
    tmp = tempfile.mkdtemp(prefix="base-gate-")
    try:
        added = subprocess.run(
            ["git", "worktree", "add", "--detach", tmp, base_ref],
            capture_output=True, text=True,
        )
        if added.returncode != 0:
            print("%s: could not check out %s to read its gate (%s)"
                  % (path, base_ref, (added.stderr or "").strip()), file=out)
            return None
        module_path = Path(tmp) / path
        if not module_path.exists():
            return None
        spec = importlib.util.spec_from_file_location("_base_rollback_coverage", module_path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        if not hasattr(module, "gated_stems"):
            return None
        module.MIG = Path(tmp) / "supabase" / "migrations"
        module.RB = Path(tmp) / "supabase" / "rollback"
        return set(module.gated_stems())
    except Exception as exc:  # a gate that cannot be read is not a pass
        print("%s: %s's gate could not be read (%s)" % (path, base_ref, exc), file=out)
        return None
    finally:
        subprocess.run(["git", "worktree", "remove", "--force", tmp],
                       capture_output=True)
        shutil.rmtree(tmp, ignore_errors=True)


def scope_from_module(module):
    """An exemption scope from a checker module, with or without the helper.

    A base written before exemption_scope() existed still has EXEMPT, and its scope
    is what that table says. Reading it here rather than giving up is what lets the
    widening check run across the commit that introduced the helper.
    """
    if hasattr(module, "exemption_scope"):
        return module.exemption_scope()
    exempt = getattr(module, "EXEMPT", None)
    if not isinstance(exempt, dict):
        return None
    key = getattr(module, "scope_key", lambda text: re.sub(r"\s*\([^()]*\)", "", text))
    scope = {}
    for stem, entry in exempt.items():
        keys = {key(text) for text in entry.get("gaps", ())}
        for kind, digests in (entry.get("unreadable_execute") or {}).items():
            for digest in digests:
                keys.add("%s:%s" % (kind, digest))
        scope[stem] = keys
    return scope


def base_exemption_scope(base_ref, path, out=sys.stdout):
    """The base branch's exemption scope, read from the base's own checker.

    None when it cannot be read: a comparison that did not run must not report
    that it passed.
    """
    tmp = tempfile.mkdtemp(prefix="base-scope-")
    try:
        added = subprocess.run(
            ["git", "worktree", "add", "--detach", tmp, base_ref],
            capture_output=True, text=True,
        )
        if added.returncode != 0:
            print("%s: could not check out %s to read its exemptions (%s)"
                  % (path, base_ref, (added.stderr or "").strip()), file=out)
            return None
        module_path = Path(tmp) / path
        if not module_path.exists():
            return None
        spec = importlib.util.spec_from_file_location("_base_scope", module_path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return scope_from_module(module)
    except Exception as exc:  # a scope that cannot be read is not a pass
        print("%s: %s's exemption scope could not be read (%s)"
              % (path, base_ref, exc), file=out)
        return None
    finally:
        subprocess.run(["git", "worktree", "remove", "--force", tmp],
                       capture_output=True)
        shutil.rmtree(tmp, ignore_errors=True)


def head_exemption_scope(path, out=sys.stdout):
    """This branch's exemption scope, or None when the checker cannot be read."""
    try:
        spec = importlib.util.spec_from_file_location("_head_scope", path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return scope_from_module(module)
    except Exception as exc:
        print("%s: this branch's exemption scope could not be read (%s)"
              % (path, exc), file=out)
        return None


def check_rollback_reverse(rollback_dir, enforced_path, base_ref, out=sys.stdout):
    enforced = gate_stems(enforced_path, out=out)
    if enforced is None:
        return 1
    on_disk = {
        p.name[: -len("_rollback.sql")]
        for p in Path(rollback_dir).glob("*_rollback.sql")
    }
    base_enforced = enforced_stems_from_git(base_ref, enforced_path, out=out)
    problems = []
    if base_enforced is not None:
        # The base still carries the opt-in list, so its own gate is that list.
        reverse_problems, stats = rollback_reverse_issues(on_disk, enforced, base_enforced)
        problems.extend(reverse_problems)
    else:
        if base_has_enforced(base_ref, enforced_path) is False:
            # The base gates under the default policy, so its gate has to be read
            # from its own checker rather than from a list that no longer exists.
            base_gated = base_gate_stems(base_ref, enforced_path, out=out)
            if base_gated is None:
                problems.append(
                    "could not read the gate %s runs on %s, so the dropped-line "
                    "check could not run - fetch the base branch "
                    "(actions/checkout with fetch-depth: 0) or pass the PR's own "
                    "--base-ref" % (enforced_path, base_ref)
                )
                base_gated = set()
        else:
            problems.append(
                "could not read %s from %s, so the dropped-line check could not "
                "run - fetch the base branch (actions/checkout with "
                "fetch-depth: 0) or pass the PR's own --base-ref"
                % (enforced_path, base_ref)
            )
            base_gated = set()
        for stem in sorted(base_gated - enforced):
            problems.append(
                "%s was gated on %s and is not gated here - an exemption added on "
                "this branch removed a rollback from the gate" % (stem, base_ref)
            )
        # A gated migration with no rollback file is the gap the coverage checker
        # reports for a migration at or above PRE_RULE. The opt-in branch has always
        # said so; the default branch did not, so a stem that stayed gated while its
        # rollback file went away passed this check and failed only the other one.
        for stem in sorted(enforced - on_disk):
            problems.append(
                "%s is gated but there is no rollback file for it" % stem)
        # Membership is not scope: an entry that keeps its migration gated can still
        # grow the gaps it excuses, and on the base that entry is already outside the
        # compared set because its own gaps put it there.
        base_scope = base_exemption_scope(base_ref, enforced_path, out=out)
        head_scope = head_exemption_scope(enforced_path, out=out)
        if base_scope is None or head_scope is None:
            problems.append(
                "could not read the exemption scope on %s or on this branch, so the "
                "exemption-widening check could not run - fetch the base branch or "
                "pass the PR's own --base-ref" % base_ref)
        else:
            for stem in sorted(set(base_scope) & set(head_scope)):
                for key in sorted(head_scope[stem] - base_scope[stem]):
                    problems.append(
                        "%s's exemption on this branch excuses %r, which it does not "
                        "excuse on %s - an exemption that widens while the base still "
                        "agrees is a gate that no longer means anything"
                        % (stem, key, base_ref))
        stats = {
            "on_disk": len(on_disk),
            "enforced": len(on_disk & enforced),
            "unenforced": len(on_disk - enforced),
            "base_enforced": len(base_gated),
        }
    for problem in problems:
        print("rollback list: %s" % problem, file=out)
    print(
        "rollback gate: %d rollback(s) on disk, %d gated, %d gated by nothing "
        "(base %s gated %d)"
        % (stats["on_disk"], stats["enforced"], stats["unenforced"], base_ref,
           stats["base_enforced"]),
        file=out,
    )
    return len(problems)


def enforced_stems_from_git(base_ref, path, out=sys.stdout):
    """ENFORCED as it stands on base_ref, or None when the ref is not available."""
    try:
        source = subprocess.run(
            ["git", "show", "%s:%s" % (base_ref, path)],
            capture_output=True, text=True, check=True,
        ).stdout
    except (OSError, subprocess.CalledProcessError):
        return None
    try:
        tree = ast.parse(source)
    except SyntaxError:
        return None
    if not enforced_assignments(tree):
        return None
    items, problems = effective_enforced(tree)
    return None if problems or items is None else set(items)


def enforced_stems(path, out=sys.stdout):
    """Return the set of stems in ENFORCED, or None if the list cannot be read."""
    if not Path(path).exists():
        print("%s: no ENFORCED list found" % path, file=out)
        return None
    tree = ast.parse(Path(path).read_text(encoding="utf-8"))
    if not enforced_assignments(tree):
        print("%s: no ENFORCED list found" % path, file=out)
        return None
    items, problems = effective_enforced(tree)
    for problem in problems:
        print("%s: %s" % (path, problem), file=out)
    if problems or items is None:
        return None
    return set(items)


def run(workflow_dir=".github/workflows", enforced="tool/check_rollback_coverage.py",
        rollback_dir="supabase/rollback", base_ref="origin/master",
        out=sys.stdout):
    problems = 0
    files = sorted(Path(workflow_dir).glob("*.yml")) + sorted(
        Path(workflow_dir).glob("*.yaml")
    )
    for path in files:
        problems += check_workflow(path, out=out)
    if Path(enforced).exists():
        problems += check_enforced(enforced, out=out)
    if Path(rollback_dir).exists():
        problems += check_rollback_reverse(rollback_dir, enforced, base_ref, out=out)
    else:
        # Skipping the check and printing ok is the shape this guard exists to
        # end, and a missing directory is exactly what a bad checkout looks like.
        print(
            "%s: the rollback directory is missing, so the rollback checks did "
            "not run. That is not a pass - check the checkout." % rollback_dir,
            file=out,
        )
        problems += 1
    if problems:
        print(
            "\nA list several people fold into by hand drifts: the same line gets "
            "appended twice, or the line next to it gets dropped. Fix the list, "
            "not the check.",
            file=out,
        )
        return 1
    print(
        "ci list guard: ok, %d workflow file(s), no array assigned twice and no "
        "duplicate entries" % len(files),
        file=out,
    )
    return 0


def self_test():
    cases = [
        ("clean array", ["x=(", "  a", "  b", ")"], 0),
        ("one duplicate", ["x=(", "  a", "  b", "  a", ")"], 1),
        ("assigned twice", ["x=(", "  a", ")", "x=(", "  b", ")"], 1),
        ("empty arrays are fine", ["x=()", "y=()"], 0),
        ("comment lines are ignored", ["x=(", "  # a", "  a", ")"], 0),
        ("trailing comment ignored", ["x=(", "  a  # a", ")"], 0),
        ("quoted hash is an entry", ["x=(", '  "a#b"', ")"], 0),
        ("three duplicates are three", ["x=(", "  a", "  a", "  a", ")"], 1),
        # A list several people fold into by hand does not always put one entry
        # per line: the opening line can carry entries, the closing paren can
        # sit on the last entry, and an escaped quote must not turn the rest of
        # the line into a comment. Each of these used to hide a duplicate.
        ("entry on the opening line of a multiline array", ["x=(a", "  a", ")"], 1),
        ("duplicate on the closing line", ["x=(", "  a", "  a)"], 1),
        ("escaped quote keeps the rest of the line",
         ["x=(", '  "a\\" # b" dup dup', ")"], 1),
        ("an escaped paren does not end the array", ["x=(", "  \\) dup dup", ")"], 1),
        # Inside single quotes a backslash is a literal character. Skipping the
        # character after it swallowed the closing quote, so the paren was read
        # as text and the entries after it - including this duplicate - went
        # unread.
        ("a backslash in single quotes does not escape the closing quote",
         ["x=(", "  'a\\' b b)"], 1),
        # An array that never closes eats the rest of the file. Reporting the
        # arrays it did read as if that were all of them is the shape this guard
        # exists to end.
        ("an array that never closes is a problem", ["x=(", "  a"], 1),
    ]
    failures = 0
    for label, lines, expected in cases:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "ci.yml"
            path.write_text("\n".join(lines) + "\n", encoding="utf-8")
            got = check_workflow(path, out=open("/dev/null", "w"))
        if got != expected:
            failures += 1
        print("self-test %s: %s (expected %d, got %d)"
              % ("ok" if got == expected else "FAIL", label, expected, got))
    # ENFORCED: a literal list, a duplicate in it, and a missing list.
    enforced_cases = [
        ("clean ENFORCED", 'ENFORCED = [\n    "a",\n    "b",\n]\n', 0),
        ("duplicate ENFORCED", 'ENFORCED = [\n    "a",\n    "a",\n]\n', 1),
        ("missing ENFORCED", 'OTHER = []\n', 1),
        # Python runs the last assignment. A second ENFORCED is a problem in its
        # own right: the rollback check would read the list that does not run.
        ("ENFORCED assigned twice",
         'ENFORCED = [\n    "a",\n]\nENFORCED = [\n    "b",\n    "b",\n]\n', 2),
        # Python builds one list from the assignment and every +=. The coverage
        # check imports the module and enforces that list; a reader that stopped
        # at the assignment would compare a shorter list and call the difference
        # a dropped enforcement.
        ("ENFORCED extended with += is one list",
         'ENFORCED = [\n    "a",\n]\nENFORCED += [\n    "b",\n    "b",\n]\n', 1),
        ("ENFORCED changed by a method call cannot be read",
         'ENFORCED = ["a"]\nENFORCED.append("b")\n', 1),
        # The inverted gate: no opt-in list, exemptions that carry a reason, and
        # a ceiling the list has to fit under.
        ("inverted gate with a reasoned, gap-scoped exemption",
         'EXEMPT = {"a": {"reason": "kept on purpose", "gaps": ["table t is '
         'created and never dropped"]}}\nEXEMPT_CEILING = 3\n'
         'def gated_stems():\n    return {"b"}\n', 0),
        ("an exemption with no reason is a problem",
         'EXEMPT = {"a": {"reason": "", "gaps": ["table t is created and never '
         'dropped"]}}\nEXEMPT_CEILING = 3\n'
         'def gated_stems():\n    return set()\n', 1),
        ("an exemption that names no gaps excuses the whole migration",
         'EXEMPT = {"a": {"reason": "kept on purpose", "gaps": []}}\n'
         'EXEMPT_CEILING = 3\n'
         'def gated_stems():\n    return set()\n', 1),
        ("an exemption list over the ceiling is a problem",
         'EXEMPT = {"a": {"reason": "kept on purpose", "gaps": ["x"]}}\n'
         'EXEMPT_CEILING = 0\n'
         'def gated_stems():\n    return set()\n', 1),
    ]
    for label, source, expected in enforced_cases:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "tool.py"
            path.write_text(source, encoding="utf-8")
            got = check_enforced(path, out=open("/dev/null", "w"))
        if got != expected:
            failures += 1
        print("self-test %s: %s (expected %d, got %d)"
              % ("ok" if got == expected else "FAIL", label, expected, got))
    reverse_cases = [
        ("dropped enforcement", {"a"}, {"a", "b"}, {"a", "b"}, 1),
        ("new rollback not enforced is allowed", {"a", "b"}, {"a"}, {"a"}, 0),
        ("enforced entry with no rollback file", {"a"}, {"a", "b"}, {"a"}, 1),
        ("unchanged", {"a", "b"}, {"a", "b"}, {"a", "b"}, 0),
        ("newly enforced is fine", {"a", "b"}, {"a", "b"}, {"a"}, 0),
    ]
    for label, on_disk, enforced, base_enforced, expected in reverse_cases:
        problems, _stats = rollback_reverse_issues(on_disk, enforced, base_enforced)
        got = len(problems)
        if got != expected:
            failures += 1
        print("self-test %s: %s (expected %d, got %d)"
              % ("ok" if got == expected else "FAIL", label, expected, got))
    # The effective ENFORCED is the last assignment, because that is the one
    # Python runs. Reading the first one silently checks a different list.
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "tool.py"
        path.write_text('ENFORCED = ["a"]\nENFORCED = ["b"]\n', encoding="utf-8")
        got = enforced_stems(path, out=open("/dev/null", "w"))
    ok = got == {"b"}
    if not ok:
        failures += 1
    print("self-test %s: the effective ENFORCED is the last assignment (got %r)"
          % ("ok" if ok else "FAIL", got))
    # The effective list is what the coverage check enforces, so += entries are
    # part of it - and a change that cannot be read must return None, not a
    # short list.
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "tool.py"
        path.write_text('ENFORCED = ["a"]\nENFORCED += ["b"]\n', encoding="utf-8")
        got = enforced_stems(path, out=open("/dev/null", "w"))
        unreadable = Path(tmp) / "other.py"
        unreadable.write_text('ENFORCED = ["a"]\nENFORCED.append("b")\n', encoding="utf-8")
        got_unreadable = enforced_stems(unreadable, out=open("/dev/null", "w"))
    ok = got == {"a", "b"} and got_unreadable is None
    if not ok:
        failures += 1
    print("self-test %s: += is part of the effective list, an unreadable change is not a short list (got %r, %r)"
          % ("ok" if ok else "FAIL", got, got_unreadable))
    # A base ref that cannot be read must fail the guard. Skipping the
    # dropped-line check and reporting success is the shape this guard exists
    # to end.
    with tempfile.TemporaryDirectory() as tmp:
        rollback_dir = Path(tmp) / "rollback"
        rollback_dir.mkdir()
        (rollback_dir / "a_rollback.sql").write_text("-- x\n", encoding="utf-8")
        enforced_path = Path(tmp) / "cov.py"
        enforced_path.write_text('ENFORCED = ["a"]\n', encoding="utf-8")
        got = check_rollback_reverse(
            rollback_dir, enforced_path, "refs/heads/does-not-exist",
            out=open("/dev/null", "w"),
        )
    ok = got >= 1
    if not ok:
        failures += 1
    print("self-test %s: an unreadable base ref fails instead of skipping (got %d)"
          % ("ok" if ok else "FAIL", got))
    total = len(cases) + len(enforced_cases) + len(reverse_cases) + 3
    if failures:
        print("self-test: %d of %d cases wrong" % (failures, total))
        return 1
    print("self-test: %d cases ok" % total)
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workflow-dir", default=".github/workflows")
    parser.add_argument("--enforced", default="tool/check_rollback_coverage.py")
    parser.add_argument("--rollback-dir", default="supabase/rollback")
    parser.add_argument("--base-ref", default="origin/master")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    return run(args.workflow_dir, args.enforced, args.rollback_dir, args.base_ref)


if __name__ == "__main__":
    sys.exit(main())
