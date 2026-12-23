#!/usr/bin/env python3
"""livebody - the body a function actually runs, and where it came from.

WHY THIS EXISTS. "Which definition is live" is a different question for every function in this
chain, because it uses three mechanisms and only the last one wins: CREATE OR REPLACE, an anchor
rewrite inside a DO block, and a drop-and-re-create in a later file. Two lanes read the file they
had open and cited it - 601:548 for _wallet_credit - when the live body was a later one, because
a later file dropped the function and created it again. The guards happened to be identical, so
the finding survived by luck. This answers the question once, with provenance, so a reviewer
cites it instead of re-deriving the chain.

WHAT IT WILL NOT DO. Where the body is not in any file text it refuses and says why. A body
assembled by pg_get_functiondef string surgery is the server's printed form and no file contains
it; a body installed by EXECUTE inside a DO block is built at run time. Returning the last literal
CREATE in those cases is the exact mistake this module exists to prevent.

Usage:
    python3 tool/livebody.py _wallet_credit
    python3 tool/livebody.py create_order --json
    python3 tool/livebody.py _insurance_enabled --root .

Exit: 0 resolved, 1 refused (and it says why, with the sites), 2 bad invocation.
"""

from __future__ import annotations

import argparse
import glob
import json
import os
import re
import sys
from dataclasses import dataclass, field
from typing import List, Optional

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sqlbody  # noqa: E402


class Refused(Exception):
    """The body cannot be derived from file text, and the reason is not a guess."""

    def __init__(self, message, index=None):
        super().__init__(message)
        self.index = index


def chain_order(path):
    """Sort key for a migration path: the number as a number, then the letter, then the name.

    NOT plain sorted(). "1166_x.sql" sorts before "410_y.sql" as text, and replaying the chain in
    that order applies later rewrites before earlier installs - the body carried forward is then a
    body no database ever had. This is the order the chain itself applies.
    """
    base = os.path.basename(path)
    m = re.match(r'^(\d+)([a-z]?)_', base)
    return (int(m.group(1)), m.group(2), base) if m else (10 ** 9, '', base)


def chain_paths(directory):
    """Every migration in chain order. An empty directory is a failure, not a pass."""
    paths = sorted(glob.glob(os.path.join(directory, '*.sql')), key=chain_order)
    if not paths:
        raise Refused('no migration files in %s' % directory)
    return paths


_SCAN_CACHE = {}


def scan(path):
    """(text, events) for a migration, cached: a resolver run touches every file once per name,
    and a test that resolves four names should not read the tree four times."""
    try:
        stamp = os.path.getmtime(path)
    except OSError:
        stamp = None
    hit = _SCAN_CACHE.get(path)
    if hit is not None and hit[0] == stamp:
        return hit[1], hit[2]
    text = sqlbody.read_text(path)
    events = list(sqlbody._events(text))
    _SCAN_CACHE[path] = (stamp, text, events)
    return text, events


def _line_of(text, offset):
    return text[:offset].count('\n') + 1


@dataclass
class Provenance:
    file: str
    line: int
    mechanism: str

    def __str__(self):
        return '%s:%d (%s)' % (self.file, self.line, self.mechanism)


@dataclass
class Resolution:
    name: str
    definitions: int = 0
    body: Optional[str] = None
    md5: Optional[str] = None
    length: Optional[int] = None
    provenance: Optional[Provenance] = None
    stages: int = 0
    refusals: List[str] = field(default_factory=list)

    @property
    def resolved(self):
        return self.body is not None and not self.refusals


def _blocks(events):
    """The DO blocks in a file's events, as (offset, content)."""
    for offset, kind, payload in events:
        if kind in ('create', 'drop'):
            continue
        yield payload.start, (payload.content or '')


def surgery_sites(paths, bare):
    """[(index, file, line)] where a block REWRITES this function out of pg_get_functiondef output.

    Reading pg_get_functiondef is not surgery: most uses in this chain are checks - an md5 against
    a pin, a position() that must be non-zero - and a detector that counted those refused
    _wallet_credit over a precondition at 1166:74 that only verifies the body it then replaces
    with a literal CREATE. A rewrite reads the printed body, applies replace(), and EXECUTEs the
    result. It also has to BE about this function: a block that rewrites another function and
    merely calls this one is not a rewrite of it.
    """
    sites = []
    for index, path in enumerate(paths):
        text, events = scan(path)
        if 'pg_get_functiondef' not in text:
            continue
        for offset, block in _blocks(events):
            upper = block.upper()
            if 'PG_GET_FUNCTIONDEF' not in upper or 'REPLACE(' not in upper or 'EXECUTE' not in upper:
                continue
            if sqlbody._function_named_by(block) == bare:
                sites.append((index, os.path.basename(path), _line_of(text, offset)))
    return sites


def execute_sites(paths, bare):
    """[(index, file, line)] where a block installs this function with EXECUTE, not a CREATE."""
    sites = []
    pattern = re.compile(r"EXECUTE\s+.*?CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+(?:public\.)?%s\b"
                         % re.escape(bare), re.I | re.S)
    for index, path in enumerate(paths):
        text, events = scan(path)
        if 'EXECUTE' not in text.upper():
            continue
        for offset, block in _blocks(events):
            if pattern.search(block):
                sites.append((index, os.path.basename(path), _line_of(text, offset)))
    return sites


def _walk(paths, bare):
    """Carry the body through the chain in order, and say where each step came from.

    Returns (body, provenance, stages, winner) where winner is the index of the file that last
    touched it. Raises Refused at the first anchor that is not in the body it is applied to, and
    carries that file's index so the caller can name an earlier surgery as the cause.
    """
    body = None
    provenance = None
    winner = -1
    stages = 0
    for index, path in enumerate(paths):
        text, events = scan(path)
        base = os.path.basename(path)
        for offset, kind, payload in events:
            if kind in ('create', 'drop'):
                if payload.name != bare:
                    continue
                stages += 1
                line = _line_of(text, offset)
                if kind == 'create' and payload.body is not None:
                    body = payload.body.text
                    provenance = Provenance(base, line, 'CREATE OR REPLACE')
                else:
                    body = None
                    provenance = Provenance(base, line, 'DROP')
                winner = index
                continue
            block = payload.content or ''
            pairs = sqlbody.replace_pairs(block)
            if not pairs or sqlbody._function_named_by(block) != bare:
                continue
            if body is None:
                raise Refused('%s:%d rewrites %s before any file installs it'
                              % (base, _line_of(text, payload.start), bare), index)
            for anchor, _ in pairs:
                if anchor not in body:
                    raise Refused('the anchor at %s:%d is not in the body carried from %s'
                                  % (base, _line_of(text, payload.start),
                                     provenance.file if provenance else 'nowhere'), index)
            for anchor, replacement in pairs:
                body = body.replace(anchor, replacement)
            provenance = Provenance(base, _line_of(text, payload.start),
                                    'anchor rewrite in a DO block')
            winner = index
            stages += 1
    return body, provenance, stages, winner


def resolve(name, paths=None, directory='supabase/migrations'):
    """The live body for `name`, or a refusal that names the mechanism and its sites."""
    bare = name.split('.')[-1].lower()
    paths = list(paths) if paths is not None else chain_paths(directory)
    result = Resolution(bare)

    # The definition count is printed on every run, refusal included: a list that was cut short
    # must not be able to look complete.
    for path in paths:
        text, events = scan(path)
        for offset, kind, payload in events:
            if kind in ('create', 'drop') and payload.name == bare:
                result.definitions += 1

    try:
        body, provenance, stages, winner = _walk(paths, bare)
    except Refused as refusal:
        cause = [s for s in surgery_sites(paths, bare)
                 if refusal.index is None or s[0] <= refusal.index]
        if cause:
            result.refusals.append(
                'the body is not the one the files describe: %s rewrites it out of '
                'pg_get_functiondef output, and the walk breaks after that at %s'
                % (', '.join('%s:%d' % (f, l) for _, f, l in cause), refusal))
        else:
            result.refusals.append(str(refusal))
        return result

    if body is None:
        result.refusals.append('no file in the chain installs %s and none drops it last' % bare)
        return result

    # A surgery BEFORE the winning literal definition is superseded by it: 610 rewrites
    # _wallet_credit out of pg_get_functiondef output, and 1166 then drops the function and
    # creates it again, so the surgery leaves nothing behind. A site at or after the winner is the
    # last word, and then no file text is the body.
    late_surgery = [s for s in surgery_sites(paths, bare) if s[0] >= winner]
    late_execute = [s for s in execute_sites(paths, bare) if s[0] >= winner]
    if late_surgery:
        result.refusals.append(
            'assembled by pg_get_functiondef string surgery at %s (%d site(s) at or after the last '
            'literal definition) - the server prints the body, so no file text is the body'
            % (', '.join('%s:%d' % (f, l) for _, f, l in late_surgery), len(late_surgery)))
    if late_execute:
        result.refusals.append(
            'installed by EXECUTE inside a DO block at %s (%d site(s) at or after the last literal '
            'definition) - the text is built at run time, so no file text is the body'
            % (', '.join('%s:%d' % (f, l) for _, f, l in late_execute), len(late_execute)))
    if result.refusals:
        return result

    # The replay is a second, independent path to the same body. Two paths that agree are evidence;
    # one path is this module's own opinion.
    try:
        replay = sqlbody.replay_chain(paths, bare)
    except sqlbody.SqlBodyError as error:
        result.refusals.append('the chain replay refused where the walk did not: %s' % error)
        return result
    replayed = replay.stages[-1]
    if replayed.md5 != sqlbody.md5_of(body):
        result.refusals.append(
            'the walk and the replay disagree: walk %s/%d, replay %s/%s at %s'
            % (sqlbody.md5_of(body)[:8], len(body), replayed.md5 and replayed.md5[:8],
               replayed.length, replayed.detail))
        return result

    result.body = body
    result.md5 = sqlbody.md5_of(body)
    result.length = len(body)
    result.provenance = provenance
    result.stages = stages
    return result


def report(resolution):
    """The text a person reads. Every line that could look complete carries its count."""
    lines = ['livebody: %s' % resolution.name,
             '  definitions in the chain: %d, replayed in %d stage(s)'
             % (resolution.definitions, resolution.stages)]
    if resolution.resolved:
        lines.append('  live body: md5 %s, %d characters' % (resolution.md5, resolution.length))
        lines.append('  provenance: %s' % resolution.provenance)
        lines.append('  the walk and the replay agree on the digest')
    else:
        for refusal in resolution.refusals:
            lines.append('  REFUSED: %s' % refusal)
        lines.append('  no body is reported, because none of these can be derived from file text')
    return '\n'.join(lines)


def main(argv=None):
    ap = argparse.ArgumentParser(description='The body a function actually runs, and where it came from.')
    ap.add_argument('name', nargs='?', help='function name, bare or schema-qualified')
    ap.add_argument('--root', default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap.add_argument('--directory', default=None, help='migrations directory (default <root>/supabase/migrations)')
    ap.add_argument('--json', action='store_true')
    args = ap.parse_args(argv)
    if not args.name:
        ap.error('a function name is required')

    directory = args.directory or os.path.join(args.root, 'supabase', 'migrations')
    try:
        resolution = resolve(args.name, directory=directory)
    except Refused as refusal:
        sys.stderr.write('livebody: REFUSED: %s\n' % refusal)
        return 2

    if args.json:
        print(json.dumps({
            'name': resolution.name,
            'resolved': resolution.resolved,
            'definitions': resolution.definitions,
            'stages': resolution.stages,
            'md5': resolution.md5,
            'length': resolution.length,
            'provenance': (str(resolution.provenance) if resolution.provenance else None),
            'refusals': resolution.refusals,
        }, indent=2))
    else:
        print(report(resolution))
    return 0 if resolution.resolved else 1


if __name__ == '__main__':
    sys.exit(main())
