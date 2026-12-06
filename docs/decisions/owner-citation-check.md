# Owner-decision citation check

Stops the next batch of comments that claim an owner decision, or assert an
approval, and cannot be traced to the message that decided it.

## What is here

| path | what it is |
| --- | --- |
| `scripts/check_owner_citations.py` | the check; Python 3, standard library only |
| `scripts/owner-citations-baseline.txt` | the 144 legacy uncited lines at installation base 84dd6f98 |
| `.github/workflows/ci.yml` | the installed CI job, and the one pinned number that caps the baseline |

## Installation

Installed in `.github/workflows/ci.yml`, with the baseline reconciled against master `84dd6f98`. Migration bytes are unchanged.

## The rule

A comment in `supabase/migrations/**.sql` or `pos/**.{cs,xaml}` that names
an owner decision, or that asserts an approval, passes only when the same claim
carries a citation **and** a time (`21:51` or `14:52:10`).

Two citation forms are accepted, because the policy allows both and a gate
stricter than its policy gets worked around:

* **a WhatsApp wamid** - `wamid.HBgM...`, or a bare `HBgM...` with the prefix
  trimmed. This is the pointer with the most reach and the most exposure: its
  payload carries the owner's phone number, and this repository is public.
* **an observation record reference** - `record <uuid>`, the id of the message
  in the access-controlled record. This is the form
  `docs/decisions/attribution-corrections.md` uses, and it is the one to prefer
  in new comments. It points at the message without publishing it.

Neither the message time alone nor a description of the message is a citation.

**What a claim is.** A physical line of a `--` or `//` comment, or a whole
`/* */` or `<!-- -->` block. A block comment is one claim: the citation must be
inside the block, and a citation on the line after the block does not count. The
alternative - judging each line of a block on its own - turns a header that cites
once into a pile of findings, which teaches people to game the check instead of
using it.

Nothing weaker counts. A date is not a citation, with or without a source word:
"owner decision 2026-12-03 (owner WhatsApp 21:51)" cannot be looked up any more
than "owner decision 2026-12-05" can, and the first is the shape that was wrong
23 times. An abbreviated wamid ("wamid ...QUNBNTMyOUIw...") fails for the same
reason, and so does a full-length one followed by an ellipsis: a pointer that
cannot be resolved is the same defect as no pointer, because it reads as
provenance and leads nowhere.

Why the time as well as the citation: a wamid is 76 characters of base64 that a
person copies by eye, and of the eleven citations in this repository, two are
wrong by exactly one character. A citation should fail soft. A wrong wamid with
the right time is a bad pointer that a reader can still walk past; a wrong wamid
with no time is a dead end that reads like provenance. The wamid is the pointer,
the time is the floor under it.

**The structural rule.** A line that names the owner and carries a date is
claiming an attribution whether or not it uses any of the words below. That is
deliberate: a word list is a thing people learn to avoid, a structural rule is
not. It is also the shape that made 749:2202 read as cited - "Q2 (owner
2026-12-05 12:19:44," with a broken wamid two lines below it.

Phrases, two groups:

* **owner-decision** - owner decision, owner ruling, owner approved, owner's
  call, owner's approval, owner's instructions, owner decided/ruled/confirmed/
  said/asked/requested/wants/wanted/instructed/directed/chose/agreed, approved
  by the owner, per the owner, he approved, owner-approved.
* **approval with no person named** - the approved screen/dialog/mockup/design/
  layout/copy/wording/flow/panel/prompt/version, "approved mockup", "approved
  mockup, Dec 3 2026", "mockup approved", "approved on <date>", "the approved
  <anything>". This is the fourth class: `The approved buy/renew screen (Dec 3
  2026)` asserts an approval, names nobody, and never says the word owner, which
  is why the first phrase list missed it.

Two things are deliberately not failures:

* **Negated or still-open phrasing** - "not an owner decision", "still an owner
  decision", "needs the owner's decision", "the scope is his call and is being
  confirmed with him", "not approved yet". Those say no decision was made or one
  is still owed; they are the opposite of the defect. The exemption is judged
  **per clause**, not per comment: a comment that says one thing is pending and
  another thing was decided still needs a citation for the decided one.
* **`owner-cite: ignore`** anywhere in the comment, for a genuine false positive.
  Two are in the baseline today: "a customer whose ID card an owner approved"
  (a merchant's own owner) and "owner-approved top-up" (a top-up type, not a
  decision). It is visible in the diff and greppable, which is the point.

## What it cannot do

* It reads comments, never statements, so it cannot fail on DDL or on a string
  literal. Dollar-quoted bodies are treated as code so that the comments inside
  a function body are checked; the cost is that a `--` inside a dollar-quoted
  string constant is read as a comment. That can produce a false failure, never
  a false pass.
* It cannot check a citation split away from its claim: a wamid on the line
  below a `--` claim does not count, and neither does one after a block. One
  claim, one citation, in the same comment.
* It reads comments, not string literals, so a claim inside a `RAISE EXCEPTION`
  message or a `comment on` string passes unseen; those are covered by hand in
  `docs/decisions/attribution-corrections.md`, and the absence of a finding here
  is not evidence that no claim exists there.
* It can check the shape of a citation, never its existence: it has no access to
  the message record. Whether a wamid resolves is checked once, by hand, in the
  same corrections file.

**What a green run means.** It means every non-exempt claim that is not in the
baseline carries something shaped like a citation. It does not mean every claim
is cited: the 144 baseline entries are claims with nothing to check them, and a
green run says nothing about them. It does not mean every citation is real: two
of the eleven in this repository are wrong by one character and pass on shape.
Read the green line as "no new uncited claim", nothing more.

## The baseline

`owner-citations-baseline.txt` holds the lines already uncited on master, keyed
by path plus a hash of the comment text, so moving a line does not break the
entry and editing it re-opens the finding. Those entries do not fail CI. A new
uncited claim that is not among them does. Regenerate with `--write-baseline`;
drop entries as the lines get cited, and leftover entries are reported as stale
(a note, not a failure).

**The baseline only ever shrinks.** The check runs with `--ceiling` set to
`OWNER_CITATIONS_BASELINE_CEILING` in `.github/workflows/ci.yml`, and with
`--base-ref` set to the target branch. It fails if the file holds more entries
than the ceiling, and it fails if it holds more than the target branch holds.
Counting the candidate against itself would make the baseline a check that can
be satisfied by editing its own expectation, which is the defect class this
whole family of checks exists to remove. If a legitimate one-time installation
correction is ever needed again, it is a deliberate edit to that pinned number
in the workflow with the reason beside it, in the same commit, not a file a pull
request can grow. If the target branch cannot be read, the run fails closed
rather than passing on a comparison it could not make.

**How a correction that adds entries gets through.** Not on the file alone. Two
limits apply and they are separate: the ceiling, which is the pinned number in
the workflow, and the target-branch comparison, which is what the base branch
actually holds. An installation correction that legitimately adds entries needs
the ceiling raised in `.github/workflows/ci.yml` in the same commit, with the
reason beside it, and it still fails the target-branch comparison until the base
carries those entries, which it does not until the correction merges. The honest
order is: land the correction with the ceiling raised and this one pull request
expected to fail the comparison, then let the merged baseline become the target
for everything after. If no such path is wanted, then a correction may not add
entries at all and the claim gets a citation instead. What is not available is
adding entries quietly, which is the point of the ratchet.

**The comparison reads key sets, not totals.** A total cannot see a
substitution: drop one entry, add another, and the count is unchanged while a
new uncited claim has bought itself an exemption. That is the same defect as a
report that counts only what it found.

Population on master (2a2e1703, the base this was rebased onto): 146 comment
claims assert an owner attribution. 2 carry a wamid and a time (749:3730 and
:3812). 144 do not, and those are the 144 baseline entries. Of the 144, 35 name
the owner and a date without using any phrase word, so only the structural rule
sees them.

## Installation proof

Local run: 146 claims, 144 baseline entries, zero uncited, exit 0. One temporary new uncited claim gave 147 claims, one uncited, exit 1. A baseline grown by one entry against a base ref exits 2. The temporary file was removed. The actual CI conclusion must also be checked on the pushed PR head.
