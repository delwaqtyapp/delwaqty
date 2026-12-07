# Three gates in the migration path, and where each one lives

Three different things in this lane are called "the gate". They live in two files, they are
owned by different lanes, and only one of them is in the repository today. This note says which
is which before it says anything about behaviour, because a note that covers two gates without
saying which file each one is in gets quoted wrongly within a week.

| Called | Where it lives | Owner | State on 2026-12-07 |
| --- | --- | --- | --- |
| the per-file gate | `tool/apply_migration.py`, `plan()` and the guard inside `build_batch()` | production lane. **PR #1133** touches this file, for a different question | in the repository |
| the chain registry gate | `tool/apply_migration_chain.py` | this lane, branch `keeper/chain-gate` | not pushed: no push credential in this lane |
| the chain's atomicity and the splice hole | the same `tool/apply_migration_chain.py` | production lane owns the cost | question open, waiting |

`tool/test_chain_resume.py` goes with the second row and is not optional: without it the chain
gate has no cluster evidence at all.

## 1. The per-file gate: recorded versus high-water

### What the code does today, measured rather than read

`plan()` reads the registry twice: the high-water, and the rows for the versions in the run. For
each file it decides in this order:

1. the version is recorded, whatever its number, so the file is refused with
   `already recorded as '<name>'` (with ` with different text` appended when the recorded md5
   differs);
2. otherwise the version's digits are at or below the high-water, so the file is refused with
   `at or below the registry high-water <N>`;
3. otherwise it would apply.

The operator sees, per file, the name, the version, the number, the md5 and either
`REFUSED: <reason>` or `would apply (high-water is <N>)`, and then, if anything was refused,
`refused: N of M file(s) would not be applied. Nothing was written.` on stderr with exit 1. The
dependency gate runs before that exit and reports first when it is the one refusing.

Two layers, not one. `build_batch()` puts a `DO` block at the top of the file's transaction that
re-reads both facts, and raises on either, after taking
`pg_advisory_xact_lock(hashtext('delwaqty.apply_migration'))`. The window between the plan and
the transaction is a real one, so the same question is asked twice: once where it can print a
useful refusal, once where it cannot be true and false at the same moment.

Measured on 2026-12-07 by driving `plan()` and `build_batch()` with a stub transport, so no
database was involved: with a stub high-water of 1014,

| version | recorded on the target | outcome |
| --- | --- | --- |
| 1055 | no | would apply |
| 1014 | no | REFUSED: at or below the registry high-water 1014 |
| 1003 | no | REFUSED: at or below the registry high-water 1014 |
| 1003 | yes | REFUSED: already recorded as '1003_probe' |
| 1055 | yes | REFUSED: already recorded as '1055_probe' |

The third row is the whole subject of this section. A version below the mark that the target has
never recorded is refused, and its own record says nothing about it. That is what strands a file
cut early and merged late, and renumbering it is what produced the 970 pin pointing at a
pre-rename body.

### What PR #1133 changes, and what it does not

#1133 (head `9c42f5e09`, `tool/apply_migration.py` only, 31 added and 3 removed) changes
`check_dependencies`, not `plan()`. Before it, a problem with a *declaration* refused the run
before the target was asked anything, so a migration whose declared dependency's file had left
the tree could not be applied to a target that had already recorded that dependency. After it,
`dependency_state()` answers first and the declaration problem refuses only where the target does
not already satisfy it. It adds three unit cases: a declared dependency with no file,
recorded on the target, is satisfied; the same dependency unrecorded is still refused; and a dependency declared later in the same batch is refused. The third was added in response to a review that reached for that path, not found by the author.

It does not touch the high-water refusal, and the 970-merged-today case is still refused after
it. A note that presented #1133 as the recorded-versus-high-water change would be describing a
gate that does not exist, so: #1133 is the dependency-declaration change. The below-mark question
is untouched by it and is open.

### The decision for a file that lands below the mark

Decided, not open:

- A migration that lands late should be applicable. The alternative is renumbering, and
  renumbering is what put the 970 pin on a pre-rename body.
- The default stays refuse. Nothing about this makes a below-mark apply quiet.
- Applying below the mark requires an explicit flag naming the version. A version, not a run:
  the risk is a stale body written against a schema that has moved, and that risk is per-file, so
  the operator has to have looked at this file.
- The opt-in is recorded in the ledger row itself, in the row the run writes, so a later reader
  can see that this version was applied out of order rather than inferring it from a gap between
  numbers.

None of that is written. There is no flag today: the applier's arguments are the files,
`--target`, `--apply`, `--confirm`, `--print-sql`, `--verify`, `--no-probe`, `--strict`,
`--allow-uncommitted` and `--self-test`. The guard inside `build_batch()` would refuse a
below-mark version even if `plan()` let it through, so the change is in both layers or it is not
a change.

### What would prove it, and what is therefore unproven

The proof needs a database whose mark sits above the file being applied: a scratch database with
the registry mark at N, a file numbered below N that is not recorded there, a run without the
flag that must refuse and write nothing, and a run with the flag that must apply, record the
version, and mark the row as out of order. Nothing has run it. No server exists in this lane's
environment, only the `psql` client, so this half is unproven by construction and the note says
so rather than describing an intent as a behaviour.

What is proven today, and how:

- the three-row decision table above, by executing `plan()` against a stub, no database;
- that the guard repeats both checks inside the transaction, by reading the SQL `build_batch()`
  emits, not by running it;
- #1133's change, by its three unit cases in the patch and the four-run measurement in its body,
  which this lane did not reproduce.

## 2. The chain registry gate

`tool/apply_migration_chain.py` exists because the single-file applier refuses the 58 migrations
that carry their own top-level `BEGIN`, and a chain that cannot run those is not the chain the
database had. It answers a different question from section 1: not "may this file apply" but
"what does this target hold, and what is still owed".

The three sets, and there is no fourth outcome:

- **to_apply**: rows the target does not have, plus resumes, where a file's work is partly
  present and the remainder is provably the tail.
- **divergent**: rows present whose recorded text differs from the file, split cosmetic from
  substantive. Cosmetic is reported and not refused. Substantive refuses.
- **refusals**: rows with no text, rows below the mark that are not on the target, and anything
  the gate cannot prove. An opaque row fails the chain closed; it is never "probably fine".

Two properties are worth stating because they are the ones that cost something to keep:

- **The registry row goes in the last transaction the file's work occupies.** `spliced_text()`
  finds that boundary by re-parsing with `pglast` and puts the `INSERT` inside it, so there is no
  state in which the work committed and the row did not, or the row committed and the work did
  not. This replaced an `INSERT` after a top-level `COMMIT`, which is the one thing a resumable
  chain must not do.
- **A WARNING fails the run** unless the file declares that exact warning with
  `-- expected-warning: <text>`, because 448 and 1049 both issue revokes against a role the
  statement does not name, and the server warns and continues. A warning that nobody watched is
  a revoke that did nothing.

State: 21 unit cases green, re-run 2026-12-07 12:47 with master's `tool/apply_migration.py` as
the sibling module; nine cluster checks green on a real UTF8 cluster at 11:40, run by the cashier
team, after two earlier cluster runs failed on the resume path and both failures were fixed here.
Not pushed: this lane holds no push credential, so the branch exists as two attached files with
their sha256s and a PR body, and the merger lands it.

## 3. The chain's atomicity and the splice hole

Same file as section 2, different question: when a chain stops in the middle, what state is the
database in, and can a resumed run tell what landed.

The ruling is (b): per-file atomic apply-and-insert, with the recorded stop point. Not one
transaction for the chain.

What decided it, measured by the production lane on 2026-12-07. The pending batch is 34 files,
878 to 1001: 756 KB, 795 statements, 24 `CREATE INDEX`, 36 tables, and no file carrying
`CONCURRENTLY` or any other statement that cannot run inside a transaction block. Spot-checked
here rather than taken whole: 565's only occurrence is line 13, a comment explaining why a plain
`CREATE INDEX` with a `lock_timeout` was used instead. 34 transactions measured 0.127 s and
0.120 s against one transaction at 0.122 s and 0.121 s, five milliseconds apart locally. The cost
of one transaction is not the time: every `ACCESS EXCLUSIVE` lock from the first file that touches
a table would be held to the final `COMMIT`, about two minutes across the pooler at the measured
157 ms round trip, and a failure at file 34 replays all 34.

Three things the cost answer does not say in prose:

1. **Per-file atomicity already exists, and it is not the defect.** `build_batch()` writes the
   advisory lock, the in-transaction guard, the file text, the registry `INSERT` and the `COMMIT`
   as one transaction. What does not exist is resume: on a re-run the first file's guard raises
   `already recorded` and psql stops, so the chain halts at file 1 with 33 unapplied. The job is a
   pre-pass that reads `supabase_migrations.schema_migrations` and drops recorded versions from
   the plan. The guard is the safety net, and the obvious wrong fix is to weaken it.
2. **The 58 files that carry their own `BEGIN`/`COMMIT` stay non-atomic**, and the chain cannot
   promise otherwise. For those the registry row lands after the file's own `COMMIT`, so a crash
   between the two leaves work applied and unrecorded, which is the one state a resume cannot tell
   from work never done. The production lane proved that state on a real database rather than
   arguing it. The chain counts what it holds, then resumes at the own-`BEGIN` file, and the file's
   own error is the only signal:

       chain: 5 of 6 already recorded
       chain: resuming at 005_e
       ERROR:  relation "e" already exists

   The tool cannot tell that state from never-applied, which is why it resumes rather than
   skipping. For the 58 own-transaction files the resume is not merely ambiguous: it re-runs a
   file whose work already landed, so what stops the chain is the file's own error rather than a
   refusal from the chain. That is the price of running files the single-file applier refuses, and
   it is why the three-set gate fails closed on an opaque row rather than assuming.
3. **(a) was rejected on measurement, not on principle.** One transaction is not a live risk today
   because every `CONCURRENTLY` in the repository sits inside a comment, 565 line 13 among them.
   The day someone writes a real one, (a) fails at apply time on production rather than in review,
   which is an argument for the warning rule in section 2 and not for (a).
