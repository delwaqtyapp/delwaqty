#!/usr/bin/env python3
"""Apply a chain of migration files to a real PostgreSQL, in order, then run assertions.

The point of this file: static checks cannot tell you whether a function body applies,
whether an object already exists at that point in the chain, or whether a rollback
restores what it replaced. Only a real server can.

Usage
-----
  python3 pgharness.py --data-dir /tmp/pgdata-x \\
      --apply base.sql --apply bodies.sql --apply ../migrations/9xx_x.sql \\
      --run assert.sql [--keep] [--no-teardown]

  # one file, no chain:
  python3 pgharness.py --data-dir /tmp/pgdata-x --apply migration.sql --run check.sql

Options
-------
  --data-dir DIR    cluster directory; wiped before every run (see --keep). Must be
                    absent, empty, or a cluster this user owns - a directory with
                    somebody else's data in it is refused rather than deleted.
  --apply FILE      SQL file applied with ON_ERROR_STOP=1, in the order given.
                    Repeatable. Each is a separate psql run, so a failure names
                    the file that failed.
  --run FILE        SQL file run after the chain applies. Repeatable. Non-zero
                    exit here is reported separately from a chain failure.
  --keep            do not wipe the cluster at the end (for inspecting state)
  --no-teardown     leave the server running when the script exits
  --mutation SQL    run this SQL after the chain and after the --run files have
                    passed once unmutated, then run them again. Use it to undo one
                    thing the chain did and prove the assertions notice. If they
                    still pass under the mutation, the harness says so loudly: a
                    check that cannot fail is not a check. The unmutated pass is
                    required first, because otherwise a connection error or a
                    broken fixture looks exactly like a detected mutation.

Exit codes
----------
  0  chain applied and every --run file passed
  1  the chain failed (bad migration), the mutation itself failed to apply, or the
     cluster directory was refused / could not be prepared
  2  the chain applied but a --run file failed, either unmutated or under the
     mutation with --mutation absent
  3  the chain applied, the --run files passed unmutated, a mutation was applied,
     and the --run files still passed (i.e. the mutation was invisible - the test
     is not measuring what you think)

What it touches
---------------
The harness prints every data directory and every postmaster it starts, and stops
only a process it can prove it started: a pid it recorded at startup, still
running, whose command line still names the canonical data directory it created.
It never kills by process-name or command-substring match, because on a shared box
that eventually stops a cluster somebody else started and the symptom appears in
their run as a mystery crash. If it cannot prove it started a process, it does not
stop it.

Notes learned the hard way
--------------------------
* A stale postmaster holds the data dir and the next run fails confusingly. Find
  it by the data dir you own, not by process name.
* The server URI from pgserver has no hostname: postgresql://postgres:@/postgres?host=DIR
  psql must get that whole string, quoted, as one argument.
* psql -f is production semantics: one commit per statement. That is what you want.
  Do not wrap migrations in BEGIN/COMMIT to "make it atomic" - you would be testing
  something production never does.
* pgserver runs as superuser, so RLS and role checks are NOT exercised. Stub them
  explicitly and say in your test header which gates you stubbed.
* pgserver bundles PostgreSQL 16, not 17. The server's own version() is printed at
  startup so the run records what it actually tested; do not describe this as 17
  anywhere. If a test depends on a 17-only behaviour, this harness cannot prove it.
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
import time

# pids this run started, with the canonical data directory each one owns.
STARTED = []


def canonical(path):
    """The one spelling of a path this run will compare against."""
    return os.path.realpath(os.path.abspath(os.path.expanduser(path)))


def cluster_is_ours(data_dir):
    """True when the directory is absent, empty, or a cluster this user owns.

    Anything else is somebody else's data and is refused rather than deleted: a
    harness that wipes a path it was handed will eventually be handed a path that
    matters.
    """
    if not os.path.exists(data_dir):
        return True, "absent"
    if not os.path.isdir(data_dir):
        return False, "exists and is not a directory"
    entries = os.listdir(data_dir)
    if not entries:
        return True, "empty"
    if os.stat(data_dir).st_uid != os.getuid():
        return False, "owned by another user"
    if "PG_VERSION" not in entries:
        return False, "not a PostgreSQL cluster and not empty"
    return True, "an existing cluster this user owns"


def wipe(data_dir):
    """Remove the cluster, and say so if the removal did not happen."""
    if os.path.exists(data_dir):
        shutil.rmtree(data_dir, ignore_errors=True)
        if os.path.exists(data_dir):
            print(f"[harness] cannot remove {data_dir}: it still exists after a "
                  "delete attempt, so the next run would test the wrong cluster",
                  file=sys.stderr)
            return False
    return True


def postmaster_pids_for(data_dir):
    """Every pid whose command line names this exact data directory.

    Matched as a whole argument, not a substring: /tmp/pg and /tmp/pg2 are two
    clusters, and a harness that kills by substring eventually kills the wrong one.
    """
    ps = subprocess.run(["ps", "-eo", "pid,args"], capture_output=True, text=True)
    pids = []
    for line in ps.stdout.splitlines():
        parts = line.split(None, 1)
        if len(parts) != 2:
            continue
        pid, args = parts
        if "postgres" in args and data_dir in args.split():
            pids.append(int(pid))
    return pids


def start(data_dir):
    import pgserver  # noqa: E402  (imported late so --help works without it)

    before = set(postmaster_pids_for(data_dir))
    srv = pgserver.get_server(data_dir, cleanup_mode=None)
    uri = srv.get_uri()
    # Record only processes that were not there before this call: those are the
    # ones this run started, and they are the only ones it may stop.
    for pid in postmaster_pids_for(data_dir):
        if pid not in before:
            STARTED.append({"pid": pid, "data_dir": data_dir})
    print(f"[harness] started data_dir={data_dir} uri={uri}")
    for rec in STARTED:
        print(f"[harness] started postmaster pid={rec['pid']} data_dir={rec['data_dir']}")
    if not STARTED:
        print("[harness] no postmaster process could be identified for this data "
              "dir, so nothing will be stopped at teardown", file=sys.stderr)
    return uri


def stop_started():
    """Stop only a process this run started, and only while it still owns the dir."""
    for rec in STARTED:
        pid, data_dir = rec["pid"], rec["data_dir"]
        try:
            raw = open(f"/proc/{pid}/cmdline", "rb").read().decode("utf-8", "replace")
        except OSError:
            print(f"[harness] pid {pid} is already gone")
            continue
        argv = [a for a in raw.split("\0") if a]
        if not any("postgres" in a for a in argv) or data_dir not in argv:
            print(f"[harness] pid {pid} no longer matches the data dir this run "
                  "created, so it is left alone", file=sys.stderr)
            continue
        try:
            os.kill(pid, signal.SIGTERM)
        except ProcessLookupError:
            continue
        for _ in range(50):
            time.sleep(0.1)
            try:
                os.kill(pid, 0)
            except ProcessLookupError:
                break
        else:
            try:
                os.kill(pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        print(f"[harness] stopped postmaster pid={pid} data_dir={data_dir}")
    STARTED.clear()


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


def run_all(uri, files):
    """Run every --run file; return the first that failed, or None."""
    for f in files:
        if psql(uri, sql_file=f, label="run " + os.path.basename(f)) != 0:
            return f
    return None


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

    data_dir = canonical(args.data_dir)
    ok, why = cluster_is_ours(data_dir)
    if not ok:
        print(f"[harness] refusing {data_dir}: {why}. Point --data-dir at a path "
              "this harness may own, or delete it yourself.", file=sys.stderr)
        return 1

    try:
        if not wipe(data_dir):
            return 1
        uri = start(data_dir)
        psql(uri, sql="select version()", label="server version")

        for f in args.apply:
            if psql(uri, sql_file=f, label="apply " + os.path.basename(f)) != 0:
                print("[harness] CHAIN FAILED at " + f, file=sys.stderr)
                return 1

        # The unmutated run first. Without it, a connection error or a fixture
        # that never inserted anything looks exactly like a mutation the test
        # caught, and the harness would report a detection it never made.
        failed = run_all(uri, args.run)
        if failed:
            print(f"[harness] {failed} fails unmutated, so a mutation would prove "
                  "nothing; fix the assertion first", file=sys.stderr)
            return 2

        if not args.mutation:
            print("[harness] chain applied and every run file passed")
            return 0

        if psql(uri, sql=args.mutation, label="mutation") != 0:
            print("[harness] the mutation itself failed to apply", file=sys.stderr)
            return 1
        caught = run_all(uri, args.run)
        if caught is None:
            print("[harness] MUTATION WAS INVISIBLE: the assertions passed unmutated "
                  "and still passed after " + args.mutation[:120], file=sys.stderr)
            return 3
        print(f"[harness] mutation made {caught} fail, as it must")
        return 0
    finally:
        if not args.no_teardown:
            stop_started()
            if not args.keep and not wipe(data_dir):
                print("[harness] the cluster directory could not be removed", file=sys.stderr)


if __name__ == "__main__":
    sys.exit(main())
