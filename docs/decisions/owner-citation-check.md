# Owner-decision citation check

Stops the next batch of comments that claim an owner decision, or assert an
approval, and cannot be traced to the message that decided it.

## What is here

| path | what it is |
| --- | --- |
| `scripts/check_owner_citations.py` | the check; Python 3, standard library only |
| `scripts/owner-citations-baseline.txt` | the 144 legacy uncited lines at installation base 84dd6f98 |
| `.github/workflows/ci.yml` | the installed CI job |

## Installation

Installed in `.github/workflows/ci.yml`, with the baseline reconciled against master `84dd6f98`. Migration bytes are unchanged.

## The rule

A comment line in `supabase/migrations/**.sql` or `pos/**.{cs,xaml}` that names
an owner decision, or that asserts an approval, passes only when the same line
carries a WhatsApp wamid (`wamid.HBgM...` or a bare `HBgM...`) **and** a time
(`21:51` or `14:52:10`).

Nothing weaker counts. A date is not a citation, with or without a source word:
"owner decision 2026-12-03 (owner WhatsApp 21:51)" cannot be looked up any more
than "owner decision 2026-12-05" can, and the first is the shape that was wrong
23 times. An abbreviated wamid ("wamid ...QUNBNTMyOUIw...") fails for the same
reason.

Why the time as well as the wamid: a wamid is 76 characters of base64 that a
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
  is still owed; they are the opposite of the defect.
* **`owner-cite: ignore`** anywhere on the line, for a genuine false positive.
  Two are in the baseline today: "a customer whose ID card an owner approved"
  (a merchant's own owner) and "owner-approved top-up" (a top-up type, not a
  decision). It is visible in the diff and greppable, which is the point.

## What it cannot do

* It reads comments, never statements, so it cannot fail on DDL or on a string
  literal. Dollar-quoted bodies are treated as code so that the comments inside
  a function body are checked; the cost is that a `--` inside a dollar-quoted
  string constant is read as a comment. That can produce a false failure, never
  a false pass.
* A wamid wrapped onto the next line does not count. One line, one claim, one
  citation, so a long claim has to keep its wamid on its own line.
* It reads comments, not string literals, so a claim inside a `RAISE EXCEPTION`
  message or a `comment on` string passes unseen; those are covered by hand in
  `docs/decisions/attribution-corrections.md`, and the absence of a finding here
  is not evidence that no claim exists there.
* It can check the shape of a citation, never its existence: it has no access to
  the message record. Whether a wamid resolves is checked once, by hand, in the
  same corrections file; a green run here means every claim is shaped like a
  citation, not that every citation is real.

## The baseline

`owner-citations-baseline.txt` holds the lines already uncited on master, keyed
by path plus a hash of the comment text, so moving a line does not break the
entry and editing it re-opens the finding. The check fails only on lines that
are not in it. Regenerate with `--write-baseline`; drop entries as the lines get
cited, and leftover entries are reported as stale (a note, not a failure).

Population on master (84dd6f98, the commit the check was installed on): 146
comment lines assert an owner attribution. 2 carry a wamid and a time (749:3730
and :3812). 144 do not, and those are the baseline. Of the 144, 36 name the owner
and a date without using any phrase word, so only the structural rule sees them.

The baseline grew from 103 to 139 when the structural rule went in, and to 144 at
installation, where five more lines were uncited: three real decisions with
citations verified in `docs/decisions/attribution-corrections.md`, one false
positive ("the approved baseline", a policy term), and one whose citation is not
yet located. It did not change when the rule tightened from wamid-only to
wamid-and-time, because no line on master was relying on a wamid alone: the
people writing these comments put the citation on its own line and the claim
above it, which is the shape the gate now enforces.

## Installation proof

Local run: 146 claims, 144 baseline entries, zero uncited, exit 0. One temporary new uncited claim gave 147 claims, one uncited, exit 1. The temporary file was removed. The actual CI conclusion must also be checked on the pushed PR head.
