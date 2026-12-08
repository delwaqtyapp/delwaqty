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

Fails loudly, and refuses to print a set, when:
  * a declared dependency names a migration with no file in the tree;
  * the requires graph has a cycle (a defect in the declaration, not something to
    paper over by dropping an edge);
  * a root has no file in the tree.
"""
import argparse
import os
import re
import sys

ROOTS = ("984", "985", "999", "1000", "1001")
LINE = re.compile(r"^\s*(\d{3,4})\s+requires\s+(.+?)\s*$")


def parse(path):
    deps = {}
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
    return deps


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

    deps = parse(args.dependencies)
    present = files_by_number(args.migrations)
    roots = [r for r in re.split(r"[\s,]+", args.roots) if r]

    missing = sorted({t for ts in deps.values() for t in ts if t not in present}, key=int)
    if missing:
        sys.exit("refusing: DEPENDENCIES.txt names migrations with no file in %s: %s"
                 % (args.migrations, ", ".join(missing)))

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
