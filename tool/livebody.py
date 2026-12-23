#!/usr/bin/env python3
"""livebody - the body a function actually runs, and where it came from.

WHY THIS EXISTS. "Which definition is live" is a different question for every function in this
chain, because it uses three mechanisms and only the last one wins: CREATE OR REPLACE, an anchor
rewrite inside a DO block, and a drop-and-re-create in a later file. Two lanes read the file they
had open and cited 601:548 for _wallet_credit when the live body was a later one, because a later
file dropped the function and created it again. The guards happened to be identical, so the
finding survived by luck. This answers the question once, with provenance, so a reviewer cites it
instead of re-deriving the chain.

WHAT IT WILL NOT DO. Where the body is not in any file text it refuses and says why. A body
assembled by pg_get_functiondef string surgery is the server's printed form and no file contains
it; a body installed by EXECUTE inside a DO block is built at run time. Returning the last literal
CREATE in those cases is the exact mistake this module exists to prevent - 1248:172 patches
_pos_stock_apply_internal and 1384:904 patches merchant_cancel_order_after_arrival, and both went
unreported for as long as this module could not name the function such a block operates on.

ONE DERIVATION, NOT TWO. There is no second path that "agrees": the walk and sqlbody.replay_chain
read the same lexer and the same events, so their agreement is a check that two loops over one
reading agree, not evidence that the reading is right. Corrupt the shared primitive and both go
quiet together. The claim this module makes is the one it can keep: one ordered walk over every
install in the chain, with every install it cannot read named rather than skipped.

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


_HELPERS_CACHE = {}


_UNCLASSIFIED_CACHE = {}


def unclassified_count(path, text, helpers):
    """Blocks in a file that touch EXECUTE or pg_get_functiondef and are not installs.

    Cached per (file, helper set): a run that resolves a thousand names must not re-lex the tree
    a thousand times to print the same count.
    """
    key = (path, tuple(sorted(helpers)))
    hit = _UNCLASSIFIED_CACHE.get(key)
    if hit is None:
        hit = len(sqlbody.unclassified_blocks(text, helpers))
        _UNCLASSIFIED_CACHE[key] = hit
    return hit


def chain_helpers(paths):
    """Every function in the chain that installs a body itself, by name.

    A DO block that calls such a helper installs a body without containing a single keyword the
    block classifier looks for. The set is chain-wide because a helper can be defined in one file
    and called from a later one; 1388 defines and calls in the same file, 652 calls its own.
    """
    cache_key = tuple(paths)
    hit = _HELPERS_CACHE.get(cache_key)
    if hit is not None:
        return hit
    known = frozenset()
    for _ in range(8):
        out = set()
        for path in paths:
            out |= set(sqlbody.helper_installers(_text(path), known))
        if frozenset(out) == known:
            break
        known = frozenset(out)
    _HELPERS_CACHE[cache_key] = known
    return known


def _text(path):
    text = _TEXT_CACHE.get(path)
    if text is None:
        text = sqlbody.read_text(path)
        _TEXT_CACHE[path] = text
    return text


_TEXT_CACHE = {}


def scan(path, helpers=frozenset()):
    """(text, installs) for a migration, cached per helper set: a resolver run touches every file
    once, and a test that resolves four names should not read the tree four times."""
    text = _text(path)
    key = (path, tuple(sorted(helpers)))
    hit = _SCAN_CACHE.get(key)
    if hit is not None:
        return text, hit
    events = sqlbody.installs(text, helpers=helpers)
    _SCAN_CACHE[key] = events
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
class Blind:
    """An install whose text is not in the file, and the function it touches if it can be told."""

    index: int
    file: str
    line: int
    kind: str
    targets: tuple
    mechanism: str = ""

    @property
    def unattributable(self):
        return not self.targets

    def __str__(self):
        who = ', '.join(self.targets) if self.targets else 'a function this module cannot name'
        return '%s:%d (%s on %s)' % (self.file, self.line, self.kind, who)


@dataclass
class Resolution:
    name: str
    definitions: int = 0
    body: Optional[str] = None
    md5: Optional[str] = None
    length: Optional[int] = None
    provenance: Optional[Provenance] = None
    stages: int = 0
    installs_seen: int = 0
    installs_after: int = 0
    unclassified_after: int = 0
    files_after: int = 0
    refusals: List[str] = field(default_factory=list)

    @property
    def resolved(self):
        return self.body is not None and not self.refusals


def _walk(paths, bare, helpers=frozenset()):
    """Carry the body through the chain in order, and say where each step came from.

    Returns (body, provenance, stages, winner, blind) where winner is the index of the file that
    last installed or dropped the body, and blind is every install that leaves no file text and
    that could be this function. Nothing is applied that this module cannot read: a rewrite is
    not simulated, because simulating it would be this module's opinion of Postgres, which is the
    thing a reviewer citing this tool must not be given.
    """
    body = None
    provenance = None
    winner = -1
    stages = 0
    blind: List[Blind] = []
    for index, path in enumerate(paths):
        text, events = scan(path, helpers)
        base = os.path.basename(path)
        for event in events:
            line = _line_of(text, event.offset)
            if event.visible:
                if bare not in event.targets:
                    continue
                stages += 1
                winner = index
                if event.kind == 'create':
                    body = event.body_text
                    provenance = Provenance(base, line, 'CREATE OR REPLACE')
                else:
                    body = None
                    provenance = Provenance(base, line, 'DROP')
                continue
            if event.unattributable or bare in event.targets:
                blind.append(Blind(index, base, line, event.kind, event.targets,
                                   event.mechanism))
    return body, provenance, stages, winner, blind


def resolve(name, paths=None, directory='supabase/migrations'):
    """The live body for `name`, or a refusal that names the mechanism and its sites."""
    bare = name.split('.')[-1].lower()
    paths = list(paths) if paths is not None else chain_paths(directory)
    result = Resolution(bare)

    helpers = chain_helpers(paths)
    try:
        body, provenance, stages, winner, blind = _walk(paths, bare, helpers)
    except Refused as refusal:
        result.refusals.append(str(refusal))
        return result

    # Every install in the chain is counted on every run, refusal included: a walk that stopped
    # early must not be able to look complete.
    for path in paths:
        text, events = scan(path, helpers)
        result.installs_seen += len(events)
        for event in events:
            if event.visible and bare in event.targets:
                result.definitions += 1

    result.stages = stages
    if body is None:
        result.refusals.append('no file in the chain installs %s and none drops it last' % bare)
        return result

    # A rewrite before the winning literal definition is superseded by it: 610 rewrites
    # _wallet_credit out of pg_get_functiondef output and 1166 then drops the function and
    # creates it again, so the surgery leaves nothing behind. One at or after the winner is the
    # last word, and then no file text is the body.
    late = [b for b in blind if b.index >= winner]
    if late:
        named = [b for b in late if bare in b.targets]
        unknown = [b for b in late if b.unattributable]
        if named:
            result.refusals.append(
                'the body is not the one the files describe: %d install(s) at or after the last '
                'literal definition rewrite it out of text no file contains - %s'
                % (len(named), ', '.join('%s:%d (%s)' % (b.file, b.line, b.mechanism)
                                         for b in named)))
        if unknown:
            result.refusals.append(
                '%d DO block(s) at or after the last literal definition install or rewrite a body '
                'this module cannot attribute to a function, so they may be %s - %s'
                % (len(unknown), bare, ', '.join('%s:%d (%s)' % (b.file, b.line, b.mechanism)
                                                 for b in unknown)))
        return result

    # What the resolve line counts: every install event in the files at or after the winning
    # definition, and every DO block in those files the classifier does not recognise. A zero
    # without a population behind it is the claim this line used to make, and it was not one.
    for path in paths[max(winner, 0):]:
        text, events = scan(path, helpers)
        result.files_after += 1
        result.installs_after += len(events)
        result.unclassified_after += unclassified_count(path, text, helpers)

    result.body = body
    result.md5 = sqlbody.md5_of(body)
    result.length = len(body)
    result.provenance = provenance
    return result


def report(resolution):
    """The text a person reads. Every line that could look complete carries its count."""
    lines = ['livebody: %s' % resolution.name,
             '  definitions in the chain: %d, stages carried: %d, installs seen: %d'
             % (resolution.definitions, resolution.stages, resolution.installs_seen)]
    lines.append('  derivation: one ordered walk over the chain, literal definitions only - '
                 'no second path, no database')
    if resolution.resolved:
        lines.append('  live body: md5 %s, %d characters' % (resolution.md5, resolution.length))
        lines.append('  provenance: %s' % resolution.provenance)
        lines.append('  installs with no file text at or after that definition: 0 of %d install '
                     'event(s) in the %d file(s) from %s onward'
                     % (resolution.installs_after, resolution.files_after,
                        resolution.provenance.file))
        lines.append('  DO blocks in those files that touch EXECUTE or pg_get_functiondef and are '
                     'not installs this module recognises: %d (unclassified, so not evidence '
                     'either way)' % resolution.unclassified_after)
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
            'installs_seen': resolution.installs_seen,
            'installs_after': resolution.installs_after,
            'unclassified_after': resolution.unclassified_after,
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
