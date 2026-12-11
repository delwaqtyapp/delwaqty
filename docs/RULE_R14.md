# R14: a carried acceptance names the head it was verified at, and what changed since

"Rebased and squashed again, pixels identical, the acceptance carries" is a sentence
that cannot be checked. It names no acceptance head, so "pixels identical" is a claim
about a diff nobody wrote down, and "the acceptance carries" is a conclusion with no
premise in the same paragraph.

The row in section 0 of `AGENTS.md` names the check. This file is the reasoning, and
the measurement that shows what a note would have had to say.

## The case that produced the rule

#1764 carried its UI acceptance through two rewrites before it merged at `8466a031`.

- **Acceptance at `c34077944e`.** Four frames, with numbers.
- **First note, `7610369986` at `a411fcba`.** This one does what the rule asks: it names
  the acceptance head `c34077944e`, states the change since it ("`git diff c3407794
  a411fcba` touches four files and no images - the disabled-button test plus three
  `tool/` files from master; `lib/` identical, zero goldens changed"), and gives the
  four frames' blob shas at both heads. A reader can check every clause.
- **Second note, `7611588947` at `8466a031`.** It names `8466a031` and `a411fcba`, gives
  the four frame blobs "at both heads" (those two), and states `git diff a411fcba
  8466a031` is one file, `tool/merge_gate.sh`, +14/-2. What it does not name is the
  head the pixels were actually accepted at. `c34077944e` appears nowhere in it.

So the chain was intact and the anchor was two hops away. The first note is the model;
the second is the failure mode, and the failure mode is not a lie - it is a pointer to a
pointer, which is what every carried acceptance degrades into by its third hop.

## The measurement the note did not make

Taken independently, per path by blob sha, at the acceptance head and the merged head
(not by tree sha: see below):

- 105 of the PR's 106 paths are byte-identical between `c34077944e` and `8466a031`.
- 1 path exists only at the merged head: `test/theme/disabled_button_foreground_test.dart`
  (+78/-0), added after the acceptance. A test, with no rendered surface.
- No other path changed.

This is the measurement's own input, not a claim taken from the note. It is what a
carried acceptance would have had to say, and the sentence that says it can be checked:

> Accepted at `c34077944e19595eb01ebe17045bff09394f350f`. Between it and
> `8466a03126f38e94a7539c3297c318ca49cdcf5e`: 105 of 106 paths byte-identical by blob sha;
> one path new at the head, `test/theme/disabled_button_foreground_test.dart` (+78/-0), a
> test with no rendered surface and therefore exempt from the equality test rather than
> failed by it. No shared path changed. Nothing else changed. This covers the PR's own
> paths only: base-side files those paths render through are outside the comparison.

## Why the tree sha cannot carry this

`c34077944e` and `8466a031` have different tree shas (`4b6b5d40...` and `2fd4ecf3...`)
while 105 of the 106 paths are identical, because the rebase moved the base. A tree
comparison answers "is the whole repository the same", which after any rebase is always
no. The acceptance question is "is the surface the same", which is per path.

## What enforces it

Nothing in this tree, and the assumption that something does is the second half of the
defect. `--carry-from` appears once in the repository before this row, in R3's row in `AGENTS.md`; the row and this file are the two occurrences a check would have to find;
`tool/merge_gate.sh` accepts `--self-test`, `--print-required-contexts` and `--pr`, and
nothing else. The per-path carry comparison R3 describes is performed by the gate that
runs outside this repository, which is exactly what R3's own "Enforced outside this
repository" says. An acceptance note is not a verdict, so even that gate does not read
one.

The comparison's scope is the PR's paths. It does not cover a shared base-side file that the
accepted frames render through, so a master change to one of those is invisible to it - which
is why the example's conclusion states what it checked rather than claiming the surface is
unchanged.

**NOT ENFORCED today:** a note that names a sha and lies about the diff; a PR whose UI
surface changed with no acceptance note at all; and a note that names the previous note
instead of the acceptance head. All three are reviewer territory until the gate reads
the note, and the third is the one that actually happened.
