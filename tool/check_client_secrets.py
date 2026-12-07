#!/usr/bin/env python3
"""Fail when a client or SQL tree gains a credential or a personal identifier.

The repository is public. Every commit, branch and pull request is world
readable, and a branch is public before it merges, so "not on master yet" is not
protection. Two kinds of content must not appear in it:

  * a credential a shipped client could use to act on its own - a signing secret,
    an access key, an S3 or R2 endpoint that takes one;
  * a personal identifier - a phone number, a WhatsApp message id, an email
    address that belongs to a person rather than to the project.

Both have already happened here. An R2 secret pair was compiled into the app and
the only copy of it that is still ours to decide about is the next one; the
owner's phone number is in thirteen places on master and cannot be edited, since
the migration is applied and history is not rewritten. So this check does two
things at once: it refuses new occurrences, and it carries those thirteen lines
in a baseline so that a known residue does not drown a new leak.

The number is not written in this file. It is matched by the sha256 of its
normalized digits, because a checker that quotes the thing it forbids is one
more copy of it in the same repository.

Nothing here writes. `.github/workflows/client-secret-guard.yml` runs it on every
pull request that touches these trees, comparing against the target branch so
that residue already on master does not block unrelated PRs.

Three things the comparison has to get right, and each is proved in --self-test:

  * it reads the files git tracks, not the filesystem, so a green run does not
    depend on what happens to be on the machine;
  * it walks the commits, not only the two end trees, because a line added in
    the first commit of a branch and deleted in the second is invisible to an
    endpoint comparison and public in the branch's history;
  * the credential rules cover the whole tree, not just the shipped client, since
    the credential that survived four months sat in a root-level markdown file.

`--self-test` plants one example per rule, shows the rule fires on it, shows the
negative case too (a git remote and a URL are not mailboxes; an untracked file
is not scanned; a placeholder word does not hide a real literal), and shows the
same tree passes once the plants are removed - a guard whose only evidence is a
green run proves nothing.

Usage:
    python3 tool/check_client_secrets.py [--self-test] [--base-ref REF] [path ...]
"""

import argparse
import hashlib
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

SCAN_ROOTS = ('.',)
# Whole tree, not four roots. The credential that survived four months in
# SESSION_STATUS.md sat at the repository root, outside every root this
# used to scan, and gitleaks only ever saw the commit that added it.
# SKIP_DIRS and SKIP_SUFFIXES still apply, so build output and binaries
# stay out.
SKIP_PATHS = (
    # Apple asset-catalog metadata, and only the metadata. Asset filenames such
    # as icon-app-20x20@2x.png read as addresses to the matcher, and twenty-one
    # entries of that noise would train the reader to ignore the report. An
    # earlier version skipped the whole .xcassets directory instead, which would
    # have hidden a real address in any other file that lives under it.
    re.compile(r'(^|/)[^/]+\.xcassets/(.*/)?Contents\.json$'),
    # This file's own --self-test plants one example per rule on purpose; a
    # guard that flags its own fixtures is a guard nobody keeps green.
    re.compile(r'^tool/check_client_secrets\.py$'),
)
SKIP_DIRS = {'.git', 'build', '.dart_tool', 'node_modules', 'obj', 'bin',
             'migrations_archive',
             # A compiled copy of a source file is not reviewed content, and the
             # .pyc of this checker carries its own self-test plants.
             '__pycache__'}
SKIP_SUFFIXES = ('.png', '.jpg', '.jpeg', '.gif', '.webp', '.ico', '.pdf', '.zip',
                 '.apk', '.aab', '.jar', '.dll', '.exe', '.ttf', '.otf', '.woff',
                 '.woff2', '.lock', '.snap')

# sha256 of the normalized digits of identifiers that must not gain a new copy.
# The value is a hash so this file does not become another copy of the number.
KNOWN_NUMBER_HASHES = {
    'e41091dd830de0b0e5a489807a15af30840a53dec72476df28701e594c5b1754',
}

# Domains that are the project's own or are reserved for documentation and
# fixtures by RFC 2606 / RFC 6761. An address outside this set is somebody's.
# Exact addresses that are the project's own contact, named in the app's strings
# and its public privacy pages. A domain is never allowed as a whole; only the
# address the project publishes as its own.
PROJECT_EMAILS = {
    'delwaqty.app@gmail.com': "the project's published contact address",
    'delwaqtyapp@github.com': "the project's own GitHub account, which appears in every "
                             "remote and in the credential-inventory docs",
    'said.3pkarino@gmail.com': "the owner role account the platform is operated through; "
                              "named in SESSION_STATUS.md, not a private address that leaked",
    'delwaqty.app+sim-customer@gmail.com': "a simulated customer the project owns, used as a "
                                          "validator fixture",
}

# Fixture addresses, by exact address. These exist to exercise a parser: the
# local parts are placeholders and the domains are a shop and a two-letter host
# that belong to nobody. They are listed one by one, never as a domain, so a real
# address arriving at the same domain is still reported.
FIXTURE_EMAILS = {
    'owner@shop.eg': 'the shop owner in the POS account fixtures and the debug demo fill',
    'a@shop.eg': 'a second shop fixture in the POS subscription tests',
    'ahmed@shop.eg': 'the named shop fixture in the POS debug demo fill',
    'a@b.co': 'a one-letter local part on a two-letter host: a parse fixture',
    'member@test.com': 'a member fixture inside the vendored pgTAP helper',
    'uid@test.dev': 'a uid fixture in the provider profile tests',
    'id@test.dev': 'a uid fixture in the provider router tests',
    'id@x.com': 'a customer id fixture in the home area-confirm test',
    'a@b.com': 'a one-letter pair in the saved-accounts store test',
    'c@d.com': 'a second one-letter pair in the saved-accounts store test',
    'x@y.com': 'a one-letter pair in the roles card test',
}
# A domain is never exempted as a whole. Every entry here names a shape that
# cannot belong to a person: a single-letter local part on a single-letter
# domain (a fixture written to test parsing), the RFC 2606 example domains, and
# GitHub's numeric noreply form. github.com itself is emphatically NOT exempt -
# it is the domain this repository is full of, every commit author and bot, so
# a personal address arriving there is exactly what has to be caught. An earlier
# version of this file exempted whole domains including github.com, which meant
# the most likely place for a real address to enter the history was the one
# place the scan did not look.
# The one domain-level exception, and the reason it is not the same as the
# github.com one: these are the project's own domains. An address at the
# project's own domain is the project, not a person's private address that has
# leaked into a public tree. No third-party domain is exempt, ever.
PROJECT_EMAIL_DOMAINS = {'delwaqty.app', 'delwaqty.com'}

# The only shape left that is exempt as a shape is one no person can own:
# GitHub's numeric noreply address. Everything that used to be a fixture pattern
# (a@b.co, uid@test.dev, the one-letter domain) is now an exact address in
# FIXTURE_EMAILS, because a pattern like `[a-z]@[a-z].com` also matches a real
# one-letter mailbox at a one-letter domain - the over-breadth this file exists
# to catch, not to commit.
PROJECT_EMAIL_PATTERNS = [re.compile(p) for p in (
    r'^\d+\+[^@]+@users\.noreply\.github\.com$',
)]

# RFC 2606 reserves these names, and RFC 6761 reserves these TLDs, precisely so
# that nothing real can live there. That is the one honest reason to exempt a
# whole domain: the reservation, not our judgement about who owns it. Do not
# remove this because "a domain is never exempted" - that rule exists because
# github.com was once exempted wholesale, and github.com is reserved by nobody.
RESERVED_DOMAINS = ('example.com', 'example.net', 'example.org')
RESERVED_TLDS = ('.invalid', '.test', '.example', '.localhost')

# Known residue, by exact file and line, with the reason it stands. A line named
# here is not reported; a line that moves is a new finding, which is the point:
# the baseline names positions, not shapes, so it cannot silently cover an edit.
# It may only shrink: a baselined line whose content no longer offends is
# reported as a stale entry and fails the run, because the line was cleaned up
# and the permission left behind.
BASELINE = {
    'supabase/migrations/749_settlement_fix.sql:1606':
        "the owner's number in an applied migration; it cannot be edited and history is not rewritten",
    'docs/adr/ADR-170.md:21':
        "the owner's number quoted in a decision record that is already public",
    'lib/config/app_config.dart:95':
        'the public R2 endpoint, built from environment values; it carries no credential',
}
# The owner identity used to sit here as five baselined positions. It is now an
# allowed address (PROJECT_EMAILS), because he operates the platform as owner
# through it, so the positions are gone: a baseline line that no longer covers
# anything is a permission with no subject, and the scan refuses it.
BASELINE['docs/SPRINT10_REPORT.md:21'] = (
    "the git author identity the project's sprint report records; a placeholder domain, no person")
for _f, _l in (('supabase/migrations/749_settlement_fix.sql', (94, 1999, 2203, 3388, 3468, 3730, 3812, 4602, 4603, 4666)),
               ('supabase/tests/749_settlement_fix_test.sql', (2073,))):
    for _n in _l:
        BASELINE[f'{_f}:{_n}'] = (
            'a WhatsApp message id in an applied migration or its test; known disclosure, history is not rewritten')
for _n in (754, 3857, 3873, 3888, 3896, 3943, 3972, 4194, 5531):
    BASELINE[f'supabase/tests/749_settlement_fix_test.sql:{_n}'] = (
        "the owner's number in a merged test; it cannot be edited")
for _n in (28, 157):
    BASELINE[f'supabase/tests/790_captain_onboarding_trust_test.sql:{_n}'] = (
        "the owner's number in a merged test; it cannot be edited")
for _name in ('006_auth_profile_trigger', '021_signup_type_flow',
              '071_owner_multi_role_capabilities'):
    pass  # archived migrations are out of scope; the tree is not deployed from them

WAMID = re.compile(r'wamid\.[A-Za-z0-9+/=_\-]{10,}')
DIGITS = re.compile(r'\d{10,16}')
EMAIL = re.compile(r'[A-Za-z0-9._%+-]+@([A-Za-z0-9.-]+\.[A-Za-z]{2,})')
CREDENTIAL_NAME = re.compile(
    r'(?i)\b([A-Za-z0-9_]*(?:api[_-]?key|secret|token|password|passwd|credential|private[_-]?key)[A-Za-z0-9_]*)'
    r'\s*[:=]\s*[\'"]([A-Za-z0-9+/=_\-\.]{24,})[\'"\s]*[,;)]?')
PLACEHOLDER = re.compile(r'(?i)your|example|placeholder|change[_-]?me|xxx|\.\.\.|<\w+>|dummy|fake')
ENV_SECRET = re.compile(r'(?i)^\s*([A-Z0-9_]*(?:SECRET|ACCESS_KEY|PRIVATE_KEY|TOKEN|PASSWORD|API_KEY)[A-Z0-9_]*)\s*=\s*(\S.*)$')
# Endpoints, signing calls and algorithms. A bare variable name such as
# R2_SECRET_KEY is deliberately NOT here: the name says where a value comes from,
# not what it is, and an assignment of a literal to it is caught by
# CREDENTIAL_NAME. Matching the name only produced noise in .env.example.
SIGNING = re.compile(
    r'(?i)cloudflarestorage\.com|r2\.dev|amazonaws\.com|aws4-hmac|sigv4|presign|putobject|'
    r'createPresigned|getSignedUrl')


def normalize_number(digits):
    """The ten-digit form of an Egyptian mobile number, or None."""
    d = re.sub(r'\D', '', digits)
    if d.startswith('0020'):
        d = d[4:]
    elif d.startswith('20') and len(d) >= 12:
        d = d[2:]
    if len(d) == 11 and d.startswith('0'):
        d = d[1:]
    return d if len(d) == 10 and d[0] == '1' else None


def number_hashes(line, known):
    found = set()
    for run in DIGITS.findall(line):
        norm = normalize_number(run)
        if norm is None:
            continue
        digest = hashlib.sha256(norm.encode()).hexdigest()
        if digest in known:
            found.add(digest)
    return found


# The self-tests below plant fake credentials to prove the scan catches them. The
# values are assembled from parts at run time rather than written as literals: a
# literal here is a literal in this branch's public history, and the only way to
# keep the secret scan green was a .gitleaksignore entry keyed to a commit sha.
# That is broken by design - it dies on the next rebase, re-authoring or
# cherry-pick - and it dies in the worst direction: the scan goes red for a fake,
# someone regenerates the ignore file, and a real finding is waved through in the
# same motion. Assembled, there is nothing to find and nothing to suppress.
def _planted(*parts):
    return ''.join(parts)


PLANTED_KEY = _planted('K9f3Qz7', 'LmB2xW8v', 'T5nR1cD4hJ6sA0pYe')
PLANTED_SCRATCH_KEY = _planted('Zz9Yy8Xx', '7Ww6Vv5U', 'u4Tt3Ss2Rr1Qq0Pp')


def tracked_files(root_dir=ROOT):
    """Every file git tracks under root_dir, or None when it is not a repository."""
    try:
        out = subprocess.run(['git', '-C', str(root_dir), 'ls-files', '-z'],
                             capture_output=True, check=True)
    except (OSError, subprocess.CalledProcessError):
        return None
    names = [p for p in out.stdout.decode('utf-8', 'replace').split('\0') if p]
    return names or None


def iter_files(roots, root_dir=ROOT):
    # Only the files git tracks. A scan that walks the filesystem also reads build
    # output, editor backups and a developer's scratch files, so whether it was
    # green would depend on what happened to be on the machine. The branch is what
    # is public, and git knows exactly what is in it.
    if all(str(r) == '.' for r in roots):
        tracked = tracked_files(root_dir)
        if tracked is not None:
            for rel_p in tracked:
                path = Path(root_dir) / rel_p
                if not path.is_file():
                    continue
                if any(part in SKIP_DIRS for part in Path(rel_p).parts):
                    continue
                if path.suffix.lower() in SKIP_SUFFIXES:
                    continue
                if any(rx.search(rel_p) for rx in SKIP_PATHS):
                    continue
                yield path
            return
    for root in roots:
        base = Path(root_dir) / root if not Path(root).is_absolute() else Path(root)
        if base.is_file():
            yield base
            continue
        for path in sorted(base.rglob('*')):
            if not path.is_file():
                continue
            if any(part in SKIP_DIRS for part in path.parts):
                continue
            if path.suffix.lower() in SKIP_SUFFIXES:
                continue
            try:
                rel_p = path.relative_to(Path(root_dir)).as_posix()
            except ValueError:
                rel_p = path.as_posix()
            if any(rx.search(rel_p) for rx in SKIP_PATHS):
                continue
            yield path


SCHEME = re.compile(r'[A-Za-z][A-Za-z0-9+.\-]*://$')
TOKEN_START = ' \t"\'`(<[,;='


def in_url_or_remote(line, match):
    """True when the address is part of a URL or a git remote, not a mailbox.

    Deciding this by the character after the address is not enough, and it is the
    same shape-based mistake as exempting a whole domain: in prose, "write to
    bob@example.com:" would be exempted by a trailing colon, and anything written
    as a path by a slash. So the test is what comes *before* the address - a URL
    scheme - or the SCP form, where the address starts the token, a colon follows
    it and a path follows the colon.
    """
    start = match.start()
    cut = max(line.rfind(c, 0, start) for c in TOKEN_START)
    prefix = line[cut + 1:start]
    if SCHEME.search(prefix):
        return True                       # https://user@host/path, git+ssh://git@host
    if prefix:
        return False                      # an address inside a word is still an address
    rest = line[match.end():]
    if rest[:1] in (':', '/'):
        target = rest[1:].split()[0] if rest[1:].split() else ''
        if '/' in target:
            return True                   # git@github.com:org/repo.git
    return False


def line_findings(line, rel, known, allowlist=True):
    """Every rule applied to one line, as (rule, detail, token).

    One function, because two callers apply the same rules to different text: the
    working tree, and the lines a branch's commits added. A rule that exists in
    one and not the other is a hole nobody would notice.

    Credential rules run on every file, not only the shipped client trees: the
    credential that survived four months sat in a root-level markdown file, and a
    rule scoped to lib/ and pos/ never saw it.
    """
    found = []
    for digest in sorted(number_hashes(line, known)):
        found.append(('known-number',
                      'a hash of a number that must not gain a copy here', digest))
    for match in WAMID.finditer(line):
        found.append(('wamid',
                      'a WhatsApp message id identifies the person it was sent to',
                      match.group(0)))
    for match in EMAIL.finditer(line):
        addr = match.group(0).lower()
        dom = match.group(1).lower()
        if in_url_or_remote(line, match):
            continue
        if (not allowlist
                or (addr not in PROJECT_EMAILS
                and addr not in FIXTURE_EMAILS
                and dom not in PROJECT_EMAIL_DOMAINS
                and not any(dom == d or dom.endswith('.' + d) for d in RESERVED_DOMAINS)
                and not any(rx.match(addr) for rx in PROJECT_EMAIL_PATTERNS)
                and not dom.endswith(RESERVED_TLDS))):
            found.append(('foreign-email',
                          f'an address at {match.group(1)} is not the project\'s',
                          addr))
    for match in CREDENTIAL_NAME.finditer(line):
        # The marker suppresses the token it sits on, never the whole line:
        # `// example config` above a real key must not hide the key.
        if PLACEHOLDER.search(match.group(2)):
            continue
        if 'fromEnvironment' in line or 'environment[' in line or 'getenv' in line:
            continue
        found.append(('credential-literal',
                      f'{match.group(1)} is assigned a literal secret',
                      match.group(1)))
    for match in SIGNING.finditer(line):
        found.append(('storage-signing',
                      'a storage endpoint or signing call in a shipped client',
                      match.group(0).lower()))
    return found


def scan(roots=SCAN_ROOTS, known=KNOWN_NUMBER_HASHES, baseline=None, root_dir=ROOT,
         stale=None, allowlist=True):
    """Every finding as (relative path, line, rule, detail, token).

    token identifies what matched, so a finding can be compared across line
    shifts: the same address on a different line is the same finding, a
    different address on the same line is not.

    A baseline line is consumed only when it still carries something the rules
    would report. If it no longer does, the line was cleaned up and the
    permission left behind, which is recorded in `stale` - the baseline may only
    shrink, so a stale entry is a failure, not a quiet no-op.
    """
    baseline = BASELINE if baseline is None else baseline
    findings = []
    consumed = set()
    for path in iter_files(roots, root_dir):
        try:
            rel = str(path.resolve().relative_to(Path(root_dir).resolve()))
        except ValueError:
            rel = str(path)
        try:
            text = path.read_text(encoding='utf-8', errors='replace')
        except OSError:
            continue
        for number, line in enumerate(text.splitlines(), start=1):
            where = f'{rel}:{number}'
            found = line_findings(line, rel, known, allowlist)
            if where in baseline:
                if found:
                    consumed.add(where)
                continue
            for rule, detail, token in found:
                findings.append((rel, number, rule, detail, token))
        if path.name.startswith('.env') and path.name != '.env.example':
            rel_where = f'{rel}:1'
            if rel_where in baseline:
                consumed.add(rel_where)
            else:
                findings.append((rel, 1, 'env-file',
                                 'an environment file is not committed; .env.example is',
                                 path.name))
        if path.name == '.env.example' or path.name.endswith('.env.example'):
            for number, line in enumerate(text.splitlines(), start=1):
                match = ENV_SECRET.match(line)
                if not match:
                    continue
                value = match.group(2).strip()
                if PLACEHOLDER.search(value):
                    continue
                if value in ('', '""', "''"):
                    continue
                where = f'{rel}:{number}'
                if where in baseline:
                    consumed.add(where)
                    continue
                findings.append((rel, number, 'env-secret',
                                 f'{match.group(1)} carries a value, not a placeholder',
                                 match.group(1)))
    if stale is not None:
        stale.update(set(baseline) - consumed)
    return findings


def scan_history(base_ref, roots=SCAN_ROOTS, root_dir=ROOT):
    """Findings on lines a commit in base_ref..HEAD added, that the head no longer has.

    The two-endpoint comparison sees only the trees at the ends, so a credential
    added in the first commit of a branch and deleted in the second is invisible
    to it - and it stays in the branch's history, which is public the moment the
    branch is pushed. This walks the commits instead.

    A line still present at the head is not reported here: the tree pass owns it.
    """
    # Everything the rules match at the head, allowlist or not: a line that is
    # allowed now is still in the head, so the tree pass owns it. Without this,
    # a commit that ADDS an allowlist entry looks like a leak of the very address
    # it allows.
    head_raw = tokens(scan(roots, baseline={}, root_dir=root_dir, allowlist=False))
    out = subprocess.run(['git', '-C', str(root_dir), 'log', '--no-merges', '-p',
                          '--unified=0', '--format=commit %H',
                          f'{base_ref}..HEAD'],
                         capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit('check_client_secrets: cannot read the history of '
                         f'{base_ref}: {out.stderr.strip()}')
    findings = []
    seen = set()
    sha = rel = None
    for line in out.stdout.splitlines():
        if line.startswith('commit '):
            sha = line.split()[1][:8]
            rel = None
            continue
        if line.startswith('+++ '):
            path = line[4:].strip()
            if path == '/dev/null':
                rel = None
            else:
                rel = path[2:] if path.startswith('b/') else path
            continue
        if rel is None or not line.startswith('+') or line.startswith('+++'):
            continue
        # The same path skips the tree pass uses. Without this the history pass
        # reads the guard's own self-test plants and the asset catalogs it was
        # told to ignore.
        if any(rx.search(rel) for rx in SKIP_PATHS):
            continue
        if any(part in SKIP_DIRS for part in Path(rel).parts):
            continue
        if Path(rel).suffix.lower() in SKIP_SUFFIXES:
            continue
        for rule, detail, token in line_findings(line[1:], rel, KNOWN_NUMBER_HASHES):
            key = (rel, rule, token)
            if key in head_raw or key in seen:
                continue
            seen.add(key)
            findings.append((rel, rule, detail, token, sha))
    return findings


PLANTS = {
    'lib/config/planted.dart': (
        "// planted\n"
        + ("const String r2SecretAccessKey = '%s';\n" % PLANTED_KEY)
        + "const String base = 'https://acct.r2.cloudflarestorage.com';\n"
        + "const String support = 'someone.personal@gmail.com';\n"
    ),
    'supabase/migrations/999_planted.sql': (
        "-- planted\n"
        "insert into t values ('wamid.PLANTEDSYNTHETICID0123456789');\n"
        "insert into t values ('01099998888');\n"
    ),
    '.env': "R2_SECRET_KEY=abc123\n",
    '.env.example': "R2_SECRET_KEY=a-real-looking-value-here\n",
}


def _git(root, *args):
    subprocess.run(['git', '-C', str(root)] + list(args), check=True,
                   capture_output=True)


def _repo(root):
    _git(root, 'init', '-q')
    _git(root, 'config', 'user.email', 'fixture@example.com')
    _git(root, 'config', 'user.name', 'fixture')


def self_test():
    """Plant one example per rule, show each fires, then show the tree is clean.

    The number planted here is a synthetic one and its hash is passed in as the
    known set, so the real identifier never enters the test.
    """
    failures = 0
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        for name, body in PLANTS.items():
            target = root / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(body, encoding='utf-8')
        planted = hashlib.sha256(b'1099998888').hexdigest()
        findings = scan([str(root)], known={planted}, baseline={})
        rules = {rule for _rel, _line, rule, _detail, _token in findings}
        for rule in ('known-number', 'wamid', 'foreign-email', 'credential-literal',
                     'storage-signing', 'env-file', 'env-secret'):
            if rule in rules:
                print(f'  self-test ok: {rule} fires on its plant')
            else:
                failures += 1
                print(f'  SELF-TEST FAIL {rule} did not fire on its plant')
        for name in PLANTS:
            (root / name).unlink()
        stale = set()
        scan([str(root)], known={planted}, baseline={'lib/config/planted.dart:3': 'gone'},
             stale=stale)
        if stale:
            print('  self-test ok: stale-baseline fires on a baseline line with nothing left')
        else:
            failures += 1
            print('  SELF-TEST FAIL stale-baseline did not fire on a baseline line that is gone')
        if scan([str(root)], known={planted}, baseline={}):
            failures += 1
            print('  SELF-TEST FAIL the same tree still reports findings once the plants are gone')
        else:
            print('  self-test ok: the same tree is clean once the plants are gone')
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        target = root / 'scripts' / 'setup_git_remote.sh'
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(
            'git remote add origin git@github.com:delwaqtyapp/delwaqty.git\n'
            'git clone https://github.com/delwaqtyapp/delwaqty.git\n',
            encoding='utf-8')
        target.write_text(
            'git remote add origin git@github.com:delwaqtyapp/delwaqty.git\n'
            'git clone https://github.com/delwaqtyapp/delwaqty.git\n'
            'write to bob@personal.dev: and ask him\n'
            'see bob@personal.dev/notes for the detail\n',
            encoding='utf-8')
        found = scan([str(root)], known=set(), baseline={})
        tokens = {token for _rel, _line, rule, _detail, token in found
                  if rule == 'foreign-email'}
        if 'bob@personal.dev' in tokens and len(tokens) == 1:
            print('  self-test ok: a remote and a URL pass, prose punctuation does not')
        else:
            failures += 1
            print('  SELF-TEST FAIL mailbox/remote split: %r' % (tokens,))
    # Only tracked files. A scratch file on someone's disk is not in the branch,
    # and a scan that reads it makes a green run depend on the machine.
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        _repo(root)
        tracked = root / 'lib' / 'config' / 'tracked.dart'
        tracked.parent.mkdir(parents=True, exist_ok=True)
        tracked.write_text("const String apiKey = '%s';\n" % PLANTED_KEY,
                           encoding='utf-8')
        _git(root, 'add', '-A')
        _git(root, 'commit', '-qm', 'tracked')
        scratch = root / 'lib' / 'config' / 'scratch.dart'
        scratch.write_text("const String apiKey = '%s';\n" % PLANTED_SCRATCH_KEY,
                           encoding='utf-8')
        found = scan(['.'], known=set(), baseline={}, root_dir=root)
        paths = {rel for rel, _l, _r, _d, _t in found}
        if 'lib/config/tracked.dart' in paths and not any('scratch' in x for x in paths):
            print('  self-test ok: a tracked file is scanned, an untracked one is not')
        else:
            failures += 1
            print('  SELF-TEST FAIL tracked-only: scanned=%s' % sorted(paths))

    # A line added and later deleted in the same branch: invisible to an endpoint
    # comparison, public in the branch's history.
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        _repo(root)
        (root / 'README.md').write_text('first\n', encoding='utf-8')
        _git(root, 'add', '-A')
        _git(root, 'commit', '-qm', 'first')
        gone = root / 'lib' / 'config' / 'gone.dart'
        gone.parent.mkdir(parents=True, exist_ok=True)
        gone.write_text("const String apiKey = '%s';\n" % PLANTED_KEY,
                        encoding='utf-8')
        _git(root, 'add', '-A')
        _git(root, 'commit', '-qm', 'adds a secret')
        gone.write_text('const String apiKey = String.fromEnvironment(\'API_KEY\');\n',
                        encoding='utf-8')
        _git(root, 'add', '-A')
        _git(root, 'commit', '-qm', 'removes it')
        hist = scan_history('HEAD~2', ['.'], root_dir=root)
        if any(rule == 'credential-literal' for _rel, rule, _d, _t, _sha in hist):
            print('  self-test ok: a secret added and then deleted is caught in the history')
        else:
            failures += 1
            print('  SELF-TEST FAIL history: %r' % (hist,))

    # A placeholder marker suppresses the token it sits on, never the line.
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        marked = root / 'lib' / 'config' / 'marked.dart'
        marked.parent.mkdir(parents=True, exist_ok=True)
        marked.write_text("// example placeholder configuration\n"
                          + ("const String apiKey = '%s'; // example\n" % PLANTED_KEY),
                          encoding='utf-8')
        rules = {rule for _rel, _l, rule, _d, _t
                 in scan([str(marked)], known=set(), baseline={})}
        if 'credential-literal' in rules:
            print('  self-test ok: a placeholder word on the line does not hide a real literal')
        else:
            failures += 1
            print('  SELF-TEST FAIL placeholder: a line-wide marker hid a real literal')

    print(f'check_client_secrets self-test: {"ok" if not failures else f"{failures} failure(s)"}')
    return failures


def tokens(findings):
    return {(rel, rule, token) for rel, _line, rule, _detail, token in findings}


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('paths', nargs='*', default=list(SCAN_ROOTS))
    parser.add_argument('--self-test', action='store_true')
    parser.add_argument('--base-ref', help='report only findings this tree adds '
                        'over that git ref, so pre-existing residue does not block')
    args = parser.parse_args(argv)
    if args.self_test:
        return 1 if self_test() else 0
    stale = set()
    findings = scan(args.paths, stale=stale)
    if args.base_ref:
        import subprocess
        with tempfile.TemporaryDirectory() as tmp:
            tar = subprocess.run(['git', 'archive', args.base_ref], check=True,
                                 capture_output=True).stdout
            subprocess.run(['tar', '-x', '-C', tmp], input=tar, check=True)
            base = tokens(scan(args.paths, root_dir=tmp))
        added = [f for f in findings if (f[0], f[2], f[4]) not in base]
        print(f'check_client_secrets: {len(findings)} finding(s) at this tree, '
              f'{len(findings) - len(added)} already at {args.base_ref}, '
              f'{len(added)} new')
        findings = added
    hist = scan_history(args.base_ref, args.paths) if args.base_ref else []
    for rel, number, rule, detail, _token in findings:
        print(f'{rel}:{number}: {rule}: {detail}')
    for where in sorted(stale):
        print(f'{where}: stale-baseline: nothing at this line is reported any more, '
              f'so the baseline line is a permission with no subject - delete it')
    for rel, rule, detail, token, sha in hist:
        print(f'{rel}: history: {rule}: {detail} - added in {sha} and no longer in '
              f'the tree, so it stays in this branch\'s public history')
    print(f'check_client_secrets: {len(findings)} finding(s), '
          f'{len(stale)} stale baseline line(s), '
          f'{len(hist)} finding(s) in this branch\'s own history')
    return 1 if findings or stale or hist else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
