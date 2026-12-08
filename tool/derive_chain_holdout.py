#!/usr/bin/env python3
"""Derive the migrations the returns-gap chain job must hold out of the startup set.

The hold-out set is not a list to maintain by hand. It is the closure of the
returns-chain roots under the `requires` edges declared in DEPENDENCIES.txt: a file
that requires a held file cannot be applied while that file is hidden, so it is held
with it. The hardcoded glob this replaces held 984/985/999/1000/1001 and missed 1057,
which declares `1057 requires 528 749 984`.

WHY 1057 BELONGS IN THE SET, because this is the sentence that stops a later reader
"tidying" the declaration by dropping 984. 1057's merchant_receipts() reads
public.pos_returns in a LEFT JOIN LATERAL inside its receipts CTE. That table is created
by 856, which tool/prod_gap_skip_list.txt hides, and restored by 984, which this job
holds. So at startup 1057 is applied into a database where the table does not exist, and
it succeeds only because PostgreSQL does not resolve a plpgsql body at CREATE time; 984
then arrives later in the same job. End state correct, order wrong. Holding 1057 out
applies it after 984, which is the order production needs. 1057 is in the closure for
that production-ordering reason, not because the chain build needs it.

NOTE ON SCOPE: the dependency check below is GLOBAL - it refuses if any `requires` line
in DEPENDENCIES.txt names a migration with no file in the tree, whether or not that file
is in the closure. That is fail-closed on purpose, but it means an unrelated renumbering
anywhere in the tree reds this job with a message about the hold-out set.

WHY THE REFUSAL NAMES THE LINE AND THE TREE. A number on its own cannot tell a reader
whether the branch is stale or the registry is wrong, and on 2026-12-08 it told two lanes
the wrong one: a stale base reds on a number its author never touched, and the number was
read as a fault in the registry. So the refusal keeps its first clause verbatim and then
prints every line that declares it, and what the numbers were measured on. It names a
revision only when the revision is true of the bytes read - both inputs inside one work
tree and neither with local changes - because a sha the input may not correspond to is
worse than no sha: `DEPENDENCIES.txt:109 declares `1116 requires 1007``, then
`measured: .../DEPENDENCIES.txt and the .sql files in .../supabase/migrations at revision
1741ddf4`. The test itself is unchanged: this is the message, not the rule.

Fails loudly, and refuses to print a set, when:
  * a declared dependency names a migration with no file in the tree;
  * the requires graph has a cycle (a defect in the declaration, not something to
    paper over by dropping an edge);
  * a root has no file in the tree.
"""
import argparse
import os
import re
import subprocess
import sys

ROOTS = ("984", "985", "999", "1000", "1001")
LINE = re.compile(r"^\s*(\d{3,4})\s+requires\s+(.+?)\s*$")


def parse(path):
    """Return (deps, where): the edges, and for each declared target the line that names it.

    `where` exists so a refusal can point at the line instead of only the number. A
    number names nothing a reader can act on: it does not say who declared it, on which
    line, or whether the declaration is the stale half.
    """
    deps = {}
    where = {}
    with open(path, encoding="utf-8") as fh:
        for n, line in enumerate(fh, 1):
            s = line.split("#", 1)[0].strip()
            if not s:
                continue
            m = LINE.match(s)
            if not m:
                sys.exit("DEPENDENCIES.txt:%d: not a `N requires ...` line: %r" % (n, line.rstrip()))
            num, rest = m.group(1), m.group(2)
            targets = [t for t in re.split(r"[\s,]+", rest) if t]
            deps.setdefault(num, set()).update(targets)
            for t in targets:
                # Every declaration, not the first one seen. Two lines can name the same
                # absent migration - a file's own edge and another file's edge to it - and
                # a refusal that prints one of them is the same defect as a checker that
                # answers for one of two populations.
                where.setdefault(t, []).append((n, num))
    return deps, where


def files_by_number(migrations):
    out = {}
    for name in os.listdir(migrations):
        m = re.match(r"^(\d{3,4})_.*\.sql$", name)
        if m:
            out.setdefault(m.group(1), []).append(name)
    return out


def find_cycle(deps):
    state = {}
    stack = []

    def walk(node):
        state[node] = "open"
        stack.append(node)
        for nxt in sorted(deps.get(node, ())):
            if state.get(nxt) == "open":
                return stack[stack.index(nxt):] + [nxt]
            if state.get(nxt) is None:
                got = walk(nxt)
                if got:
                    return got
        stack.pop()
        state[node] = "done"
        return None

    for node in sorted(deps):
        if state.get(node) is None:
            got = walk(node)
            if got:
                return got
    return None


def git_out(cwd, *args):
    """Run git and return stdout, or None when git cannot be run or refuses.

    A tool that prints a traceback because a machine has no git is worse than one that
    says it could not determine the revision: the refusal is the product, and the
    revision is evidence attached to it. So a launch failure is a None like any other
    failure to answer, never an exception.
    """
    try:
        p = subprocess.run(("git",) + args, cwd=cwd, capture_output=True, text=True, check=False)
    except OSError:
        return None
    if p.returncode != 0:
        return None
    return p.stdout


def measured_label(migrations, dependencies):
    """Describe the bytes this run read, and name a revision only when it is true of them.

    `git rev-parse HEAD` of the working tree says nothing about `--migrations` or
    `--dependencies` when they point elsewhere, or when either file has local edits: the
    revision then names a tree the numbers did not come from, which is how an object and
    its measurement come apart. So the label always names the two paths, and adds a
    revision only when both are inside one work tree and neither has local changes.
    """
    deps = os.path.abspath(dependencies)
    migs = os.path.abspath(migrations)
    label = "measured: %s and the .sql files in %s" % (deps, migs)
    root = git_out(os.path.dirname(deps) or ".", "rev-parse", "--show-toplevel")
    if root is None or not root.strip():
        return label + ", with no revision (not a git work tree, or git unavailable)"
    root = root.strip()
    for path in (deps, migs):
        try:
            inside = os.path.commonpath([root, path]) == root
        except ValueError:
            inside = False
        if not inside:
            return label + ", with no revision (inputs are outside the work tree %s)" % root
    dirty = git_out(root, "status", "--porcelain", "--", deps, migs)
    if dirty is None:
        return label + ", with no revision (git could not report the work tree state)"
    if dirty.strip():
        return label + ", with no revision (these paths have local changes in %s)" % root
    rev = git_out(root, "rev-parse", "--short", "HEAD")
    if rev is None or not rev.strip():
        return label + ", with no revision (git could not resolve HEAD)"
    return label + " at revision %s" % rev.strip()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--migrations", default="supabase/migrations")
    ap.add_argument("--dependencies", default="supabase/migrations/DEPENDENCIES.txt")
    ap.add_argument("--roots", default=" ".join(ROOTS))
    ap.add_argument("--paths-only", action="store_true",
                    help="print only the file paths to hold out, nothing on stdout for the caller to parse")
    ap.add_argument("--allow-absent-roots", action="store_true",
                    help="on a ref that does not carry the returns chain, print nothing and exit 0")
    args = ap.parse_args()

    deps, where = parse(args.dependencies)
    present = files_by_number(args.migrations)
    roots = [r for r in re.split(r"[\s,]+", args.roots) if r]

    missing = sorted({t for ts in deps.values() for t in ts if t not in present}, key=int)
    if missing:
        # The first clause is the message this check has always printed and is kept
        # verbatim, so a log that greps it still matches. What follows it is the evidence
        # a reader needs to act: every line that declares the edge, and what the numbers
        # were actually measured on.
        # One clause per declaring line, not one per (target, line) pair: a single line
        # that declares two absent migrations is one piece of evidence, and printing it
        # twice reads like two declarations and hides the second line that matters.
        decls = sorted({(n, num) for t in missing for (n, num) in where.get(t, ())})
        detail = "; ".join(
            "%s:%d declares `%s requires %s`"
            % (args.dependencies, n, num, " ".join(sorted(deps[num])))
            for (n, num) in decls)
        sys.exit("refusing: DEPENDENCIES.txt names migrations with no file in %s: %s"
                 "\n  %s"
                 "\n  %s"
                 % (args.migrations, ", ".join(missing), measured_label(args.migrations, args.dependencies), detail))

    absent_roots = [r for r in roots if r not in present]
    if absent_roots:
        if args.allow_absent_roots and len(absent_roots) == len(roots):
            if not args.paths_only:
                print("# this ref does not carry the returns chain: nothing to hold out")
            return
        sys.exit("refusing: hold-out root(s) with no file in the tree: %s" % ", ".join(absent_roots))

    cycle = find_cycle(deps)
    if cycle:
        sys.exit("refusing: the requires graph has a cycle: %s" % " -> ".join(cycle))

    held = set(roots)
    changed = True
    while changed:
        changed = False
        for num, targets in deps.items():
            if num in held:
                continue
            if targets & held:
                held.add(num)
                changed = True

    derived = sorted(held, key=int)
    added = [n for n in derived if n not in roots]
    if args.paths_only:
        for n in derived:
            print(os.path.join(args.migrations, present[n][0]))
        return
    print("# derived hold-out set: %d file(s)" % len(derived))
    for n in derived:
        print("#   %s %s%s" % (n, present[n][0], "" if n in roots else "   (requires a held file)"))
    if added:
        print("# beyond the hardcoded roots: %s" % ", ".join(added))
    else:
        print("# beyond the hardcoded roots: none")

    startup = sorted(set(present) - held, key=int)
    # The startup set is a FILE count, and it is not the same number as the count of
    # numbered migrations that get applied. Two things separate them, and a bare
    # "N migrations" hides both: files that are held out, and .sql files whose names
    # the chain's CLI pattern ^(\d+)_ does not match, which the applier leaves
    # unapplied and says so ("2 file(s) the CLI pattern does not apply"). Today that
    # is 424a_hardening_acl_and_helpers.sql and 424b_prod_backports.sql - there is no
    # 424_*.sql at all. Printing one number under one label is how 431, 433 and 439
    # came to be quoted at each other, so print the arithmetic.
    on_disk = sorted(f for f in os.listdir(args.migrations) if f.endswith(".sql"))
    held_files = [f for n in derived for f in present[n]]
    unnumbered = [f for f in on_disk if not re.match(r"^\d+_", f)]
    print("# startup set: %d .sql file(s) on disk - %d held out = %d; of those %d are "
          "numbered and apply, %d are left unapplied by the CLI pattern; highest %s"
          % (len(on_disk), len(held_files), len(on_disk) - len(held_files),
             len(startup), len(unnumbered), startup[-1] if startup else "-"))
    if unnumbered:
        print("#   left unapplied, named by the applier in its own output: %s"
              % ", ".join(unnumbered))
    for n in derived:
        print(os.path.join(args.migrations, present[n][0]))


if __name__ == "__main__":
    main()
