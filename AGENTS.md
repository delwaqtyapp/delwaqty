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

### What counts as done
Four rules. They apply to every agent, every check and every report in this repository.
1. **A green check is not evidence.** A passing suite, a merged pull request, a skipped job and a written claim all mean something was attempted. Evidence is: the test executed and its output was read; the guard was observed refusing a mutation; the number was measured from the artefact rather than computed from a design; the row count was read from the restored database.
2. **A guard that has never refused anything is not a guard.** Before a check counts, feed it something it must catch and show it catching it. If no mutation can be produced that fails it, say the check is unproven rather than that it passes.
3. **Absence is a failure.** A required check that never reports, a required job that skips with no declared reason, a workflow that has never run, a migration with no rollback file, an archive that was never written: worse than red, because red is visible. A job that is deliberately left out of an event is not absence when the workflow declares that omission where the job is defined, and a skip nobody declared still is. When reporting on a guard, say whether it ran, not only whether it passed.
4. **The verifier reads the artefact, not the author's explanation.** Two readers of the same summary make the same mistake. Read the code, the database, the rendered pixels, the job log.
Why these exist: on 2026-12-06 this repository had a branch guard that had run 208 times and never once checked anything, a nightly backup that had skipped seven times out of seven, 86 pgTAP files that had never executed, and a contrast test that measured its own scrim twice. None of them failed. All of them were absent.

| # | Rule | What fails when it is broken |
|---|------|------------------------------|
| R1 | Every migration ships a rollback. | `tool/check_rollback_presence.py` fails on a migration with no `supabase/rollback/<stem>_rollback.sql` that is not named in `tool/rollback_presence_baseline.txt`. The baseline is the debt that existed at e43453b9 and it only shrinks. **Not on master yet: PR #1245.** Until it lands, nothing fails. |
| R2 | A pin is proved by running the file, not by review. | `tool/pin_refusal_harness.py` runs the pinned file and asserts it refuses a body it did not pin. **Not on master yet: PR #1246.** |
| R3 | A verdict names the exact head it covers, and a head that moves voids it. | The merge gate refuses unless a GO verdict names the current head, or `--carry-from` names a full 40-character verdict head that carries a GO and every path the PR touches has a byte-identical blob at both heads. It now also refuses a carry head with no GO on it (exit 12), proven on #1245 and #1235 on 2026-12-08. **Enforced outside this repository:** it binds every merge made through the gate, and nothing here stops a merge made by hand. |
| R4 | No copy stands in for a committed file. | **No check in this tree.** The partial coverage this row describes arrives with #1246: the pin harness reads migrations by path from `supabase/migrations`, so a copy is refused where a file is expected. **NOT ENFORCED elsewhere:** nothing detects a test that pastes a function body instead of reading the file, or a rollback that duplicates one. |
| R5 | A number in a report comes from a tool, not from arithmetic on two other numbers. | **NOT ENFORCED, and no check will be built for it.** What replaces enforcement is a discipline: a load-bearing number names the command that produced it, or it is reported as unknown. This rule exists because "master is at 1115, production at 1023" was reported as a 92-migration backlog when the count of files above 1023 was three. A checker over PR bodies was considered and rejected on 2026-12-08 for two reasons: a check that fires on counts teaches lanes to write "a handful" instead of a number, and a vague claim cannot be checked at all while a wrong one can; and the error that prompted the rule was spoken aloud, not written in a PR body, so the checker would not have covered its own case. |
| R6 | Production is migrated only by something this repository contains. | The applier (`tool/apply_migration.py`, `tool/apply_migration_chain.py`) and the `apply_migration.py --self-test` job. **NOT ENFORCED outside the applier:** a hand-run psql in production leaves no trace this repository can check. |
| R7 | A sale that has been taken must reach the shop's books. | `supabase/tests/1190_cashier_refusal_clearing_test.sql` reads `pos_create_sale`'s own body out of `prosrc` at run time, enumerates every refusal code it raises, and exercises each one against a real till: for every code it counts five tables before and after the call and fails if a sale, a payment, an item or a ledger row is left behind. The assertion is that the call is atomic and leaves nothing, proved per code, and the property it depends on is the transaction rather than the order the validations happen in - which is why the count, not the message, is the test. The count it prints is its own: a code added to the body with no scenario reads as `12 of 13` and fails, and a row in the table whose code the body no longer raises fails the set comparison the other way. It runs in the existing `supabase/tests` step. **Red once, on #1327's head `53837437`, at line 477 in half one: the extractor demanded the raise literal be exactly the code, so it missed `COMMISSION_RATE_MISSING merchant`, which is raised after the sale and payment rows are written. Fixed in `95a85706` and `c22069af`. Green since at `53b3bac1` and `fb39bb8f`, where the file ran to completion in `mode=assert` and all 35 asserts held. The evidence of execution is the exit code, not the `COUNT ... source=file` line, which states how many asserts the source contains.** **Covers the refusal half only.** Nothing yet checks that a clearing path is reachable from the app, and the payments clause of (b) waits on #1256. **`CUSTOMER_INACTIVE` is R7's own defect, found by building R7's instrument:** `pos_customers.is_active` is read by four functions and updated by none, so the state can neither be set nor cleared through an RPC. A refusal with no way back is worse than a refusal with a bad message, because the person at the till is told to fix something that has no fix. Its repair path is **unimplemented**; building it is a migration of its own. Written without a database: the test's first execution was its first CI run, which went red in half one, and the negative control that proves the count can see a leak has never executed either - the test's own output says so, next to the count. |
| R8 | An entry refusal names what refused, and says whether the entry was checked or refused without checking. *(the wording is a reconstruction - see the right-hand cell)* | **The rule text in this row is reconstructed, not quoted.** The canonical wording is not in this tree, not in section 0 as it stood before this patch, and not in memory; the sentence is built from `docs/CODING_RULES_RESEARCH.md`, which is where the trail starts. What enforces it: the cashier lane's entry-refusal tests, written in PR #1252 (`cashier/entry-refusal-is-named`) and not on master yet, so **NOT ENFORCED** until they land. They then run under the existing `supabase/tests` step, not a new job. |
| R9 | A check that reports a count reports what it examined against what exists, and fails when the two differ. | **NOT ENFORCED by a check, and the reviewer is what enforces it.** A reviewer reads the count line and asks what the denominator was. Nothing fails on a wrong non-zero total, because a wrong non-zero total is not something a runner can see. R10 is the floor this stands on: the one case a runner can settle is that the count was zero. |
| R10 | A check must refuse an empty input rather than pass on it. | `tool/check_zero_input_refusal.py` runs every `tool/check_*.py` against an empty input and fails on any that exits 0, on any that exits nonzero with a traceback instead of a sentence, and on any checker with no entry in its table. **Does not enforce:** whether a non-zero count is the right count. That is R9's half and it stays with the reviewer. |
| R11 | A money-path migration does not read `GET DIAGNOSTICS ... = ROW_COUNT`. | `tool/check_money_rowcount.py` reads the raw text of every migration whose name matches the money pattern, statement and string literal alike, and fails on a site that is not in `tool/check_money_rowcount_baseline.txt`. Fourteen sites in thirteen files, plus ten spliced sites in two files, each with an exact count and its reason, and the baseline only shrinks. **NOT ENFORCED:** a migration whose name does not match the money pattern, which is why the step prints both populations on every run instead of a number written here. At this head it prints `14 in scope (14 statement(s) in 13 money-path file(s)), 129 statement(s) across 39 of 448 migration file(s), 10 string literal(s) and 2 comment line(s) counted separately`, and 448 counts this change's own `1190_cashier_refusal_clearing.sql`: a checkout of the base has 447 and does not carry the tool at all, so the base is not a place this line can be reproduced. The out-of-scope total grows with every migration, so the run is the number and this row is not. Reasoning in `docs/RULE_R11.md`. |
| R12 | A test that can pass or fail depending on when it runs is not a test. Pin the window, not the date. | `tool/check_test_clock_pins.py` fails on a file under `supabase/tests` that pins a date or timestamp and also reads a clock, unless the file is in `tool/check_test_clock_pins_baseline.txt`, and fails on a baseline line whose file is gone or no longer mixes, so the list only shrinks. It also fails on any file that writes a pinned value into a window key (`expires_at`, `valid_until`, `confirm_deadline`, `support_until`, `deadline`, `ends_at`, `end_at`, `expires_on`, `due_at`), which has no baseline: the first one is a failure to fix, not a line to add. **Does not enforce:** whether a pinned value meets a clock inside the function a test calls, which is why each baseline line says what its pin is for. There is no maximum-window bound to reason from either: a window is created by comparison or by arithmetic, the arithmetic ones can be longer than any comparison in the tree, and a bound taken from the largest number you can find is right about the tree and can be wrong about the file. Check the file, not the tree. |
| R13 | Assert the behaviour or the ACL, never the source text of the object that implements it. | `tool/check_test_source_assertions.py` fails on a test file that takes an md5 of a source object (or pins a 32-hex hash beside a read of one), or asserts on a policy's qual text, unless the file is in `tool/check_test_source_assertions_baseline.txt`, and fails on a baseline line whose file is gone or no longer asserts on source text, so the list only shrinks. **Does not enforce:** the substring shape (a body searched with `position(... in prosrc)` or `LIKE`) and the constraint-list shape; the check counts those and prints the files instead of failing, because the fix is a decision about live tests rather than something a checker should take on its own. It also does not read what an assertion means: a baseline line says what the assertion is for, not that it is right. |
| R14 | A push names the lane that made it. | **NOT ENFORCED by a check yet.** Lanes share one git identity - `agent@instinct.com`, `instinct@local` and `task-agent@instinct.local` all appear on the same day's commits from different lanes - so a commit does not say which lane pushed it. That is an integrity gap, not tidiness: when a head moves under a verified verdict, when a branch appears that nobody claims, or when a production change has to be attributed after the fact, the commit is the only durable record, and today it is silent. Every commit a lane pushes carries a trailer naming the lane, as the last line of the message: `Lane: <lane>`, for example `Lane: cashier`. A trailer rather than a per-lane git identity, because the forge knows one account and every worktree shares one config, so an identity per lane would be a fiction the forge rewrites anyway. Forward from the next push only: today's commits are not retro-fitted, because rewriting history on branches other lanes hold costs more than it buys, and the keeper's ledger is the record for anything older. The check that would enforce it is not written; until it is, a reviewer reads the trailer. |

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

### R3 in full
**A verdict names a tree, not a patch.** The head it names is the commit whose tree the reviewer read, and every claim in a verdict is a claim about that tree. The rule is written this way because a signature that outlives the tree it was written for is a signature on work nobody read: a GO at head N-1 surviving a push to head N was a real hole, and #1525 closes it - that pull request is open, not merged.
**Two heads may carry a signature, and only two.** The head itself. Or, when the head is a merge commit, `parents[0]` - the branch head the reviewer read - but only if `parents[1]` is the base the pull request targets. A merge commit whose second parent is something else signs nothing: a GO naming the base is a GO about somebody else's tree that happened to land first. A single-parent head signs nothing from its parent, whatever the diff says, because on an ordinary branch the parent is the previous head and that is exactly the head that moved.
**How a branch updates after the base moves: merge the base into it, never rebase it.**
`git merge origin/master` on the branch, or the Update branch button, which does the same thing, makes the head a merge commit whose second parent is the base. Every GO that named the previous head still signs, and what it now covers beyond what the reviewer read is exactly the base's own commits, each already reviewed and gated on its own pull request. That is an attested tree with a nameable boundary.
A rebase produces a new single-parent head whose diff text is identical and whose composition with the base nobody has read, and this rule refuses it. `git patch-id` was considered as a way to carry a signature across a rebase and rejected, because it identifies a patch and not what the patch now sits in. Two cases from this queue decide it. A migration-bearing branch keeps an identical patch-id when another pull request lands its number first, so the repository ends up with two migrations sharing one number and the verdict still says GO. And a verdict's evidence is usually counts over the base tree ("`lib/` has no `inherit: false`", "23 checkers probed, 1 missing an entry"), so a base commit can falsify every sentence of the reasoning without touching a byte of the patch. patch-id also produces nothing for a merge commit, so it does not even cover the shape this rule exists for.
**Costs, stated rather than discovered:** the branch carries a merge commit, so the eventual merge to master is a real merge and not a fast-forward; the signature carries only while `parents[1]` is still the current base, so a second base move needs a second update and a second merge commit; and a hand rebase still voids every verdict, with re-signing the correct answer to it.
**Not on master yet:** the parent rule above is in #1525, which is open. Until it lands, the gate on master accepts a GO that names a merge head and not its parents. The `HEAD:` line trimming and the `PRODUCED BY` carriage-return strip are already on master, in `names_head` and `field_of` of `tool/merge_gate.sh`; #1429 was closed without merging because that content arrived by another path. **Enforced outside this repository**, like the rest of R3: it binds merges made through the gate, and nothing here stops a merge made by hand.

### The honest state of this table

R7 is checked for the refusal half: every code `pos_create_sale` raises is enumerated from its own body and exercised, and none of them leaves a row behind. What is not checked is the clearing half - that a clearing path exists and is reachable from the app - and the payments clause of (b) waits on #1256. R5 has none and will not get one - its substitute is the discipline in its row. R4 has a check only where a file is read by path. R6's check covers the applier only: a hand-run psql in production leaves no trace this repository can check. R3's check is a merge gate that lives outside this repository. R1 and R2 are written and tested but not merged. R8's rule text in this table is a reconstruction and its tests are in #1252, unmerged. R9 has no check: the reviewer is what enforces it, and a wrong non-zero total is outside what a runner can see. R10 is the zero case, and that one is checked. R11 fixes nothing today and says so in its own entry. R12 is checked for the two shapes a file can be read for, a pin beside a clock and a pin written into a window key, and not for whether the pinned value meets a clock inside a function: the files that trip the first shape are baselined with what each pin is for, the second has no baseline, and the check prints both counts rather than this paragraph carrying a number. R13 is checked for the two shapes it can read for, an md5 of a source object and a policy's qual text; the substring and constraint-list shapes are counted and printed rather than failed, because the fix is a decision about live tests. Those are the gaps, named rather than implied.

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

**Never commit failing code.**

## 8. GitHub Synchronization

Keep GitHub synchronized after every stable milestone:

```bash
git add .
git commit -m "sprint N: <description>"
git push origin <sha>:refs/heads/<branch>
```

A push goes to a branch, never to `master`; merging stays with the one merger.
The sha is the one `git log` printed a moment earlier, and the branch is the one this work belongs to, not the upstream of whatever checkout the command runs in.

### Push by sha, never by `HEAD`
**`git push origin <sha>:refs/heads/<branch>`, with the sha printed by `git log` a moment earlier.** Never `git push origin HEAD:<branch>` from a helper checkout, and never a bare `git push` whose upstream you have not just read.
`HEAD` is a pointer that is right most of the time, which is the shape of every failure on this repository: a check that looks like permission, a name that nearly matches. A helper checkout exists to hold a credential; the commit to push belongs to a worktree somewhere else, and the two are one `git checkout` apart from being different commits.
The near miss, on 2026-12-09: a patch verified in a worktree at `a9e3bb13f` was pushed as `HEAD:refs/heads/ci/gate-verdict-by-diff` from the credential checkout, which was on `ci/lane-registry`. **Git rejected it as a non-fast-forward, and the rejection is the only reason a lane-registry commit did not land on a pull request about verdict counting.** Nothing in the process would have caught it after the push: the branch would have moved, the head would have changed, and every verdict on it would have been about a different change.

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

## 14. Commit Message Format

```
sprint N: <description>
```

- Use imperative mood ("add" not "added")
- Keep description under 72 characters
- Reference issues: `sprint 5: add login (#42)`
- End with a `Lane: <lane>` trailer naming the lane that produced the commit (R14).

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
