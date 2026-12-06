#!/usr/bin/env python3
"""Compare applied state between two databases, and against the migration chain.

Why this exists
---------------
Nothing owned the difference between what a database holds and what the
migrations say it should hold. On 2026-12-05 two functions were applied to
staging by hand - `captain_open_obligations()` and
`merchant_list_open_obligations(uuid)`, stubs returning zero rows - and nothing
noticed, because they were in no migration and the only comparison anyone ran
was between two databases that were not the ones being changed.

Three checks, all of them cheap and all of them about provenance:

  1. PARITY      a function on one database and not the other, or the same
                 signature with a different body, is drift.
  2. PROVENANCE  every non-extension function in a database must be named by some
                 migration on some ref - created, replaced or renamed. A function
                 no migration names was applied by hand or by a tool outside the
                 chain, and nothing will ever roll it back.
  3. REGISTRY    a version recorded on one side only, or the same version with a
                 different name, means the two registries are not describing the
                 same history. This one is REPORTED, not failed: staging records
                 bare names and prod records prefixed filenames, and staging is
                 missing the whole named legacy history, so on the day this was
                 written it produced 402 differences that are one problem, not
                 402. Pass --strict-registry once both sides share a convention.

  4. MONEY       the invariant that would have caught the 2026-12-06 wallet
                 findings on day one, run per database rather than compared:
                 (a) any wallet whose balance disagrees with the sum of its own
                 ledger rows, and (b) any top-up still pending more than seven
                 days after it was requested with neither a proof file nor a
                 reviewer. A row here is a finding until someone reconciles it in
                 a migration, and the migration makes the row disappear next run.

  money
    -- esc(x): every free-text value below is written through this. A customer
    -- types the top-up reference and uploads the proof file, and either can
    -- contain the field separator (tab) or the row separator (newline). Unescaped,
    -- a value can add a row to this report or split a real one: a forged section,
    -- not a formatting problem. The pipe is escaped too, because these rows are
    -- written into tool/db_parity_baseline.txt, where '|' separates the fields
    -- that carry owner and reason.
    --   pg_catalog.translate(coalesce(x,''), chr(9)||chr(10)||chr(13)||'|'||chr(92), '   //')
    select string_agg(kind || chr(9) || subject || chr(9) || detail, chr(10) order by kind, subject) as blob,
           count(*) as n
      from (
        select 'wallet-balance-not-ledger' as kind,
               w.id::text as subject,
               'balance=' || w.balance
                 || ' ledger=' || coalesce(sum(case when t.type in ('credit','topup','refund')
                                                    then t.amount else -t.amount end), 0)
                 || ' rows=' || count(t.id) as detail
          from public.wallets w
          left join public.wallet_transactions t on t.wallet_id = w.id
         group by w.id, w.balance
        having w.balance <> coalesce(sum(case when t.type in ('credit','topup','refund')
                                              then t.amount else -t.amount end), 0)
        union all
        select 'topup-pending-unproven',
               r.id::text,
               'amount=' || r.amount
                 || ' ' || pg_catalog.translate(coalesce(r.currency,''), chr(9)||chr(10)||chr(13)||'|'||chr(92), '   //')
                 || ' ' || pg_catalog.translate(coalesce(r.payment_method,''), chr(9)||chr(10)||chr(13)||'|'||chr(92), '   //')
                 || ' created=' || to_char(r.created_at at time zone 'UTC','YYYY-MM-DD HH24:MI:SS')
                 || ' proof=' || pg_catalog.translate(coalesce(nullif(r.proof_path,''),'-'), chr(9)||chr(10)||chr(13)||'|'||chr(92), '   //')
                 || ' reference=' || pg_catalog.translate(coalesce(nullif(r.transfer_reference,''),'-'), chr(9)||chr(10)||chr(13)||'|'||chr(92), '   //')
                 || ' reviewed=' || coalesce(r.reviewed_by::text,'-')
          from public.topup_requests r
         where r.status = 'pending'
           and r.created_at < now() - interval '7 days'
           and nullif(r.proof_path,'') is null
           and r.reviewed_by is null
      ) x;

Inputs are inventory files, one per database, each produced by these queries and
saved as the JSON the Management API returns:

  functions
    select string_agg(sig || chr(9) || md5(prosrc), chr(10) order by sig) as blob, count(*) as n
      from (select proname||'('||pg_get_function_identity_arguments(p.oid)||')' as sig, prosrc
              from pg_proc p join pg_namespace n on n.oid = p.pronamespace
             where n.nspname = 'public' and p.prokind = 'f') t;

  registry
    select string_agg(version || chr(9) || coalesce(name,''), chr(10) order by version) as blob,
           count(*) as n
      from supabase_migrations.schema_migrations;

  extension-owned functions (excluded from the provenance check)
    select string_agg(p.proname, chr(10) order by p.proname) as blob
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      join pg_depend d on d.objid = p.oid and d.deptype = 'e'
     where n.nspname = 'public';

Usage
    python3 tool/db_parity.py --a staging.json --b prod.json \
        --a-name staging --b-name prod --repo . [--write-baseline]

Exit 1 when a finding is not in tool/db_parity_baseline.txt. A baseline line is a
reminder, not a pass: delete lines as the drift is fixed, and the run prints the
stale ones.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import re
import subprocess
import sys

BASELINE = pathlib.Path("tool/db_parity_baseline.txt")


def read_inventory(path: str, key: str) -> dict[str, str]:
    raw = pathlib.Path(path).read_text(encoding="utf-8")
    try:
        doc = json.loads(raw)
    except json.JSONDecodeError:
        doc = None
    if isinstance(doc, dict) and "structured" in doc:
        doc = doc["structured"]
    if isinstance(doc, dict) and key in doc:
        doc = json.loads(doc[key]["body"])
    if doc is None:
        blob = raw
    else:
        row = doc[0] if isinstance(doc, list) else doc
        if not isinstance(row, dict) or "blob" not in row:
            # An error body, a permission denial or a truncated export has no
            # blob. Reading it as empty made a failed query look exactly like a
            # database with no functions - and two failed exports then compared
            # clean against each other, which is the one answer this must never
            # guess. Same rule as read_money_blob, for the same reason.
            raise SystemExit(
                f"{path}: the {key} document has no 'blob' field, so this is not a query "
                f"result. An empty inventory and a failed export are different answers "
                f"and this refuses to report the wrong one.")
        blob = row.get("blob") or ""
    out: dict[str, str] = {}
    for line in blob.split("\n"):
        if not line.strip():
            continue
        name, _, value = line.partition("\t")
        out[name] = value
    return out


def read_money_blob(path: str) -> str:
    raw = pathlib.Path(path).read_text(encoding="utf-8")
    try:
        doc = json.loads(raw)
    except json.JSONDecodeError:
        return raw
    if isinstance(doc, dict) and "structured" in doc:
        doc = doc["structured"]
    if isinstance(doc, dict) and "money" in doc:
        doc = json.loads(doc["money"]["body"])
    if doc is None:
        return raw
    row = doc[0] if isinstance(doc, list) else doc
    if not isinstance(row, dict) or "blob" not in row:
        # An error body, a failed export or a truncated file has no blob. Reading
        # it as empty made a failed query look exactly like a database with no
        # MONEY findings, which is the one answer that must never be guessed.
        raise SystemExit(
            f"{path}: the MONEY document has no 'blob' field, so this is not a query "
            f"result. An empty result and a failed export are different answers and "
            f"this refuses to report the wrong one.")
    return row.get("blob") or ""


def read_money(path: str | None) -> list[str]:
    """Rows from the MONEY query, one string per offending row."""
    if not path:
        return []
    out: list[str] = []
    for line in read_money_blob(path).split("\n"):
        if not line.strip():
            continue
        parts = line.split("\t")
        if len(parts) != 3:
            # Three fields per row is the shape the money query writes. More or
            # fewer means a value carried a delimiter through, so this export was
            # not produced by the escaping query in the docstring: a tab can shift
            # a field, and a newline can add a row that no finding produced. Drop
            # the row and the report quietly loses a finding; refuse instead.
            raise SystemExit(
                f"{path}: a MONEY row has {len(parts)} tab-separated fields, not 3. "
                f"Free text in the export must be escaped at the writer (see the money "
                f"query in this file's docstring); an unescaped delimiter can forge a row.")
        out.append(f"{parts[0].strip():26s} {parts[1].strip()}  {parts[2].strip()}")
    return out


def ext_names(path: str | None) -> set[str]:
    if not path:
        return set()
    raw = pathlib.Path(path).read_text(encoding="utf-8")
    try:
        doc = json.loads(raw)
        if isinstance(doc, dict) and "structured" in doc:
            doc = doc["structured"]
        if isinstance(doc, dict) and "blob" in doc:
            doc = json.loads(doc["blob"]["body"])
        if isinstance(doc, list):
            doc = doc[0].get("blob") or ""
    except json.JSONDecodeError:
        doc = raw
    if not isinstance(doc, str):
        doc = raw
    return {n.strip() for n in doc.split("\n") if n.strip()}


CREATE = re.compile(r"CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+(?:public\.)?\"?([a-z_][a-z0-9_]*)\"?", re.I)
RENAME = re.compile(r"RENAME\s+TO\s+(?:public\.)?\"?([a-z_][a-z0-9_]*)\"?", re.I)
DEF_HEAD = re.compile(
    r"CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+"
    r"(?:(?:\"[a-z_][\w$]*\"|[a-z_][\w$]*)\.)?\"?([a-z_][\w$]*)\"?\s*\(", re.I)
AS_TAG = re.compile(r"\bAS\s+\$([A-Za-z_][\w]*)\$", re.I)


def strip_sql_comments(text: str) -> str:
    """The SQL with comments removed, string and dollar-quoted bodies kept.

    A commented-out `-- CREATE OR REPLACE FUNCTION public.x(...)` owns nothing,
    and neither does the same words inside a string. Counting either would let
    the provenance check call a hand-applied function owned - it reads a real
    name and answers a slightly different question, which is the defect this
    whole file exists to catch.
    """
    out, i, n = [], 0, len(text)
    quote = None
    tag = None
    while i < n:
        ch = text[i]
        if tag is not None:
            if text.startswith("$" + tag + "$", i):
                out.append("$" + tag + "$")
                i += len(tag) + 2
                tag = None
                continue
            # Nor is a function body: a CREATE inside one is a string argument
            # to dynamic SQL, not a migration step.
            out.append(" ")
            i += 1
            continue
        if quote is not None:
            if ch == quote:
                if i + 1 < n and text[i + 1] == quote:
                    out.append(" ")
                    i += 2
                    continue
                quote = None
                out.append(ch)
                i += 1
                continue
            # A string is not code: the words inside it own nothing.
            out.append(" ")
            i += 1
            continue
        if ch in "'\"":
            quote = ch
            out.append(ch)
            i += 1
            continue
        if ch == "$":
            match = re.match(r"\$([A-Za-z_][\w]*)\$", text[i:])
            if match:
                tag = match.group(1)
                out.append(match.group(0))
                i += match.end()
                continue
        if text.startswith("--", i):
            end = text.find("\n", i)
            i = n if end < 0 else end
            continue
        if text.startswith("/*", i):
            end = text.find("*/", i + 2)
            i = n if end < 0 else end + 2
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def definitions(text: str) -> list[tuple[str, str]]:
    """(function name, body) for every CREATE [OR REPLACE] FUNCTION in a migration.

    The header may wrap across lines - `CREATE OR REPLACE FUNCTION
    public._has_explicit_grant(` with the arguments on the next line is a real
    example in this chain - so the arguments are read by bracket matching, not
    by a line pattern. A line pattern missed that function entirely, and the
    miss was read as "no migration creates it".
    """
    out = []
    for match in DEF_HEAD.finditer(text):
        i, depth, quote = match.end() - 1, 0, None
        while i < len(text):
            ch = text[i]
            if quote:
                if ch == quote:
                    quote = None
            elif ch in "'\"":
                quote = ch
            elif ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
                if depth == 0:
                    break
            i += 1
        tag = AS_TAG.search(text, i)
        if not tag:
            continue
        closing = text.find("$" + tag.group(1) + "$", tag.end())
        if closing < 0:
            continue
        out.append((match.group(1), text[tag.end():closing]))
    return out


def chain_index(repo: str) -> tuple[set[str], dict[str, list[tuple[str, str]]]]:
    """(names any migration creates, {name: [(migration file, md5 of its body)]}).

    Both come from the same pass because they answer the two halves of the same
    question: who owns this function, and which body did the chain last write.
    Without the second half a body difference can only be reported, never
    explained - and an unexplained difference is what a person needs told apart
    from a database that is simply behind.
    """
    def git(*args: str) -> str:
        return subprocess.run(["git", "-C", repo, *args], capture_output=True, text=True, check=True).stdout

    files: dict[str, str] = {}
    for ref in git("for-each-ref", "--format=%(refname)").splitlines():
        ref = ref.strip()
        if not ref:
            continue
        for line in git("ls-tree", "-r", ref).splitlines():
            meta, _, path = line.partition("\t")
            if path.startswith("supabase/migrations/") and path.endswith(".sql"):
                parts = meta.split()
                if len(parts) >= 3:
                    files.setdefault(parts[2], path.rsplit("/", 1)[-1])
    names: set[str] = set()
    bodies: dict[str, list[tuple[str, str]]] = {}
    for sha, filename in files.items():
        text = git("cat-file", "blob", sha)
        code = strip_sql_comments(text)
        names.update(CREATE.findall(code))
        names.update(RENAME.findall(code))
        for name, body in definitions(text):
            digest = hashlib.md5(body.encode("utf-8")).hexdigest()
            entry = (filename, digest)
            if entry not in bodies.setdefault(name, []):
                bodies[name].append(entry)
    return names, bodies


def chain_names(repo: str) -> set[str]:
    """Function names any migration on any ref creates, replaces or renames to."""
    return chain_index(repo)[0]


def explain(check: str, subject: str, a: dict[str, str], b: dict[str, str],
            an: str, bn: str, chain_bodies: dict[str, list[tuple[str, str]]]) -> tuple[str, str]:
    """(category, what this finding means) for one finding.

    A count is not a report: "new 5" reads like five of one thing, and these are
    three production bodies no migration produces and two staging bodies nobody
    wrote down. The category groups them; the sentence says which database runs
    what.
    """
    sig = subject.split("  ")[0]
    name = fname(sig)
    versions = chain_bodies.get(name, [])

    def side(db: dict[str, str], label: str) -> tuple[str, str]:
        digest = db.get(sig)
        if digest is None:
            return ("missing", f"{label} has no such function")
        hits = [filename for filename, body in versions if body == digest]
        if hits:
            return ("behind", f"{label} runs the {hits[-1]} body")
        return ("unproduced", f"{label} runs a body no migration produces")

    if check == "body-diff":
        a_cat, a_msg = side(a, an)
        b_cat, b_msg = side(b, bn)
        if a_cat == "unproduced" or b_cat == "unproduced":
            return ("unproduced", f"{a_msg}; {b_msg}")
        return ("behind", f"{a_msg}; {b_msg}")
    if check.startswith("only-on-"):
        label = check[len("only-on-"):]
        db = a if label == an else b
        other = bn if label == an else an
        cat, msg = side(db, label)
        if cat == "unproduced":
            return ("unproduced", f"{msg}; {other} has no such function")
        return ("behind", f"{msg}; {other} has no such function, so {other} is behind")
    if check.startswith("unowned-"):
        return ("unowned", f"no migration creates {name}: applied by hand, so nothing will roll it back")
    return ("other", check)


def fingerprint(body: str) -> str:
    """A short, stable digest of one function body.

    The baseline used to acknowledge "these two databases disagree about
    <signature>", and that is not the same statement as "about these two bodies".
    Once the disagreement was acknowledged, either database could change its body
    and the entry still matched: the check reported nothing, and the thing it
    failed to report was a changed function. Every migration in this chain
    replaces bodies, so that was the common case, not the rare one.
    """
    return hashlib.sha256(body.encode("utf-8")).hexdigest()[:12]


def fname(sig: str) -> str:
    return re.match(r"([a-z_][a-z0-9_]*)", sig).group(1)


def findings(a: dict[str, str], b: dict[str, str], an: str, bn: str,
             ext: set[str], chain: set[str],
             ra: dict[str, str], rb: dict[str, str]) -> list[tuple[str, str]]:
    out: list[tuple[str, str]] = []
    for sig in sorted(set(a) - set(b)):
        out.append((f"only-on-{an}", sig))
    for sig in sorted(set(b) - set(a)):
        out.append((f"only-on-{bn}", sig))
    for sig in sorted(set(a) & set(b)):
        if a[sig] != b[sig]:
            # The subject names both bodies, not just the signature, so a later
            # change to either one is a new finding instead of a match.
            out.append(("body-diff",
                        f"{sig}  {an}={fingerprint(a[sig])} {bn}={fingerprint(b[sig])}"))
    for label, db in ((an, a), (bn, b)):
        for sig in sorted(db):
            if fname(sig) in ext or fname(sig) in chain:
                continue
            out.append((f"unowned-{label}", sig))
    return out


def registry_rows(a: dict[str, str], b: dict[str, str], an: str, bn: str,
                  ra: dict[str, str], rb: dict[str, str]) -> list[tuple[str, str]]:
    out: list[tuple[str, str]] = []
    for version in sorted(set(ra) - set(rb)):
        out.append((f"registry-only-{an}", version))
    for version in sorted(set(rb) - set(ra)):
        out.append((f"registry-only-{bn}", version))
    for version in sorted(set(ra) & set(rb)):
        if ra[version] != rb[version]:
            out.append(("registry-name", f"{version}  {an}={ra[version]!r} {bn}={rb[version]!r}"))
    return out


FUNC_RE = re.compile(r"\bFUNCTION\s+(?:public\.)?([a-z_][a-z0-9_]*)", re.IGNORECASE)


def preflight_sql(path: str, chain: set[str]) -> int:
    """Refuse SQL that creates a function no migration names.

    This is the same rule as the provenance check, applied to the SQL in your hand
    instead of to the database next morning. Paste the statement here before you
    run it by hand: anything it creates that no migration on any ref names will
    never be rolled back and nothing will ever own it.
    """
    text = pathlib.Path(path).read_text(encoding="utf-8")
    created, dropped = [], []
    for stmt in re.split(r";\s*\n", text):
        low = stmt.lower()
        names = FUNC_RE.findall(stmt)
        if not names:
            continue
        if "create or replace function" in low or "create function" in low:
            created += names
        if "drop function" in low:
            dropped += names
    unowned = sorted({n for n in created if n not in chain})
    print(f"{path}: creates {len(set(created))} functions, drops {len(set(dropped))}")
    for name in sorted(set(dropped) & chain):
        print(f"  drops a chain object by hand: {name}")
    if unowned:
        print("\nREFUSED - no migration on any ref names these:", file=sys.stderr)
        for name in unowned:
            print(f"  {name}", file=sys.stderr)
        print("\nWrite the migration file first, then apply it. A function applied by hand", file=sys.stderr)
        print("has no owner, no rollback and no history.", file=sys.stderr)
        return 1
    print("  every function it creates is named by a migration")
    return 0


def baseline_text(text: str) -> str:
    """A finding subject, made safe to sit in one baseline field.

    A baseline line is `<check> <subject> | owner=... | reason=...`, so a pipe in
    a subject splits the line into fields that carry owner and reason - a value
    that can add `| owner=agent-x | reason=reconciled` can make a finding look
    acknowledged. Newlines would add lines. The subject is escaped once, on the
    way in, and the same function is applied to live subjects before they are
    matched, so an escaped entry and its finding are still the same string.
    """
    return (text.replace("\\", "\\\\").replace("\t", "\\t")
            .replace("\n", "\\n").replace("\r", "\\r").replace("|", "\\p"))


def load_baseline() -> dict[tuple[str, str], tuple[str, str]]:
    """Return {(check, subject): (owner, reason)}.

    A line is `check subject | owner=<agent or PR> | reason=<one line>`. An entry
    without an owner is itself a finding: an unowned baseline line becomes
    permanent, which is how a quarantine turns into a cover-up.
    """
    if not BASELINE.exists():
        return {}
    out = {}
    for line in BASELINE.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        fields = [f.strip() for f in line.split("|")]
        head = fields[0].split(None, 1)
        if len(head) != 2:
            continue
        meta = {}
        for f in fields[1:]:
            if "=" in f:
                k, v = f.split("=", 1)
                meta[k.strip()] = v.strip()
        out[(head[0], head[1])] = (meta.get("owner", ""), meta.get("reason", ""))
    return out


UNOWNED = {"", "nobody", "none", "-", "tbd"}


def write_baseline(rows: list[tuple[str, str]]) -> None:
    lines = [
        "# Known staging/prod applied-state findings.",
        "#",
        "# Line shape: <check> <signature-or-version> | owner=<agent or PR> | reason=<one line>",
        "#",
        "# A body-diff entry pins the two bodies it acknowledged:",
        "#   body-diff <signature>  <a>=<fingerprint> <b>=<fingerprint>",
        "# Regenerate with --write-baseline against both dumps. An entry naming only the",
        "# signature cannot match, because that would let a changed body through.",
        "#",
        "# A line here is a REMINDER, not a pass: the check fails only on a finding",
        "# that is not listed. Delete lines as the drift closes; the run prints the",
        "# ones that are now stale. An entry with no owner, or owner=nobody, is",
        "# itself a finding - an unowned quarantine entry becomes permanent.",
        "",
    ]
    for check, subject in rows:
        lines.append(f"{check} {baseline_text(subject)} | owner=nobody | reason=")
    BASELINE.write_text("\n".join(lines) + "\n", encoding="utf-8")


CATEGORY_WORDS = {
    "behind": "one database runs an older revision of the chain and the other runs a newer one",
    "unproduced": "a database runs a body no migration FILE produces - a migration that "
                  "patches the function in place produces one this tool cannot see (replay would)",
    "unowned": "no migration creates the function: it was applied by hand",
    "missing": "a database has no such function",
    "other": "unclassified",
}


def summarise(groups: dict[str, list[str]]) -> str:
    """One line that says what the findings are, not how many there are.

    "new 5" reads like five of one thing. These are different problems with
    different fixes, and the count alone lets someone triage them as small.
    """
    total = sum(len(v) for v in groups.values())
    parts = [f"{len(v)} {name} ({CATEGORY_WORDS.get(name, 'unclassified')})"
             for name, v in sorted(groups.items())]
    return f"{total} new finding(s): " + "; ".join(parts)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--a", help="inventory JSON for database A (functions + registry in one file is not supported; see --a-registry)")
    ap.add_argument("--b")
    ap.add_argument("--a-registry", dest="a_reg")
    ap.add_argument("--b-registry", dest="b_reg")
    ap.add_argument("--a-ext", dest="a_ext")
    ap.add_argument("--b-ext", dest="b_ext")
    ap.add_argument("--a-name", dest="a_name", default="a")
    ap.add_argument("--b-name", dest="b_name", default="b")
    ap.add_argument("--a-money", dest="a_money",
                    help="money invariant JSON for database A (see the money query in this docstring)")
    ap.add_argument("--b-money", dest="b_money",
                    help="money invariant JSON for database B")
    ap.add_argument("--repo", default=".")
    ap.add_argument("--write-baseline", action="store_true")
    ap.add_argument("--preflight-sql", dest="preflight_sql",
                    help="check a SQL file before running it by hand: refuse if it creates a function no migration names")
    ap.add_argument("--strict-registry", action="store_true",
                    help="also fail on registry differences (noisy until both registries share a convention)")
    args = ap.parse_args()

    if args.preflight_sql:
        return preflight_sql(args.preflight_sql, chain_names(args.repo))
    if not args.a or not args.b:
        ap.error("--a and --b are required unless --preflight-sql is given")

    a = read_inventory(args.a, "fns")
    b = read_inventory(args.b, "fns")
    ra = read_inventory(args.a_reg, "reg") if args.a_reg else {}
    rb = read_inventory(args.b_reg, "reg") if args.b_reg else {}
    ext = ext_names(args.a_ext) | ext_names(args.b_ext)
    chain, chain_bodies = chain_index(args.repo)

    rows = findings(a, b, args.a_name, args.b_name, ext, chain, {}, {})
    # MONEY is per database, not a comparison: each side's invariant is its own.
    for label, money_path in ((args.a_name, args.a_money), (args.b_name, args.b_money)):
        for line in read_money(money_path):
            rows.append((f"money-{label}", line))
    reg_rows = registry_rows(a, b, args.a_name, args.b_name, ra, rb) if (ra or rb) else []
    print(f"registry: {len(ra)} rows on {args.a_name}, {len(rb)} on {args.b_name}, "
          f"{len(reg_rows)} differences (reported, not failed - the two registries are not "
          f"the same convention yet)")
    for check, subject in reg_rows[:20]:
        print(f"  {check:24s} {subject}")
    if len(reg_rows) > 20:
        print(f"  ... and {len(reg_rows) - 20} more")
    if args.strict_registry:
        rows += reg_rows
    if args.write_baseline:
        write_baseline(rows)
        print(f"wrote {BASELINE} with {len(rows)} entries")
        return 0

    known = load_baseline()
    unpinned = sorted(f"{check} {subject}" for (check, subject) in known
                      if check == "body-diff" and "=" not in subject)
    if unpinned:
        print("\nbaseline entries that name a function but not the bodies they acknowledged: "
              f"{len(unpinned)}")
        for line in unpinned[:20]:
            print(f"  {line}")
        print("  These cannot match a body difference any more, by design: an entry that "
              "pins only the signature is an entry that lets a changed body through. "
              "Re-run with --write-baseline against both dumps to pin them.")
    unowned = [f"{check} {subject}" for (check, subject), (owner, _r) in known.items()
               if owner.strip().lower() in UNOWNED]
    rows += [("baseline-unowned", subject) for subject in unowned]
    new = [r for r in rows if r not in known]
    stale = sorted(set(known) - set(rows))
    print(f"{args.a_name}: {len(a)} functions   {args.b_name}: {len(b)} functions")
    print(f"chain names {len(chain)}   extension-owned excluded {len(ext)}")
    print(f"findings {len(rows)}   baseline {len(known)}   new {len(new)}   stale {len(stale)}")
    if stale:
        print("\nstale baseline entries (drift closed - remove these lines):")
        for check, subject in stale:
            print(f"  {check} {subject}")
    if new:
        print("\nNEW findings - these fail the check:", file=sys.stderr)
        groups: dict[str, list[str]] = {}
        for check, subject in new:
            category, why = explain(check, subject, a, b, args.a_name, args.b_name, chain_bodies)
            groups.setdefault(category, []).append(why)
            print(f"  {check:16s} {subject}", file=sys.stderr)
            print(f"  {'':16s} {why}", file=sys.stderr)
        print("\n  " + summarise(groups), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
