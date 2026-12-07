# Lessons

This file is the canonical record of the review lessons this repository has paid for. It is
deliberately short: one heading per lesson, the defect that bought it, and the check that would
have caught it. Nothing here is a policy for its own sake. Each entry cost a night.

Where a lesson has a longer account elsewhere, this file points at it rather than copying it. A
copy drifts; a pointer does not.

## A hash tells you two things differ; only a diff tells you what differs and whether it matters

Four body hashes were walked in a single evening and none of them was read. Each one was compared,
found different, and repinned - and repinning is what makes a wrong body look settled: the pin and
the body agree, the check is green, and the thing the check was supposed to catch is now the thing
it certifies. The same night a reviewer was told "the base is `80c70060`" and answered "no, base it
on `149a84a6`, from `d3de83ca`". Both hashes were real. Only the diff showed that one of them was
14 lines of a different function.

The check: before repinning anything, read the body the hash covers and say in the commit message
what changed in it. A repin without a reading is not a fix.

## A post-check that asserts fewer bodies than the file installs reports success on the part it did not look at

A migration installed two functions and its post-check asserted the md5 of one. The run was green
and half the file was unexamined. Worse, the assertions that were supposed to cover the rest were
measuring the wrong object entirely - a 582-character trigger body where they meant a
16855-character return path - so they passed on text that had nothing to do with the claim.

The check: count the bodies the file installs, from the file, and count the bodies the post-check
asserts. If the two numbers differ, the post-check is incomplete no matter how green it is.

## A passing assertion can measure the wrong thing

Every one of these has happened here:

- a string searched for on the wrong row, so the check passed on another function's text;
- `now()` frozen at the start of a transaction, so an ordering assertion compared a value to itself;
- a fixture that raised before the first assertion, so the scenario never ran and the file was green;
- `plpgsql.check_asserts` off, which turns every `ASSERT` in the file into a no-op;
- one measurement variable reused across two assertions, so the second reported the first's value;
- an assertion counting `%` placeholders in a message instead of the arguments it was given.

The check: for any assertion that matters, name the failure it is supposed to produce and confirm
the assertion can produce it. An assertion nobody has seen fail is a claim, not a check.

## A measurement variable is not reusable; each assertion names what it measured

A variable filled for one assertion and read again by a later one reports the first measurement
under the second's name. The message then describes a body that the assertion never looked at, and
the person reading the failure is sent to the wrong file.

The check: a variable is filled immediately before the assertion that reads it, and every failure
message names the object it measured - which function, which body, which length.

## A result you cannot reproduce is not a finding

Twice in one night a conclusion was reported from a run that could not be repeated: once from a
local cluster this box cannot host, once from a comparison whose inputs had already been
overwritten. Both had to be retracted, and a retraction costs more trust than the finding was worth.

The check: when a result cannot be reproduced, say what you tried and why it did not convince you.
An honest "I could not confirm this" is a result. A confident claim resting on one unrepeatable run
is not.

## If a check cannot come back the other way, it is not evidence

A check that has only ever returned "pass" is indistinguishable from a check that cannot fail. The
same holds for a search: a review that looked at the first page of a pull-request list and found
nothing had not established absence - the pull request it was looking for was below the limit.

The check: prove the check can fail, by a targeted mutation, before trusting it to pass. When
looking for something, say what you searched and how far the search went, not just that you did not
find it.

## A test that has never run is not a test

`supabase/tests/985_pos_credit_sale_test.sql` had never executed a single assertion. Every CI run
that reached it died earlier, at 985's precondition, and the file was green by never having been
asked. Its first real execution found, in consecutive scenarios, a return attempted with no shift
open (the till correctly refused `NO_OPEN_SHIFT`) and an assertion that a sale created by
`pos_create_sale` had stamped a field only `cashier_sync_push` writes. Neither was a code defect.
Both were setup assumptions that had never been exercised, and each one hid the scenarios behind it.

The same night, from the other direction: 999's test sent the wrong string, got `SALE_NOT_FOUND`,
and aborted before six of its scenarios ever executed, while the suite reported green.

The check: a file that has never run is treated as unproven, not as passing. Run it once against a
database that is known good, count how many setup faults it takes to get through, and treat that
count as a measure of how much of the behaviour has never been exercised.

## A working tree follows you across a branch switch, and an uncommitted fix carries itself onto whatever head is checked out

An uncommitted fix, written while one branch was checked out, was still in the working tree after
switching to the mutation branch, and the first commit of it landed on the mutation head - the
commit that deliberately reintroduces the defect the fix was meant to prove. Nothing was pushed and
the mistake was caught by reading `git log`, but the same shape ships silently when nobody looks: a
fix on top of a broken head, with every pin agreeing because the repin travelled with it.

The check: before every commit, not just before every push, read `git branch --show-current` and
`git log --oneline -3`, and confirm the head is the one the work belongs on.

## A sentence that carries a conclusion gets measured, not recalled

Three databases were described as "chain-built" in a report to the lane that owns the handover. They
were not. This environment has no `postgis`, so the repository's own builder stops on the baseline at
`CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA public`, and those databases had been built from
the same tree with the postgis statements removed. The description was recalled rather than measured,
and the sentence it appeared in carried the report's conclusion: whether a new assertion would be
green in CI.

The same morning, in another lane: a dump was grepped for `security_invoker`, the grep returned
nothing, and the conclusion drawn was that any signed-in user could read every customer's address.
The absence was in the instrument, not in the database.

Two lanes, one morning, one mechanism. The sentence that decides something is the sentence written
fastest, and it is written from memory.

The check: a sentence that carries a conclusion gets measured, not recalled. When a number or a
provenance is second-hand, name whose it is in the same sentence - "1024's DEPENDENCIES entry says
140.00" is a claim a reader can check; "140.00" is not. When a description cannot be measured, say
what it rests on instead: "built from the tree with postgis removed" was available the whole time
and cost one query.

## A deparser prints its own layout, and an absence check cannot fail

`pg_get_viewdef`, `pg_get_constraintdef` and `pg_get_functiondef` return a reconstruction, not the
source. Only `pg_get_functiondef`'s body is verbatim `prosrc`; the view and constraint deparsers
print their own whitespace and parentheses, so a condition copied out of the file that defines the
object will not be found in the output even when the object is exactly what that file wrote. 1055's
post-check counted `r.status = 'searching'::text AND r.rider_id IS DISTINCT FROM auth.uid()` inside
`pg_get_viewdef` and found 0 on every server, because its own `CREATE VIEW` writes that condition
across four lines. The migration refused to apply anywhere, and the first time it was executed was
the first time anyone knew.

The mirror of that check is worse. A present-check fails loudly; an absence check - "this text must
not be there" - passes silently when the layout differs, so the guard meant to refuse never fires
and the green run reads as proof. 788:301 looks for `recipient_name, recipient_phone` in a body that
writes its INSERT column list one column per line; that string cannot occur there, applied or not,
so the "already applied" refusal is inert.

The check: before pinning a body by counting a string, ask whether the string is one a machine would
ever print. Single tokens and deparse-produced expressions are safe in a view or constraint
definition; a body's own source text is safe only for `pg_get_functiondef`, and only in the present
direction. An absence check must always be paired with a positive check that the replacement
actually happened, and both must have been seen to fail - a check nobody has watched refuse is a
claim, not a check.

## A mutation that stops the file installing proves the file did not exist

`1080_pos_sync_refuses_non_positive_lines.sql` pins its own body twice: a pre-image check that the
installed function is the one 837 wrote (`md5 9eefe3f5... / 32534`), and a post-install check that
the body now in the catalog is the one this file carries (`md5 45276ed6... / 39509`). A mutation
changes the body, so it changes the second hash and nothing else. The first attempt at the case G
proof moved the wrong pin - the pre-image - and the run came back with the migration refusing to
install: `1080 pre: the installed body is not the one this migration carries`. That is a proof that
the file did not install. It says nothing at all about whether the test depends on the refusal.

The check: before reading a mutation run, ask which pin the mutation moved, and read the failure
line to see whether it came from the migration or from the test. A migration that refuses to install
and a test that fails are both red, and only one of them is evidence. The same shape recurs wherever
a file checks itself: a marker check, a body hash, a length, a column comment. Move every one the
mutation touches, then confirm the run got far enough to execute the assertion.

## A removed guard is replaced by whatever is behind it, and what is behind it may be a clamp

The `NON_POSITIVE_QTY` refusal in 1080 was removed to see whether the suite depended on it. The
answer was not a crash. The op returned `ok: true`, wrote sale `e749f51b`, and reported
`total: 200.00`: a sale with a `qty -1` line booked at a plausible number, the till told it
succeeded, and no constraint raised a hand. The line had been clamped by the repricing and discount
clamps rather than refused, so the money was wrong and looked right.

That is the argument for mutating a refusal rather than reading it. A refusal's value is not the
sentence it prints. Without it, the code behind it decides, and the code behind it is often a
`GREATEST`/`LEAST` pair whose whole job is to make a bad input into a number. A crash is visible. A
clamp is not, and a clamp on a money path is the worse failure of the two.

The check: for every refusal, ask what happens if it is deleted - not "would the test fail" but "what
does the function do instead". If the answer is "it books a sale with a different number", the
refusal is the only thing standing between the client and a wrong total, and that is the sentence
the report should carry. If the answer is "a constraint raises", say which constraint, because a
constraint on a computed column and a check on an input are not the same surface.

## `psql -f` without `ON_ERROR_STOP=1` prints the error, keeps going, and exits 0

Run by hand, a file whose third statement fails prints the error to stderr, executes the rest, and
returns success. An assertion file run that way reports `ok` lines, a stack of errors and a zero exit
status, and the exit status is what a shell `&&` chain reads. The whole file can be red and the run
green.

The check: any `psql` invocation that carries a verdict passes `-v ON_ERROR_STOP=1`, and a harness
that runs a directory of `.sql` files passes it per file and fails the step on a non-zero exit. The
CI harness does this and reports `ERROR <file> (exit 3)`. A hand run that did not is not evidence of
anything, including its own last line.

## A pinned body moves when a comment inside it moves, and a pin on the wrong body is worse than no pin

`pg_proc.prosrc` is the text between the dollar quotes, comments included. So every edit to a
pinned function is a body change - a reworded comment, a line of explanation, a reason added for
the next reader - and the pin has to be recomputed in the same commit that makes it. This fired
twice in one evening on the same migration: the first push pinned `42488` against an installed
`43181` and the chain check caught it by name, and the second correction moved the body again to
`43138`. Both times the file was right and the number was stale.

The mirror case is worse, because it does not fail loudly. `1115` checked
`v_md5 = 'a09e81d3...'` - its body before the hoist commit - while installing `96bd192d / 39744`.
A pin on the wrong body does not raise where it is written; it makes the branch dead code, and
then the check underneath fires on the file's own output. A second apply of 1115 therefore
reported "another migration has re-emitted this body", which was false about the world and was
addressed to whoever was retrying a deploy.

The check: compute the pin from the file as committed, last, after every comment edit; and when a
guard exists to tell a rerun from a drift, prove the branch is reachable rather than reading it.
A no-op branch nobody has watched take is the same species as a scanner returning zero - the value
is not missing, it is wrong, and it reads as a fact.
