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
  4  the run's own result was reached, but teardown did not finish: a postmaster
     this run started could not be stopped, or the cluster directory could not be
     removed. A pass is not a pass if it leaves a server running and a directory
     behind, so this is never 0.

What it touches
---------------
The harness prints every data directory and every postmaster it starts, and stops
only a process it can prove it started: a pid it recorded at startup, still
running, whose argv still names the canonical data directory it created, with the
process start time it had when it was recorded. The start time is what makes "this
pid" mean this process rather than this number: a pid recycled by something else
in the same second passes every other test, and killing it would stop a stranger's
process. It never kills by process-name or command-substring match, because on a
shared box that eventually stops a cluster somebody else started and the symptom
appears in their run as a mystery crash. If it cannot prove it started a process,
it does not stop it, and it does not delete the directory that process is using.

argv is compared as a list of arguments read from /proc/<pid>/cmdline, never as a
substring of a `ps` line: a data directory may contain a space, and a `ps` line is
one string with spaces in it, so a substring test is a guess about where the
arguments end.

Notes learned the hard way
--------------------------
* A stale postmaster holds the data dir and the next run fails confusingly. Find
  it by the data dir you own, not by process name - and refuse to wipe a cluster
  that still has a server on it, rather than deleting the files under it.
* The unmutated and the mutated pass each get their own cluster, and the mutated
  one is a second directory (`<data-dir>-mutated`), not the same path restarted:
  pgserver caches one server per path inside the process, so reusing the path
  hands back the postmaster that was just stopped. Sharing one cluster meant the
  mutation was applied to the database the baseline had just passed against with
  nothing to put it back, so the second run asserted against a database no run
  had set up.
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


def _proc_cmdline(pid):
    """argv of a live process, split on NUL, or None when it is not there.

    /proc keeps the boundaries: one element per argument. A `ps` line is a single
    string, so any match against it is a guess about where arguments end.
    """
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as handle:
            raw = handle.read().decode("utf-8", "replace")
    except OSError:
        return None
    argv = [a for a in raw.split("\0") if a]
    return argv or None


def _proc_starttime(pid):
    """The kernel's start time for a pid, or None.

    Two different processes can hold the same pid number over time. The start time
    is what tells them apart: without it, "pid 4242 still runs our postmaster" is
    a claim about a number, not about a process.
    """
    try:
        with open(f"/proc/{pid}/stat", "r", encoding="utf-8", errors="replace") as handle:
            stat = handle.read()
    except OSError:
        return None
    # The second field is the command in parentheses and may contain spaces, so
    # fields are counted from the last ')'.
    tail = stat.rsplit(")", 1)[-1].split()
    # After comm, field 3 is state; starttime is field 22 overall, so index 19 here.
    return tail[19] if len(tail) > 19 else None


def postmaster_pids_for(data_dir):
    """Every pid whose argv names this exact data directory as one argument.

    Compared argument by argument, not as a substring: /tmp/pg and /tmp/pg2 are
    two clusters, and a data directory is allowed to contain a space.
    """
    pids = []
    try:
        entries = os.listdir("/proc")
    except OSError:
        return pids
    for name in entries:
        if not name.isdigit():
            continue
        pid = int(name)
        argv = _proc_cmdline(pid)
        if not argv:
            continue
        if not any("postgres" in arg for arg in argv):
            continue
        if data_dir in argv:
            pids.append(pid)
    return pids


def describe_pids(pids):
    return ", ".join(str(p) for p in pids) if pids else "none"


def start(data_dir):
    import pgserver  # noqa: E402  (imported late so --help works without it)

    before = set(postmaster_pids_for(data_dir))
    srv = pgserver.get_server(data_dir, cleanup_mode=None)
    uri = srv.get_uri()
    # Record only processes that were not there before this call: those are the
    # ones this run started, and they are the only ones it may stop.
    for pid in postmaster_pids_for(data_dir):
        if pid not in before:
            STARTED.append({"pid": pid, "data_dir": data_dir,
                            "starttime": _proc_starttime(pid)})
    print(f"[harness] started data_dir={data_dir} uri={uri}")
    for rec in STARTED:
        print(f"[harness] started postmaster pid={rec['pid']} data_dir={rec['data_dir']}")
    if not STARTED:
        print("[harness] no postmaster process could be identified for this data "
              "dir, so nothing will be stopped at teardown", file=sys.stderr)
    return uri


def _still_ours(rec):
    """True only when this pid is still the process this run started."""
    pid = rec["pid"]
    if _gone(pid):
        return False, "already gone"
    argv = _proc_cmdline(pid)
    if argv is None:
        return False, "already gone"
    if not any("postgres" in arg for arg in argv):
        return False, "no longer a postgres process"
    if rec["data_dir"] not in argv:
        return False, "no longer names the data directory this run created"
    now = _proc_starttime(pid)
    if rec["starttime"] is not None and now is not None and now != rec["starttime"]:
        return False, "the pid was reused: its start time changed"
    return True, ""


def _proc_state(pid):
    try:
        with open(f"/proc/{pid}/stat", "r", encoding="utf-8", errors="replace") as handle:
            stat = handle.read()
    except OSError:
        return None
    tail = stat.rsplit(")", 1)[-1].split()
    return tail[0] if tail else None


def _gone(pid):
    """True when the pid is not running any more, zombies included.

    A child this process killed stays in /proc as a zombie until it is reaped, and
    os.kill(pid, 0) still succeeds on one. Treating that as "still running" is how
    a harness waits five seconds for a process that is already dead and then
    refuses to clean up.
    """
    if _proc_state(pid) == "Z":
        try:
            os.waitpid(pid, os.WNOHANG)
        except (ChildProcessError, OSError):
            pass
        return True
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return True
    except PermissionError:
        return False
    return False


def _wait_gone(pid, seconds):
    for _ in range(int(seconds / 0.1)):
        if _gone(pid):
            return True
        time.sleep(0.1)
    return _gone(pid)


def stop_started():
    """Stop only the processes this run started. False when one survived."""
    all_stopped = True
    for rec in STARTED:
        pid, data_dir = rec["pid"], rec["data_dir"]
        ours, why = _still_ours(rec)
        if not ours:
            print(f"[harness] pid {pid} {why}, so it is left alone")
            continue
        try:
            os.kill(pid, signal.SIGTERM)
        except ProcessLookupError:
            continue
        if _wait_gone(pid, 5):
            print(f"[harness] stopped postmaster pid={pid} data_dir={data_dir}")
            continue
        # The pid may have been recycled while we waited, so it is proved ours
        # again before the one signal that cannot be caught or undone.
        ours, why = _still_ours(rec)
        if not ours:
            print(f"[harness] pid {pid} {why} before SIGKILL, so it is left alone")
            continue
        try:
            os.kill(pid, signal.SIGKILL)
        except ProcessLookupError:
            continue
        if _wait_gone(pid, 5):
            print(f"[harness] killed postmaster pid={pid} after SIGTERM was not "
                  f"enough, data_dir={data_dir}")
            continue
        all_stopped = False
        print(f"[harness] pid {pid} is still running after SIGKILL; the data "
              f"directory {data_dir} is left in place rather than deleted under a "
              "live server", file=sys.stderr)
    STARTED.clear()
    return all_stopped


def teardown(data_dir, keep):
    """Stop what we started, then remove the cluster. False when either failed."""
    stopped = stop_started()
    if keep:
        return stopped
    if not stopped:
        print("[harness] the cluster directory is left in place because a server "
              "this run started is still on it", file=sys.stderr)
        return False
    running = postmaster_pids_for(data_dir)
    if running:
        print(f"[harness] not deleting {data_dir}: a server is still running on it "
              f"(pid {describe_pids(running)})", file=sys.stderr)
        return False
    if not wipe(data_dir):
        print("[harness] the cluster directory could not be removed", file=sys.stderr)
        return False
    return True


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


def bring_up(data_dir, applies):
    """Check the directory, refuse a live server on it, wipe, start, apply the chain.

    Returns the server URI, or None when the run cannot start.
    """
    ok, why = cluster_is_ours(data_dir)
    if not ok:
        print(f"[harness] refusing {data_dir}: {why}. Point --data-dir at a path "
              "this harness may own, or delete it yourself.", file=sys.stderr)
        return None
    # A directory that passes cluster_is_ours can still have a server on it - the
    # common case is a previous run left one behind. Wiping then deletes the files
    # under a live postmaster: this run tests nothing real, and the run that owns
    # that server dies with a mystery crash later.
    running = postmaster_pids_for(data_dir)
    if running:
        print(f"[harness] refusing {data_dir}: a server is already running on it "
              f"(pid {describe_pids(running)}). Stop it first, or pass a different "
              "--data-dir.", file=sys.stderr)
        return None
    if not wipe(data_dir):
        return None
    uri = start(data_dir)
    psql(uri, sql="select version()", label="server version")

    for f in applies:
        if psql(uri, sql_file=f, label="apply " + os.path.basename(f)) != 0:
            print("[harness] CHAIN FAILED at " + f, file=sys.stderr)
            return None
    return uri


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
    code = 0
    try:
        uri = bring_up(data_dir, args.apply)
        if uri is None:
            code = 1
        else:
            # The unmutated run first. Without it, a connection error or a fixture
            # that never inserted anything looks exactly like a mutation the test
            # caught, and the harness would report a detection it never made.
            failed = run_all(uri, args.run)
            if failed:
                print(f"[harness] {failed} fails unmutated, so a mutation would prove "
                      "nothing; fix the assertion first", file=sys.stderr)
                code = 2
            elif not args.mutation:
                print("[harness] chain applied and every run file passed")
            else:
                # The mutated pass gets its own cluster. Sharing one meant the
                # mutation was applied on top of the database the baseline had
                # just passed against, with nothing to put it back: the second
                # run then asserted against a database no run had ever set up.
                if not teardown(data_dir, keep=False):
                    print("[harness] could not give the mutated pass a clean "
                          "cluster, so the mutation was not run", file=sys.stderr)
                    code = 4
                else:
                    # A second directory, not the same one restarted: pgserver
                    # caches one server per path inside this process, so reusing
                    # the path hands back the postmaster that was just stopped.
                    # The suffix is derived from the argument, so it is still a
                    # path this run may own, and it is torn down like the first.
                    mutated_dir = canonical(data_dir.rstrip("/") + "-mutated")
                    uri = bring_up(mutated_dir, args.apply)
                    if uri is None:
                        code = 1
                    elif psql(uri, sql=args.mutation, label="mutation") != 0:
                        print("[harness] the mutation itself failed to apply",
                              file=sys.stderr)
                        code = 1
                    else:
                        caught = run_all(uri, args.run)
                        if caught is None:
                            print("[harness] MUTATION WAS INVISIBLE: the assertions "
                                  "passed unmutated and still passed after "
                                  + args.mutation[:120], file=sys.stderr)
                            code = 3
                        else:
                            print(f"[harness] mutation made {caught} fail, as it must")
    finally:
        if not args.no_teardown:
            ok_clean = teardown(canonical(data_dir.rstrip("/") + "-mutated"), args.keep)
            ok_clean = teardown(data_dir, args.keep) and ok_clean
            if not ok_clean:
                # A pass that leaves a server running and a directory behind is not
                # a pass, and the shell script that called this harness has no other
                # way to learn that.
                if code == 0:
                    code = 4
    return code


if __name__ == "__main__":
    sys.exit(main())
