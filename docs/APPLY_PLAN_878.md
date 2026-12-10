# The 878 pass: what production has, what it lacks, and how the backlog gets applied

**This document is not permission to apply anything.** It exists so that the work can be
reviewed before it is run, and so that whoever finds it in six months can see what was known
when it was written. Finding it is not a licence to execute it.

Three things must be true before anyone runs a single statement from this plan, and none of
them is true today:

1. Production has a backup that has been restored once, and the restore has been checked.
   As of 2026-12-07 that is half true and must not be stated either way round. A restore has
   been executed and verified for data and registry: `delwaqty_restore_v9`, loaded from a
   hand-made 2026-12-06 dump, ends with 236 public tables against production's 236, and with
   production's 557 registry rows and high-water 877 rather than staging's 263. It was not
   verified for privileges, and the dump's privilege emission was defective: it emitted
   FORCE ROW LEVEL SECURITY on all 236 tables against production's 7, and no GRANT statements
   at all, so a restored database carried explicit ACLs on 3 relations and 0 functions against
   production's 281 and 1,756 - psql returns booleans as `t`/`f`, and the string `f` is truthy
   in Python, so "if forced" was true for every table and would have stamped WITH GRANT OPTION
   on all 7,702 grants. The dump is fixed (`f787f584`: 7 FORCE lines, 7,702 GRANTs, 1,991
   REVOKEs, 0 grant options) and the proof run against a rebuilt database is in progress, not
   finished. And nothing runs it: it was one dump taken by hand, `BACKUP_ENABLED` is not true
   so the nightly workflow has skipped every run, and nothing verifies a dump until someone
   tries to use one. So the precondition is not met, and "there is no restore path at all" is
   false in the first sense and true in the sense that matters.
2. The absent set is known from a catalog read, not inferred from the tree. The read on
   2026-12-07 covers the objects of 856, 851 and 875 only; it says nothing about the rest of
   the below-mark backlog.
3. The order is fixed and written down, including which file installs a shape another file
   needs. Ascending numbers are not an order on their own. Declared dependencies live in
   `supabase/migrations/DEPENDENCIES.txt` - one line per migration, `1030 requires 1028` -
   and are read by `tool/apply_migration.py` before an apply. The path matters: the copy at
   the repo root does not exist and returns 404, which has already cost one reader a fetch.

Until all three hold, this is a plan under review.

The pass starts at 878 because production's registry high-water is 877. Everything below it
that never ran is dead at its own number - the applier refuses at or below the mark and
writes nothing - so the fix for a below-mark file is a new file above it, never a re-run.

## What the registry can and cannot tell you

This section exists because the rest of the plan was written as if production's registry were
a list of files that ran. It is not. Read on production on 2026-12-07, raw rows:

- **557 rows, 242 with statements.** 315 carry none.
- **The text is banded, not continuous.** Nothing below 387 kept text; 387 through 675 did;
  from 676 upward every row is null again, including 877. Three rows inside the band are null
  anyway: 430, 431 and 471.
- **Three writers, at least.** Of the 242 text-bearing rows, 222 are file text; 5 are file text
  from files that carry their own top-level `BEGIN` (406, 409, 410, 411, 413), which the
  single-file applier refuses outright - so the chain has run against production; and 15 are
  not file text at all, reading `applied via Management API <date>; sha256 <hash>` (429 and 435
  on 2026-11-24, 438-449 and 451 on 2026-11-26).
- **The tree and the database disagree 28 times.** Of the 227 file-text rows, 197 are
  byte-identical to master and 2 match after stripping a trailing newline. The other 28 differ
  because the file was edited after it ran: 18 by a single blank line, 3 by one comment line
  (545, 546 and 547 lost "owner direction " from their header), and 7 substantively - 392,
  393, 395, 397, 398, 399, 400. For those seven every function defined in both texts has an
  identical body once whitespace is normalised, and what changed is additive: functions that
  exist only in master's file, and grant counts that moved (392 goes from 3 grants to 7, 399
  from 1 to 0). Re-running 392 would grant seven times where the recorded run granted three;
  re-running 399 would grant nothing where the run granted one.

**The rule that follows, and the one this plan was missing:** where a pre-image question turns
on which body is live, the answer comes from the catalog, never from the tree. The 28 rows are
the proof that the two disagree, and the 5 `BEGIN` rows are the proof that the chain, not the
applier, is what advanced production.

**How this rule was made to fail.** Two guards were written against it and both were broken on
purpose before they were trusted: a gate that treated a null `statements` column as "not
applied" refused 315 of 557 rows and was rewritten to treat a row as the record; and a gate
that treated a differing recorded text as a refusal aborted a chain on the 28 rows that are
correctly applied. A guarantee in this document that has not been broken on purpose is a hope,
not a check.

### The three review findings, as applications of that rule

- **Cap the re-emission number.** Yes, and the reason is the registry rather than tidiness:
  the tree's top (1014) is not the database's mark (877), and a file's number decides whether
  it can be applied at all on a target whose registry has moved. A re-emit that sorts below a
  number already recorded on the target is skipped there and says so in one line.
- **Include 881 in the close pre-image.** 881 is above the mark, so it has not run on
  production - but it re-emits `cashier_sync_push` with the body 837 installed, and 837 is
  below the mark and did run. So the pre-image for anything touching that function is the
  live body, which today is 837's; after 881 runs it is 881's. The plan must state which of the
  two a guard expects, by hash, and refuse on the other.
- **Plan the 984 rollback for the state 881 leaves behind.** 984's rollback restores the close
  it replaced. If 881 has run first, the body to restore is 881's `b5a02ce2` / 5315, not
  production's current `cdf65031` / 4504. A rollback that restores the older body puts the
  shift-float defect back while reporting success.

## What production actually has

Read from the production catalog on 2026-12-07 by the production lane, read-only, and not
inferred from the tree.

Of the 25 objects that 856, 851 and 875 create, **24 are absent in every schema**, not only
in `public`: the three `pos_return*` tables, all nine indexes, all three policies, the
trigger, all nine of 856's functions, 851's four, 875's two, and both views. Not one is
present with a matching body hash.

The twenty-fifth is the finding. **`cashier_daily_close` is present, and production runs
631's text, not the tree's:**

| Body | md5(prosrc) | length | Where it lives |
| --- | --- | --- | --- |
| what production runs | `cdf650311f7667ab2ec97fbe99ee38cf` | 4504 | `631_cashier_sync_per_op_flags.sql:688` |
| what 856 and 984 install | `103f581a16fb...` | 6462 | `856_cashier_returns.sql`, `984_cashier_returns_gap_restore.sql` |
| what 837's shift-float fix installs | `b5a02ce2...` | 5315 | `837_shift_float_correction.sql` |

So production runs an older body than the tree, and both the shift-float correction and 856's
version are absent from it. That is a defect in its own right, on the money path, separate
from the returns work, and it is tracked separately.

`pos_stock_moves_kind_check` exists in production in the shape 856 replaces, without
`return_undo`. The constraint is in its pre-856 state, consistent with 856 never having run.
Nobody should read that constraint and assume it is already right.

## What that changes in the plan

**1. Three functions need no replacement, only creation.** `cashier_return_sale`,
`cashier_return_undo` and `cashier_sale_returnable` do not exist in production at all. The
question of whether production runs 984's, 985's or 1001's text has the answer "none of
them", so no file has to replace them: whichever file installs them creates them fresh, and
the pre-image guard for those three should be "must not exist", not "must be this body".

The body-hash distinction still has work to do, but for the tree's history rather than for
production. In the tree:

- six of 856's nine functions are byte-identical to 984's bodies - `_pos_block_void_returned`,
  `_pos_line_value`, `_pos_line_net`, `_pos_return_commission`, `cashier_returns_list`,
  `cashier_daily_close`;
- three differ from every definer in the tree - `cashier_return_sale`, `cashier_return_undo`,
  `cashier_sale_returnable`;
- four have no other definer anywhere - `_wallet_resolve_account`, `my_wallet_summary`,
  `_pay_shop_cancel_compensation` and `_admin_level_uid` - so if production had them their
  body could only be these files' text. Production has none of them, which makes the point
  moot here and worth keeping for the next file that makes the same claim.

**2. 984's dependency is on a function production does not have in that shape.** 984 calls
the six-argument `cashier_daily_close`. Production's is 631's four-thousand-five-hundred-
character body, which is not the shape 984 was written against. So either 984 installs the
six-argument body itself, or 856 runs before 984. This plan takes the first: **984 installs
it**, because a dependency on a body that is not there is not a dependency, it is a
precondition, and a file that needs a shape should create it rather than assume a sibling
did. The alternative - ordering 856 before 984 - makes 984 unappliable on its own and puts
the same fact in two files' headers instead of one.

**3. `cashier_daily_close` is the one object where a migration meets a real body.** Any file
that replaces it must declare `cdf65031` / 4504 as its pre-image and refuse by name when the
installed body is something else. That guard is not decoration: it is the only thing that
will notice if production's body moves again between this read and the apply.

## 851 and 875: re-emit whole, in a new file, above the mark

Neither file ever ran, both are below 877, and the applier will not run them at their own
numbers. Their objects are absent from production, which is the evidence that they did not
run rather than an inference from the mark.

The honest fix is one new file above 878 that re-emits 851's and 875's content whole: the two
views, the four functions, the five ledger-table constraint additions, and 875's two functions
plus its three DO blocks. Not a rename of 851, because a rename reorders the chain and leaves
every later file's ordering assumptions describing a tree that no longer exists. Not a re-run
of 851, because the applier refuses it and the only way to make it run is to lower the mark,
which is the same as deleting the record of what ran.

Re-emitting whole is safer than carrying the deltas for one reason worth stating: a delta file
has to prove what the earlier file already did, and there is no version of that proof which
survives the earlier file never having run. A whole body plus a pre-image guard has one
question to answer - "is what is installed the thing I expect, or nothing at all" - and both
answers are checkable in the file itself.

The exception is the five ledger tables 851 alters: those exist in production, so their
constraint additions need "add if absent" guards and a pre-image check on what is there,
because a re-emit cannot assume an empty slate for them the way it can for the views.

## The 55-file classification, and what it is worth

The 07:51 classification stands as the answer to "what state are the below-mark files in":
11 record-only, 7 partly present, 10 genuinely absent, plus the by-design set. It is a
classification of files, not of objects, and it should not be used to decide whether an
individual object exists - the catalog read above is what decides that.

One correction to the record: the earlier "856 is 1 of 25 present" figure was confirmed by the
catalog read rather than replaced by it. The one is `cashier_daily_close`, and it is present
with a different body, so the honest statement is "24 absent, 1 present and different" rather
than "1 present". A plan built on 1 of 25 being present-and-matching would have skipped a
replacement that is needed.

## How a body pin is written, from here on

A pin proves a rollback got back to a hash. It does not prove that hash was what the database
held before the migration ran, and it says nothing about what kind of object carries the body.
Two habits close that, and both belong in every migration header from here:

**The pre-image pin is measured from the live object, not from the migration's text.** The
number comes from reading the object before the change, and the message says where the
measurement came from - database, date, and the query. A pin copied from an earlier file is a
pin of an intention.

**A body pin is accompanied by an attributes assertion and by the grants.** `md5(prosrc)`
proves the text and nothing else: not `prosecdef`, not `proconfig`, not `proowner`, and not who
may execute it. A rollback can restore a body exactly and leave the function running as a
different kind of object - SECURITY DEFINER swapped for invoker, or a search_path pin gone -
and it fails in the safe-looking direction, which is the direction nobody investigates.

So each pin block asserts all four, in the migration and again in the rollback:

- `md5(prosrc)` and `length(prosrc)`, with the delimiter named;
- `prosecdef` (SECURITY DEFINER or not) and `proconfig` (the search_path pin, exactly);
- `proowner`, by role name;
- the grants on the function, which is the half 1046 already does and 1047 does not.

Neither of today's two files does both halves. That is the gap this section closes, and it is
not a new rule so much as the missing half of one everyone thought they were following.

## What this plan does not decide

- Whether the 851/875 re-emit is one file or two. One file is simpler to guard and to roll
  back; two files keep the ledger-table constraints separate from the wallet views. This plan
  assumes one, and says so rather than leaving it to whoever cuts it.
- The number for that file. It is allocated by the keeper like any other, and it must sit
  above 878 and above anything it depends on.
- The backup and restore that has to happen first. It is a precondition of the pass, not part
  of it.
