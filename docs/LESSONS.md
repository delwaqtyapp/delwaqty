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

## A check that cannot fail looks like diligence

Three of these arrived in one night, from three different lanes, and none of them was a coding error.

A dump builds each composite attribute as `format_type(...) || ' ' || quote_ident(attname)` and pastes
the result into `CREATE TYPE ... AS (...)`. The test beside it asserts the correct name-first string
and passes, because its fake answers the type query with that string already assembled: the builder's
expression never runs, so the assertion is about the fake. Fix the builder and the test stays green.

A gate prints the assertion-count mismatch it found and exits zero. And a restore recipe's `guard()`
requires `rows[0][0] is True` while both of its transports return strings, so a registry row that is
present arrives as text and the guard refuses a correct database. That one fails closed, which is why
it harmed nothing - a guard that refuses a correct answer is the same shape as the other two seen from
the other side, and it is the one that would have been hardest to believe, because refusing is what a
guard is for. Each of the three cannot come back the other way, so each green run reads as proof of
something nobody measured.

The general sentence: a fake that returns the correct answer tests the fake. If the thing under test
builds a string and the fake supplies that string already built, the assertion is green whatever the
builder does. Test the builder by executing what it produces, or by giving the fake the raw inputs
the builder consumes, never by handing it the output.

The same failure sits one layer down when the output is a type. Composite attributes are
`attribute_name data_type`. Written the other way round, `CREATE TYPE t AS (integer a);` errors with
`type "a" does not exist` on a clean database - and on a database that happens to hold a type named
like one of the attributes it succeeds, creating a type with the name and the type transposed and
nothing reported. A restore target is not a clean database, so the silent case is the one a restore
meets. Read the result back by joining `pg_type.typrelid` to `pg_attribute.attrelid` and comparing the
attribute-to-type pairs. The mistake to avoid is specific: a type's oid is not the oid of the relation
behind it, so comparing the type oid directly to `attrelid` matches nothing, yields zero rows, and an
assertion written that way passes without comparing anything. `'name'::regtype` itself is fine - it
maps a type name to a type oid, and it is the correct first step. It is the step after it, the join to
`attrelid`, that has to go through `typrelid`.

The same question from the other side: an assertion that the fix's own text is absent is an assertion
that fails on success. Two of those were written in one lane on one night - a postcheck asserting the
wallet body does not contain a fragment that the wide body also contains, so a correct install was
reported broken, and then an assertion that the installed body contains a parameter name when the
caller passes that argument positionally and the name never appears. Before asserting that something
is gone, find the text that only the broken version carries; before asserting that something is
present, find the text that only a correct install produces. **A check that reddens on a good result
teaches the next person to delete the check, and it will be deleted before it is fixed.**

The check: for every assertion added, name the input the fake supplies and the expression the subject
runs on it. If the fake supplies the subject's own output, the assertion tests nothing. Where the
output is DDL, execute it and read the catalog back; a statement that parses is not a type that came
out right.
