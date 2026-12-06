#!/usr/bin/env python3
"""Apply a chain of migration files to a real PostgreSQL, in order, then run assertions.

The point of this file: static checks cannot tell you whether a function body applies,
whether an object already exists at that point in the chain, or whether a rollback
restores what it replaced. Only a real server can.

Usage
-----
  python3 pgharness.py --data-dir /tmp/pgdata-x \
      --apply base.sql --apply bodies.sql --apply ../migrations/9xx_x.sql \
      --run assert.sql [--keep]

  # one file, no chain:
  python3 pgharness.py --data-dir /tmp/pgdata-x --apply migration.sql --run check.sql

Options
-------
  --data-dir DIR    cluster directory; wiped before every run (see --keep)
  --apply FILE      SQL file applied with ON_ERROR_STOP=1, in the order given.
                    Repeatable. Each is a separate psql run, so a failure names
                    the file that failed.
  --run FILE        SQL file run after the chain applies. Repeatable. Non-zero
                    exit here is reported separately from a chain failure.
  --keep            do not wipe the cluster at the end (for inspecting state)
  --no-teardown     leave the server running when the script exits
  --mutation SQL    run this SQL after the chain and before --run files. Use it to
                    undo one thing the chain did and prove the assertions notice.
                    If the --run files still pass under a mutation, the harness
                    says so loudly: a check that cannot fail is not a check.

Exit codes
----------
  0  chain applied and every --run file passed
  1  the chain failed (bad migration)
  2  the chain applied but a --run file failed (assertions caught something)
  3  the chain applied, a mutation was applied, and the --run files still passed
     (i.e. the mutation was invisible - your test is not measuring what you think)

Notes learned the hard way
--------------------------
* A stale postmaster holds the data dir and the next run fails confusingly.
  Always kill by data-dir match, not by process name.
* The server URI from pgserver has no hostname: postgresql://postgres:@/postgres?host=DIR
  psql must get that whole string, quoted, as one argument.
* psql -f is production semantics: one commit per statement. That is what you want.
  Do not wrap migrations in BEGIN/COMMIT to "make it atomic" - you would be testing
  something production never does.
* pgserver runs as superuser, so RLS and role checks are NOT exercised. Stub them
  explicitly and say in your test header which gates you stubbed.
* Needs `pgserver` (pip) and `psql` on PATH. The server it stands up is a scratch
  cluster; it is not a Supabase database, so anything Supabase provides (auth
  roles, extensions, storage) has to be created by a file in the chain.
* Output is printed whole, never trimmed. A harness that cuts the diagnostic is
  the reason nobody can read a failure.
"""

import argparse
import os
import shutil
import signal
import subprocess
import sys

DATA_DIR = None


def kill_postmaster(data_dir):
    """Kill any postmaster whose command line mentions this data dir."""
    ps = subprocess.run(["ps", "-eo", "pid,args"], capture_output=True, text=True)
    pids = []
    for line in ps.stdout.splitlines():
        if "postgres" in line and data_dir in line:
            pids.append(line.split()[0])
    for pid in pids:
        try:
            os.kill(int(pid), signal.SIGKILL)
        except ProcessLookupError:
            pass
    if pids:
        print(f"[harness] killed stale postmaster(s): {' '.join(pids)}")
    return pids


def wipe(data_dir):
    kill_postmaster(data_dir)
    if os.path.exists(data_dir):
        shutil.rmtree(data_dir, ignore_errors=True)


def start(data_dir):
    import pgserver  # noqa: E402  (imported late so --help works without it)

    srv = pgserver.get_server(data_dir, cleanup_mode=None)
    uri = srv.get_uri()
    print(f"[harness] server up: {uri}")
    return uri


def psql(uri, sql_file=None, sql=None, label=""):
    args = ["psql", uri, "-X", "-q", "-v", "ON_ERROR_STOP=1"]
    args += ["-f", sql_file] if sql_file else ["-c", sql]
    proc = subprocess.run(args, capture_output=True, text=True)
    tag = label or os.path.basename(sql_file or "<inline>")
    print(f"[harness] {tag}: rc={proc.returncode}")
    if proc.stdout.strip():
        print(proc.stdout)
    if proc.stderr.strip():
        print(proc.stderr, file=sys.stderr)
    return proc.returncode


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data-dir", required=True)
    ap.add_argument("--apply", action="append", default=[])
    ap.add_argument("--run", action="append", default=[])
    ap.add_argument("--mutation")
    ap.add_argument("--keep", action="store_true")
    ap.add_argument("--no-teardown", action="store_true")
    args = ap.parse_args()

    if not args.run:
        # Nothing was asserted. Saying "every run file passed" here would be a
        # pass with no check behind it, which is the failure mode this harness
        # exists to catch elsewhere.
        print("[harness] no --run file given: the chain will apply but nothing is asserted",
              file=sys.stderr)

    data_dir = args.data_dir
    try:
        wipe(data_dir)
        uri = start(data_dir)

        for f in args.apply:
            if psql(uri, sql_file=f, label="apply " + os.path.basename(f)) != 0:
                print("[harness] CHAIN FAILED at " + f, file=sys.stderr)
                return 1

        if args.mutation:
            if psql(uri, sql=args.mutation, label="mutation") != 0:
                print("[harness] mutation itself failed to apply", file=sys.stderr)
                return 1

        failed = None
        for f in args.run:
            if psql(uri, sql_file=f, label="run " + os.path.basename(f)) != 0:
                failed = f
                break

        if args.mutation:
            if failed is None:
                print(
                    "[harness] MUTATION WAS INVISIBLE: the assertions passed after "
                    + args.mutation[:120],
                    file=sys.stderr,
                )
                return 3
            print(f"[harness] mutation made {failed} fail, as it must")
            return 0

        if failed:
            return 2
        print("[harness] chain applied and every run file passed")
        return 0
    finally:
        if not args.no_teardown:
            kill_postmaster(data_dir)
        if not args.keep and not args.no_teardown:
            shutil.rmtree(data_dir, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
