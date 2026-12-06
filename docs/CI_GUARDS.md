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
| Migration number guard (single tree) | do two files in this one tree share a number | is this number free anywhere else |
| Migration number guard (`--across-refs`) | does any number carry different files on any branch | whether a branch was pushed after the fetch it used - the output prints the ref count, the fetch state and the time for that reason |
| `check_migration_numbers.py --next-free` | what holds each number across every origin branch, and the next free one | the same, for a ref it could not read: those are printed and fail the run |
| Secret scan (pull request) | does this PR's own commit range contain a secret | whether the repository's history does - that is `secret-history-scan.yml`, on cron |
| pgTAP applied-schema artifact | what the database actually contains after the whole chain applies | whether that database matches production; it is a reading artifact, not a restore artifact |
| Null-assertion lint | does a test read a value from a table and then assert on it without checking it is not NULL | whether the value is the right one |
| `db_parity.py` body-diff | do these two databases hold the same body for this signature, pinned by fingerprint | why they differ, or which one is correct |
| `db_parity.py` registry rows | do the two migration registries differ | whether either registry is complete - reported, not failed |
| Localizations match the generator | does `flutter gen-l10n` with the pinned Flutter version reproduce `lib/l10n/` exactly, after the checked-in output is deleted first | whether the strings themselves are right; whether an ARB edit is missing its generated counterpart in a way the generator agrees with; it compares the tree against the generator, not the strings against each other |
| PR base branch | is this PR based on the branch it claims | whether the change belongs on that branch |

Two rules that came out of the same night:

- **A check that cannot tell "nothing to check" from "the check did not run" must
  fail, not pass.** A MONEY export with no `blob` field is a failed query, not a
  clean database; a ref that could not be read is not a free number.
- **A NULL comparison is not a false one.** `IF v <> 75 THEN RAISE` is not taken
  when `v` is NULL, so a test whose row was invisible to the session passes having
  compared nothing. Read, check it is not NULL with its own message, then assert.

Where a guard's baseline exists (`tool/null_assertion_baseline.txt`,
`tool/db_parity_baseline.txt`), it is a debt list with a date, not a set of
known-good assertions. It only shrinks, and an entry that moves comes back as a new
finding rather than inheriting an exemption.
