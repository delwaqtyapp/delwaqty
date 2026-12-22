# Reviewing a rollback

A rollback is not the migration read backwards. It is a second program, written against a database that the forward file has already changed, and it has to be reviewed as one.

**A rollback is judged by what it leaves behind when one anchor does not match.**

Every finding below came from asking that question, or from the one question that is not about the file at all.

## 1. For every replacement, what is the state after it does not match?

A file that patches functions by anchor has three possible behaviours for a missing anchor: raise, skip, or guess. Only one of them is safe.

A skip is the dangerous one, because the file continues and does the rest of its work anyway. A skipped function patch followed by a `DROP COLUMN` leaves a function whose body names a column that no longer exists. plpgsql does not resolve names at creation time, so the `CREATE OR REPLACE` succeeds, the drop succeeds, and the database holds a function that compiles and fails on first use. Nothing announces it.

Read every replacement and count the two kinds. A file whose header says "an anchor that does not appear exactly once raises and changes nothing" is a file making a claim, and the claim is checkable: five raising and three skipping is a header that is false.

## 2. What does each re-created function call, and does that still exist afterwards?

The reverse of a patch that changed a signature has to drop every overload the forward created. The ones that get forgotten are the newest ones, because they were added last and are the least familiar.

Two functions of the same name where one has trailing defaults make some calls ambiguous. A function whose body writes a column the rollback drops is worse: it exists, it is listed in `pg_proc`, and it fails when somebody uses it. Either way, the reverse patch has not returned the database to the state it claims.

Check by name and argument list, not by the name alone.

## 3. Was the reverse of a two-step patch applied in the reverse order?

A forward patch that replaces A with B and then B with C has to be undone C to B, then B to A. Undone in the forward order, the branch ends up wrong in a new way, and wrong in a new way is harder to notice than a loud failure.

Each step anchors on the text the step before it produced. If a step's anchor is not exactly once, raise. A rollback that cannot find what it expected should stop, not improvise.

## 4. Which branch of each patched function does the reverse not touch?

Count the branches the forward patched and the branches the reverse restores. A branch that is neither restored nor left a table for is a half-rolled-back function, and the quiet version of that failure is worse than the loud one: a branch that silently stops carrying a difference looks exactly like a branch that was never supposed to.

The read-back list comes from the migration's columns and the functions it touched, not from the patches it made. A patch that edits one function can leave a second one depending on a column the file drops, and the second one is not in the diff.

## 5. Has this file ever been run?

If no test `\i`s it, the answer is no, and no amount of reading changes the answer.

This is the only question on the list that is about reality rather than about a file. A rollback with four clean answers and no execution is a rollback nobody has ever seen work, and the four clean answers are what makes that easy to forget.

The shape already exists in this repository: a test file that `\i`s the rollback, then reads back what the rollback claims to have restored. At minimum, read back that the rollback completes, that no overload it should have dropped is still installed, and that the restored body matches the pin the file itself carries. Then call one function the rollback rewrote, on a fixture that reaches the branch the last finding was about.

## 6. For every value a patch writes twice and reads once, which write does the reader see?

This one is not about rollbacks. It is about money, and it applies to every patch.

A value can be written in two places by two replacements that each look right on their own, with every row the patch produces still correct, and only the number a person is told wrong. No assertion over rows catches it. The test has to read the number the person receives: the notification payload, the response field, the audit row.

The way to find it is to read two replacement texts against each other and ask what the branch looks like after both have run. That is slower than running the tests and it is the only way to catch a bug the tests are shaped to miss.

## Three smaller rules

**Anchors are only valid against the head they were read from.** A patch built at one head and re-sent at the next applies against a body that no longer exists, and the failure looks like a bad anchor rather than a stale one. Rebuild the strings from the head you are sending to.

**A rollback is verified by what the migration touched, not by what the patch changed.** The migration is the thing that has to be undone. The patch is only how it was undone.

**A row a rollback writes back is guarded, or it is not a rollback.** A rollback that re-inserts a row it removed needs one of three spellings, and any of them satisfies this rule: ON CONFLICT DO NOTHING, ON CONFLICT (columns) DO UPDATE, or a WHERE NOT EXISTS on the rows it selects. Neither is a fallback for the other - ON CONFLICT needs a unique constraint on the columns it names and errors without one, WHERE NOT EXISTS needs none. Without either it fails in one of two ways. A duplicate key aborts the whole rollback transaction, which leaves the database un-rolled-back rather than wrong. Worse, it can insert a second row where one existed, silently: a customer granted free delivery twice, a commission posted twice. The second is why the guard is not optional - and strip the dollar-quoted function bodies before you look for one, because most INSERTs in a rollback are fragments of a restored function body rather than data the rollback writes. In `supabase/rollback/` a literal grep counts 487 INSERT INTO - `grep -rh 'INSERT INTO' supabase/rollback/*.sql | wc -l` - and that number reproduces; how many of them are data inserts rather than body text is a question a plain grep cannot answer, which is why `tool/sqlbody.py`'s lexer exists and why the rule is stated as a property of the data inserts rather than as a count of them. Read the inserts that sit at statement level rather than inside a `$tag$` body; each of those is guarded.

The directory uses two of the three spellings, and the choice between the first two is not a style preference. Every `public.cashier_policy_pins` insert in `supabase/rollback/` is `ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now()`: in a pin table the rollback's job is to put the pinned value back, and DO NOTHING would leave whatever pin is there now and silently restore nothing. The WHERE NOT EXISTS form is permitted by this rule and not yet demonstrated by it.
