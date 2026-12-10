# The decision rung

The check that makes a decision count. Not a body, not a new authority: the decision team already
exists, is registered as a lane in `tool/lanes.txt`, and is the decider recorded throughout
`docs/decision-register.md`. What was missing was anything that made a decision bind a
pull request. This is it.

## Why this exists: the same failure twice

On 2026-12-08 ADR-170 was corrected. Its "owner-approved" label on v11/v12 was a team claim with no
message from the owner behind it, and the correction set the rule: nothing is called owner-approved
without a message from him carrying a timestamp. The rule was written down and enforced by nobody.
Nothing since has read it.

That is the second instance of one defect. `AGENTS.md` §0 says a rule that depends on being read is
not a rule. The project's stop rule was a paragraph, and it held until someone was tired. The
owner-approval rule was a paragraph, and a label that had no message behind it stood for three days
because the only thing checking it was whoever remembered to.

So this file is the second rule made mechanical, and the first one made mechanical with it. It adds
no authority and it takes none away. It adds a check that goes red.

## Scope

The decision team decides product, UX, engineering, architecture, priority and merge sequencing, and
the calls a rule or a standing preference already answers. It decides them; it does not propose them
and wait.

That scope is wider than it was this morning and the widening is the owner's, at 09:00 on 2026-12-10.
It is recorded as the register entry dated that morning, not asserted here.

## How a question reaches it

A lane that hits something it cannot settle asks in one place: the pull request body, as
`Question: <one line>`, or straight to the team in chat if there is no pull request yet. The answer
comes back in the same exchange. There is no queue, no filing, and no waiting state to declare - a
lane that has asked is not idle, it works the answer in or moves to the next item and comes back.

The register is the record of a decision that was made. It is not an application for one.

## What a lane does with an answer

1. It cites the decision in the pull request body: `Decision: <id>`. The id is the heading of the
   entry in `docs/decision-register.md` that authorizes the change, minus the `## ` - either the
   entry for this decision, or the standing entry that already covers this class of change. Most
   changes cite a standing entry and need no new one.
2. It proceeds. There is no third step.

If no standing entry covers the change, the answer is a new entry and the lane cites it. Writing the
entry is the decision team's job, and it happens when the answer is given.

## The gate

`.github/workflows/decision-gate.yml` runs on every pull request and fails the merge when either of
these is true. The logic is in `tool/decision_gate.sh` so it can be tested on fixtures, and
`tool/decision_gate_selftest.sh` runs first on every pull request: a check whose first real run is a
live pull request fails in a way that looks like a broken pull request.

1. **No decision cited.** The body carries no `Decision: <id>`, or the id is not the start of a live
   entry's heading in the register, or that entry is marked superseded, or the id matches more than
   one entry. Output: `RESULT: UNVERIFIED` and a `WHY:` line naming which.
2. **An owner-only path without a verified owner approval.** A changed path matches
   `tool/owner-only-paths.txt`, and the body's `Owner-approval: <fingerprint>` is missing, is not well
   formed, does not appear in the cited entry, or the cited entry does not carry
   `Owner verification:` naming Main, the fingerprint and the date he confirmed it. Output:
   `RESULT: UNVERIFIED OWNER APPROVAL`.

A base older than `tool/owner-only-paths.txt` is a normal state, not a failure: the list is treated
as empty and the result line says `OWNER-ONLY PATHS: list absent on this base`, so a base without
the list is visible rather than silently permissive. That case is in the self-test, because the
first base this gate ever runs against is the one that predates its own file.

Two shapes for the id, and the second is not a shortcut. Entries written after this rung lands carry
a number and are cited as `Decision: D-<n>`. Entries that predate it are cited by their own heading
as it already stands, `Decision: 9 Dec 18:23. A merchant with two active shops sees the older one, and that is a gap, not a rule`, because the register's own rule is that an entry is never edited, and
adding a number to an existing heading would be exactly that edit. The id is a literal prefix of the
heading, so the date it already carries and the words that tell it apart from the other entries
dated the same minute are the id it already has.

Neither form is a legacy concession. The second exists because the first, applied to an old entry,
would break the rule it is meant to enforce, and a rule that breaks itself on its first use is a
rule nobody keeps.

The gate says `UNVERIFIED`, never `DISHONEST`. A change that is early reads differently from a
change that is wrong, and a check that accuses a lane of lying when it is only early teaches lanes
to route around the check.

## The owner line

Money, publishing a build, Google Play, the owner's accounts and anything that changes his stated
intent are not decidable by the team or by any lane. They are the only things that go to him, and
they go through Main.

The gate enforces that by path rather than by good intentions: a pull request touching a path in
`tool/owner-only-paths.txt` cannot merge on a decision id alone.

Two locks, and they are different people:

1. The decision team drafts the register entry.
2. **Main verifies the owner message** against the owner's own conversation, and the entry records
   `- **Owner verification:** Main confirmed the message <fingerprint> on <date>`.

Only after step 2 is that entry citable. A lane cannot fabricate the owner's approval, because the
one party who can check it is the one party who is not a lane.

**Why a fingerprint and not the message id.** The register forbids message ids in this repository,
and the repository is public. So the entry carries the first twelve hex characters of the SHA-256 of
the id, the pull request body cites `Owner-approval: <fingerprint>`, and the gate compares the two.
The id stays where it already lives, in the owner's conversation and in Main's record. A lane can
only claim an approval Main has already verified, because the only fingerprints that exist in the
register are ones he wrote there, and a twelve-character digest is not a way back to the message it
came from. The register keeps its rule and the gate keeps its check.

## Where message ids still exist, and why they stay

The rule is forward-looking, and it is worth saying so plainly rather than letting the file imply
that the tree is clean. A sweep on 2026-12-10 found six owner message ids, all in one place: the
comment block on the 749 settlement function, copied into `supabase/migrations/749_settlement_fix.sql`,
its rollback, `supabase/baseline/production_functions_2026_12_06.sql` and
`supabase/reference/production_only_function_bodies_2026_12_07.sql`, and appearing truncated in
`supabase/tests/749_settlement_fix_test.sql`.

They stay. Three of those files are records of what production runs, one says in its own header that
its use is to be diffed against production when a later run asks whether production moved, and the
rollback has to be a faithful inverse of the migration it undoes. Rewriting them would make the
record disagree with the database and the rollback disagree with the migration, and it would not
unpublish anything: the ids are in this repository's history and in its forks, and an edit to the
working tree does not reach them. An edit that leaves the exposure in place and breaks the record is
worse than a stated exception.

What the rule binds is every file written from here on, and every document. The register already
says the same thing in its own words - the 6 Dec entry "History is not rewritten for earlier exposed
ids" - so this is not a new rule, it is that one applied to message ids rather than to ids in
general. A forward fix, if one is
ever wanted, is a migration that rewrites the comment inside the deployed function plus a fresh read
of production - a change to a money function for a comment, which is the owner's to ask for and not
something to spend on unprompted.

Fingerprints of the six, so they can be correlated without being repeated: `01b845f6188b`,
`881c670f5e0d`, `0b273689312e`, `5347ca39be9a`, `0c2eea615665`, `a2182a9e5463`.

## What the rung does not do

It does not stop a lane working. It does not replace the review lanes: a GO means the change is
right, this means the change is allowed. And it does not decide the owner's calls - it is the thing
that keeps them from reaching him by accident.
