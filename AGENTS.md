# AGENTS.md — Delwaqty Development Rules

> **Permanent project rules. Every AI agent and contributor MUST follow these.**
> Repository and documentation are the only source of truth (never rely on chat history).

---

## HIGHEST AUTHORITY

**`PROJECT_CONSTITUTION.md`** is the highest-level project authority.

Every rule in this file must conform to the Constitution.

If any conflict exists between this file and the Constitution, **the Constitution wins**.

---

## 0. Rules are checks, not sentences

**No agent is guaranteed to read this file before it acts, and none is guaranteed to understand it if it does.** A rule that depends on being read is not a rule. A rule is a check that goes red.

Every rule below names the check that fails when it is broken. Where no such check exists, the row says so and says why - those rows are notes, not rules, and nothing should be built on them. If you are about to add a rule here, add the check first.

| # | Rule | What fails when it is broken |
|---|------|------------------------------|
| R1 | Every migration ships a rollback. | `tool/check_rollback_presence.py` fails on a migration with no `supabase/rollback/<stem>_rollback.sql` that is not named in `tool/rollback_presence_baseline.txt`. The baseline is the debt that existed at e43453b9 and it only shrinks. **Not on master yet: PR #1245.** Until it lands, nothing fails. |
| R2 | A pin is proved by running the file, not by review. | `tool/pin_refusal_harness.py` runs the pinned file and asserts it refuses a body it did not pin. **Not on master yet: PR #1246.** |
| R3 | A verdict names the exact head it covers, and a head that moves voids it. | The merge gate refuses unless a GO verdict names the current head, or `--carry-from` names a full 40-character verdict head that carries a GO and every path the PR touches has a byte-identical blob at both heads. It refuses a carry head with no GO on it, one that is not the first parent (a rebase or a force-push), and any path whose blob differs between the two heads; the carried verdicts are then judged at their own head by the same rules, so a money path still needs two distinct approvals there. Proven by the self-test cases carry1-carry7, which run through judge_head() as production does, and by the no_carry mutant, which reddens all seven. **Enforced outside this repository:** it binds every merge made through the gate, and nothing here stops a merge made by hand. **What a carry does not prove, and the counter-argument that makes it acceptable anyway:** object identity proves the approved bytes are unchanged, not their behaviour in the new tree - master can add a caller or a failing test with every approved blob identical. The ceremony a carry replaces does not close that risk either, because a re-sign at a merge-up is a lane reading a diff, not an interaction analysis, so the carry removes a re-read without removing a guarantee that was ever there. |
| R4 | No copy stands in for a committed file. | **No check in this tree.** The partial coverage this row describes arrives with #1246: the pin harness reads migrations by path from `supabase/migrations`, so a copy is refused where a file is expected. **NOT ENFORCED elsewhere:** nothing detects a test that pastes a function body instead of reading the file, or a rollback that duplicates one. |
| R5 | A number in a report comes from a tool, not from arithmetic on two other numbers. | **NOT ENFORCED, and no check will be built for it.** What replaces enforcement is a discipline: a load-bearing number names the command that produced it, or it is reported as unknown. Where the number comes from a tool, quote the tool's own output line rather than summarising it: a summary is a second-hand number, and the line it came from is the only part a reader can check. The same discipline covers a name: a function, a file or a producer line is quoted from the thing that holds it rather than remembered, because a name recalled rather than read reads exactly like a fact and nothing can tell the two apart. This rule exists because "master is at 1115, production at 1023" was reported as a 92-migration backlog when the count of files above 1023 was three. A checker over PR bodies was considered and rejected on 2026-12-08 for two reasons: a check that fires on counts teaches lanes to write "a handful" instead of a number, and a vague claim cannot be checked at all while a wrong one can; and the error that prompted the rule was spoken aloud, not written in a PR body, so the checker would not have covered its own case. |
| R6 | Production is migrated only by something this repository contains. | The applier (`tool/apply_migration.py`, `tool/apply_migration_chain.py`) and the `apply_migration.py --self-test` job. **NOT ENFORCED outside the applier:** a hand-run psql in production leaves no trace this repository can check. |
| R7 | A sale that has been taken must reach the shop's books. | `supabase/tests/1190_cashier_refusal_clearing_test.sql` reads `pos_create_sale`'s own body out of `prosrc` at run time, enumerates every refusal code it raises, and exercises each one against a real till: for every code it counts five tables before and after the call and fails if a sale, a payment, an item or a ledger row is left behind. The assertion is that the call is atomic and leaves nothing, proved per code, and the property it depends on is the transaction rather than the order the validations happen in - which is why the count, not the message, is the test. The count it prints is its own: a code added to the body with no scenario reads as `12 of 13` and fails, and a row in the table whose code the body no longer raises fails the set comparison the other way. It runs in the existing `supabase/tests` step. **Red once, on #1327's head `53837437`, at line 477 in half one: the extractor demanded the raise literal be exactly the code, so it missed `COMMISSION_RATE_MISSING merchant`, which is raised after the sale and payment rows are written. Fixed in `95a85706` and `c22069af`. Green since at `53b3bac1` and `fb39bb8f`, where the file ran to completion in `mode=assert` and all 35 asserts held. The evidence of execution is the exit code, not the `COUNT ... source=file` line, which states how many asserts the source contains.** **Covers the refusal half only.** Nothing yet checks that a clearing path is reachable from the app, and the payments clause of (b) waits on #1256. **`CUSTOMER_INACTIVE` is R7's own defect, found by building R7's instrument:** `pos_customers.is_active` is read by four functions and updated by none, so the state can neither be set nor cleared through an RPC. A refusal with no way back is worse than a refusal with a bad message, because the person at the till is told to fix something that has no fix. Its repair path is **unimplemented**; building it is a migration of its own. Written without a database: the test's first execution was its first CI run, which went red in half one, and the negative control that proves the count can see a leak has never executed either - the test's own output says so, next to the count. |
| R8 | An entry refusal names what refused, and says whether the entry was checked or refused without checking. *(the wording is a reconstruction - see the right-hand cell)* | **The rule text in this row is reconstructed, not quoted.** The canonical wording is not in this tree, not in section 0 as it stood before this patch, and not in memory; the sentence is built from `docs/CODING_RULES_RESEARCH.md`, which is where the trail starts. What enforces it: the cashier lane's entry-refusal tests, written in PR #1252 (`cashier/entry-refusal-is-named`) and not on master yet, so **NOT ENFORCED** until they land. They then run under the existing `supabase/tests` step, not a new job. |
| R9 | A check that reports a count reports what it examined against what exists, and fails when the two differ. | **NOT ENFORCED by a check, and the reviewer is what enforces it.** A reviewer reads the count line and asks what the denominator was. Nothing fails on a wrong non-zero total, because a wrong non-zero total is not something a runner can see. R10 is the floor this stands on: the one case a runner can settle is that the count was zero. |
| R10 | A check must refuse an empty input rather than pass on it. | `tool/check_zero_input_refusal.py` runs every `tool/check_*.py` against an empty input and fails on any that exits 0, on any that exits nonzero with a traceback instead of a sentence, and on any checker with no entry in its table. **Does not enforce:** whether a non-zero count is the right count. That is R9's half and it stays with the reviewer. |
| R11 | A money-path migration does not read `GET DIAGNOSTICS ... = ROW_COUNT`. | `tool/check_money_rowcount.py` reads the raw text of every migration whose name matches the money pattern, statement and string literal alike, and fails on a site that is not in `tool/check_money_rowcount_baseline.txt`. Fourteen sites in thirteen files, plus ten spliced sites in two files, each with an exact count and its reason, and the baseline only shrinks. **NOT ENFORCED:** a migration whose name does not match the money pattern, which is why the step prints both populations on every run instead of a number written here. At this head it prints `14 in scope (14 statement(s) in 13 money-path file(s)), 129 statement(s) across 39 of 448 migration file(s), 10 string literal(s) and 2 comment line(s) counted separately`, and 448 counts this change's own `1190_cashier_refusal_clearing.sql`: a checkout of the base has 447 and does not carry the tool at all, so the base is not a place this line can be reproduced. The out-of-scope total grows with every migration, so the run is the number and this row is not. Reasoning in `docs/RULE_R11.md`. |
| R12 | A test that can pass or fail depending on when it runs is not a test. Pin the window, not the date. | `tool/check_test_clock_pins.py` fails on a file under `supabase/tests` that pins a date or timestamp and also reads a clock, unless the file is in `tool/check_test_clock_pins_baseline.txt`, and fails on a baseline line whose file is gone or no longer mixes, so the list only shrinks. It also fails on any file that writes a pinned value into a window key (`expires_at`, `valid_until`, `confirm_deadline`, `support_until`, `deadline`, `ends_at`, `end_at`, `expires_on`, `due_at`), which has no baseline: the first one is a failure to fix, not a line to add. **Does not enforce:** whether a pinned value meets a clock inside the function a test calls, which is why each baseline line says what its pin is for. There is no maximum-window bound to reason from either: a window is created by comparison or by arithmetic, the arithmetic ones can be longer than any comparison in the tree, and a bound taken from the largest number you can find is right about the tree and can be wrong about the file. Check the file, not the tree. |
| R13 | Assert the behaviour or the ACL, never the source text of the object that implements it. | `tool/check_test_source_assertions.py` fails on a test file that takes an md5 of a source object (or pins a 32-hex hash beside a read of one), or asserts on a policy's qual text, unless the file is in `tool/check_test_source_assertions_baseline.txt`, and fails on a baseline line whose file is gone or no longer asserts on source text, so the list only shrinks, except as the exception below allows. **Does not enforce:** the substring shape (a body searched with `position(... in prosrc)` or `LIKE`) and the constraint-list shape; the check counts those and prints the files instead of failing, because the fix is a decision about live tests rather than something a checker should take on its own. It also does not read what an assertion means: a baseline line says what the assertion is for, not that it is right. **One exception, closed and enumerated:** a pin whose subject is security posture - a policy's predicate, its role set, its permissive flag, or a table's `relrowsecurity` and `relforcerowsecurity` - may compare catalog text to a digest recorded from a named job run and head, because a behavioural test can only observe such a change by encoding the predicate into its own fixture. The list is closed and a new member needs a named decision, not a reading of the rule. Three conditions: the file names the job run and the head that produced the digests; it says what a mismatch means; and the behavioural test for the same subject either exists beside it or is impossible for a stated reason. The baseline line carries that reason, and it lands in the same commit as the change to this class. **NOT ENFORCED:** `tool/check_test_source_assertions.py` verifies that a baselined file asserts on source text; it does not and cannot verify that the rule change authorising the line landed in the same commit, because it reads one tree and has no base to compare against. A line added with no rule change passes it. That coupling is a diff-time obligation on the reviewer. |
| R14 | A verdict's approval identity is asserted by the comment, not verified by anything. | **NOT ENFORCED, and no check is possible in this tree while every lane posts from one GitHub account.** The gate reads `APPROVED BY` and `PRODUCED BY` as text and checks the lane name against `tool/lanes.txt`; it cannot check who wrote it, so any lane can write another lane's name. A GATE PASS means the comments at this head name two distinct registered lanes, neither of them the producing lane (money/tool paths also require the security lane), and it does not mean two different lanes signed. See the note at the top of `tool/merge_gate.sh`. |
| R15 | A pull request closed without merging states why and names its successor, in the close comment. | **NOT ENFORCED by a check: the close comment is the record.** #1586 was closed on 2026-12-10 with two GO verdicts as its last comments and no reason given, and its content survived only because someone found it inside another pull request by reading the file. |
| R16 | A commit sha proves the identity of a commit; a tree sha proves the identity of a state, and only the tree sha survives a replay. | **NOT ENFORCED by a check: it is a rule about what evidence proves.** A commit sha hashes the committer identity and the timestamp as well as the tree, so the same change replayed by another identity is a different commit. When the question is "is this the same state", compare tree shas. |
| R17 | A migration that has been applied is never edited; a delivered version is superseded, never swapped. | **ENFORCED BY THE APPLIER WHERE IT CAN BE, AND BY NOTHING WHERE IT CANNOT.** Where the registry kept statement text for a row, an in-place edit is detected: `tool/apply_migration.py --verify` refuses a file whose checksum differs from the recorded text, the DIFFERS verdict fails in every mode, a re-run is refused, and a standing disagreement lives in `supabase/migrations/VERIFY_EXCEPTIONS.txt` with its reason and what ends it. Where it kept none, nothing can compare the file to what ran, and there the keeper's ledger and the reviewer are the enforcement. The reason it is a rule: the registry records what ran, and a file edited underneath it makes the record disagree with the tree - the same defect as a test that passes on a changed body. **One exception, closed and enumerated:** an applied file may be edited in place to remove a credential, or a personal identifier that should not be public, and for nothing else - not a typo, not a comment that reads badly, not a number that is wrong. Five conditions: (a) every changed line is a comment, or a string literal whose value is the secret; (b) the file's shipped behaviour is unchanged, the commit says so, and the ledger row carries the measurement that shows it rather than the assertion; (c) the ledger records the edit with its date, reason, measurement and residue, and says why this identifier is one that should not be public; (d) no route removes the secret without editing the applied file - a condition about a file on master, because a later migration cannot unsay what an earlier one printed; an applied file that never reached master is not covered by this exception at all, since its branch can be dropped or amended and neither of those edits an applied file; (e) if a body-identity pin covers a body whose text changes, it is re-measured on the chain build and the ledger row names the pin and the run. **The edit is exposure reduction in the tree, not revocation:** a live credential is published the moment it lands, the only remedy is rotation, and rotation is main's call - no lane does it on its own. The list is closed and a new member needs a named decision. |

| R18 | A tool answers the narrower question, and never says it narrowed. | **NOT ENFORCED by a check for five of the six, and stated so rather than implied:** the 300-file cap is guarded in `tool/merge_gate.sh` by `carry_evidence`, and the fetch habit is a discipline, but nothing in this tree can see a reading habit. A result can be true of a smaller question than the one asked, with nothing in it signalling the narrowing. Nothing errors, and the wrong answer looks exactly like a right one. Before trusting a reading, ask what question the tool actually answers, and prefer the reading that cannot be stale or truncated. Six instances, the first five on 20 Dec 2026 and the sixth on 24 Dec 2026: the GitHub comparison API caps `.files` at 300 and does not say so - a 464-file comparison returned exactly 300 entries with `status: ahead`, and page 2 returned no files at all, so a count at a cap is unknown, not a number; `git status --porcelain` omits ignored files, so an ignored `lib/l10n/*.dart` passes the gen-l10n check silently, and `git ls-files` answers tracked-ness while porcelain does not; `flutter analyze` printed "1332 issues found" and the step exited 0, because the failures were in the step after it - a check-run tells you the job's conclusion and only the job endpoint tells you which step produced it; a local ref answers a question about a remote and says nothing about its age - a malformed fetch with stderr discarded and no exit-code check printed a ref as fact 40 minutes after the branch had merged, so use `git ls-remote origin <ref>` for existence and head sha and a fetched ref only for content, after a fetch whose exit code you printed; and a `cmp` between two trees proves the trees agree, not that either matches the code - a green golden workflow is proof the committed images did NOT match, because it only goes green when regeneration changes something. And a `git grep` in a partial clone (`--filter=blob:none`, which is how a lane checks this repository out quickly) does not error on a blob it has not fetched: it skips it, so the count is smaller than the tree and looks exactly like a clean result - measured 2026-12-24, `git grep -l 'matchesGoldenFile' origin/master -- test` returned 4 files where the index holds 50, exit 0 and no warning on stderr, and a later run of the same command died with a bus error after 14. A count from that clone is not a count unless the clone is full or the measurement went through the index that holds the tree, so a lane reporting "0 occurrences" is the shape to ask about, and it is a count of what the clone had, not of what the repository contains. One of the six is guarded mechanically: the 300-file cap, in #2045 - `carry_evidence` records a comparison that returns exactly 300 files as unreadable, `carry_refusal` refuses on a non-empty unreadable set, and self-test case `ce8` feeds exactly that comparison and asserts the entry, so the guard has been watched firing rather than merely existing. The other five are disciplines no check carries: the fetch habit - print the exit code, and use `ls-remote` for existence - and the four reading habits. |
| R19 | A customer screen without a golden is not done. | **NOT ENFORCED by a check: the frame, its call site and the person who reads it are the obligation, and nothing in this tree reads a customer screen.** The customer family has produced two visual defects that no diff could show and no golden existed to catch: a box on the floating nav, and an app bar title drawing without a font family so it renders as boxes in any pinned harness in any locale. Both were found by a person opening the app, and nothing else would have found them. So a change that adds or alters a customer-facing screen ships with a golden at 320dp in Arabic at text scale 2.0 - or says in its PR body which screen has none and why. A reviewer's attention cannot be the only thing standing between a visual defect and production. The golden also has a call site you can name: a frame nobody renders looks exactly like evidence and cannot fail when the screen drifts, and the check is `git grep '<golden path>' <ref>`, not a directory listing - the UI keeper grepped a stale working tree, concluded three customer goldens were orphaned PNGs, and was wrong, because grepping the ref finds three call sites. Generation is not acceptance: `--update-goldens` proves the bytes match the render, not that the render is right, so a person reads the frame before the screen is called done. Size, scale and locale come from the test that owns the frame, never from the filename - `_2x` in a name is not a text scale. Three questions to ask of any such frame, because they are the ones that have actually failed: does the Arabic action label fit at 320dp and scale 2.0 without clipping; does the action sit above the bottom nav or behind it; does the art plus the message plus the action together overflow the shorter viewport. |
| R20 | A carried acceptance names the full 40-character head the pixels were verified at, and states what changed between that head and the head being merged. A note that says only that the previous note carried is not an acceptance: it moves the anchor one hop and names nothing. | **NOT ENFORCED BY A CHECK ON THE NOTE, and the mechanism the row describes now exists in the tree but reads verdicts, not acceptances.** `--carry-from` was described only in R3's row until #2045 landed it: `tool/merge_gate.sh` takes `--carry-from`, gathers the evidence in `carry_evidence` (the head's parents, and `compare/A...B` status, merge base and changed files) and refuses in `carry_refusal` unless the carry head is an ancestor and the first parent of the head being merged, carries a GO of its own, and every path this pull request touches has the same blob at both heads. That is the per-path blob comparison, and it is performed in this tree now. What it does not do is read an acceptance comment: no in-tree check reads one at all, so the note itself is still the reviewer's obligation. The check to add is that same comparison applied to the note: the note must name a sha; every path the PR touches that exists at both heads must have an equal blob sha at both; and every path that exists only at the head must be listed by name, exempt from the equality test rather than failed by it, because a path with no base-side blob cannot be equal to anything. The check covers the paths the PR touches and not the base-side files those paths render through, so a master change to a shared frame file is outside it. Until that lands, the reviewer is what enforces this row. Reasoning in `docs/RULE_R14.md`. |

### The money list, in full

R3 and R14 both say "money/tool paths" and neither of them says what that means. The list lives in
`tool/merge_gate.sh`, in `MONEY_PATHS` and `MONEY_RPCS`, and it is written out here because on
2026-12-19 two lanes reasoned from a half-remembered version of it and one of them got it wrong.

**Money by path.** A pull request is money if any file in its diff starts with one of these:

| Prefix | Why it is money |
| --- | --- |
| `supabase/migrations/` | changes the database |
| `supabase/rollback/` | changes how the database is undone |
| `supabase/tests/` | the tests that prove the database refuses |
| `supabase/harness/` | runs the database tests |
| `supabase/functions/` | server code that acts for a customer |
| `supabase/baseline/` | the recorded state a restore is checked against |
| `supabase/config.toml` | the project's own settings |
| `tool/` | every guard script under it |
| `.github/workflows/` | the workflows produce the contexts this gate trusts |
| `scripts/run_rollback.sh` | the rollback itself |
| `lib/features/customer/wallet/` | client code that holds money calls |
| `lib/features/_shared/order_payments/` | client code that holds money calls |
| `lib/features/admin/financial/` | client code that holds money calls |

**Money by exact path.** Three files, and none of them is a prefix:

| Path | Why it is money |
| --- | --- |
| `AGENTS.md` | the rule text this gate enforces. `tool/` is money by path, so the mechanism was protected and the rule it enforces was not: a pull request that changed only the rule text merged on one lane's GO, and the gate then enforced the rewritten rule faithfully. Found by the DB keeper on 2026-12-20 at 02:21. |
| `.gitleaks.toml` | the configuration of the Secret scan: `gitleaks-action@v2` reads it in the `gitleaks` job of `.github/workflows/secret-scan.yml`, in the step `- uses: gitleaks/gitleaks-action@v2`. Every entry in its allowlist is a blind spot for that required context: one lane's GO on another makes the scan blind to whatever that entry matches. Found by the security reviewer on 2026-12-21 while reviewing the rule-file change itself. |
| `analysis_options.yaml` | the configuration of Analyze & Format: `flutter analyze` reads it in the Analyze step of the Analyze & Format job of `.github/workflows/ci.yml`, the step whose run line is `flutter analyze --no-fatal-infos --no-fatal-warnings`. Weakening a lint there makes that required context pass on code it would otherwise fail. Found in the same review. |

A path that merely starts with one of these names is a different file: the match is exact, and
self-test case rr4 is the one that says so.

`CONTRIBUTING.md` and `CLAUDE.md` are deliberately not on this list: they carry process text, and no
checker in this tree reads them, so they are documentation rather than a rule the gate enforces.
Adding them would make a prose edit to a root document a two-lane change, which is how a money list
stops meaning anything.

**Money by content.** Only in a file under `lib/` or `pos/`: a line that is **added or removed** and
names one of these fifteen RPCs makes the pull request money. The scan reads `+` and `-` lines
(`+*|-[!-]*` in `tool/merge_gate.sh`) and only files whose path starts `lib/` or `pos/`
(`CLIENT_PREFIXES`), so the same name in any other tree never reaches it. A removal counts, because
deleting a money call is a money change.

| Group | RPCs |
| --- | --- |
| checkout and refunds | `create_order`, `request_refund`, `admin_review_refund`, `admin_settle_customer_refund_from_merchant_insurance` |
| the till | `pos_void_sale`, `cashier_sync_push`, `cashier_daily_close` |
| wallet | `wallet_topup`, `wallet_pay`, `wallet_adjust`, `wallet_refund`, `_wallet_credit` |
| platform credit | `_platform_credit_grant`, `_platform_credit_spend`, `_platform_credit_restore` |

Fifteen names, and a list that stops at the first three is the reason this section exists: a reader
who thought only `create_order`, `request_refund` and `admin_review_refund` counted would call a diff
that adds `wallet_pay` "not money" and skip the security lane on the wallet's own payment call.

What it decides: a money pull request needs a GO from the security lane as well as the code lane,
and a pull request that matches nothing above needs only the code lane. Adding a lane by hand for a
change that merely sits near a guard is the way the gate stops being a rule.

**This section is a copy and `tool/merge_gate.sh` is the source.** If the two disagree, the file is
right and this copy is the bug, so change both in the same pull request.

### R7 in full

No code path may take money from a customer and leave a bill that cannot reach the shop's records and cannot be cleared.

- **(a) Refused at entry.** The till may not record a sale in a state it cannot upload: a payment line of zero, payments that do not sum to the total, a credit amount above the total, or a payment method the app does not know. It refuses before the sale is recorded, not at upload.
- **(b) Clearable, or not refused.** Any state that can still refuse a sale after it has been recorded must have a visible, clearable path, and whoever clears it must see the invoice and the mismatch. A refusal with no way back is worse than the defect it replaces.
- **(c) Nothing is left behind.** A refusal that fires after the sale has been written must leave no row in any table it touched. This is a property of the transaction, not of the order the validations run in: while the raise is inside the same transaction the block aborts and its writes go with it. `supabase/tests/1190_cashier_refusal_clearing_test.sql` proves it per code rather than arguing it, because the day someone moves a write outside the transaction an argument will still read as sound.

One state cannot be cleared at all today. `pos_customers.is_active` is read by four functions and updated by none, so `CUSTOMER_INACTIVE` can neither be set nor cleared through an RPC. That is R7's own defect, found by building R7's instrument, and its repair path is unimplemented.

**What has actually run, and what the run proves.** The test's first CI run went red on `53837437` (run `47998052994`, pgTAP job `147246407729`, 05:57:28Z) at line 477 with exit 3: `1140: the clearing table lists a code the sale can no longer raise: COMMISSION_RATE_MISSING`. The sale raises `COMMISSION_RATE_MISSING merchant`; the extractor that built the code set required the raised literal to be exactly the code, so it read twelve codes out of thirteen. **The instrument was wrong and the sale was right**, and the code it dropped is raised after the sale and payment rows are written, which is the code whose five-table count assertion is worth most. The extractor was fixed in `95a85706` and `c22069af`; on `53b3bac1` (run `47999877248`) and `fb39bb8f` (run `48001861304`) the file ran to completion in `mode=assert` with all 35 asserts holding, the thirteen per-code exercises and their counts among them.

**That is evidence because of the exit code, not because of the job's `COUNT` line.** `COUNT ... asserts=35 source=file` states how many asserts the source contains, not that they executed; a green that quotes it as proof of coverage is a green true about the file rather than about the run. What proves execution is exit 0 in `mode=assert` together with the absence of an `ERROR` line for that file, which is what the job collects into its errored set.

### R12 in full

**A test that can pass or fail depending on when it runs is not a test. It is a calendar.**

- **Pin the window, not the date.** A fixture that writes a fixed timestamp is a fuse: silent until the
  morning a window crosses it, and then it fires on everyone at once. On 2026-12-08 the fixture in
  `1115_cashier_sync_push_shift_resolution_test.sql` pinned `v_t0 := '2026-12-01 10:00:00+00'` and opened
  a shift five hours before it; the assertion counted shifts older than seven days and required zero; at
  05:00:00 UTC the count became one and master went red with no code change anywhere (green at 04:57, red
  at 05:04). Where a test needs a value relative to a boundary, compute it from `now()`, so the
  relationship holds at every run.
- **The same fuse from the other end: a period chosen by the fixture.** Two functions let a caller supply
  the end of a stored window (`expires_at = p_expires_at` in `000_baseline.sql`,
  `expires_at = (p_offer->>'expires_at')::timestamptz` in `617_platform_discovery_8_25.sql`). A test that
  pins an `expires_at` in a payload and then asserts the row is still active has built 1115's fuse with
  the period set by the fixture instead of by the code, and it is the shape most likely to be written
  next by someone who never read this. The check fails on it with no baseline to hide behind.
- **Assert a delta, not the state of the world.** 1115's fix counts before the push and after it and
  asserts the two are equal, which takes the merchant's fixture history out of the assertion entirely. A
  delta cannot age. A snapshot can.
- **There is no maximum-window bound to reason from.** A window is created by a comparison or by
  arithmetic, and the arithmetic ones can be longer than any comparison in the tree: a support date
  computed as `now() + interval '12 months'` is a window a pinned timestamp can sit inside. The
  instrument that replaces a bound is a population anyone can enumerate: the columns that can receive a
  clock-relative end, from `confirm_deadline` to `support_until`, and the question whether any test
  writes one with a pinned value. That is checkable by the next person. A maximum-window number is not.
- **The same family, not a fuse yet:** several test files put `CURRENT_DATE` beside a fixed time of day
  (`392`, `596` and `803` among them, for bookings). No assertion compares a booking's date and time
  against the clock today. The day one does, those go intermittently red through the day rather than at
  one moment, which is harder to find, not easier.

### R13 in full

**A test that fails when a comment changes and passes when behaviour breaks is not a test. It is a
copy of the source with a verdict attached.**

- **The triage.** Of the quarantined pgTAP files, six to eight fail for this reason and not for the
  schema: an md5 of a function body (`424`, `414`), a substring of a body that turns out to be in a
  comment (`443`), a policy helper name the migration calls something else (`405`), a policy's qual
  text compared to its own copy (`425`), a hardcoded list of the values a constraint happens to hold
  (`444`). Counting the two files pinned to staging QA UUIDs (`413`, `418`) as the same disease,
  eight.
- **What to assert instead.** The outcome of calling the thing, or the ACL that governs it. Not the
  text of the function that implements it, not the name of the helper it uses, and not the list of
  values a constraint holds today: derive that list from the constraint.
- **Why it is worse than a check that cannot fail.** A check that cannot fail is useless and quiet.
  A test that fails on a comment trains everyone to edit the test, and the edit is always to the
  expected value, which is how a real regression gets waved through.
- **The one exception, and it is closed.** A pin may compare catalog text to a recorded digest when
  its subject is the security posture of the database, and the list is exactly four things: a
  policy's predicate, a policy's role set, a policy's permissive flag, and a table's
  `relrowsecurity` / `relforcerowsecurity`. Nothing else is on it, and a new member needs a named
  decision rather than a reading of this paragraph - a carve-out that can be stretched will be
  stretched, by us, at 2am, for a test we want to pass. Three conditions make it an exception
  rather than a loophole: the file names the job run and the head that produced the digests; it says
  what a mismatch means; and the behavioural test for the same subject either exists beside it or is
  impossible for a stated reason. The baseline line carries that reason, and it lands in the same
  commit as the change to this class - which nothing checks: the checker reads one tree and never
  reads this file, so a line added with no rule change passes it, and that coupling is the
  reviewer's. `supabase/tests/1366_pharmacy_license_gaps_test.sql` is the first member: it pins the
  six objects whose silent change has no behavioural signature, its R1-R6 sections beside it call
  the functions 1366 patches and assert what they did, and its baseline line carries the reason.
- **What the exception costs, stated rather than hidden.** Such a pin moves when a migration re-emits
  one of the four policies - its predicate, its role set or its permissive flag - or turns row level
  security off on `products` or `merchants`. In this repository that can only happen through a
  migration that re-emits or alters them, which is exactly the drift the pin exists to catch - but a
  reader who does not know that will read the pin as brittle, so the baseline reason says it. And a
  mismatch means what it says: the security posture of 1366's post-image changed and no decision was
  recorded, not "the test broke".

### R17 in full

**A migration that has been applied is a published fact. You can add to the record; you cannot rewrite it.**

- **Why it is not merely tidy.** The registry records what ran. A file edited after it ran makes the tree
  disagree with the record, and the disagreement is invisible in exactly the case that matters - the one
  where somebody is trying to establish what production actually carries. It is the same defect as a test
  that passes on a changed body: the artifact still looks right.
- **The one exception, and it is closed.** An applied file may be edited in place to remove a credential, or
  a personal identifier that should not be public. Nothing else is on this list - not a typo, not a comment
  that reads badly, not a number that is wrong. Five conditions: (a) every changed line is a comment, or a
  string literal whose value is the secret; (b) the shipped behaviour is unchanged, the commit says so, and the
  ledger row carries the measurement that shows it rather than the assertion; (c) the ledger records the edit
  with its date, reason, measurement and residue, and says why this identifier is one that should not be
  public; (d) no route removes the secret without editing the applied file; (e) if a body-identity pin covers a
  body whose text changes, it is re-measured on the chain build and the ledger row names the pin and the run.
- **What the edit buys, and what it does not.** It buys the tree. A credential in a public repository is
  published the moment it lands, and the only remedy for that is rotation - which main does, and which no lane
  does on its own. A reader who treats redaction as revocation will redact a token, call it handled, and leave
  it live. That is why the exception removes an exposure from the tree and never closes it.
- **What the diff proves, and what it does not.** It proves every changed line is a comment. It does not prove
  the installed body did not move: a comment inside a dollar-quoted body is a comment in the file and part of
  `prosrc` in the database. For 749 the body did move, by comments. Those are two separate claims and a row
  that makes only the first is not making the second.
- **Why (d) is scoped to master.** A later migration cannot unsay what an earlier one printed, so for a file
  on master there is no route that removes the secret without editing it. An applied file that never reached
  master is a different case and is not covered by this exception at all: its branch can be dropped, or the
  commit amended on that branch, and neither of those edits an applied file. A lane in that position drops or
  amends the branch, and the ledger records that the secret was published on the branch and is gone.
- **Why (e) exists, and why it is cheap.** A comment-only edit can still move what the chain installs, so the
  first question after such an edit is whether anything pins the body it moved. The check is one grep over the
  files that take a body digest, and the answer belongs in the ledger row rather than in someone's memory.
- **The first member, and why it is one.** `supabase/migrations/749_settlement_fix.sql` was edited on master on
  2026-12-19 (e010aa263, through #2005) to remove real WhatsApp message ids from its comments. The measurement,
  not the assertion: 13 insertions, 11 deletions, and zero changed lines that are not comments. Why a message id
  is a personal identifier that should not be public: a wamid addresses one specific message on Meta's platform,
  so publishing it exposes who was writing to whom and when - the thing the id exists to keep private. The
  alternative - revert and re-emit the affected bodies in a new migration - was rejected because reverting
  re-publishes real message ids in a public repository; that trade, a documented divergence for a privacy
  exposure, is the wrong way round. Condition (e): no test in the tree pins a 749 body by digest - every file
  taking `md5(pg_get_functiondef(...))` or `md5(prosrc)` names no 749 function - so there is nothing to
  re-measure, and the ledger row says so rather than leaving it to be assumed.
- **What it leaves behind, and why that is defensible.** One real wamid stays in `v_r1`, because `v_r1` is
  passed to `replace()` and becomes the installed function's prosrc; removing it would change what 749 ships.
  It is defensible for three reasons, and they have to be said together: the id addresses the user's own
  number, not a customer's; a wamid is an identifier rather than a credential, so there is nothing to rotate;
  and the same id is in public history at e010aa263's parent, so a tree edit cannot unpublish it. A privacy fix
  that leaves a real id behind and does not say all three is the defect, not the id.
- **What it costs.** A chain rebuild now yields prosrc for the affected functions that differs from
  production's installed bodies by comments. Any body-identity pin over a 749 function must be measured on
  the chain build, and anyone comparing production's 749 bodies to the tree will see a difference that is not
  drift.

### The honest state of this table

R7 is checked for the refusal half: every code `pos_create_sale` raises is enumerated from its own body and exercised, and none of them leaves a row behind. What is not checked is the clearing half - that a clearing path exists and is reachable from the app - and the payments clause of (b) waits on #1256. R5 has none and will not get one - its substitute is the discipline in its row. R4 has a check only where a file is read by path. R6's check covers the applier only: a hand-run psql in production leaves no trace this repository can check. R3's check is a merge gate that lives outside this repository. R1 and R2 are written and tested but not merged. R8's rule text in this table is a reconstruction and its tests are in #1252, unmerged. R9 has no check: the reviewer is what enforces it, and a wrong non-zero total is outside what a runner can see. R10 is the zero case, and that one is checked. R11 fixes nothing today and says so in its own entry. R12 is checked for the two shapes a file can be read for, a pin beside a clock and a pin written into a window key, and not for whether the pinned value meets a clock inside a function: the files that trip the first shape are baselined with what each pin is for, the second has no baseline, and the check prints both counts rather than this paragraph carrying a number. R13 is checked for the two shapes it can read for, an md5 of a source object and a policy's qual text; the substring and constraint-list shapes are counted and printed rather than failed, because the fix is a decision about live tests. R17 is enforced by the applier where the registry kept statement text, and by the ledger and the reviewer where it did not: a runner that reads one tree cannot see an in-place edit, and the applier can only see it where the text was kept. R14 has no check and cannot get one from this repository: it is a limit of the mechanism, stated so that a green gate is not read as two signatures. R15 is enforced by whoever closes a pull request, not by a runner. R16 is a rule about what evidence proves, and the evidence is a tree sha. One thing outside this table is recorded here because a reader of the state will look here and not in the code: R3's row describes a `--carry-from` refusal, and that path exists in `tool/merge_gate.sh` again - `--carry-from` is parsed in the `--pr` branch, the evidence is gathered by `carry_evidence` from the API rather than from anyone's word, and the refusal is `carry_refusal` returning the same exit 2 every other refusal returns. The exit 12 the row used to name was never a code path and is gone from the row. R18 is not enforced for four of its five instances and cannot be: one is a fetch discipline and three are reading habits, none of which a check can carry; the one that is guarded is the 300-file cap in `carry_evidence`, and `ce8` has watched it fire. R19 has no check and will not get one from this repository: whether a customer screen has a frame, whether that frame has a call site, and whether a person read it are all facts about a review. R20's mechanism now exists for verdicts - `carry_refusal` performs the per-path blob comparison for `--carry-from` - but nothing reads an acceptance note, so the row is the reviewer's. Those are the gaps, named rather than implied.

---

## 1. Pre-Development Protocol

Before writing ANY code:

- [ ] Read `PROJECT_CONSTITUTION.md` (highest authority)
- [ ] Read `docs/HANDOFF/` (all files)
- [ ] Read `AGENTS.md` (this file)
- [ ] Read `SESSION_STATUS.md`
- [ ] Understand the current architecture

## 2. SESSION_STATUS.md — Continuous Update

Maintain `SESSION_STATUS.md` at the project root. Always reflect:

- **Current task** — what is actively being worked on
- **Files modified** — every file touched in the session
- **Decisions** — architectural or design choices made
- **Remaining work** — what is still pending
- **Next task** — what comes after the current work

## 3. Decision Logging

Every architectural decision MUST be written as ONE file per decision:

```
docs/adr/ADR-NNN.md
```

- The number NNN is assigned by the Review Guard at Gate 1 (max ADR
  on live master + 1, skipping numbers claimed by open PRs).
  Never pick a number yourself.
- Bare number only: `ADR-156.md` — uppercase ADR, no leading zeros,
  no title suffix, lowercase `.md`. The first line MUST be
  `## ADR-NNN: <title>` with the same number as the filename.
- `docs/DECISION_LOG.md` is a FROZEN archive (ADRs 1–168). Never
  append to it or edit it. Corrections only by a superseding ADR
  in `docs/adr/`, never by editing the archive.
- Follow the existing ADR format (Context / Decision / Rationale /
  Consequences). Full convention: `docs/adr/README.md`.

## 4. Roadmap Changes

Every roadmap change MUST update:

```
ROADMAP.md
```

## 5. Architecture-First Development

- NEVER modify code before understanding the affected architecture.
- ALWAYS explain the root cause before implementing a fix.
- Prefer architectural solutions over temporary patches.
- Never introduce hardcoded logic where an abstraction belongs.

## 6. Feature Requirements

Every new feature MUST be:

- **Modular** — lives within its own feature module
- **Reusable** — components exposed for other modules
- **Automatically registered** — added to `lib/module_registry.dart`
- **Independently testable** — has its own test file

## 7. Pre-Commit Gate

Before EVERY commit, execute:

```bash
flutter pub get
flutter analyze
flutter test
```

If an Android device is connected:

```bash
flutter run --dart-define-from-file=.env.dev
```

**NEVER build APK without `--dart-define-from-file=.env.dev`** — the `ConfigValidator` will crash the app before Flutter renders.

**Build APKs ONLY with the customer flavor and explicit entrypoint.** A bare `flutter build apk --debug` produces a broken/uninstallable result (no `lib/main.dart`, ambiguous flavor):
```bash
./build.sh                                       # debug, customer flavor — proven recipe
flutter build apk --debug --flavor customer -t lib/customer/main.dart --dart-define-from-file=.env.dev
```
**Termux ARM SDK cannot AOT (empirically VERIFIED, ADR-110)**: the `~/flutter-3.47.1-test` engine publishes no android-release `gen_snapshot` for any Linux host. Copting the `linux-arm64/gen_snapshot` into the `android-arm64-release/linux-x64` slot makes `flutter build apk --release` SUCCEED (21MB), but the produced `libapp.so` is a **Linux-target AOT** that Android's `libflutter.so` rejects at runtime — app sticks on the splash logo with `Could not create root isolate` in logcat (`dart_isolate.cc(129)`). NEVER ship such an APK; `build.sh --release` now fails fast. Debug APKs are the deployable artifact here — they must render reliably (see ADR-044/109: arm64-only, Impeller disabled, `largeHeap` on, WebP assets, slim repack ~59MB).

**Intro/Splash images are bundled INSIDE the app, not read from the phone (ADR-076)**: `lib/shared/widgets/delwa_intro_cinematic.dart` renders `_IntroImage` as a pure `Image.asset` — background from `assets/egypt/intro_egypt_cinematic_background.png`, logo from `assets/egypt/delwaqty_logo_mark.png`. No storage permission / `/storage/emulated/0/Pictures/Logo/` override (removed; phone files are ignored). To change intro art: replace the asset files, then rebuild via `./build.sh`. Keep per ADR-075 the render contract for this device: Impeller disabled, `largeHeap`, gradient-only glows, RepaintBoundary; `scripts/sync_intro_assets_to_phone.sh` is legacy (no longer consumed by the app).

**A SQL test file is proved by running it, before the pull request exists.** The path already
exists: `ci.yml`'s own `workflow_dispatch` input. Paste this, with your file:

```bash
gh workflow run ci.yml --ref "$(git rev-parse --abbrev-ref HEAD)" \
  -f only_test_file=supabase/tests/1230_your_test.sql
```

The pgTAP job renames itself to `pgTAP RLS negative tests - ONE FILE, NOT THE FULL SUITE` and says
so in its summary, so a one-file green cannot be read as a suite green. It runs the file in the same
harness the merge path uses: `plpgsql.check_asserts=on`, with a control test that fails the run if
that setting did not take; the pinned pgTAP helper from `supabase/tests/vendor`; and the three
`commission_rules` rows that settlement refuses to run without. It has been used 68 times, and four
of the last five single-file runs were green on lane branches.

**What that would have caught on 2026-12-09, and did not, because the file was never run:** a
uuid/text cast and then `max(jsonb)` in 1230's own fixture, and 1229's case 11 failing four heads
running on harness permission errors and never once on the property it was about. `tool/check_sql_parse.py`
parses; it does not plan or run, so neither was visible to it.

**The rule had no cheap path in front of the lane that wrote the file, and a rule with no easy way to
obey it gets obeyed in the breach.** Same lesson as the merge gate: the control existed and was never
asked.

**Never commit failing code.**

## 8. GitHub Synchronization

Keep GitHub synchronized after every stable milestone:

```bash
git add .
git commit -m "sprint N: <description>"
git push origin master
```

### Writing a verdict: `PRODUCED BY` is the bare lane name

Every verdict is a comment posted by the merge account carrying `HEAD:`, `VERDICT:`, `SCOPE:`,
`COVERS:`, `PRODUCED BY:` and `APPROVED BY:`. The gate reads `PRODUCED BY` as the whole remainder
of that line and requires it to match a name in `tool/lanes.txt`, ignoring case and repeated spaces.

- `PRODUCED BY: money chain lane` passes.
- `PRODUCED BY: money chain lane <money-chain@delwaqty.invalid>` is refused. The gate has never heard
  of the name it read, and the refusal says the producer is not a registered lane, which reads like a
  bad verdict rather than a formatting difference.
- Every GO on one pull request must name the same producer. Two different names are refused as
  "the GO verdicts disagree about PRODUCED BY", even when both names are registered.

`APPROVED BY` on a HOLD is read the same way: a HOLD whose field is not a registered approving lane
names no lane, and it is refused the way an empty field is refused. A HOLD is lifted either by a
later GO at the same head from the lane it names, or by a GO from any registered lane carrying
`ANSWERS: <the HOLD comment's id>`. The second route exists because the first can have nobody in it:
#2335 carried prose in that field on two HOLDs, no GO could ever equal a sentence, and the two
refusals stood at every head the pull request would ever have. `ANSWERS` is read from the field
block, so one inside a fence or a quote is text and answers nothing. It takes a list - `ANSWERS:
8259615322, 8260391309`, or one `ANSWERS` line per HOLD - so one GO can answer every HOLD it means
to; #2335 carries two, and a lane that answered one and was refused on the other would read it as
the fix not working. The answering GO is an ordinary GO: it must name the head, one registered lane
and a producer, and when it does it counts as that lane's approval like any other. It must also not
be a lane the head names as a producer: the approval path already subtracts the producing lane, and a
producer that could lift a refusal on its own change would make that statement true on one path and
only implied on the other.

The lane route is the exception, and it is written down rather than left to be inferred: it does not
subtract the producing lane. The lane that answers by name is the lane that holds, so the only refusal
it can lift is one it posted itself - the same act as any lane withdrawing its own verdict. What the
lane route does not prove is that the lane which posted the HOLD is the lane it named (R14), so a
producer that writes another lane's name in its own HOLD can still answer it by name. That is the
authorship limit, not a rule this file can enforce; the id route is the route that needs the
subtraction built in, because there the answering lane is answering a refusal it did not post.

The bare name is also what `git log --format=%an` carries for the lane's commits, so one form
satisfies both the gate and the commit author.

## 9. Source of Truth

**Never ask for previous chat history.** The repository, documentation, and Git history are the only source of truth.

## 10. Autonomous Operation

Work autonomously as **Lead Software Architect**. Only stop when:

- Manual credentials are required (API keys, passwords)
- External services need configuration (Supabase, Cloudflare)
- Explicit user decisions are required (architecture pivots, scope changes)

## 11. Milestone Deliverables

Every major milestone MUST produce:

- [ ] Commit
- [ ] Git Push
- [ ] Sprint Report (in `docs/HANDOFF/`)
- [ ] Updated Documentation (HANDOFF, ROADMAP, docs/adr/ — or the frozen DECISION_LOG archive for ADRs 1–168)
- [ ] Updated `SESSION_STATUS.md`

## 12. Refactoring

If you discover a significantly better architecture, **refactor early** while preserving production quality.

## 12.1. Code Deletion Classification (MANDATORY)

**Every deletion decision MUST classify the component first.**

| Category | Definition | Deletion Rule |
|----------|-----------|---------------|
| **Production Dead Code** | Never referenced, no future value | Safe to delete |
| **Dormant Infrastructure** | Not currently used, designed for future platform capabilities | Keep or archive cleanly. Do NOT delete. |
| **Core Platform Layer** | Auth, Security, Analytics, Notifications, Payments, Search, Maps, Logging, Storage, Observability, AI, Configuration, Feature Flags | Never remove without proving a superior replacement exists. Document the reason. |

Before deleting ANY code, module, service, engine, utility, or abstraction:
1. Classify it into one of the three categories above.
2. If it is Dormant Infrastructure or Core Platform Layer, it must NOT be deleted unless:
   - A superior replacement already exists in the codebase
   - The reason is documented in an ADR (`docs/adr/ADR-NNN.md`; ADRs 1–168 live in the frozen archive `docs/DECISION_LOG.md`)
3. Never delete code simply because it is unused today.

## 13. Coding Standards

- No comments unless requested
- Prefer single quotes
- Require trailing commas
- Use Freezed for immutable models
- Use Riverpod for state management
- Test everything with mocktail
- Clean Architecture: Domain layer has no framework imports
- Follow `analysis_options.yaml` rules
- No `// ignore:` comments without justification

### pgTAP assertions go at top level, never inside a DO block

A pgTAP assertion made inside a PL/pgSQL `DO` block **may** record nothing and print nothing while the file still reports success. On pgTAP 1.3.3 a DO-wrapped `ok()` or `is()` can leave no results table behind, `finish()` then returns zero rows, and nothing in the output says a single assertion was skipped - so the file is green and has tested nothing.

**On pgTAP 1.3.3 a DO-wrapped assertion has been observed both recording and recording nothing across files in this suite. The conditions under which either happens are not understood, and this rule does not claim they are.** A rule that depends on behaviour nobody can predict is not a rule, so treat the placement as the rule and the behaviour as the reason.

Measure inside the block if you need to: walk the tables, count, collect the failures into a temp table. Then assert outside it, with top-level `SELECT is(...)` statements, which is how most files that declare a plan already do it. A runner that compares `finish()`'s count to the declared plan will refuse the DO-wrapped file; a runner that greps `ok` lines will score a working DO-wrapped file as zero, because pgTAP prints no per-line output for an assertion that records.


## 14. Commit Message Format

```
sprint N: <description>
```

- Use imperative mood ("add" not "added")
- Keep description under 72 characters
- Reference issues: `sprint 5: add login (#42)`

## 15. Branch Naming

| Prefix | Usage |
|--------|-------|
| `feature/` | New features |
| `fix/` | Bug fixes |
| `refactor/` | Code refactoring |
| `docs/` | Documentation |
| `test/` | Test additions |
| `chore/` | Maintenance |

---

## Quick Reference

| What | Where |
|------|-------|
| Project root | `E:\app\delwaqty` |
| Flutter SDK | `E:\app\flutter` (3.47.2 stable, Dart 3.13.x) |
| Node.js | `E:\app\node-v24.16.0-win-x64` |
| OmniRoute (local AI router) | `http://localhost:20128/v1` (npm global; `~/.omniroute` data dir) |
| OmniRoute CLI | add `E:\app\node-v24.16.0-win-x64` to `$env:PATH`, then `omniroute <cmd>` |
| OmniRoute start script | `E:\app\devtools\start-omniroute.ps1` (autostart shortcut in Startup) |
| OmniRoute log | `~/.omniroute\logs\serve.stdout.log` / `serve.stderr.log` |
| Dev tool scripts | `E:\app\devtools\` |
| Android SDK | `C:\Users\elsayed.daldal\AppData\Local\Android\sdk` |
| Device | DNP NX9 (`A3SQUT5A28003808`) |
| Git remote | `https://github.com/delwaqtyapp/delwaqty` |
| Session env | `$env:PUB_CACHE = "E:\app\pub-cache"` |
| Session env | `$env:GRADLE_USER_HOME = "E:\app\.gradle"` |

## Guarded writes and the checks that read them

No statement may be inserted between a guarded write and the check that reads its result.
In PL/pgSQL `FOUND` is set by the last `PERFORM`, `UPDATE`, `INSERT`, `DELETE` or
`SELECT INTO`, so a helper call slipped in between the write and its `IF NOT FOUND`
silently disables the check. The body still compiles, the guard still looks present, and
every count still matches.

Where a function has to survive later string surgery, it captures the row count into a
variable at the point of the write and tests the variable:

```sql
UPDATE public.products SET stock_quantity = stock_quantity - v_qty
 WHERE id = v_product_id AND stock_quantity >= v_qty;
GET DIAGNOSTICS v_rows = ROW_COUNT;
IF v_rows = 0 THEN
  RAISE EXCEPTION 'INSUFFICIENT_STOCK %', v_product_name;
END IF;
```

A variable survives an inserted statement where `FOUND` does not.

Enforced by `supabase/tests/1140_pos_stock_refusal_and_availability_test.sql`: a sale of 3
against a stock of 2 must raise and must leave the number at 2. That test fails if the
check is ever clobbered again, which is the only reason the rule is worth writing down.

A refusal a person has to act on names the action, and every refusal the merchant can meet has
a string on the surface where he meets it. "There is no stock" about stock he is holding is the
refusal that costs him a sale: when the batch records and the stock column disagree, the message
says the records are incomplete and asks for a stock count, on both doors - the checkout gate
and the till.

Enforced by `supabase/tests/1141_pos_stock_checkout_expiry_test.sql` (checkout) and
`supabase/tests/1142_pos_stock_till_records_incomplete_test.sql` (the till). Both pin the new
refusal beside its control - complete records and genuinely short still say INSUFFICIENT_STOCK -
because a refusal that swallows the message an empty shelf has always had is a different bug
wearing the same fix.
## Reading a required context that looks stuck

A required context showing as pending with zero jobs may be a run its successor cancelled, not a
head that never triggered CI. The concurrency group is per workflow and ref with
`cancel-in-progress`, so a push supersedes the run queued for the previous head, and the cancelled
run keeps a record with no jobs - which the checks API cannot tell apart from a run that never
started.

Do not conclude that a head was never tested from the checks API alone. Read the gate's `CONTEXTS`
line: it prints how many runs it read, what each concluded, and when a run was superseded. If that
still does not settle it, read the jobs endpoint rather than the run object - the run object's
`updated_at` lags its jobs by minutes, and a lane that reports from the run object reports the past.

## What a change to the merge gate costs, before you start

Touching any file in this list costs a pull request hours, not minutes:

`tool/merge_gate.sh`, `tool/lanes.txt`, `tool/gate_dispatch_guard.sh`, `tool/merge_gate_publish_test.py`,
`tool/merge_pr.sh`, `tool/merge_pr_test.py`, `tool/check_required_contexts.py`,
`tool/required_contexts_baseline.txt`, `tool/mutant_red_baseline.txt`,
`.github/workflows/merge-gate-tests.yml`, `.github/workflows/merge-gate.yml`

`.github/workflows/merge-gate-tests.yml` decides that list, in the step "Does this change touch the gate's
own files?" - read it there rather than here, because this paragraph is a copy.

On such a pull request the job `Merge gate self-test` runs, in order: the self-test cases (seconds), the
dispatch guard, the publication test, the protection-read test, and then **the mutant sweep**, which
removes one rule at a time and requires the cases that depend on it to go red. The mutant sweep took
**1h 10m 43s** at run 51421201099 on 23 Dec 2026. That is the price of the substantive proof, and it is
deliberate: each rule in the gate has a case that goes red without it, and a rule whose case has never
been red is a rule nobody has tested.

The same run measures the premise of this whole section, so it can be checked rather than believed: the
step `The cases, fifty times` took 1h 4m 31s, the mutant sweep 1h 10m 43s, and the job 2h 16m 46s. Two
hours fifteen of a two-hour-sixteen job are exactly the two steps this change moves and keeps.

**The fifty-repeat race pass is not in that path any more.** It ran on every gate-touching pull request
and on every push to master until 26 Dec 2026, adding fifty full suites on top of the sweep, and it
charged every gate fix hours for a race it cannot plausibly have - which is what capped the queue at one
gate pull request per two and a half hours. It now runs in the job `The cases, fifty times`, nightly at
03:10 UTC on master and nowhere else. It still answers the same question: a race shows as a red on some
run and not others.

What that means for a lane: **do not cancel a gate pull request's run because it is slow.** A cancelled
run at 26 minutes on 25 Dec 2026 was a legitimate run stopped by a lane that had not been told the price,
and it cost an afternoon. If a run looks stuck, read `CONTEXTS` in the gate's output and the jobs
endpoint, as the section above says, before concluding anything.
