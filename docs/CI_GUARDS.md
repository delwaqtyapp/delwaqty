# What the CI guards compare, and what they do not

Every guard in this repository exists because something was expected to be
verified by a person, in a place where nobody could see whether they had done it.
Most of them were written the same night, after the same failure in five different
costumes.

The sentence worth keeping, because it is the shape of all of them: **the check ran,
read a real value, and answered a question about something else.**

A guard that does that is worse than no guard. No guard leaves a gap someone might
notice; a confident wrong answer is evidence that someone looked.

So each guard below says, in one line, what it compares. If you change one, keep
that line true. If you cannot make it true, say what it really does in its own
header - do not leave it implying a guarantee it does not give.

| guard | answers | does NOT answer |
|---|---|---|
| Migration number guard | do two files in this one tree share a number | is this number free anywhere else - that needs the other branches, and this check reads one tree |
| Secret scan (gitleaks) | does the checkout this job made contain a secret gitleaks can see | a complete audit of the repository's past: it reports on the checkout it was given, and on a pull request that is not the same set of commits as the whole history |
| Localizations match the generator | does `flutter gen-l10n` with the pinned Flutter version reproduce `lib/l10n/` exactly, after the checked-in output is deleted first | whether the strings themselves are right; it compares the tree against the generator, not the strings against each other |
| PR base branch | is this pull request based on `master`, and is that base still a live branch | whether the change belongs on that branch, or whether it is any good |

Two rules that came out of the same night:

- **A check that cannot tell "nothing to check" from "the check did not run" must
  fail, not pass.** A query that returned an error and a query that returned no
  rows are different answers, and a ref that could not be read is not a free
  number. The localization guard deletes the generated output before regenerating
  for exactly this reason: an unchanged tree and a generator that never ran look
  identical otherwise, and both would pass.
- **A NULL comparison is not a false one.** `IF v <> 75 THEN RAISE` is not taken
  when `v` is NULL, so a test whose row was invisible to the session passes having
  compared nothing. Read the value, check it is not NULL with its own message,
  then assert.

Where a guard keeps a baseline, it is a debt list with a date, not a set of
known-good results: it only shrinks, and an entry that moves comes back as a new
finding rather than inheriting an exemption.

## What is not listed here

Checks that live in an open pull request are not in this table. This file describes
what runs on `master`, not what is planned, because a document that describes a
check nobody wrote is the same defect as a check that answers the wrong question -
and it is worse in one way, since it makes the next person believe the check
exists. When a guard lands, its row lands with it, in the same pull request.
