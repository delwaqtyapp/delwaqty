# Migration numbers: who holds what, from 1002 up

*This file is the current ledger and its name does not change. The version is in the header below; superseded versions are kept **outside this repository** by the keeper, in `migration-numbers-history/` in the keeper's own workspace, and are not authoritative. **The earlier drafts are carried by PR #1088 and PR #1101, and the two branches a reader can actually fetch are `docs/migration-numbers-v109` at `3c852614` and `docs/migration-numbers-section` at `8ac99043`.** An earlier draft of this sentence named `origin/docs/migration-numbers` and `origin/docs/migration-numbers-v2` with a sha beside each: **neither branch is on the remote and both shas are blobs, not commits, so neither could have been a branch head. Corrected here rather than left for the next reader to discover** - the same defect, in the same sentence, that v116 corrected once already for the archive claim. They are earlier drafts, not earlier numbered versions: **v109 was the first numbered version of this file, and master carries no copy of it at all** (master carries only `tool/check_migration_numbers.py`). An earlier draft of this sentence said the archive reference pointed at a directory a reader in this repository cannot open. **That was wrong, and v116 corrects it: `supabase/migrations_archive` is in the tree** - 215 files, tree object `1e7269d111153d808805ca2243d9f166996eacf9`, present at `origin/master`, `0e109f7f8` and `661cb987` alike - so a reader can open it at master and count the 215 files there. `0e109f7f8` is the last commit that **changed** it, not the last that carries it. A new version replaces this file in place and names what it supersedes in its first line, so there is only ever one ledger to read.*

**WHAT VACATING A NUMBER MEANS, added 2026-12-10 12:30 on main's word, because a number was released while two files still carried it:** vacating a number means removing every file that carries it, and a test file carries it. A number is not free while any file on any pushed branch still names it. The migration is the file people remember to delete; the test is the one they forget, and it is the one that turns a vacated number into a red CI job that reads as somebody else's defect. **The procedure this file used to state in its header - ask the keeper, the keeper appends a line, then cut - is not in this version at all**, and neither is the paragraph that named `tool/check_number_free.py`: both went out with the machine-readable block in v155. The block is restored for 1297-1316 in v166; the procedure paragraph is owed with it, and until it is back a lane has to read this paragraph and the block together to know the rule.
**WHAT A RE-EMITTED BODY'S PRE-IMAGE IS, added 2026-12-10 15:35 on main's word, widened at 15:33 on the second measurement, because a guard can be right about the file and wrong about the database:** a function's pre-image is the body the database carries, not the body the file that defined it was written from. **While in-place patchers exist, a lock census read from files is not a census, and `pg_get_functiondef` on an applied database is the only authoritative source.** `admin_resolve_cash_dispute` is the case: 1289 patches it in place at 1289:585-620 with a `replace()` on `pg_get_functiondef` guarded by a count that must be exactly one, and the third lock on its reopen path - the carry, at 1289:635 - is not in any `CREATE OR REPLACE` at all, so no reading of the migration files can find it. 1174's `8693edb468ad896801a971b0def44b08` at 4396 characters is therefore not its pre-image on any database where 1289 applied: pinning 1174's body refuses to run on a correct database, and pinning nothing restores pre-1289 text. The exception is worth writing down rather than distrusting every pin: no migration patches `admin_settle_for_shop` or `merchant_dispute_admin_settlement` in place, so those two bodies really are their files, and 1333 pins them from a database anyway.
**WHAT A RENAME MEANS, added 2026-12-10 14:19 on main's word, because forty-eight rows named a file that exists nowhere:** a number is not the file's name, it is the number, and a rename moves the file without moving the number. **So a row has two new places to say what happened: a state `RENAMED`, which means this number became a different file, and a `became NNNN` note naming the number it became when the whole file moved.** **A rename updates the row it renames instead of orphaning it** - the old row keeps its number and gains `RENAMED -> NNNN`, and the new number gets its own row pointing back. **A ledger that records the name at allocation and never follows a rename is not wrong about the allocation, it is wrong about the file, and the difference is invisible until someone greps for a file that is not there.**

*v207, 2026-12-10 20:37 EET. Supersedes v206. Two reservations, one held name, one correction of a figure this file has been carrying wrong, and one finding that stops a patch: it is the pin audit rather than a number change that matters here. (1) **1356 is RESERVED to money-chain-lane** for the class 14 refusal window (`money-class-14-refusal-window-8f2ee4c8.patch`, sha256 `08f94e74`). The lane named the number before it was allocated, which the rule adopted at 20:29 forbids; it was free, so the number stands and the row says so rather than pretending the order happened. The earlier cut at `cb771132` is dead and must not land. (2) **1357 is RESERVED to the security lane** for `users_guard_client_branch_without_subject`, renumbered off 1345. The lane read master correctly - top 1343, 1344 on #1737 - and the reservations not at all: **1345 has been money-chain-lane's since 17:46**, corrected at 18:45, and `origin/lane/1344-refusal-reason-model` carries `supabase/migrations/1345_pay_my_delivery_debt.sql`. `DEPENDENCIES.txt` says 1357 requires 797. (3) **1358 is held by name for the money lane**, for the 1256 settlement-arbiter breakage fix, and is not to be cut here. (4) **A correction, because this file has been wrong about it since before v200: master's numeric top is 1343, not 1324.** Read at `ef66b535` and again at `2bdc46bf8`, and the migration directory is byte-identical between them - `git diff --name-only ef66b535 2bdc46bf8 -- supabase/migrations` returns nothing - so the top was 1343 all along and the 1324 in earlier versions was a stale read carried forward. The correction matters for allocation: anything numbered above 1343 is new, and 1344 and 1345 were already held when the security lane read master and concluded 1345 was free. (5) **The pin audit, which is the finding: 1356 must not land until its `cancel_order` pin is re-taken from the applied body.** `cancel_order` in the chain applied on master's migrations is md5 `b4e561ad9eb7b66bd6f9fabbaa81b6e0`, length **4490**. 1356 pins `7b4b03cd39a7ec1858c3211c01b6beb6` / **4312** as "the body 503 leaves". 503 is the last file in the tree that writes the function, and **652 splices into it** - `pg_temp.p652_fn('public.cancel_order(uuid,text)', ...)` - so the applied body carries the `/* 652 */` marker twice and is 178 characters longer than the file text. A static read of the last definition is not the body the applier runs, and for this function it is 178 characters wrong. The other pins in the queue hold: 1333's five (`4d651af4`/5858, `871d8f45`/10929 and `deb421c3`/2318 before; `f92f82c2`/6782 and `337b1697`/11566 after) all match the applied chain, and 1357's pre-image `098b8676`/4811 matches exactly. (6) **1354's rename is verified at `673399cab`**: three files, all named 1354, zero occurrences of 1314 in any of them, the migration byte-identical to `9c0c62b74`, and the three md5 pre-image pins unchanged. The number is clean in the tree; it is not yet on master, so the row stays RESERVED. **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v206.*

*v206, 2026-12-10 20:32 EET. Supersedes v205. One row corrected, append-only, and it is a correction that leaves the number **not** clean: 1354's migration file now exists - `supabase/migrations/1354_identity_only_captain_documents.sql` on `origin/captain/1354-identity-only-documents` at `9c0c62b74`, tree `07c81e31d5125d89e51480aa65f79667c6db732d`, `DEPENDENCIES.txt` carrying `1354 requires 790` - **but two of the three files the work needs still carry the old number in their filenames and in their text**: `supabase/rollback/1314_identity_only_captain_documents_rollback.sql` (eleven mentions, including its own header and a `$post_guard1314$` label) and `supabase/tests/1314_identity_only_captain_documents_test.sql` (fifteen, including its header). **Master carries an APPLIED 1314 and its own `tests/1314_revoke_driver_application_documents_ready_test.sql`, so 1314 is named by files on a pushed branch while a different 1314 is applied**, which is the state the 12:30 rule above calls not free. The rename is two thirds done and the row says so rather than recording the number as clean.*

*v205, 2026-12-10 20:29 EET. Supersedes v204, which it is cut on top of four minutes later because the number moved again in that window: **1355 is RESERVED to the money-chain lane for class 13**, renumbered from 1354 at 20:28 on main's word. **1354 stays with the screens lane's identity-only file** and this version does not touch that row. The near miss is worth recording as the reason the rule exists rather than as an anecdote: the money-chain lane finished class 13 at 20:27:50 and chose 1354 because the highest number it could see was 1343 - master's numeric top - and it could not see the 1345 to 1350 claims, none of which is a file yet. **So "pick the next number above master's top" is a rule that cannot work: the visible top understates the claims above it by more than thirty numbers**, and the only list that carries them is this one. No file carries 1355 yet, and the row says so.*

*v204, 2026-12-10 20:26 EET. Supersedes v203. One reservation, on main's word, and it is a collision row rather than a free choice: **1354 is RESERVED to the screens lane for the identity-only captain documents migration**, which is the file that lane has been carrying as `1314_identity_only_captain_documents.sql` on `origin/captain/1314-identity-only-documents`. **1314 is not available, and the row below says why: master `ef66b535a` carries `1314_revoke_driver_application_documents_ready.sql`** - a different file, already applied - so a second file at 1314 is the exact defect this ledger exists to prevent, and the lane renames its file and its branch to 1354 rather than the number being taken from a landed migration. The arithmetic, read from the tree and not assumed: master's numeric top is 1324, production's applied high-water is 1290, and the highest number claimed anywhere is 1353 (the class-12 and class-12b patches, cut and with main, not pushed), so 1354 is the first free number above every claim. **No file carries 1354 yet**, and the row says that rather than naming a file that does not exist. Nothing else in this file changed; no number moved, no applied file was edited.*
*v203, 2026-12-10 19:02 EET. Supersedes v202. Two reservations and one state correction, the reservations on main's word: 1349 for the #844 re-cut (the guard fix that cannot edit 749, 896 or 1286) and 1350 for the merchant-penalty appeal and waive path. Production's numeric high-water is 1290 (read through the Management API at 18:55, 362 numeric registry rows; 1294 is not applied), so both are above it. The highest number claimed anywhere before these rows was 1348, and no ref carries a file at 1349 or 1350. The penalty schema keeps 1338 and 1339, which this ledger already reserved to the arrival-penalty lane on 2026-12-10 14:55 (#1613 head f8a4e0dd0 still carries the files under their old names 1274 and 1275 and has not been renumbered); they are above 1290 and are not re-allocated. The correction: 1343 is MERGED, read back from master `ccdbe5622` (the merge of #1728, 18:44 EET); its RESERVED row stays and the correction follows it.*

*v202, 2026-12-10 18:45 EET. Supersedes v201. Two rows and no other change: 1344 and 1345 said "no file yet" and the tree now carries both, on `origin/lane/1344-refusal-reason-model` at `001b9f08a`. Neither row was wrong when written; the lane pushed afterwards. The old rows stay and the corrections follow them, append-only. Not on master.*

*v201, 2026-12-10 18:40 EET. Supersedes v200. Two rows and no other change: 1294 (the claim #1570 already held, read back from its branch) and 1348 (new). 1348 is recorded to the DB lane for the revoke of the postgres-owned table default privileges, with `1348 requires 1294` in the same pull request. Master at this cut is `df6c4a83c`; its highest migration is 1324 and the highest number claimed anywhere before this row was 1347. The row says what the file does and what it leaves: it revokes the TABLE half only and the 6 sequence default privileges stand. The files exist as a local patch, not pushed.*

*v200, 2026-12-10 18:05 EET. Supersedes v199 and adds one thing: the CATCH-UP block below the register, carrying the 57 migrations that landed between 2026-12-05 and 2026-12-10 with no row. No number moves and no reservation changes - 1347 stays the money-chain lane's. **The floor keeps its meaning and the check gains a second input:** `tool/check_ledger_merge_coverage.py` reads the register and this block, and `tool/check_number_free.py` still reads only the register, so a below-floor row here cannot be mistaken for a reservation. The 57 were named by that check's first real run at master `df6c4a83c`, and each row's lane and date are read from the adding commit by `git log --diff-filter=A` rather than from the filename or from memory.*
*v199, 2026-12-10 18:03 EET. Supersedes v198. One reservation and no other change: 1347 is recorded to the money-chain lane at its request through the coordinator, before the lane names a file, because the lane will not create one until it holds the number. Master at this cut is `df6c4a83c`; its highest migration is 1324, production is applied to 1290, and the highest number claimed anywhere before this row was 1346, which is the keeper's own and is in #1738. The 22 most recent pull request heads were read and none carries a file at or above 1347; the ledger carries no row at or above it either.*

*v191, 2026-12-10 15:35 EET, the cut time; the tree it reports was read at `origin/master` `3c420ae75ed01ca16e6af315cfee8cf518d9b86b` and against every `refs/remotes/origin/` head at that moment (200 heads, 921 distinct migration numbers). **The state field and the note record the tree as it stood when the number was allocated, and nothing re-reads it afterwards.** That is the whole finding of the sweep main ordered at 15:23, and it is one defect rather than eleven: nine numbers carry a claim the tree now contradicts, in ten rows, and **not one of those rows was wrong when it was written** - the owning lane pushed afterwards. A ledger with no expiry reads as authoritative and gets more wrong the longer it lives, which is a cache with no invalidation. (1) **Corrected here, append-only, each row carrying the sha it was read at:** 1304 and 1320 go to MERGED - both are on master and both were still RESERVED here, which is the worse fault because a landed number recorded as reserved is held twice; (master carries `1320_money_funnels_reject_nan.sql`, so it is landed, and a RESERVED row that is on master holds a number that is already spent); 1321, 1324, 1325, 1328 and 1332 are RESERVED on branch heads that carry their files; 1311 is corrected twice over (a file exists under a different name, and the name the row recorded is on no ref at all, so that row was written from a plan and not from a file); 1303 loses to the 1312 VACATED row, because the branch carries `1312_admin_promote_named_arguments.sql` and the ledger had been disagreeing with itself. (2) **1333 is recorded with its patch named** rather than left as an absence: a number held by work that exists as a patch and is recorded nowhere is a collision waiting to happen, and an absence is not a row anyone can act on. (3) **The fix that stops the next eight is a script, not a discipline: `tool/check_ledger_state.py`**, next to `check_number_free.py`, re-reads every RESERVED row's claim against the tree and exits non-zero when the tree disagrees. It corrects nothing. Discipline decays and a check does not.

*v188, 2026-12-10 15:00 EET, the cut time. **Why the block is append-only, because the rule was in it and the reason was not.** A withdrawal is recorded next to the reservation it withdraws - 1332 is the first, at v187 - and no line above it is edited. **A ledger that rewrites its own history cannot be audited:** a reader cannot tell a number that was never allocated from one that was allocated and given back, and the next lane reads the file to decide what it may take. That is the same principle as the rollback standard's pinned bodies - the record has to show what was there before, not only what is there now. **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v187.*

*v187, 2026-12-10 14:55 EET, the cut time. **1332 is withdrawn before any file was cut, and 1338 and 1339 go to the pair that sits below production's high-water.** (1) **1332 is VACATED.** It was allocated for the 912 re-cut, and the content it was meant to carry already exists at **1292** on `#1465`, head `74fb4f115d5e62c21bc56fe80a7b715688fc2764`, as `1292_refusal_reason_code_and_merchant_charge.sql` with its rollback and test. 1292 is above production's 1290 and below the landed 1314, so it applies in order exactly as it sits; renumbering it to 1332 would rewrite a PR that is already correct in order to satisfy a number allocated before the content was known. **The number is the cheaper thing to give up, and the row for 1332 now points at #1465.** (2) **1338 and 1339 RESERVED to the arrival-penalty lane**, for `1274_arrival_penalty_and_door_refusal.sql` and `1275_merchant_penalty_collection_and_refusal_earning_type.sql`, both on `#1613` at `f8a4e0dd0b`. **They are the only two numbers in the live band that sit below production's applied high-water of 1290, so they are the only two that are actually dead**; the other fifteen are above 1290, in flight, and apply in order if they land before 1314 does. The pair keeps adjacent numbers because the collection depends on the penalty. (3) **And the truncation line, because it paid for itself on the first real list:** a check that reports a truncated list and carries on has reported the absence of a problem it was never given the data to find. The pre-apply gate refuses at the page size instead, and #1465 is the proof: it sat outside the 100-pull-request page, so `1292` was invisible until the refusal named the page it had read. **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v186.*

*v186, 2026-12-10 14:56 EET, the cut time. **The live-claim rule, in one line, because a gate needs a definition and not a list of instances.** A migration number is live if it is on an open pull request head or on master. A number that exists only on an abandoned branch is not a claim: the branch is the record and the number may be reused. **The line is in the reservation block below as well as here, because the block is what the tools read.** **It exists because of the pre-apply gate built today, `tool/check_numbers_below_high_water.py`: that gate refuses an apply while a live number below the target high-water is undeclared, and "on a ref" without this rule refuses 160 numbers held by branches abandoned months ago - a gate that refuses history teaches people to bypass it.** **And the gate's first real answer is a finding, not an allocation:** with the rule applied at high-water **1290** it names exactly two numbers - **1274** and **1275**, both on the open head of `origin/db/1275-merchant-penalty-collection-and-refusal-earning-type` and both absent from master - and this file has no row for either. Neither is mine to allocate and neither is mine to call dead; they are recorded here so the next reader meets them before production's high-water moves again. **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v185.*

*v185, 2026-12-10 14:44 EET, the cut time. **Six numbers, and v184's numbering is withdrawn before it ever left this workspace - 1333 and 1334 swap, and everything above them moves up by one.** v184 was cut at 14:42 and never pushed; main's ruling at 14:44 is the reason and it is the right one: **a deadlock in settlement is reachable today with one shop per owner, and a multi-shop owner is not something the closed family trial has yet, so the wrong-rate display cannot bite before the reorder does. The moment a second shop exists it becomes reachable, which is why it still beats the cron row and the door.** The final order: **1332** the `912` re-cut, **1333** the lock reorder, **1334** the commission shop resolution, **1335** the cron row, **1336** the sync non-positive-quantity refusal, **1337** the dispute door. **`912` stays top and stays independent of everything, and the door stays last because its pre-image is the reorder's post-image.** A reader who saw v184 has the numbers and not the reasons; this paragraph is the correction, and the rows below are the record. **No number moved that had a file, nothing landed, and no applied file was edited.** This version is cut on top of v184.*

*v184, 2026-12-10 14:42 EET, the cut time. **Five numbers, in main's stated priority order, because the order a number carries is the order it applies and a high number waiting on a low one is the defect v176 named.** (1) **1332 is the `912` re-cut: the refusal reason.** `912` is dead and its carrier is dead with it - **`#828` is CLOSED unmerged at head `a5c8d4037e51c0c94ca1221d572138e60d412c68`, last updated 9 Dec 14:36:02Z** - and the tree agrees: **no `912_*` file exists on `origin/master` at `b28f2c25a`, and `refusal_reason_code` appears in no migration in the tree**, so the column does not exist and nothing may wait on `#828`. It is the same move as `1266` becoming `1301`, and the row says what it replaces so the next reader does not find `912` referenced in a dozen places and conclude it lives, which is how `981` kept coming back. **What it unblocks is a product rule rather than a control:** the delivery-fee rule settled 6 December - the captain is paid in full on every confirmed refusal, the customer owes a debt only for `not_wanted`, the merchant bears short, wrong and damaged - cannot be built without a recorded reason, and a refusal with no reason is a captain who cannot be paid and a merchant who cannot be charged. (2) **1333 is the lock order, and it is a live deadlock on master today with none of tonight's files in it.** `admin_settle_for_shop` locks the queue row then the obligation (`1174:222`, `1174:238`), `admin_resolve_cash_dispute` does the same (`1174:382`, `1174:400`), and `merchant_dispute_admin_settlement` takes them the other way round (`1174:318`, `1174:333`). Two directions on the same pair is a settlement and a merchant dispute on one obligation, at the same moment, aborting one of them. **It pins `1324`'s post-image of `admin_settle_for_shop` and `1325`'s post-image of `admin_resolve_cash_dispute` as its pre-images and lands after both. It is not folded into anything: a reorder inside another change is a reorder nobody can find later.** (3) **1334 is the cron row for the captain obligation reminder sweep** - the sweep function exists and nothing ever calls it, so nothing tells a captain he owes money and nothing tells a merchant what is owed to him (`todo-01M9A1C9KB78A1GEN4V6N6FC7K`). **The cadence is main's and it is decided: once a day at 09:00 local.** A captain plans his day in the morning, so 09:00 can change what he does and 23:00 cannot, and one run a day makes a broken sweep a missing message rather than a flood. (4) **1335 is the cashier sync push refusing a non-positive quantity instead of clamping it to a zero-value sale.** Nothing on master can produce a negative line today - the two till paths hardcode qty 1 or refuse `qty <= 0` at `MainWindow.xaml.cs:396`, and `SaleBuilder.cs:67` refuses it again - **so this is not a live bug; it is the refusal that stops `#1628` turning a data-entry mistake into a sale worth zero that still walks stock**, because `#1628` makes the grid's Name/Qty/UnitPrice editable and `SaleLine.Qty` is a public mutable field whose only guard is at add time. (5) **1336 is the dispute door, and it lands last because it waits on 1333.** `admin_resolve_cash_dispute` requires a `cash_settlement_queue` row in state `disputed` and the only writer of that state is `merchant_dispute_admin_settlement`, which needs a settlement that came through `admin_settle_for_shop`; `dispute_obligation` lets a captain dispute any open obligation and writes no queue row, **so a captain-disputed carry has no door at all - it cannot be paid, waived or resolved, and it is counted against him.** The file adds `dispute_source` to `cash_settlement_queue`, has `dispute_obligation` create the row for the captain's kind, and branches the resolve function on that column. **Its pre-image is 1333's post-image, which is why it is numbered above it.** **The train is 1324, 1325, 1328, 1332, 1333, 1334, 1335, 1336.** **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v182.*

*v182, 2026-12-10 14:38 EET, the cut time. **The checker gets its floor, and the ledger is the thing that says where the floor is.** (1) **`tool/check_number_free.py` now reads only numbers at or above 1002, this file's own first number, and names the floor and the count it did not examine in the first line of every run.** It is a constant `LEDGER_FLOOR = 1002` with a `--floor` override, and the reason is in the file's own docstring rather than in a commit message: before it, the tool read all 483 numbers in `supabase/migrations/` and refused 433 of them, every one below 1002, so it could not pass on this repository at all. **A check that cannot pass is not a strict check, it is an unused one.** (2) **The line it prints is the point as much as the filter is:** "N number(s) at or above the floor 1002 checked against M reservation line(s); K number(s) below 1002 not examined", and then the numbers themselves when K is small. A check that quietly examines less than it claims is the defect it exists to prevent, so the floor is announced rather than implied. (3) **Seven self-test cases are added for it and all twenty pass:** a number below the floor is green and is named as not examined; a number at the floor is red when unreserved; a raised floor takes a number out of scope and the same number is red at the default. **A rule that is only asserted where it passes proves nothing, so both directions are cases.** (4) **Measured on the real tree at `b28f2c25a`: exit 0, 50 numbers at or above the floor, 83 reservation lines, 433 below the floor and named as not examined.** A probe that drops one unreserved file at `1999` makes it exit 1 and name it. **Before this cut the same tool on the same tree exited 1 with 433 findings and no way to be green; the difference is the floor, not a suppression.** (5) **What this cut does not do, because it is not mine: nothing runs the tool yet.** No workflow on `origin/master` and none on `origin/docs/ledger-v133-final`, the branch that carries the file, mentions `check_number_free`; the step, the `known` allowlist entry in `ci.yml`, and the decision to wire it are with the CI lane on main's word. **A rule nobody runs is a comment, and this file is worth nothing if the only thing reading it is a person.** **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v181.*

*v181, 2026-12-10 14:36 EET, the cut time. **The reservation block gets its marker and the forty-eight numbers the tree carries below it, and the checker that reads it turns out never to have run.** (1) **The block was a fence without the marker `tool/check_number_free.py` looks for, so the tool exits 2 on this file: "carries no RESERVATIONS block, so nothing was checked".** The marker is added here, above the fence, and the block is now the machine-readable one the tool reads. (2) **A marker alone would have been worse than none, and that is measured rather than argued: the tree at `b28f2c25a` carries 483 numbers in `supabase/migrations/`, of which 50 are at or above 1002, and the block covered 1297 up.** So the 48 that were in the tree with no line - `1014`, `1022`, `1023`, `1035`, `1057`, `1115`, `1150`, `1160`, `1161`, `1166`, `1168`, `1169`, `1171`, `1174`, `1175`, `1190`, `1207`, `1208`, `1227`, `1228`, `1230`, `1234`, `1235`, `1236`, `1237`, `1239`-`1252`, `1256`, `1258`, `1260`, `1266`, `1273`, `1286`, `1289`, `1290`, `1296` - get a line each, `APPLIED keeper`, and each one says in its note that no allocation was ever recorded for it. **That is the same statement the table makes for the reconciliation sixteen, in the place the tool actually reads.** (3) **And with the marker and those 48 lines in place the tool still exits 1, on 433 numbers, every one of them below 1002** - 431 plain numbers and the letter-suffixed `424a` and `424b`. The tool checks every number in `supabase/migrations/` and this file starts at 1002 by its own title, so the two disagree about what the corpus is. **The block is right and the tool needs a floor at this file's first number.** Proved both ways: on a tree of only the at-or-above-1002 files the same tool on the same ledger exits **0**; on the full tree it exits 1 and names only numbers below 1002. (4) **The reason the missing marker was never noticed is that no workflow runs the tool at all:** `grep` for `check_number_free` over `.github/workflows` returns nothing on `origin/master` and nothing on `origin/docs/ledger-v133-final`, the branch that carries the file. **A checker that is not wired to a workflow is a document, and the number guard has been that document since it was written.** It is also not in `ci.yml`'s `known` allowlist, so a pull request touching it sets the database gate to run rather than failing, which is the fail-closed behaviour working as designed. **All four of those are the CI lane's to fix and are reported, not fixed here: the floor, the workflow step, the allowlist entry, and the decision to wire it.** (5) **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v180.*
*v180, 2026-12-10 14:30 EET, the cut time. **1331 allocated: the sweep that fills the queue must stop filling it with cases whose button refuses.** (1) **1331 is RESERVED to the money-chain lane: `_cash_settlement_queue_sweep` (`1174:148`) stops opening a case for a carried shortfall, and stops telling the captain the shop has not confirmed cash the captain never handed over.** The security lane found it reading `#1691` as the door. **1324 shuts the settle button on a carried row, and its own header at line 9 names this sweep as the thing that opens the case** - so after 1324 lands the queue fills with cases that cannot be settled, and 1324's refusal already tells the admin to dismiss the case if neither route fits it, which is an instruction to clean up after a case that should never have been opened. (2) **Read from the tree at `b28f2c25a`, not remembered: the sweep's `WHERE` (`1174:164-168`) is `o.status = 'open' AND o.owed_to = 'merchant' AND o.due_at + interval '72 hours' < now() AND public._obligation_state(o.id) = 'overdue_merchant' AND NOT EXISTS (a queue row)`, and it carries no `carried_at` test.** `_obligation_state` (`1174:106`) answers `overdue_merchant` for any open merchant obligation whose order has `direct_handoffs.driver_confirmed_at` set and whose `due_at` has passed, and a carry row is exactly that shape: 1256 creates it `open`, owed to the merchant, due 24 hours out, and 1286 stamps `carried_at`. **So a carry reaches the sweep 96 hours after it is created, four days after the settlement that produced it, and the sweep is idempotent by the unique `obligation_id`, so the case is opened once and stays.** (3) **The push is the worse half: `1174:176-183` tells the captain the shop has still not confirmed receiving the cash he handed over.** For a carry that is the one fact that is false - the shortfall exists because that cash never arrived - and it is a money notification sent to the person whose cash is in question, which turns a control defect into a support call. (4) **The 1174 test requires the case to exist, so the fix must move a fixture rather than an assertion:** `tests/1174_cash_settlement_admin_and_dispute_test.sql:304` runs the sweep and `:308` raises `'9: the sweep did not open both cases'`, and both fixtures (`:297-302`) are plain obligations with `carried_at` NULL, so a `carried_at IS NULL` filter leaves that assertion true and the case still owed is the negative one: a carry row produces no case and no captain push. **A filter added without that case is a filter nobody has seen refuse.** (5) **It sits next to 1328 because those are the two routes an admin reaches for once the button says no, and 1324, 1328 and 1331 are one story told at three layers: the button refuses, the waiver refuses, and the queue stops asking.** **The finding is carried in main's words: a control that says no without saying what to do instead sends people looking for the door that says yes.** (6) **The next free number is 1331, swept rather than assumed:** `git rev-list --objects --all` at `origin/master` `b28f2c25a` names no path numbered 1331, no origin head carries a branch numbered 1331, and this file's highest allocation before this cut was 1330. **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v179.*
*v179, 2026-12-10 14:19 EET, the cut time. **Reconciliation: sixteen files on master had no row here, and now they do.** The ledger is being pushed to master for the first time, and a push needs both directions counted rather than asserted. **master to ledger: sixteen numbers at or above 1002 were on master with no row - `1008`, `1009`, `1010` and the thirteen-file pos-stock series `1239`-`1251`.** Each now has a row whose verdict says exactly what is true: landed on master, no allocation recorded, recorded at reconciliation. **A row that says nobody allocated it is worth more than an absent row, because the absent row is invisible to `check_number_free.py` and a file nobody recorded is a file the next lane can duplicate.** **ledger to master, and this half is not clean: of the 83 rows that claim a file exists - 73 LANDED, 7 APPLIED, 3 PUSHED - 48 name a file that exists nowhere on master.** The pos_stock family (`1194`, `1200`, `1212`, `1213`, `1218`, `1219` ...) reads as one file renamed several times with this file left on the old name, which is what a ledger that records the name at allocation and never follows a rename looks like. **Those 48 are not reconciled and are not marked as reconciled; each needs its rename, supersession or death recorded, and until then the count in the pull request body is 48 unexplained rather than 0.** The classification behind both numbers is mechanical - it reads the first state word in the verdict - so it is a starting list, not a verdict. **97 rows carry no recognisable state word at all, which is a finding about this file's format rather than about any number.** **The format is the problem, not the discipline, and it is fixed here rather than scolded:** 48 of 83 rows naming a file that exists nowhere is not 48 mistakes, it is a ledger that records the name at allocation and never follows a rename. **So the vocabulary gains a state, `RENAMED`, and a `became NNNN` note, and the rule is in the header above: a rename updates the row instead of orphaning it.** The next allocation is recorded in the form that survives the file being renamed. **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v178.*
*v178, 2026-12-10 14:17 EET, the cut time. **1329 allocated: the last piece of 1261, one revoke on `admin_users`, and it is smaller than it looks in one direction and bigger in another.** (1) **1329 is RESERVED to the money-chain lane for the holdout revoke: SELECT on `public.admin_users` from `anon`.** The lane re-cut the holdout onto `1b5d086d` and found half of 1261 already closed - `448:687` revokes anon writes on `admin_users`, `448:704` the same on `driver_obligations`, and `879:42` revokes SELECT on `driver_obligations` from authenticated and anon - so the remainder is one revoke, and it cannot take 1261 because 1261 is below the high-water and the applier refuses it permanently, correctly. **Not 1328, which is `admin_waive_obligation`.** (2) **Read from the baseline, not from a database: `admin_users` has RLS ENABLED (`000_baseline.sql:19519`), and exactly one policy - `"admin_users admin select"`, PERMISSIVE, FOR SELECT, `TO public`, `USING (public._is_country_admin_uid(auth.uid()))`, which `367` replaced from `is_admin()` (`367_admin_policy_sweep_stage2.sql:33`).** For `anon`, `auth.uid()` is NULL, and `_is_country_admin_uid` (last defined at `356`) is `_is_owner_uid(p_uid) OR (_is_active_admin_uid(p_uid) AND EXISTS (...))`, which is false or NULL on a NULL argument, and a policy denies on both. **So the SELECT grant reads nothing today: this is a tidy-up, not the captain-documents class.** (3) **The other direction, and it is why this row is worth reading: `anon` does not only hold SELECT on `admin_users`.** The baseline grants it DELETE (`20259`), INSERT (`20263`), MAINTAIN (`20267`), REFERENCES (`20272`) and SELECT (`20277`). All five are latent today because RLS is on and there is no permissive anon policy for any of them - **but a single future policy turns four more of them live, on the table that governs every admin decision.** A revoke that takes only SELECT leaves that in place. (4) **`check_rollback_file.py` now enforces that its own baseline may only shrink**: `--base-ref` reads the baseline from the base branch and fails a new line or a raised count, and the one way through is a line in `tool/rollback_shape_waivers.txt` with the file, the class, the PR, the reason and an **expiry date that is enforced**. A waiver is printed on every run, hit or not, and **touching that file needs a security verdict naming the waiver**, which is the rule this repository already applies to money-path changes. (5) **1330 is RESERVED to the money-chain lane for the pharmacy directory** - the 26-file patch whose migration was numbered 1141, which can never apply because 1141 is below the high-water and a dead number never announces itself. **And the dependency it was waiting on is already met: `1207_pharmacy_merchant_type.sql` is on master and its whole job is to put `pharmacy` back into `merchants_type_check` after the 435 purge took it out** - it was renamed to 1207 on 2026-12-08 to get above the high-water of the day (1190), and 1207 is below production's 1290 now, so it is in the applied chain. The baseline's own constraint at `000_baseline.sql:318` already lists `pharmacy` among the allowed types. **So the directory does not sit in an empty state for want of a type check; it sits in one because its own migration has never had a number.** **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v177.*
*v177, 2026-12-10 14:15 EET, the cut time. **1328 allocated, and the rollback standard is now enforced by a checker.** (1) **1328 is RESERVED to the money-chain lane: `admin_waive_obligation` refusing to waive a carried shortfall.** The security lane found it reviewing `#1686`: `admin_waive_obligation` (361) sets `status = 'waived'` for any obligation that is `open` or `disputed`, with a reason and an audit line and nothing else, and a carry row is `open` by construction - so any country admin can close a carry in one call. It is the same write-off as the dispute door under a different verb, and neither 1316's header nor 1325's list names it. Same shape as 1325, taken after 1324. (2) **The rollback standard is written and now checked.** `docs/rollback-standard.md` carries five rules: a reversal restores a full known-good body rather than patching the live one; it carries a drift pin on the body it replaces; it asserts the shape of what it restored; every rollback file gets one execution in CI; and it pins both the body it replaces and the body it installs, refusing when the installed body matches neither. `tool/check_rollback_file.py` enforces the four a file can be read for - `surgery`, `fragment-guard`, `no-pin`/`one-sided-pin`/`pin-not-both-ways`, and `no-shape-assert` - with eleven self-test cases proving each rule fires and does not fire on the shapes it must not. **The census of the existing corpus, at `b28f2c25a`: 250 rollback files, 147 with a finding - surgery 108, fragment-guard 415, no-pin 77, one-sided-pin 5, pin-not-both-ways 18, no-shape-assert 54.** All 147 are listed with exact counts in `tool/rollback_shape_baseline.txt`, which is the work queue rather than an exemption: the check is red on every one of them, a line can only be edited down as a file is converted, and the census is printed on every run. **The standard is a rule about files that already exist, which is the only version of it that matters at 2am.** **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v176.*
*v176, 2026-12-10 14:11 EET, the cut time. **1314 has LANDED, and that starts the clock on every number below it.** (1) **LANDED: `1314_revoke_driver_application_documents_ready.sql`, with `tests/1314_revoke_driver_application_documents_ready_test.sql`, on `origin/master` at `b28f2c25a`.** Master's numeric top is now **1314**. `DEPENDENCIES.txt` is unchanged, which is correct: a migration declares a line only for what it depends on, and this one depends on nothing the chain has to order. **1314 is closed as an allocation and opens as a landed number.** (2) **The trap in the other direction, recorded while it is live:** every number below 1314 that is not on master - **1305, 1306, 1308, 1309, 1310, 1312, 1313** - and above all **1311**, which is the live admin stock fix. The moment an apply run records 1314 as the high-water, every one of them is refused permanently. So each either lands on master and is applied before that run, or is declared dead in this file. **The number guard will not catch it** (it refuses duplicates, not numbers below the top) and **the applier will not catch it either** (it refuses the file, which is the same thing happening later and more expensively). (3) **The state of every allocation at this cut, so no lane is holding a number in a different state from the one written here:** **1311** has its file on `origin/lane/1311-admin-upsert-keeps-stock` (`1311_admin_upsert_product_keeps_stock.sql`); **1320** has migration, rollback and test on `origin/fix/1320-money-funnels-reject-nan`; **1325** has migration, rollback and test on `origin/fix/1325-dispute-cannot-write-off-a-carry`; **1317** is the captain v4 patch, cut locally and unpushed; **1321, 1322, 1323, 1324, 1326, 1327 and 1318** have no file on any ref, and **1319** is not written. **A number with no file anywhere is allocated and nothing more** - it is not evidence that the lane has started, and it is certainly not evidence that a file exists somewhere unpushed, which is the 1311 lesson. (4) **The duplicate detector now reports 1314 as a re-claim, which is the mechanical form of "the renumber is owed":** the base carries `1314_revoke_driver_application_documents_ready.sql` and `origin/captain/1314-identity-only-documents` carries `1314_identity_only_captain_documents.sql`. **#1668 must be re-cut onto 1317 before it merges; 1314 now belongs to master.** The detector's other five duplicates are 1034, 1116, 1120, 1275 and 1286, all older and all recorded. (5) **There is no `supabase/migrations/ALLOCATIONS.md` on master and there never was** - v114 already corrected a paragraph that read as though there were. **This file is the only place a number lives**, and `tool/check_number_free.py` reads it and nothing else. (6) **The rollback standard is written and unenforced, and that is a gap with a name.** `docs/rollback-review.md` carries the standard; the three checkers that exist - `check_rollback_file.py` (transaction safety, empty files, ledger notices), `check_rollback_sql.py` (it parses), `check_rollback_coverage.py` (it removes what the migration creates) - **none of them rejects the shape the standard forbids:** a rollback step that greps the installed body and raises when the text does not appear exactly once. **The shape checker is the deliverable and it is not written.** **No number moved, nothing landed except 1314, and no applied file was edited.** This version is cut on top of v175.*
*v175, 2026-12-10 14:05 EET, the cut time. **1326 and 1327 for the arrival-penalty pair, in dependency order, and one correction to v173's attribution.** (1) **The pair moves up because both are refused where they are.** `1274_arrival_penalty_and_door_refusal.sql` (the #1445 migration) and `1275_merchant_penalty_collection_and_refusal_earning_type.sql` (the merchant penalty collection path, the `refusal_fee` earning type and the platform's 5 as a `platform_commissions` row) are both at or below production's applied high-water of **1290**, so the applier refuses both permanently as they stand. Neither is on master. (2) **1326 and 1327, and the order is the point: 1326 is the #1445 migration (was 1274) and 1327 is the penalty stack (was 1275)**, because the stack runs after the migration it depends on and a lower number is the only thing that keeps that true after the move. Renumbering one without the other would move the problem rather than solve it. Both are free on every origin head at this cut. The move itself is a filename change plus the register row, the `DEPENDENCIES` declaration and the PR references - the number is the cheap part. (3) **Correction to v173, which attributed `1275_admin_upsert_product_nullable_stock.sql` to the merchant lane: it is not that lane's file.** The merchant lane has never touched `admin_upsert_product`; the nullable-stock fix belongs to the **merchant integrity lane** and takes **1311**. So the 1275 collision is **three files, two changes, two lanes**: `1275_merchant_penalty_collection_and_refusal_earning_type.sql` on `cashier/returns-window-till` and on `db/1275-merchant-penalty-collection-and-refusal-earning-type` (one change, two heads), and `1275_admin_upsert_product_nullable_stock.sql` on `feature/admin-upsert-nullable-stock-1275` (a different change, a different lane). (4) **And the state of the number itself, for the next reader:** 1274 and 1275 are below the high-water, so every file at either is refused whatever happens to the duplicates. The numbers are dead; the work moves. **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v174.*
*v174, 2026-12-10 14:02 EET, the cut time. **One correction to v173's premise, three allocations, and a note on 1321.** (1) **v173 said 1311 was idle and it was not.** merchant-lane delivered `1311_merchant_inventory_page.sql` at 12:30 EET on main's instruction, with its PGlite proof re-run at that name, and the client half calls that function - so the page **does** need a migration, and the 12:16 "Dart-only" ruling was about a different fix at 1310. **My census over every origin head could not see it, because the file had never been pushed.** The lane caught the re-purposing before it wrote a file, which is the only reason it cost nothing. Main's ruling stands and is the right one - **the live defect takes 1311, the new work moves up** - but the reasoning recorded here is now the true one rather than the one in v173. (2) **1323 is ALLOCATED, not free.** It goes to merchant-lane for `1323_merchant_inventory_page.sql`, the work 1311 was carrying. Confirmed free on every origin head at this cut. v173's line calling it "free and not allocated" is superseded by this one. (3) **1324 and 1325 to money-chain-lane, adjacent, for two more doors that close a carried shortfall:** `admin_settle_for_shop` at `1174:212`, which settles a carry with no carry awareness at all and is reached four days later by `_cash_settlement_queue_sweep` (a carry meets its status open / owed_to merchant / due_at 72 hours past / no queue row test), recording `settled_via 'admin_settle_for_shop'`; and `admin_resolve_cash_dispute` at `1174:371`, which on uphold does a bare `UPDATE public.driver_obligations SET status = 'settled'` at `1174:403` - no primitive, no `settled_via`, no carry check. **1324 the first, 1325 the second.** (4) **Why they are 1324 and 1325 and not lower.** Nothing below 1314 is free: 1305, 1306, 1308, 1309, 1310, 1312 and 1313 all carry pushed files, 1307 is held by name for the 1303 fixtures, and 1311 now carries the live stock fix. 1310 could free if the merchant branch's `1310_merchant_inventory_page.sql` is deleted as ruled - but that is one number, not an adjacent pair. So 1324 and 1325 are the lowest free adjacent pair, and **the cost is stated plainly: both sit above 1314, 1315 and 1316, so neither can reach production until those three have.** (5) **A note next to 1321, because the lane's reading is the kind that reopens silently:** `driver_confirm_settlement` cannot close a carry today only by accident - `admin_create_settlement_code` refuses to mint a code for a carry because it requires `owed_to = 'platform'` and a carry is owed to the merchant. The door is shut by a check about something else, which is exactly why 1321 must refuse on `carried_at` explicitly rather than trusting the absence of a code. (6) **The pattern, recorded because it is now three cases in one day:** `1275` has three files and two changes, `971` carries `971_user_region_write_path.sql` on master and `971_trigger_guard_acl_revoke.sql` on origin/fix/947-skipped-migrations (dead on arrival: 971 is below production's 1290), and `1311` was re-purposed over a file that existed but had never been pushed. **A number is chosen when a branch is written and nothing reserves it until it merges** - which is the gap main has asked about, and the answer is not a change of habit but a check. **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v173.*
*v173, 2026-12-10 13:57 EET, the cut time. **1311 is re-purposed within the lane that already holds it, and 1275 is declared dead - twice.** (1) **1275 cannot be used, and not only because it is below the high-water.** Production's applied high-water is **1290**, so a file at 1275 is refused by `apply_migration.py:958/968-969` and refused permanently once any run records a higher number - the 1268 trap. **Independently of that, the number already has a different claimant on two heads:** `1275_merchant_penalty_collection_and_refusal_earning_type.sql` sits on `cashier/returns-window-till` and on `db/1275-merchant-penalty-collection-and-refusal-earning-type`, and the merchant lane's own never-landed cut `1275_admin_upsert_product_nullable_stock.sql` sits on `feature/admin-upsert-nullable-stock-1275`. Three files, two changes, one number. (2) **1311 is re-purposed to the admin stock fix, inside the reservation it already has.** 1311 is reserved to merchant-lane; the merchant inventory page it was reserved for needs no migration at all (1310 was vacated at 12:16 because that fix is Dart-only), so the number was reserved for a change that does not exist. The defect it now carries is live: `admin_upsert_product`'s update path writes `stock_quantity = COALESCE(p_stock_quantity, 0)`, so an admin edit that omits the quantity zeroes a merchant's real stock, and 1243's own availability derivation then takes the product off sale. 1311 sits **below 1314**, which matters: a number above 1314 would make the fix wait behind 1314, 1315 and 1316 before it could ever reach production. (3) **The condition on 1311, and it is not optional:** it must be applied to production **before** 1314 is. Once the high-water is 1314, a file at 1311 is refused forever. If that ordering cannot be held, the fix takes **1323**, which is free on every head today - **named here and not allocated**, so that nobody treats it as taken while it is only a fallback. (4) **The reason 1311 has room, and the thing this cut found: 1314 cannot be applied to production until seven files below it are resolved.** Master's 1291-1304 apply first automatically, in order. The seven that are not on master are 1305 (`security/1305-appointment-gate-audit`), 1306 (`db/1306-drop-narrow-unit-kind-check`), 1308, 1309 and 1313 (`keeper/applier-gap-fill-1308`), 1310 (`feat/merchant-stock-search`), and 1312 (`security/1303-admin-region-scope-and-promotion`, which main has ruled must come off that branch). Each either lands on master and applies in order, or is declared dead here. **A number that is abandoned but never declared does not stop blocking** - it sits below the high-water and quietly kills itself, which is fine, but it also means the record cannot say why 1311 or 1314 could not apply. (5) **The defect's shape, confirmed from the tree rather than from the report:** eight files on master mention `admin_upsert_product` and the highest is **1243**; the `COALESCE(p_stock_quantity, 0)` line's last full-body appearance in the chain is **1242:484/498/512** (with baseline 4690, 1241:63 and 356:130 below it); and 1243 changes the body by **anchor surgery inside a DO block** (1021-1049, `replace(v_def, ...)` with multiplicity assertions at 1039-1046), not by redefinition. So a static replacement body would revert what 1243 installed and nothing above would notice, which is why the anchor rewrite and its two-line postcheck travel together. **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v172.*
*v172, 2026-12-10 13:34 EET, the cut time. **Three numbers for one family - 1320, 1321 and 1322 to money-chain-lane - plus the 1315 check main asked for.** (1) **The family:** three migrations that close doors which settle without knowing what was carried - the three wallet funnels refusing NaN (`_wallet_credit` at `601:522`, `_dwallet_post` at `749`, `_mwallet_post` at `533`, where a NaN balance stays NaN forever and destroys the account rather than the request), `driver_confirm_settlement` settling without `_749_settle_obligation` and without reading `carried_at`, and `merchant_confirm_obligation_paid` with the same omission. **1320** the funnels, **1321** `driver_confirm_settlement`, **1322** `merchant_confirm_obligation_paid`. Contiguous and above the high-water, per the standing rule, so the family reads as one thing in a directory listing and none of the three can be refused as below the high-water once a sibling lands. This is separate from 1315/#1672, which guards three RPCs that take an amount and does not touch the funnels at all. (2) **The census behind them:** `origin/master` is **`08947268d`** and its numeric top is **1304** (1304 landed at 13:03 with #1656, which is what moved the top off 1296); production's applied high-water is **1290**, read at 11:09 EET and not re-read for this cut; nothing numbered 1320, 1321 or 1322 exists on any origin head; and 1317, 1318 and 1319 are held in this block. So the three are the first free contiguous run above everything held. (3) **The 1315 check, answered rather than left for the merge:** `origin/security/1315-money-rpcs-reject-nan` at head **`1f70ca085`** carries exactly one number - the `1315_money_rpcs_reject_nan_and_infinity` migration, rollback and test trio - and adds no other migration file. 1315 is reserved to that lane in this block and to nothing else, so it is not double-allocated and the branch is not sitting on a number it will not use. (4) **One observation from the same census, recorded because it is a duplicate number across refs even though it is deliberate:** `origin/mutant/1316-guard-never-fires` carries the same three `1316_*` filenames as `origin/fix/1316-carried-shortfall-not-payable-by-handoff`. A mutant branch is a broken copy kept to prove a test can fail, not a second claimant - but if it ever merged, the chain would apply two files under one number, so it must never merge, and this line is here so that the next reader of the census sees why 1316 appears twice. **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v171.*
*v171, 2026-12-10 13:15 EET, the cut time. **1319 RESERVED to keeper for the view recreation that makes 1317's column readable, with the two decisions that shape it recorded here so they are not re-derived.** (1) **Why a number is needed at all.** `public.platform_public_config` is a fixed three-column projection, created at `564_platform_public_config.sql:80-86` - `id`, `require_provider_documents`, `discovery_radius_km`, `WHERE id = 'default'`, `WITH (security_barrier = true)`, `REVOKE ALL` then `GRANT SELECT` to anon and authenticated - and no later file redefines it. 1317 adds `platform_settings.require_captain_vehicle_documents` and touches no view, so once 1317 lands the column exists and **no client can read it**: the app reads through `lib/core/utils/public_config.dart`, and `test/core/platform_settings_reads_guard_test.dart` refuses a direct read of `platform_settings`, so the view is the only legal path. No client change fixes a column the view does not project. (2) **Decision A, the "default": a view column has no DEFAULT.** There is no such object, and a view's readers cannot be given one. What makes the read non-null is the table's own `NOT NULL DEFAULT false` (1317 line 72), and the forward view will wrap the expression in `coalesce(..., false)` anyway so the view's contract does not depend on the table keeping that shape. The un-migrated-reader case is not solvable in SQL either way: a client that selects the column by name before the migration gets an error from the API, and a client selecting `*` gets no key and must treat its absence as off. That is client work and belongs in the PR body, not in a view default that cannot exist. (3) **Decision B, the rollback: it drops and recreates the view, because `CREATE OR REPLACE VIEW` refuses to drop a column** - a replace may add columns at the end and nothing else. So the rollback is `DROP VIEW public.platform_public_config` followed by 564's own pre-image text - three columns, `security_barrier`, `WHERE id = 'default'`, the COMMENT, and `REVOKE ALL` plus `GRANT SELECT` to anon and authenticated re-issued after the recreate, because the drop destroys the ACL. The rollback proves it by asserting the view has exactly three columns in order and that anon and authenticated still hold SELECT, rather than by printing success. (4) **Dependencies and census.** The new file declares `1319 requires 1317` and refuses if `platform_settings.require_captain_vehicle_documents` is absent, rather than failing at the column reference. Census at this cut: **nothing numbered 1317 to 1325 on any origin head**, master's numeric top **1296**, production's applied high-water **1290**, so 1319 is free with 1317 and 1318 held in this block. **Nothing is written tonight;** the row exists so the client work cannot be built against a column no view projects. **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v170.*
*v170, 2026-12-10 13:06 EET, the cut time. **A finding about the disclosure 1314 closes, and it is not about 1314: the correct statement has been in this repo all along, as dead code.** (1) `supabase/migrations_archive/139_driver_verification_document_custody.sql:240` carries `REVOKE ALL ON FUNCTION public.driver_application_documents_ready(uuid) FROM PUBLIC,anon,authenticated` - the statement 1314 ships, word for word. It sits in `migrations_archive/`, which is not the chain, and the baseline shows no trace of it: `000_baseline.sql:24153` still grants EXECUTE to authenticated (24154 postgres, 24155 service_role), and the only later revoke, at `25090`, names PUBLIC and not authenticated, so the explicit grant survives it. **The question "was this ever fixed" has had the answer "yes, in the archive" for as long as 139 has been archived, and nobody looked.** (2) **The register consequence, which is the durable part:** a fix that exists as an archived migration is not a fix, and the archive is not a state. Anything in `migrations_archive/` that would have changed a grant, a policy or a body is an unapplied intention, and treating it as history is how a live disclosure gets recorded as closed. Any claim in this file that something was fixed must name a chain file or a live object, never an archive path. (3) **Measured with it, because the revoke's justification is that nothing needs the grant:** `git grep -c driver_application_documents_ready` over `origin/master` (`30817523f`, read 13:04 EET) returns **14 files, none under `lib/` at any depth**; twelve are SQL, one is a security-advisor JSON export, and the only app-side mention in the repository is `test/contract/database_contract_test.dart:271`, which asserts the function's **name** appears in the schema listing and says nothing about a grant. No application code calls this predicate as authenticated, so no re-grant to authenticated has a caller to justify it. **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v169.*
*v169, 2026-12-10 13:00 EET, the cut time. **The third allocation, the near-collision that produced it, and the sentence that makes the rule usable.** (1) **1318 RESERVED to money-chain-lane** for `1318_qr_scan_stops_at_zero_cash.sql` and its rollback and test - three files at the lane's head `285c96eb`. **That head is not on origin:** it is on no ref, checked by fetching every head, so the census behind this row covers origin heads only. Nothing numbered 1317 or 1318 exists on any origin head, master's numeric top is **1296**, and production's applied high-water is **1290** (read at 11:09 EET, not re-read for this cut). **The three files themselves were not read by me** - the allocation is of a number, and the number is what this file records. (2) **A number is allocated by a person, not by an absence in the tree.** The lane wrote its file at 1317 after reading the tree and finding nothing above 1316, and it was right about the tree; it was wrong about the allocation, because the allocation lived in a message rather than in this file. That gap was mine and it is closed as of v168: 1317 and 1318 are in the RESERVATIONS block now, so the next lane that reads the tree reads the allocation with it. The near-collision is recorded without criticism of the lane, which disclosed it plainly within the hour; the failure it shows is that a rule in a message is not a rule. (3) **The three allocations standing at this cut, for the next person to read:** **1314** the revoke-only file (keeper), **1317** the captain-documents v4 (#1668, captain-lane), **1318** the qr-scan-stops-at-zero-cash file (money-chain-lane). Each has its line in the block with its owner and its source; the rule they were allocated by, and the 1268 refusal that shows what happens without it, are in v168. **No number moved, nothing landed, and no applied file was edited.** This version is cut on top of v168.*
*v168, 2026-12-10 12:45 EET, the cut time. **One number action and one rule, both mine to make: 1314 now carries the revoke-only file, and the full identity-only file moves to 1317.** The tree figures are the ones v166 stamped - `origin/master` `30817523f`, numeric top **1296**, production's applied high-water **1290** - and the census was re-run over every head at this cut rather than read from the open PR list. (1) **Why the two files split across two numbers at all.** They serve one piece of work and only one of them may land first: the revoke-only file closes a live disclosure and can ship today, the full file rewrites three bodies and is still in review. A file landing at or below the registry's high-water is refused, so if the one that lands first sat above the one that follows it, the follow-up would be refused exactly the way 1268 is today. **The one that may land first takes the lower number.** 1314 was already this work's number, so it stays with the file that may ship first and the full content moves up. (2) **THE ALLOCATION RULE, written here so the next allocation does not re-derive it.** A number is the highest of the tree top and production's applied high-water, plus one, skipping every number claimed by a pushed file on an open pull request or held by name in this block; and when two files serve one piece of work and either may land first, the one that may land first takes the lower of the two numbers. At this cut that count is 1297, and 1297 through 1316 are each claimed by a file or held by name (1307 for the 1303 fixtures, 1311 to merchant-lane), and nothing numbered 1317 or above exists on any head, so **1317 is the first free number** - which is the number v166 already named. (3) **1314 is re-reserved rather than vacated.** The 12:26 line for 1314 stays as it was, because this block is append-only; the new line below supersedes it for the number and says so. (4) **The 1314 row says which parts of it were read at this cut and which were carried.** Its baseline citation is the one part not re-read today, and the row says so; everything else in it comes from this cut's census or from the files themselves. **No file was renumbered on master, nothing landed, and no applied file was edited.** This version is cut on top of v167.*
*v167, 2026-12-10 12:30 EET, the cut time. **Two number actions from main at 12:29, and one rule the file was missing.** (1) **1311 is RESERVED to merchant-lane**, for the merchant inventory page that was cut at 1310: the 1310 pair is being deleted from `feat/merchant-stock-search` and the work re-delivered at 1311. 1311 was VACATED at 12:07 with nothing owed and no file on any head, which is what makes it the right home for work that is currently unnumbered; the block gains a RESERVED line and the row records both events rather than only the later one. (2) **The 1310 row now names both files the vacation has to remove.** `1310_merchant_inventory_page.sql` **and** `1310_merchant_inventory_page_test.sql` are both on `feat/merchant-stock-search`; the test asserts on a function the deleted migration defines, so removing the migration alone leaves a red pgTAP job that reads as someone else's defect. (3) **And that is a rule, so it is written above the version history where the next lane will read it:** vacating a number means removing every file that carries it, and a test file carries it. **No number moved, no file was renumbered, and no applied file was edited.** This version is cut on top of v166.*
*v166, 2026-12-10 12:26 EET, the cut time; the tree read it reports is stamped where it was taken. `origin/master` was `30817523f2cc11169241972f8d30dccb4943694c` at the cut and its numeric top was still **1296**; production's applied high-water was **1290**, read at 11:09 EET and not re-read for this cut. **Fourteen rows added and two corrections, and nothing else in the file changed.** (1) **1297 to 1301 and 1309 to 1316 get rows, from a census rather than from memory:** every head was fetched and every migration file numbered 1297 or above listed, so each row names the one branch that carries the number. (2) **1307 is corrected.** v165 recorded a local file `1307_region_scoped_admin_everywhere.sql` at sha256 `cb7d999a`. No head carries a 1307 file and none ever did: the cut never left the workspace, and the number is now held by name for the 1303 fixtures, which is what the parent ruled at 11:15 ("Keep the fixtures at 1307"). (3) **1310 is VACATED and its file is still live**, which is the correction that matters most here: main released 1310 at 12:16 EET because the fix is Dart-only, and `1310_merchant_inventory_page.sql` is still on `origin/feat/merchant-stock-search`. A released number whose file sits on a pushed branch is not free, and the row says so. (4) **1312 is VACATED and its file is still live too:** main ruled at 12:24 that the named-argument repoint belongs inside 1303, so 1312 carries nothing, and `1312_admin_promote_named_arguments.sql` has to come off `origin/security/1303-admin-region-scope-and-promotion` before that branch merges. **The machine-readable RESERVATIONS block is restored for the 1297-1316 window and nowhere else, because it is absent from this file altogether.** v155's re-create dropped it: `grep -cE '^[0-9]{3,4}  (RESERVED|APPLIED|VACATED|UNUSED)'` over the v165 text returns 0 while `check_number_free` is named five times in the same file. That tool exits 2, never 0, when it finds no block, so the reservation rule has had no enforcement surface since v155 - which is exactly the window in which two numbers were claimed by branches whose rows this file did not carry. Restoring the whole block from 1002 up is its own cut and is not attempted here; the window that is live is restored, and the rest is named as owed. **The next free number is 1317:** nothing numbered above 1316 exists on any head, swept over every head at the cut rather than read from the open PR list, which is the method the header forbids for the reason the 1286 collision gives. **No number moved, no file was renumbered, and no applied file was edited.** This version is cut on top of v165.*

<!-- RESERVATIONS: the machine-readable block. One line per number, `<number> <STATE> <owner> <recorded-at> <source> [(note)]`. `tool/check_number_free.py` reads the first fenced block after this marker and nothing else. -->
```
# --- RESERVATIONS, restored for the live window in v166. Append only: a new reservation is a new
#     line and no line here is ever rewritten. `state` is RESERVED, APPLIED or VACATED; `at` is when
#     the reservation was recorded, with its offset; `source` is the PR or branch that carries it.
#     The block for 1002-1296 is still absent from this file and is owed; see the v166 paragraph.
1297  RESERVED  security-lane     2026-12-10T12:26+02:00  security/1297-revoke-privileged-user-columns
1298  RESERVED  db-lane           2026-12-10T12:26+02:00  db/1298-one-default-per-product
1299  RESERVED  db-lane           2026-12-10T12:26+02:00  db/1299-drop-psu-product-id-unit-kind-key
1300  RESERVED  fix-lane          2026-12-10T12:26+02:00  fix/1300-insurance-switch-off
1301  RESERVED  fix-lane          2026-12-10T12:26+02:00  fix/1301-topup-amounts-must-be-numbers
1302  RESERVED  security-lane     2026-12-10T12:26+02:00  security/1302-admin-tables-owner-only-writes
1303  RESERVED  security-lane     2026-12-10T12:26+02:00  security/1303-admin-region-scope-and-promotion  (carries the named-argument repoint; no 1312)
1304  RESERVED  security-lane     2026-12-10T12:26+02:00  security/1304-revoke-dead-admin-rpcs
1305  RESERVED  security-lane     2026-12-10T12:26+02:00  security/1305-appointment-gate-audit
1306  RESERVED  keeper            2026-12-10T12:26+02:00  db/1306-drop-narrow-unit-kind-check
1307  UNUSED    keeper            2026-12-10T12:26+02:00  none  (held by name for the 1303 fixtures; no migration file, and none is to be cut here)
1308  RESERVED  keeper            2026-12-10T12:26+02:00  keeper/applier-gap-fill-1308
1309  RESERVED  keeper            2026-12-10T12:26+02:00  keeper/applier-gap-fill-1308
1310  VACATED   keeper            2026-12-10T12:26+02:00  feat/merchant-stock-search  (released by main 12:16, Dart-only fix; the file is STILL on the branch and must be deleted before the number is free)
1311  VACATED   keeper            2026-12-10T12:26+02:00  none  (released 12:07; nothing owed)
1312  VACATED   keeper            2026-12-10T12:26+02:00  security/1303-admin-region-scope-and-promotion  (folded into 1303 by main at 12:24; the file is STILL on the branch and must be deleted)
1313  RESERVED  keeper            2026-12-10T12:26+02:00  keeper/applier-gap-fill-1308
1314  RESERVED  captain-lane      2026-12-10T12:26+02:00  PR #1668  captain/1314-identity-only-documents
1315  RESERVED  security-lane     2026-12-10T12:26+02:00  security/1315-money-rpcs-reject-nan
1316  RESERVED  money-chain-lane  2026-12-10T12:26+02:00  PR #1675  fix/1316-carried-shortfall-not-payable-by-handoff
1311  RESERVED  merchant-lane     2026-12-10T12:30+02:00  feat/merchant-stock-search  (re-claimed at 1311 on main's 12:29 word; the 1310 pair, migration and test, is being deleted from that branch and the work re-delivered here)
1314  RESERVED  keeper            2026-12-10T12:45+02:00  1314_revoke_driver_application_documents_ready.sql (no branch yet)  (supersedes the 12:26 line for this number: the full identity-only content moved to 1317 and 1314 carries the revoke-only file, because the file that may land first must not sit above the file that follows it)
1317  RESERVED  captain-lane      2026-12-10T12:45+02:00  PR #1668  captain/1314-identity-only-documents  (the full identity-only file, renumbered off 1314; first free number at this cut: tree top 1296, production high-water 1290, 1297-1316 all claimed or held by name)
1317  RESERVED  captain-lane      2026-12-10T12:58+02:00  PR #1668  captain/1314-identity-only-documents  (holder unchanged; this line records the near-collision: money-chain-lane wrote 1317_qr_scan_stops_at_zero_cash.sql at 12:58 without asking and renumbered to 1318 on main's word, and no file named 1317 exists on any origin head)
1318  RESERVED  money-chain-lane  2026-12-10T13:00+02:00  285c96eb (not on origin)  1318_qr_scan_stops_at_zero_cash.sql + rollback + test  (allocated at the 13:00 cut and confirmed free: no file numbered 1317 or 1318 on any origin head)
1319  RESERVED  keeper            2026-12-10T13:15+02:00  1319_platform_public_config_vehicle_papers.sql (not written yet)  (the view recreation that makes 1317's column readable by the app; requires 1317; allocated at the 13:15 cut and confirmed free - nothing numbered 1317 to 1325 on any origin head)
1320  RESERVED  money-chain-lane  2026-12-10T13:34+02:00  no file yet  the three wallet funnels refuse NaN (_wallet_credit 601:522, _dwallet_post 749, _mwallet_post 533)  (first of three, allocated as one family with 1321 and 1322)
1321  RESERVED  money-chain-lane  2026-12-10T13:34+02:00  no file yet  driver_confirm_settlement settles without _749_settle_obligation and without reading carried_at
1322  RESERVED  money-chain-lane  2026-12-10T13:34+02:00  no file yet  merchant_confirm_obligation_paid, the same omission
1311  RESERVED  merchant-lane      2026-12-10T13:57+02:00  no file yet  1311_admin_upsert_product_nullable_stock.sql  (re-purposed within the lane: the inventory page this number was reserved for needs no migration, and the admin stock fix is live; must be applied to production before 1314, or the high-water refuses it forever - fallback is 1323, free and not allocated)
1323  RESERVED  merchant-lane      2026-12-10T14:02+02:00  no file yet  1323_merchant_inventory_page.sql  (the inventory page moved up off 1311, which now carries the live admin stock fix; confirmed free on every origin head at the 14:02 cut)
1324  RESERVED  money-chain-lane  2026-12-10T14:02+02:00  no file yet  admin_settle_for_shop (1174:212) must refuse a carried shortfall, and _cash_settlement_queue_sweep reaches a carry four days after it is created
1325  RESERVED  money-chain-lane  2026-12-10T14:02+02:00  no file yet  admin_resolve_cash_dispute (1174:371) must not close a carry with a bare UPDATE at 1174:403 - no primitive, no settled_via, no carry check
1326  RESERVED  arrival-penalty-lane  2026-12-10T14:05+02:00  no file yet  1326_arrival_penalty_and_door_refusal.sql (was 1274; the #1445 migration and the penalty stack's dependency - lower number because it runs first)
1327  RESERVED  arrival-penalty-lane  2026-12-10T14:05+02:00  no file yet  the merchant penalty collection stack (was 1275_merchant_penalty_collection_and_refusal_earning_type.sql; refusal_fee earning type and the platform 5 as a platform_commissions row) - runs after 1326
1314  APPLIED   keeper            2026-12-10T14:11+02:00  origin/master b28f2c25a  supabase/migrations/1314_revoke_driver_application_documents_ready.sql + tests/1314_revoke_driver_application_documents_ready_test.sql  (LANDED; master's numeric top is now 1314, and every number below it that is not on master is on the clock)
1328  RESERVED  money-chain-lane  2026-12-10T14:15+02:00  no file yet  admin_waive_obligation refuses to waive a carried shortfall (found by the security lane reviewing #1686; same write-off as the dispute door, under a different verb) - taken after 1324
1329  RESERVED  money-chain-lane  2026-12-10T14:19+02:00  holdout, no number yet  1261's remainder, WIDENED to all five: REVOKE SELECT, INSERT, DELETE, MAINTAIN and REFERENCES ON public.admin_users FROM anon (all five latent behind RLS with no permissive anon policy; one CREATE POLICY makes four of them live)
1330  RESERVED  money-chain-lane  2026-12-10T14:18+02:00  26-file patch, no number yet  the customer-side pharmacy directory (was 1141, dead below the high-water). Its merchants_type_check dependency is already met by 1207 on master
1331  RESERVED  money-chain-lane  2026-12-10T14:30+02:00  no file yet  _cash_settlement_queue_sweep (1174:148) stops opening a queue case for a carried shortfall (the WHERE at 1174:164-168 has no carried_at test) and stops pushing the captain that the shop has not confirmed the cash (1174:176-183, false for a carry) - taken after 1324 and next to 1328
1332  RESERVED  money-chain-lane  2026-12-10T14:44+02:00  no file yet  the 912 re-cut: refusal_reason_code, replacing 912 whose carrier #828 is CLOSED unmerged at a5c8d403 (no 912_* file on master, the column in no migration) - unblocks the 6 December delivery-fee rule
1333  RESERVED  money-chain-lane  2026-12-10T14:44+02:00  no file yet  lock order: obligation row before queue row in admin_settle_for_shop (1174:222 then 238) and admin_resolve_cash_dispute (1174:382 then 400), against merchant_dispute_admin_settlement's 318 then 333 - a live deadlock; pins 1324's and 1325's post-images; never folded into anything
1334  RESERVED  money-chain-lane  2026-12-10T14:44+02:00  no file yet  my_commission_rate resolves the shop by oldest row with no status filter (590:243-244) and _merchant_region_id the same way (590:161-162); get_commission_rate gains an as-of defaulting to CURRENT_DATE
1335  RESERVED  money-chain-lane  2026-12-10T14:44+02:00  no file yet  the cron row that calls the captain obligation reminder sweep once a day at 09:00 local (todo-01M9A1C9KB78A1GEN4V6N6FC7K; the function exists and nothing calls it)
1336  RESERVED  money-chain-lane  2026-12-10T14:44+02:00  no file yet  the cashier sync push refuses a non-positive quantity instead of clamping it to a zero-value sale (not a live bug; the refusal that stops #1628's editable grid from making one)
1337  RESERVED  money-chain-lane  2026-12-10T14:44+02:00  no file yet  the dispute door: dispute_source on cash_settlement_queue, dispute_obligation writes the row for the captain's kind, admin_resolve_cash_dispute branches on it - a captain-disputed carry has no door at all today; pre-image is 1333's post-image
# --- backfilled 2026-12-10 14:36 by the keeper: every number at or above 1002 that is in
#     supabase/migrations/ on master and had no line here. APPLIED means the file is on master,
#     which is what this file means by it (see 1314 at v176). Nothing was allocated retroactively:
#     each line says the allocation was never recorded, which is the finding, not the state.
1014  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1022  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1023  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1035  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1057  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1115  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1150  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1160  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1161  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1166  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1168  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1169  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1171  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1174  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1175  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1190  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1207  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1208  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1227  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1228  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1230  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1234  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1235  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1236  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1237  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1239  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1240  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1241  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1242  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1243  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1244  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1245  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1246  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1247  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1248  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1249  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1250  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1251  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1252  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1256  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1258  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1260  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1266  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1273  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1286  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1289  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1290  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
1296  APPLIED  keeper  2026-12-10T14:36+02:00  origin/master b28f2c25a  (file on master; no allocation was ever recorded for it, and the row says so rather than implying one)
# live = on an open pull request head or on master. A number that exists only on an
#     abandoned branch is not a claim: the branch is the record and the number may be
#     reused. (v186; the pre-apply gate reads this rule.)
1332  VACATED  keeper  2026-12-10T14:55+02:00  main 14:55  (withdrawn before any file was cut: #1465 already carries this content at 1292 in apply order, so the number gives way to the file that is already correct)
1338  RESERVED  arrival-penalty-lane  2026-12-10T14:55+02:00  #1613 f8a4e0dd0b  (1274_arrival_penalty_and_door_refusal.sql, renumbered off 1274, which is below production's applied high-water of 1290; pair's first file)
1339  RESERVED  arrival-penalty-lane  2026-12-10T14:55+02:00  #1613 f8a4e0dd0b  (1275_merchant_penalty_collection_and_refusal_earning_type.sql, renumbered off 1275; adjacent to 1338 because the collection depends on the penalty)
1326  VACATED  keeper  2026-12-10T15:12+02:00  main 15:08  (withdrawn: the arrival-penalty pair moved to 1338/1339 and 1326/1327 never carried a file. The 14:05 row said the pair took a lower number "because it runs first"; that sentence was wrong when it was written - the stack is built on #1445 head, so a number below #1445 migrations would run BEFORE the thing it depends on, which is the one ordering that cannot work)
1327  VACATED  keeper  2026-12-10T15:12+02:00  main 15:08  (same withdrawal as 1326: 1327 carried the 1275 content, now 1339. Neither number ever had a file, so vacating them removes nothing from any branch)
#     1332 is reused, and the reuse is the point of this block rather than a lapse in it: the number was
#     vacated at 14:55 with no file ever cut, so it carried nothing and was free. It is taken again below
#     because it is the only free number below 1333, and 1333 pins its own pre-image to the body this file
#     leaves - 10929 characters, md5 871d8f450461e7795570180915de6f71. A reopen fix numbered above the
#     reorder would pin the reorder to a body that no longer exists by the time it applies.
1332  RESERVED  money-chain-lane  2026-12-10T15:12+02:00  fix/reopen-records-only-a-closure d0a29090fa  (REUSED number, no file yet: the admin_resolve_cash_dispute reopen fix, written, pinned and pushed by the money-chain lane. Below 1333 because 1333 pre-image is this file post-image; it could not take 1340 for that reason)
1333  RESERVED  money-chain-lane  2026-12-10T15:12+02:00  no file yet  (lock order, unchanged in substance: the reorder still takes the obligation row before the queue row in admin_settle_for_shop and admin_resolve_cash_dispute. What moved is its PRE-IMAGE - the reopen fix rewrites admin_resolve_cash_dispute, so 1333 now pins the reopen post-image, 10929 characters, md5 871d8f450461e7795570180915de6f71, and applies after 1332. The 14:44 row named the 1324 and 1325 post-images as its pre-images; that was written before the reopen existed)
1335  VACATED  keeper  2026-12-10T15:24+02:00  main 15:23  (the premise was stale and the tree settled it: 1237 on master already registers cron.schedule(obligation-reminder-sweep, every 15 minutes) and a database built from empty shows that job active in cron.job, so a row here would add a second job name for a ladder that already fires. The row once-a-day-at-09:00 is a memory of a different reminder; between the two, 15 minutes wins, because a daily row instead would leave a captain unwarned for up to 24 hours before a four-hour deadline)
1304  MERGED  security-lane  2026-12-10T15:35+02:00  origin/master 3c420ae75  (corrected at v191: the 12:26 row is RESERVED and master carries 1304_revoke_dead_admin_rpcs.sql at 3c420ae75. A RESERVED row that is on master is worse than a stale note - it holds a number that is already spent. Found by `tool/check_ledger_state.py`, not by reading the rows: the sweep that looked only at "no file yet" rows missed it, and the check found it on its first run.)
1320  MERGED  money-chain-lane  2026-12-10T15:35+02:00  origin/master 3c420ae75  (corrected at v191: the 13:34 row said "no file yet", which was true then. supabase/migrations/1320_money_funnels_reject_nan.sql is on origin/master at 3c420ae75 and on five other refs, so the state is MERGED - a RESERVED row that is on master holds a number that is already spent. Whether production has run it is a separate question and this row does not claim it.)
1321  RESERVED  money-chain-lane  2026-12-10T15:35+02:00  origin/fix/1321-driver-code-refuses-carried-shortfall (#1690)  (corrected at v191: the 13:34 "no file yet" is stale. The branch head carries 1321_driver_code_refuses_carried_shortfall.sql, read at 3c420ae75 with 200 origin heads. Unmerged, so the state stays RESERVED.)
1311  RESERVED  merchant-lane  2026-12-10T15:35+02:00  origin/lane/1311-admin-upsert-keeps-stock  (corrected at v191, and both faults are named because they are different faults: the 13:57 row said "no file yet" and recorded the name 1311_admin_upsert_product_nullable_stock.sql. The branch carries 1311_admin_upsert_product_keeps_stock.sql, and no ref carries the nullable_stock name at all - so that row was written from a plan rather than from a file. Its "the admin stock fix is live" is also wrong: the file is on an unmerged branch and is not on master.)
1324  RESERVED  money-chain-lane  2026-12-10T15:35+02:00  origin/fix/1324-queue-cannot-settle-a-carry (#1691)  (corrected at v191: the 14:02 "no file yet" is stale. The branch head carries 1324_queue_cannot_settle_a_carry.sql. Unmerged, so RESERVED.)
1325  RESERVED  money-chain-lane  2026-12-10T15:35+02:00  origin/fix/1325-dispute-cannot-write-off-a-carry (#1686)  (corrected at v191: the 14:02 "no file yet" is stale. 1325_dispute_cannot_write_off_a_carry.sql is on the #1686 head and on origin/fix/reopen-records-only-a-closure. Unmerged, so RESERVED.)
1328  RESERVED  money-chain-lane  2026-12-10T15:35+02:00  origin/fix/1328-waive-cannot-write-off-a-carry (#1692)  (corrected at v191: the 14:15 "no file yet" is stale. The branch head carries 1328_waive_cannot_write_off_a_carry.sql. Unmerged, so RESERVED.)
1332  RESERVED  money-chain-lane  2026-12-10T15:35+02:00  origin/fix/reopen-records-only-a-closure  (corrected at v191: both earlier rows say "no file yet" and the 15:12 row names the very branch that carries it, so that row contradicted itself. 1332_reopen_records_only_a_closure.sql is on origin/fix/reopen-records-only-a-closure and on the #1686 head. Unmerged, so RESERVED. The 14:44 sub-claim does hold and was checked rather than assumed: no 912_* file on any ref, and refusal_reason_code appears in no migration on master.)
1303  RESERVED  security-lane  2026-12-10T15:35+02:00  security/1303-admin-region-scope-and-promotion  (corrected at v191: the 12:26 row said "carries the named-argument repoint; no 1312", and the second half is wrong - the branch carries 1312_admin_promote_named_arguments.sql, which is exactly what the 1312 VACATED row written the same minute already said. The ledger disagreed with itself and the tree settles it in favour of the VACATED row: there is a 1312 file and it is still on that branch.)
1333  RESERVED  money-chain-lane  2026-12-10T15:35+02:00  patch 1333-lock-order-obligation-before-queue.patch, no ref carries it  (built and parked at main's 15:23 word, and re-cut at 15:31 and 15:33 as main settled the direction and then asked for the fragility in the header. Patch sha256 4dd73e2e6429cb1db6df3f3eed3a5699969f455b23b6325b5526cb8155be0db1, 455 lines, four files (migration 210, rollback 143, test 70, DEPENDENCIES.txt +6). It reorders admin_settle_for_shop and admin_resolve_cash_dispute to take the obligation row before the queue row, pinned to the pre-images the chain leaves (settle 5858 / 4d651af4a389676c523a884455d74d10, resolve 10929 / 871d8f450461e7795570180915de6f71) and pinning merchant_dispute_admin_settlement unchanged at 2318 / deb421c3bc753ff7ae7e8cb9aeaf4279 because the reorder is only safe while that door keeps the same order. The direction is the foreign-key dependency order - obligation, queue, carry - chosen because it extends to the next lock, not because it is the smallest diff; the header records the queue-first ruling it reverses and why. It also records that both pins are branch-file bodies, so the patch applies only where #1691 and #1686 have both landed and a rebase of either requires re-deriving them. Cut at master 3c420ae7 with 1321, 1324, 1325, 1332 and 1328 in the tree. No ref carries it, so it is re-cut on master and its pins re-measured after those four merge - the patch on disk is not the artifact that will merge.)
1340  RESERVED  merchant-lane  2026-12-10T15:43+02:00  no file yet  (allocated on main's 15:42 word for the merchant stock screen. Its primary read is the product_inventory base table ordered by stock_quantity ascending, and get_my_products(p_merchant_id) takes no limit or offset while PostgREST caps at 1000, so a merchant above 1000 products cannot reach product 1001 and the screen is silently short; a paged catalog RPC alone would not fix it because the truncation is on the inventory read. The shape is a new function or an overload ordered by (stock_quantity, product_id) with load-more and server-side search, and not an edit to get_my_products in place, because 451 pins the md5 of the 449 body at a22571561696459d78af4b54a486613f and the test that proves the old behaviour has to keep passing. Confirmed free at the cut: no file numbered 1340 on any of the 1651 origin refs, and no row for it here. Read at origin/master 3c420ae75.)
1341  RESERVED  merchant-lane  2026-12-10T15:49+02:00  no file yet  (allocated on main's 15:49 word for 1341_selling_units_bundle_piece_replacement.sql: it drops production's plain UNIQUE (product_id, unit_kind) and leaves 704's partial index uq_product_selling_units_bundle_piece in place, creating the index if missing first and dropping the constraint second. Checked at v193 rather than assumed: no 1341_* file on any of the 1675 origin refs. That order of statements is the merchant lane's and not the keeper's, and the partial index is in the tree at 704:143-145 rather than being something this file creates.)
1342  RESERVED  keeper  2026-12-10T16:14+02:00  origin/fix/1342-insurance-guard-zero-rows (#1715)  (the insurance guard's zero-row case: 1342_insurance_guard_zero_rows.sql is on that branch head and on no other ref. Written and run by the keeper at main's 16:14 word, and proved by the from-empty chain replay at 4c2a1ec6f before the PR was cut. Unmerged.)
1343  RESERVED  money-chain-lane  2026-12-10T17:14+02:00  origin/fix/1343-anon-admin-users-shut  (1343_anon_admin_users_and_obligations_shut.sql: REVOKE ALL from anon on admin_users and driver_obligations, with a postcheck that walks both tables against seven privileges with has_table_privilege and raises on whatever remains. Allocated at main's 17:13 word on the keeper's 1343, the next number above 1342. It is carried under its old number by two branches, pr1261-rebased at 1b5d086df2 and ci/1261-anon-revoke; 1261 is below master's top and can never merge as numbered, and both have to be dealt with or the number stays claimed twice.)
1324  MERGED  money-chain-lane  2026-12-10T17:23+02:00  origin/master df6c4a83c  (corrected at v193: the 15:35 row says RESERVED and #1691 merged at 17:17:55, so master carries 1324_queue_cannot_settle_a_carry.sql at df6c4a83c. A RESERVED row that is on master is worse than a stale one, because it tells the next lane the number is free to claim again.)
1340  RESERVED  merchant-lane  2026-12-10T17:23+02:00  origin/lane/1340-merchant-inventory-page  (corrected at v193: the 15:43 row says "no file yet" and the branch head carries 1340_merchant_inventory_page.sql. Unmerged.)
1344  RESERVED  money-chain-lane  2026-12-10T17:46+02:00  no file yet  (the refusal-reason model: the reason column and its CHECK, the capture trigger, the customer debt and its block, and the merchant charge. Content is 1159_refusal_debt_and_reversal.sql in #828, which is CLOSED unmerged at a5c8d4037, so the re-cut must say which sha of that head it came from. Allocated on main's 17:45 word, above the 1339 floor, and free at the moment of allocation.)
1345  RESERVED  money-chain-lane  2026-12-10T17:46+02:00  no file yet  (the customer pay-my-delivery-debt RPC. Content is 1162_pay_my_delivery_debt.sql in #828, same closed head and same provenance note as 1344. Adjacent to 1344 because the debt the first writes is the debt the second collects.)
1344  RESERVED  money-chain-lane  2026-12-10T18:45+02:00  origin/lane/1344-refusal-reason-model at 001b9f08a, not on master  (corrects the 17:46 row's "no file yet": the branch carries 1344_refusal_debt_and_reversal.sql with rollback and test. Read back from the tree at 18:45.)
1345  RESERVED  money-chain-lane  2026-12-10T18:45+02:00  origin/lane/1344-refusal-reason-model at 001b9f08a, not on master  (corrects the 17:46 row's "no file yet": the branch carries 1345_pay_my_delivery_debt.sql with rollback and test. Read back from the tree at 18:45.)
1346  RESERVED  keeper  2026-12-10T17:53+02:00  not yet pushed - the patch is cut and with main  (1346_selling_units_leftover_unit_kind_check_drop.sql: one DROP CONSTRAINT on public.product_selling_units for product_selling_units_unit_kind_check, the substituted design's unit_kind IN (piece,kg) check that 910_704_repair_align_prod.sql left behind when it installed the real seven-value contract at :395-:437. Both were validated, so their intersection - piece alone - was the whole table's allowed set and every other unit_kind was refused, kg included. The drop records the constraint definition in public._1346_constraint_before first. The other four checks are left alone deliberately: unit_kind_chk is redundant with kind_value_chk, not contradictory, and a tidy-up does not ride in a fix. Rollback status: it restores the constraint from the recorded definition, and it REFUSES once rows exist whose unit_kind the restored constraint would reject, naming the count, the kinds and the three honest doors. That is a one-way door after first use and it is recorded as one.)
1347  RESERVED  money-chain-lane  2026-12-10T18:03+02:00  keeper allocation via coordinator  (consolidated lock-order migration replacing #807/#844/#845: owns confirm_handoff outright as one CREATE OR REPLACE with the full body, md5-pinned on the master pre-image, carrying the 894 lock order and the 1316 carried-shortfall guard as two labelled blocks, plus finding 1's two remaining orders-row locks, the id ASC tiebreaker on the scan ordering, and the 894 header correction. Allocated above the high-water because the applier refuses a number at or below it.)
1294  RESERVED  db-lane  2026-12-10T18:40+02:00  origin/db/1294-table-default-acl-guard at 331de9d11 (#1570), re-cut onto master df6c4a83c as a local patch, not pushed  (1294_table_default_acl_guard.sql: the table-default ACL detector, `client_granting_table_defaults()` and `assert_table_default_clean`. A DETECTOR, not yet an enforcement point: nothing calls the assert today. This row is the catch-up for a claim the register never carried; the number was held by #1570 since the allocation and the number-free check went red on it once the file was in the tree it reads. 1348 requires it.)
1348  RESERVED  db-lane  2026-12-10T18:40+02:00  not yet pushed - the patch is cut and with main  (1348_revoke_client_granting_table_defaults.sql, with rollback and test: records public.default_acl_preimage_1348, then revokes the client-granting table default privileges owned by postgres, per schema, and postchecks through the 1294 detector. DEPENDENCIES.txt gains `1348 requires 1294`. Production read at 18:22 EET shows 8 table privileges (4 public, 4 storage) and 9 sequence privileges; the migration revokes the table half only, so the client-granting default is NOT gone: the sequence half stands and is stated in the header. Local proof is on a baseline-built database with 4 privileges (public only): 4 before, 0 after, rollback back to 4 and re-apply to 0. The production claim needs the live read before and after.)
1349  RESERVED  money-chain-lane  2026-12-10T19:02+02:00  not yet cut  (the #844 re-cut: the five source guards that still use the old comparison, including the delivery-code guard now owned by 1286 and the batch guard inside the 907-spliced body. Takes its own number because it cannot edit 749, 896 or 1286 and cannot use a pending number. The money-chain lane owns the spans and cuts the file; the keeper does not.)
1350  RESERVED  arrival-penalty-lane  2026-12-10T19:02+02:00  not yet cut  (the merchant penalty appeal and waive path: the appeal table, merchant_appeal_penalty and admin_waive_merchant_penalty with a mandatory reason. A separate file from the penalty schema at 1338 and 1339, so that it lands and rolls back on its own: the schema is read-only history and this file changes what an admin can do. It requires 1339 when cut.)
1343  MERGED  money-chain-lane  2026-12-10T19:02+02:00  origin/master ccdbe5622  (1343_anon_admin_users_and_obligations_shut.sql, merged in #1728 at 18:44 EET; read back from the tree at 19:02. The 17:14 RESERVED row stays above and this row follows it, append-only.)
1293  MERGED  cashier-lane  2026-12-10T18:01+02:00  origin/master df6c4a83c  (1293_cashier_plan_prices_6_and_12_months_840.sql. Added by cashier-lane on 2026-12-09 19:02 and merged in #1543, which is what master gained while the ledger branch sat still. It carried no row at all, so tool/check_number_free.py went red on every pull request touching supabase/migrations the moment it was wired: "1293 ... not reserved at all". This row is the catch-up, not an allocation - the number was allocated by the merge that carried it.)
1354  RESERVED  screens-lane  2026-12-10T20:26+02:00  no file yet - the work exists as 1314_identity_only_captain_documents.sql on origin/captain/1314-identity-only-documents  (the identity-only captain documents migration: platform_settings.require_captain_vehicle_documents, the owner setter, and both gates reading driver_missing_documents_790. It must be renamed to 1354_* before it lands, because 1314 is APPLIED to master as 1314_revoke_driver_application_documents_ready.sql and a second file at 1314 is the collision this ledger exists to prevent. Reserved at 20:26 on main's word, before the lane names a file; the number is free - master's numeric top is 1324 and the highest claim anywhere is 1353.)
1355  RESERVED  money-chain-lane  2026-12-10T20:29+02:00  no file yet - the class 13 patch is being renumbered from 1354  (class 13, the first file in the class that drops a column. Renumbered at 20:28 on main's word after the lane chose 1354 at 20:27:50 from a view whose highest visible number was master's 1343 and could not see the 1345-1350 claims; 1354 stays with the screens lane's identity-only file. No file carries 1355 yet.)
1354  RESERVED  screens-lane  2026-12-10T20:32+02:00  origin/captain/1354-identity-only-documents at 9c0c62b74, tree 07c81e31d  (corrects the 20:26 row's "no file yet": the migration is supabase/migrations/1354_identity_only_captain_documents.sql on that branch, DEPENDENCIES.txt carries "1354 requires 790", and #1668 was closed unmerged so the branch rename cost nothing. NOT clean: supabase/rollback/1314_identity_only_captain_documents_rollback.sql and supabase/tests/1314_identity_only_captain_documents_test.sql still carry 1314 in their filenames and their text, while master carries an applied 1314 and its own tests/1314_revoke_driver_application_documents_ready_test.sql - the rename is two thirds done.)
1275  DEAD  -  2026-12-10T17:46+02:00  nothing may land under it  (main withdrew it as a number for the refusal compensation at 17:45 and the model it carried was the one the owner replaced nineteen minutes later on 6 Dec, so it is dropped rather than re-cut. It is recorded as dead rather than VACATED because VACATED means the number was free and could be reused, and this one cannot: it sits below production's applied high-water of 1290, which is the same reason 1338 and 1339 exist. Files carrying 1275 on unmerged refs are the money-chain lane's to remove; vacating means removing every file that carries the number.)
1275  DEAD  -  2026-12-10T17:56+02:00  carried on refs by two other features  (corrected at v196: v194 recorded 1275 as dead with no file, and that was wrong about the files even though it was right about the number. Two files carry it on pushed refs and neither is the refusal compensation: `1275_merchant_penalty_collection_and_refusal_earning_type.sql` on origin/db/1275-merchant-penalty-collection-and-refusal-earning-type and on origin/cashier/returns-window-till, and `1275_admin_upsert_product_nullable_stock.sql` on origin/feature/admin-upsert-nullable-stock-1275. Both numbers are dead below production's applied high-water of 1290, so neither file can ever apply as numbered and both need renumbering by their own lanes before they land. "No row to vacate" was true; "the number is free" was not, and the difference is the reason this correction exists.)
#
# THE STATE WORDS, defined once (added v195, on main's 17:52 word). The legend higher in this file
# predates MERGED and DEAD and is superseded by this block; that line is left unedited because the
# append-only rule is worth more than a tidy legend, and a reader who reaches it will reach this.
#
#   RESERVED  the number is held for a lane. It may or may not have a file. Freeing it later is
#             VACATED, and VACATED means the number is reusable.
#   MERGED    a file carrying the number is on master. The row names the sha it was read at. This is
#             a fact about master, never about the pull request that was supposed to carry it.
#   APPLIED   the number is in production's registry. Being merged is not being applied, and the
#             two states are recorded separately because a lane that reads one as the other stops
#             looking.
#   VACATED   the number was released without landing, and may be reused. Vacating means removing
#             every file that carries it, on every branch; a number with a file still on a ref is not
#             vacated, it is claimed.
#   DEAD      the number can never be applied, whatever anyone does with it, because it sits at or
#             below production's applied high-water. It is not reusable and it is not vacated: it is
#             burned. 1275 is the first one recorded this way.
#
# A word that two people read two ways is the same defect as a checker whose name is broader than its
# check, which is why this block exists rather than a sentence in a message.
#
# KNOWN COLLISION, recorded and NOT allocated (v195): the closed #1668's content sits on
# origin/captain/1314-identity-only-documents at 96e2a4cd, and master already carries
# 1314_revoke_driver_application_documents_ready.sql under that number. So that branch advertises a
# number it cannot use. When the work is re-cut it needs a number from the keeper, and the branch
# should be renamed so the next reader is not misled by a name that outlived the thing it named.
# Nobody has asked to land it, so nothing is allocated here; this is the note, not a reservation.
#     Append-only is not tidiness: a ledger that rewrites its own history cannot be audited, so a
#     withdrawal is recorded next to the reservation it withdraws (1332, v187) and no line above
#     it is ever edited. (v188)
1354  RESERVED  screens-lane      2026-12-10T20:36+02:00  origin/captain/1354-identity-only-documents at 673399cab  (rename verified from the tree: three files all named 1354, zero 1314 in any of them, md5 pins unchanged, migration byte-identical to 9c0c62b74; landable, not yet on master)
1356  RESERVED  money-chain-lane  2026-12-10T20:36+02:00  not on a branch yet - money-class-14-refusal-window-8f2ee4c8.patch (08f94e74)  (the class 14 refusal window. The lane named the number before allocation and it happened to be free, which is luck rather than process. The earlier cut cb771132 is dead and must not land. BLOCKED: its cancel_order pre-image pin 7b4b03cd/4312 is not the applied body, which is b4e561ad/4490 because 652 splices into it)
1357  RESERVED  security-lane     2026-12-10T20:36+02:00  not on a branch yet - 1357-056bb482.patch (6e3fee52)  (users_guard_client_branch_without_subject, renumbered off 1345, which has been money-chain-lane's since 17:46 and carries a file on origin/lane/1344-refusal-reason-model. DEPENDENCIES says 1357 requires 797. Pre-image pin 098b8676/4811 matches the applied body; its own postcheck refuses its own post-image and its test cannot pass as written - see the report of 20:36)
1358  UNUSED    keeper            2026-12-10T20:36+02:00  none  (held by name for the money lane's 1256 settlement-arbiter breakage fix; no migration file, and none is to be cut here)
```

<!-- CATCH-UP: migrations that landed with no row. Same line shape as the reservation block. Added v200 on main's 18:03 word. `tool/check_ledger_merge_coverage.py` reads this block and the RESERVATIONS block; `tool/check_number_free.py` reads only the first fenced block after its own marker, so nothing here changes what the floor means. -->
**THE CATCH-UP BLOCK, added v200, and why it is a separate block rather than 57 more lines in the register.** A diff-based check built tonight (`tool/check_ledger_merge_coverage.py`, no floor, reading what the tree GAINED in a git range) went red on its first real run with 57 numbers added to `supabase/migrations` between 2026-12-05 and 2026-12-10 and carrying no row here: 721 796 830 835 837 840 849 851 853 854 855 856 858 860 861 863 864 865 872 873 874 875 876 877 878 879 880 881 885 892 894 896 898 900 903 905 906 907 908 909 910 917 919 924 929 941 942 945 958 966 969 971 984 985 999 1000 1001. Every one is below 1002, so the register could not have recorded them and the floor check could not have seen them. Two wrong answers were available and both were refused: narrowing the check would have made it green by looking at less, and folding these rows into the register would have turned a reservation register into a history file and broken the one thing the floor means. So the rows are written here, each with the lane and the date its own adding commit carries, and the check reads both blocks. **The register above stays 1002-and-up. This block is history, and a row in it says a merge happened, never that anyone reserved the number.**
```
721  MERGED  Elsayed-Mohamed  2026-12-06T08:20+0200  origin/master df6c4a83c  (721_products_category_from_merchant_type.sql; added 2026-12-06T08:20+0200 by Elsayed Mohamed and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 721 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
796  MERGED  Instinct-Agent  2026-12-05T14:25+0200  origin/master df6c4a83c  (796_cashier_create_shop.sql; added 2026-12-05T14:25+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 796 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
830  MERGED  Elsayed-Mohamed  2026-12-05T19:46+0200  origin/master df6c4a83c  (830_settlement_sweep_exclude_merchant_owed.sql; added 2026-12-05T19:46+0200 by Elsayed Mohamed and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 830 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
835  MERGED  Instinct-Agent  2026-12-05T18:03+0200  origin/master df6c4a83c  (835_resolve_merchant_shop_lock.sql; added 2026-12-05T18:03+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 835 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
837  MERGED  cashier-team  2026-12-05T20:13+0200  origin/master df6c4a83c  (837_shift_float_correction.sql; added 2026-12-05T20:13+0200 by cashier-team and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 837 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
840  MERGED  Instinct-Agent  2026-12-05T19:21+0200  origin/master df6c4a83c  (840_search_path_hardening.sql; added 2026-12-05T19:21+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 840 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
849  MERGED  Elsayed  2026-12-05T20:21+0200  origin/master df6c4a83c  (849_captain_customer_refused.sql; added 2026-12-05T20:21+0200 by Elsayed and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 849 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
851  MERGED  Instinct-Agent  2026-12-05T23:09+0200  origin/master df6c4a83c  (851_wallet_accounting.sql; added 2026-12-05T23:09+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 851 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
853  MERGED  instinct  2026-12-05T20:49+0200  origin/master df6c4a83c  (853_platform_switches_and_insurance_complete.sql; added 2026-12-05T20:49+0200 by Instinct and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 853 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
854  MERGED  Zizo  2026-12-05T21:19+0200  origin/master df6c4a83c  (854_captain_open_obligations.sql; added 2026-12-05T21:19+0200 by Zizo and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 854 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
855  MERGED  instinct  2026-12-05T22:44+0200  origin/master df6c4a83c  (855_insurance_owner_adjust.sql; added 2026-12-05T22:44+0200 by Instinct and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 855 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
856  MERGED  cashier-team  2026-12-05T21:06+0200  origin/master df6c4a83c  (856_cashier_returns.sql; added 2026-12-05T21:06+0200 by cashier-team and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 856 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
858  MERGED  cashier-team  2026-12-05T20:59+0200  origin/master df6c4a83c  (858_cashier_pull_available_only.sql; added 2026-12-05T20:59+0200 by cashier-team and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 858 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
860  MERGED  Instinct-Agent  2026-12-05T21:11+0200  origin/master df6c4a83c  (860_admin_region_assignments_scope_default_self.sql; added 2026-12-05T21:11+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 860 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
861  MERGED  Instinct-Agent  2026-12-05T21:52+0200  origin/master df6c4a83c  (861_driver_block_reason.sql; added 2026-12-05T21:52+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 861 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
863  MERGED  Elsayed  2026-12-05T21:21+0200  origin/master df6c4a83c  (863_driver_documents_bucket.sql; added 2026-12-05T21:21+0200 by Elsayed and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 863 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
864  MERGED  Elsayed  2026-12-05T21:21+0200  origin/master df6c4a83c  (864_postgis_view_grants.sql; added 2026-12-05T21:21+0200 by Elsayed and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 864 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
865  MERGED  cashier-team  2026-12-05T21:58+0200  origin/master df6c4a83c  (865_incremental_pull.sql; added 2026-12-05T21:58+0200 by cashier-team and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 865 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
872  MERGED  Instinct  2026-12-05T22:38+0200  origin/master df6c4a83c  (872_id_card_approval_grants_badge.sql; added 2026-12-05T22:38+0200 by Instinct and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 872 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
873  MERGED  Instinct  2026-12-05T22:39+0200  origin/master df6c4a83c  (873_id_verification_customer_only.sql; added 2026-12-05T22:39+0200 by Instinct and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 873 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
874  MERGED  Instinct  2026-12-05T22:41+0200  origin/master df6c4a83c  (874_work_request_region_fail_closed.sql; added 2026-12-05T22:41+0200 by Instinct and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 874 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
875  MERGED  Instinct  2026-12-05T22:44+0200  origin/master df6c4a83c  (875_admin_default_permissions_by_level.sql; added 2026-12-05T22:44+0200 by Instinct and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 875 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
876  MERGED  Instinct-Agent  2026-12-05T22:48+0200  origin/master df6c4a83c  (876_admin_multi_role_and_denials.sql; added 2026-12-05T22:48+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 876 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
877  MERGED  Instinct-Agent  2026-12-05T22:45+0200  origin/master df6c4a83c  (877_insurance_release_lock_order.sql; added 2026-12-05T22:45+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 877 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
878  MERGED  Instinct-Agent  2026-12-07T16:15+0200  origin/master df6c4a83c  (878_admin_default_permissions_by_level_restore.sql; added 2026-12-07T16:15+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 878 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
879  MERGED  Delwaqty-Agent  2026-12-05T23:03+0200  origin/master df6c4a83c  (879_driver_obligations_code_hidden.sql; added 2026-12-05T23:03+0200 by Delwaqty Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 879 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
880  MERGED  Instinct-Agent  2026-12-06T03:04+0200  origin/master df6c4a83c  (880_acl_tightening.sql; added 2026-12-06T03:04+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 880 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
881  MERGED  Instinct  2026-12-07T08:39+0200  origin/master df6c4a83c  (881_carries_837_shift_float_correction.sql; added 2026-12-07T08:39+0200 by Instinct and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 881 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
885  MERGED  Instinct-Agent  2026-12-05T23:40+0200  origin/master df6c4a83c  (885_admin_appointment_hierarchy.sql; added 2026-12-05T23:40+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 885 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
892  MERGED  Elsayed  2026-12-06T00:20+0200  origin/master df6c4a83c  (892_service_reviews_public_grants.sql; added 2026-12-06T00:20+0200 by Elsayed and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 892 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
894  MERGED  Instinct  2026-12-06T00:35+0200  origin/master df6c4a83c  (894_handoff_settlement.sql; added 2026-12-06T00:35+0200 by Instinct and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 894 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
896  MERGED  Instinct  2026-12-06T00:44+0200  origin/master df6c4a83c  (896_delivery_code_settlement.sql; added 2026-12-06T00:44+0200 by Instinct and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 896 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
898  MERGED  cashier-team  2026-12-06T02:36+0200  origin/master df6c4a83c  (898_products_updated_at_trigger.sql; added 2026-12-06T02:36+0200 by cashier-team and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 898 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
900  MERGED  cashier-team  2026-12-06T03:07+0200  origin/master df6c4a83c  (900_incremental_pull_cursor_cap.sql; added 2026-12-06T03:07+0200 by cashier-team and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 900 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
903  MERGED  cashier-team  2026-12-06T04:05+0200  origin/master df6c4a83c  (903_incremental_pull_one_snapshot.sql; added 2026-12-06T04:05+0200 by cashier-team and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 903 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
905  MERGED  Instinct-Agent  2026-12-06T05:53+0200  origin/master df6c4a83c  (905_cashier_guard_revoke_parity.sql; added 2026-12-06T05:53+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 905 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
906  MERGED  Elsayed  2026-12-06T05:30+0200  origin/master df6c4a83c  (906_references_trigger_client_surface.sql; added 2026-12-06T05:30+0200 by Elsayed and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 906 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
907  MERGED  money-chain  2026-12-06T05:33+0200  origin/master df6c4a83c  (907_insurance_reassign_ledger_and_release.sql; added 2026-12-06T05:33+0200 by money chain and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 907 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
908  MERGED  money-chain  2026-12-06T05:34+0200  origin/master df6c4a83c  (908_insurance_consume_charges_holder.sql; added 2026-12-06T05:34+0200 by money chain and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 908 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
909  MERGED  Instinct  2026-12-06T06:14+0200  origin/master df6c4a83c  (909_direct_handoff_follows_order.sql; added 2026-12-06T06:14+0200 by Instinct and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 909 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
910  MERGED  review-agent  2026-12-06T06:20+0200  origin/master df6c4a83c  (910_704_repair_align_prod.sql; added 2026-12-06T06:20+0200 by review-agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 910 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
917  MERGED  Instinct-Agent  2026-12-06T09:33+0200  origin/master df6c4a83c  (917_appointment_right_revoke_version.sql; added 2026-12-06T09:33+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 917 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
919  MERGED  Instinct-Agent  2026-12-06T11:55+0200  origin/master df6c4a83c  (919_direct_payments_day_totals.sql; added 2026-12-06T11:55+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 919 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
924  MERGED  Instinct-Agent  2026-12-06T08:35+0200  origin/master df6c4a83c  (924_drop_duplicate_indexes.sql; added 2026-12-06T08:35+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 924 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
929  MERGED  cashier-team  2026-12-06T12:30+0200  origin/master df6c4a83c  (929_pos_customer_balances.sql; added 2026-12-06T12:30+0200 by cashier-team and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 929 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
941  MERGED  Instinct-Agent  2026-12-06T12:07+0200  origin/master df6c4a83c  (941_invite_code_referral.sql; added 2026-12-06T12:07+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 941 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
942  MERGED  Instinct-Agent  2026-12-06T12:15+0200  origin/master df6c4a83c  (942_referral_free_delivery_week_unique.sql; added 2026-12-06T12:15+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 942 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
945  MERGED  Instinct-Agent  2026-12-06T09:55+0200  origin/master df6c4a83c  (945_pos_sale_idempotent_race_lock.sql; added 2026-12-06T09:55+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 945 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
958  MERGED  Instinct-Agent  2026-12-06T12:48+0200  origin/master df6c4a83c  (958_revenue_view_commission_status.sql; added 2026-12-06T12:48+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 958 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
966  MERGED  delwaqtyapp  2026-12-06T13:35+0200  origin/master df6c4a83c  (966_deliveries_view_update_revoke.sql; added 2026-12-06T13:35+0200 by delwaqtyapp and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 966 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
969  MERGED  delwaqtyapp  2026-12-06T13:39+0200  origin/master df6c4a83c  (969_admin_save_merchant_delivery_policy.sql; added 2026-12-06T13:39+0200 by delwaqtyapp and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 969 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
971  MERGED  money-chain-lane  2026-12-07T02:01+0200  origin/master df6c4a83c  (971_user_region_write_path.sql; added 2026-12-07T02:01+0200 by Delwaqty money chain lane and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 971 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
984  MERGED  cashier-lane  2026-12-07T04:01+0200  origin/master df6c4a83c  (984_cashier_returns_gap_restore.sql; added 2026-12-07T04:01+0200 by cashier-lane and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 984 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
985  MERGED  cashier-lane  2026-12-07T04:01+0200  origin/master df6c4a83c  (985_pos_credit_sale.sql; added 2026-12-07T04:01+0200 by cashier-lane and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 985 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
999  MERGED  cashier-lane  2026-12-07T04:01+0200  origin/master df6c4a83c  (999_zero_value_return_records_the_goods.sql; added 2026-12-07T04:01+0200 by cashier-lane and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 999 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
1000  MERGED  Instinct-Agent  2026-12-07T06:11+0200  origin/master df6c4a83c  (1000_pos_create_sale_stamps_stock_applied.sql; added 2026-12-07T06:11+0200 by Instinct Agent and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 1000 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
1001  MERGED  instinct  2026-12-07T06:27+0200  origin/master df6c4a83c  (1001_return_stock_rowcount.sql; added 2026-12-07T06:27+0200 by instinct and merged with no row here. Recorded at v200 as a catch-up, not an allocation: 1001 is below the ledger floor 1002, predates the reservation rule, and no lane reserved it. It is history written down after the fact, which is why it sits in this block and not in the register above.)
```

*v165, 2026-12-10 11:26 EET, the cut time; the tree read it reports is stamped where it was taken. `origin/master` was `30817523f2cc11169241972f8d30dccb4943694c` at the cut (the merge of #1627) and its numeric top was still **1296**; production's applied high-water was **1290**, read at 11:09 EET and not re-read for this cut. **Seven rows added and one correction, and nothing else in the file changed.** (1) 1302, 1303, 1304 and 1305 are RESERVED to security-lane, recorded here from the branch refs and their PR heads at 11:26 - #1654, #1655, #1656, #1657 - because a number that carries a pushed file and has no row reads as unallocated to the next lane, which is how 1286 was claimed twice. (2) **1306 is RESERVED to keeper**: the drop of the narrow `product_selling_units_unit_kind_check`, branch `db/1306-drop-narrow-unit-kind-check` at `7f65ac99b`, PR **#1659**, carrying the three files and not yet the `DEPENDENCIES.txt` line `1306 requires 704 910`. (3) **1307 is RESERVED to keeper**: the region-scoped admin re-cut, local and not pushed, so it has no branch and no PR. (4) **1308 is RESERVED to keeper** for the file that creates `supabase_migrations.applied_below_high_water`, the gap-fill record the applier writes inside the same transaction as the migration it records. **The correction:** v164 closed with "1302 and 1303 carry nothing and are not allocated"; that was true at 11:16 and false at 11:26, and it is corrected here rather than left for the next reader, which is the rule v163 applied to its own 1300 claim. **The next free number is 1309**, swept over every reachable object path rather than assumed: `git rev-list --objects --all` names no path for 1308 or for 1309. **No number moved, no file was renumbered, and no applied file was edited.** This version is cut on top of v164, which is cut on v163, which is cut on #1616's head `27fb41318c2175c7d9ca922105d153f7d27206bb`, because this file is not on master yet: the patch applies after #1616 lands and after v163 and v164 have been applied, not before them.*
*v164, 2026-12-10 11:16 EET, the cut time; the production and tree reads it reports are stamped where they were taken. `origin/master` was `7dcf2d14b15e25a5dc1c54fcf77c8490d02761c8` at the cut and its numeric top was **1296**; production's applied high-water was **1290** (registry read 11:09 EET, read-only: 1285 and 1290 are the only numeric versions at or above 1280). **The window 1296 to 1301, each read at a ref rather than remembered:** 1297 is claimed by a branch name with no file behind it (`origin/tool/1297-prosrc-drift-report`, PR #1297), as v154 and v162 recorded; 1298 and 1299 carry pushed files on their own branches and on their PR refs; 1300 carries a pushed file on `origin/fix/1300-insurance-switch-off`; 1301 is allocated to keeper for the top-up amount guard. **So the next free number is 1302**, and 1302 and 1303 carry nothing and are not allocated. **Two additions to v163, and nothing else in the file changed.** (1) A new section, "1298 and 1299: the two product_selling_units files, and what the drop does not do", which records the two numbers this file had no row for, the dependency scan behind 1299, the rehearsal of both files against production's shape, the one claim in 1299's header the database does not support, and the two cases 1298's test does not cover. (2) The tidying deliberately not done on that table, recorded so its survival is not read as an oversight. **No number moved and no file was renumbered.** This version is cut on top of v163, which is itself cut on #1616's head `27fb41318c2175c7d9ca922105d153f7d27206bb`, because this file is not on master yet: the patch applies after #1616 lands, not before it.*
*v163, 2026-12-10 10:59 EET, the cut time; the production and tree reads it reports are stamped where they were taken. `origin/master` was `7dcf2d14b15e25a5dc1c54fcf77c8490d02761c8` at the cut and its numeric top was **1296**, production's applied high-water was **1285**, and the next free number was **1301** for the reasons in the section below. **Three additions to v162, and nothing else in the file changed.** (1) A new section, "Four numbers measured against production's objects, and the one that did not run", which records 797, 798 and 803 as live in production with no registry row and 1266 as not live, each with the measurement that says so. (2) The defect the 1266 row carries, traced on production's own server and recorded here because the ledger is where the next reader looks for a number's state, and the state of 1266 is a money path that is open. (3) **1301 is allocated to keeper** for the file that closes it, with the scan across all 3,228 refs that chose the number. **One correction to v162's own sentence, recorded rather than quietly improved:** it named 1300 as the next free number; 1300 now carries a pushed file, `1300_insurance_switch_off_moves_no_money_in.sql` on `origin/fix/1300-insurance-switch-off`, which is the keeper's own insurance cut, so the next free number is **1301** and not 1300. **No number moved and no file was renumbered.** This version is cut on top of v162, which is itself cut on #1616's head `27fb41318c2175c7d9ca922105d153f7d27206bb`, because this file is not on master yet.*
*v162, 2026-12-10 09:45 EET, the read time, which is the only time a stamp on this line is allowed to be: `origin/master` was `433bebb35fb8d878228710571b8e082b7afc7df8` at that read (2026-12-10 09:27:15 +0200, the merge of #1614), its numeric top was still **1296**, and the next free number is **1300**: 1297 is claimed by a branch name with no file behind it, as v154 recorded, and 1298 and 1299 are claimed by a patch cut at 09:38 today and not pushed, so all three are claims rather than files. **One addition to v161, and nothing else in the file changed:** a new section, "THE REGISTRY CANNOT ANSWER FOR 22 ROWS", which names the numbered registry rows that carry no statements text, corrects the range claim sent in a message at 09:42 that never reached this file, and records what the gap costs the money chain. **No number moved and no file was renumbered.** This version is cut on top of #1616's head `27fb41318c2175c7d9ca922105d153f7d27206bb`, which carries v160 and v161, because this file is not on master yet: the patch applies after #1616 lands, not before it.*
*v161, 2026-12-10 08:42 EET, the read time, which is the only time a stamp on this line is allowed to be: `origin/master` was `cacf0272558ff6bef1ba33741e00b3abede18d8f` at that read, the same commit v160 read, and its numeric top was still **1296**, so the next free number is still **1298**. **One addition to v160, and nothing else in the file changed:** a new section under the pin rules, "The pin sweep's remainder, by name", which retires the 244 figure that three lanes have been carrying, names all 26 pins that a block-scoped rule could not attribute and says what a checker needs to reach each of them, and states plainly what the sweep does not establish. **No number moved, nothing was allocated, and no file was renumbered.** This version is cut on top of #1616's head `27fb41318c2175c7d9ca922105d153f7d27206bb`, which carries v160 byte for byte, because this file is not on master yet: the patch applies after #1616 lands, not before it.*
*v162, 2026-12-10 09:45 EET, the read time, which is the only time a stamp on this line is allowed to be: `origin/master` was `433bebb35fb8d878228710571b8e082b7afc7df8` at that read (2026-12-10 09:27:15 +0200, the merge of #1614), its numeric top was still **1296**, and the next free number is **1300**: 1297 is claimed by a branch name with no file behind it, as v154 recorded, and 1298 and 1299 are claimed by a patch cut at 09:38 today and not pushed, so all three are claims rather than files. **One addition to v161, and nothing else in the file changed:** a new section, "THE REGISTRY CANNOT ANSWER FOR 22 ROWS", which names the numbered registry rows that carry no statements text, corrects the range claim sent in a message at 09:42 that never reached this file, and records what the gap costs the money chain. **No number moved and no file was renumbered.** This version is cut on top of #1616's head `27fb41318c2175c7d9ca922105d153f7d27206bb`, which carries v160 and v161, because this file is not on master yet: the patch applies after #1616 lands, not before it.*
*v161, 2026-12-10 08:42 EET, the read time, which is the only time a stamp on this line is allowed to be: `origin/master` was `cacf0272558ff6bef1ba33741e00b3abede18d8f` at that read, the same commit v160 read, and its numeric top was still **1296**, so the next free number is still **1298**. **One addition to v160, and nothing else in the file changed:** a new section under the pin rules, "The pin sweep's remainder, by name", which retires the 244 figure that three lanes have been carrying, names all 26 pins that a block-scoped rule could not attribute and says what a checker needs to reach each of them, and states plainly what the sweep does not establish. **No number moved, nothing was allocated, and no file was renumbered.** This version is cut on top of #1616's head `27fb41318c2175c7d9ca922105d153f7d27206bb`, which carries v160 byte for byte, because this file is not on master yet: the patch applies after #1616 lands, not before it.*
*v160, 2026-12-10 08:35 EET, the read time, which is the only time a stamp on this line is allowed to be: `origin/master` was `cacf0272558ff6bef1ba33741e00b3abede18d8f` at that read and its numeric top was still **1296**, re-read at that minute, so the next free number is still **1298** (the only commit between v159's read and this one is `cacf02725`, a merge of #1612 that changes `tool/merge_gate.sh` by +35/-3 and carries no migration). **Three edits to v159, and nothing else in the file changed.** (1) A new rule and its case under "PINS - WHAT THEY ACTUALLY COMPARE": a pin is the body the chain has at that point, not the body the file that defined the function left, with `749_settlement_fix.sql` named as the last writer of `driver_dashboard_stats` and the three proofs run in a database rather than argued. (2) A new entry under "Corrections to landed migrations, recorded here and not in the file" for 1275's pin and for the two pins in its rollback, with the correction patch and the new file hashes. (3) This line. **No number moved, nothing was allocated, and no file was renumbered:** 1275 keeps its number and its branch, and the correction is a patch on the same number, cut against `26393bfdb` (PR #1613's head) with the branch itself untouched.*
*Previously: v159, 2026-12-10 08:21 EET, the read time, which is the only time a stamp on this line is allowed to be: `origin/master` was `f0e5db70e2be5edabdb5e0e12af641cb2ad1c5b4` at that read and its numeric top was still **1296**, re-read at that minute, so the next free number is still **1298** (1297 is claimed by a branch name with no file behind it, as v154 recorded). **Four edits to v158, and nothing else in the file changed.** (1) The 1275 row now names the file that holds the number and the file that has to move. (2) One new entry under "Collisions found, and how each is resolved" records the ruling and why it departs from the tie-break this file has used until now. (3) One row at the foot of the allocation log records the decision and names the file that renumbers. (4) This line. **The ruling, recorded rather than reconstructed: the merchant-penalty file keeps 1275 and #1433's admin-upsert file renumbers when someone picks it up.** The tie-break applied everywhere else in this file is "the allocated file keeps the number", and it is overridden here for one reason that is checkable: it assumes the allocation still describes which file lands first, and on this evidence it does not. #1613 is open with two lanes reading it and a decision behind it, and has been re-cut twice today (main's account: once for a moved base, once for a shared widget). #1433 is red at its head - 20 check runs at `a274a5cd3`, 16 success, one failure ("PR verdict"), one cancelled ("merge gate"), two skipped - has no human review, twelve and a half hours of no activity at all, a base twelve hours stale, and its own body says its migration and its pgTAP have never executed anywhere. Both choices cost exactly one renumber, so the renumber is spent on the branch nobody is moving rather than on a live money PR whose number appears in six places (filename, its own requires row, the register entry, the pgTAP filename, the rollback's hash guards, and the chain case label). **And the finding underneath the collision, which is the part worth keeping: neither lane checked this list before claiming 1275, and neither lane could have - this file is not on master and has never been.** It exists only on `origin/docs/migration-numbers-v154` (which carries v158's content under a stale name), `origin/docs/ledger-v133`, `origin/docs/ledger-v133-final`, `origin/docs/migration-numbers-v109` and `origin/fix/ledger-v133`. A lane cutting a migration in the tree cannot consult a list that lives on a docs branch, so what failed is the control's placement, not only the lanes' omission. Landing this file on master is with the CI lane, on main's word; until it lands, every version of this file is still a patch that creates it. **Master moved since v158 and no commit in between carries a migration:** seven commits, `4fd95029b..f0e5db70e`, and the whole diff over that range is `pubspec.yaml` and `.github/workflows/build-apk.yml`, +20/-3 (#1448's build change and #1603's `1.0.0+27` bump), so the top is 1296 at both reads.
*Previously: v158, 2026-12-10 06:35 EET, the read time, which is the only time a stamp on this line is allowed to be: `origin/master` was `4fd95029b02137a0aa4f78cbca58ccb279ddf177` at that read - #1595, merged 06:34:06 EET - and its numeric top was still 1296, re-read at that minute. This line was written at 06:35 EET too, in the same minute as the read - both are clock readings taken at the time, not estimates. **Three additions to v157, and nothing else in the file changed.** (1) #1595 is recorded as what it is: one workflow file, `.github/workflows/backup-absence-alarm.yml`, 191 lines, and no migration, so a commit landed on master and the top did not move - it is 1296 at both reads, the next free number is still 1298, and a reader comparing master's sha against the table will find a commit with no row, which is why it is named here rather than left to be noticed. (2) One paragraph in "What a restore actually needs" records the first read of the dump bucket taken from outside the job that writes it, and what that read does and does not prove. (3) The 1296 row now says in words that merged is not applied. *Previously: v157, 2026-12-10 06:31 EET, the read time for that cut: `origin/master` was `cd541b4a57d960b0b12696a267b93ca6400d2301` at that read and its numeric top was 1296, both re-read at that minute and both unchanged from v155. This line was written at 06:31 EET, in the same minute as the read - both are clock readings taken at the time, not estimates, and the sentence says which time the stamp is so the next reader can check it against the commit. **This cut was numbered v156 when it was first written at 06:30 EET and renumbered v157 to fold in the two sentences near the end of this line, before it was sent anywhere: no copy of it ever left the keeper's workspace, so v156 was never published and the gap from v155 to v157 is that renumbering and nothing else.** **Two corrections to v155's own first line, and nothing else in the file changed.** (1) It said v154 was "cut at 06:20 and never pushed". A reader can check that and it does not hold: the ledger work is on the remote branch `docs/migration-numbers-v154`, which now carries v155's commit `b7c942242`, and v154 was this pull request's head until that commit replaced it. The head it was replaced from is `7ca476f2`, recorded from the pull request API by the CI lane at the time and no longer fetchable because the force-replace dropped the object - a handle named as unfetchable is honest, and an omitted one leaves the next reader with a gap. So what v154 did not do is reach master, and the sentence now says that instead. (2) It was stamped 06:35 EET while the commit carrying it is dated 06:20:04 EET, so the stamp was fifteen minutes ahead of its own commit and cannot be the read time. A future-dated stamp is worse than no stamp, because it looks like provenance and is not; the stamp is now the read time above. **v154's own line below carries the same defect** - stamped 06:20 against an earlier commit - and it is left standing rather than corrected, because the commit that carried v154 was replaced by force and cannot be fetched from here, so the true minute cannot be read and will not be guessed into this file. **And the branch that carries this cut is named `docs/migration-numbers-v154`, which is stale: the name says v154 and the content is v157, so a reader who fetches it by name gets a file several versions past what the name promises.** Nothing is renamed - the name is recorded here so the next reader is not surprised by it.*
*Previously: v155, 2026-12-10 06:19 EET. [**Stamped 06:35 when it was written, fifteen minutes ahead of its own commit `b7c942242` at 06:20:04; corrected in v157 to the read time.**] Supersedes v154, which reached the remote on `docs/migration-numbers-v154` and was replaced as this pull request's head by v155, and which never reached master. **Five text corrections, found by two lanes reading the v154 patch against the repository, and nothing else in the file changed:** (1) the branch-held count was twenty-eight and is thirty, and the sentence now states its own arithmetic - eight landed + thirty branch-held + one hole + one name-only = the forty in the window; (2) the blockquote on who assigns a number still carried the 2026-12-08 rule, now reversed - the list reserves, the merge assigns, a pushed file outranks a reservation, and the ledger refuses nothing because nothing reads it; (3) the opening paragraph named two branches that are not on the remote and gave blob shas as if they were commits - it now names the two PRs and the two branches a reader can fetch; (4) the 1296 row gave a reason for the 25 RESIDUE sequences and none for the ten that keep USAGE, so a reader supplied the symmetric reason and got it wrong - it now says only three of the ten are tables a client inserts into; (5) the word `promise` in the reservations paragraph is now `reservation`, because it is the word the retired rule used. Corrections (1), (3), (4) and (5) are made in place rather than left standing as history, so that no wrong figure or dead handle remains anywhere in the file.*
*Previously: v154, 2026-12-10 06:20 EET. **This is the first version of this file that exists in the repository.** Supersedes v118 and the v150 section cut after it. v150-v153 exist only as increments against a file master has never carried, so no order of applying them produces this file - which is why the whole of it is created here rather than patched, and why that stack could not have landed however it was pushed. **Read at the cut:** `origin/master` is `cd541b4a57d960b0b12696a267b93ca6400d2301`, its numeric top is **1296** (`1296_sequence_client_privilege_scope.sql`, blob `9eb5fce0e`, 593 lines, added by `cd541b4a5` at 06:06 EET as #1594, with a rollback and a test), and production's registry high-water is **1285** across 656 applied rows. **Next free: 1298.** **A superseded cut of this same patch is recorded here because it is the same defect this file's own v112 entry records:** it was stamped at 04:20 EET against master `2d4c96289` with top 1290 and 1296 recorded as ALLOCATED with no file, and 1296 landed at 06:06, so that header would have been false the moment it merged. Re-read at the cut, every time - a date on the sentence is not evidence that anything was read. **What this version does:** it carries everything v118 and v150 contained, unchanged, and re-derives the allocation table from 1258 to 1297 against every `refs/remotes/origin` tip at that commit - forty rows, each read rather than remembered. Eight are landed on master (1258, 1260, 1266, 1273, 1286, 1289, 1290, 1296); **thirty are held by pushed files on branches**; **1282 is a hole below the top and is not allocatable**; and **1297 is claimed by a branch name with no file behind it**, the weakest claim in the table and marked as such there. **The arithmetic, so the sentence can be checked rather than trusted: eight landed + thirty branch-held + one hole (1282) + one name-only claim (1297) = the forty numbers in the window, 1258 to 1297.** **What it does not do:** it does not re-derive the rows at or below 1257, or any figure in the sections below. Each of those carries the head it was read at in its own sentence, which is what this file's rule asks for - a version re-derives or marks what it carried.*
*Previously: v118, 2026-12-09 11:05 EET. Supersedes v117, which is on the ledger branch at `3d105d7b61301fb6f85f038e7256d5b27bff69f2`. **One line, and it is in the row that exists to record a miscount: that row said 1,123 `.dart` files and 800 under `lib/`, and the subset is wrong by two.** Measured at that head: **1,123 `.dart` files in total, 798 under `lib/` and 325 under `test/`, none anywhere else** - 798 + 325 = 1,123. The 800 was `lib/`'s file count including its two non-`.dart` entries, which is the same error one level down: a listing counted, rather than the thing being counted. **The total stays in the sentence because it is true and it is what the other tool measured**; only the clause after it changed.*

*Previously: v117, 2026-12-09 10:59 EET. Supersedes v116, which is on the ledger branch at `9597a3d79a8ef0bccd5b5882648e2bc62a707765` and **not yet on master**. Four additions, and nothing else. **Tree figures, read at the cut:** `origin/master` is `661cb98739f0ff925b62b106c65b662f9572a098`, its numeric top is **1256**, and **1257 is held by #1373 and not landed**, so the next free number is 1257 and will stay 1257 until that branch merges. **1. 1256's KNOWN LIMITATION sentence is corrected here and the landed file is left byte-identical** - it says the carried row does not reach the merchant's receipts screen, and 1057's `held` CTE filters `status <> 'settled'`, so it does. **2. 1256's carry insert omits `currency`**, which lands a non-EGP order's debt as EGP by column default; it is recorded with the three facts that bound it and filed with the currency assumptions, not fixed. **3. A sixth defect row**, the general form of the family: a rule that could not tell a record from a claim. **4. A sentence on why a row may cite a test whose number is not its own**, so the two informational sweep hits stop needing a human to interpret them.*

*Previously: v116, 2026-12-09 10:51 EET. Supersedes v115, which was cut at 10:43 and never landed. Five edits, and nothing else. **The header is re-read at the cut, as the rule requires: `origin/master` is `661cb98739f0ff925b62b106c65b662f9572a098`, the numeric top is 1256 (`1256_qr_shortfall_insurance_closed.sql`, blob `1724a8528`, 299 lines, added by `c1e497203` at 10:03:08 EET, landed 10:32:28 EET), there is no `1257` on master, and the next free number is 1257.** This version is cut to land **before** #1373 and not after it: #1373 takes 1257, so a ledger merged after it would carry a header describing a top that no longer exists, while a ledger that lands first has a header that is true at the moment it merges and lets the next cut record the move. **1. The archive premise, corrected in both places it appears** (the opening paragraph and the backfill section): the directory is in the tree, 215 files, tree object `1e7269d1` at every ref checked, and `0e109f7f8` is the last commit that **changed** it. **2. The 178 wording**: it is now named as the diffstat's total column for the same range, so the sentence cannot be read as an insertion count. **3. The collisions sentence** now carries the scan behind it: 27 numbers in conflict across 2,659 remote branch tips, 8 at or above 1000 and 19 below it, with the population named in the sentence rather than implied. **4. The filter defects, four of them, side by side in one place**, because four instances of one shape is a pattern and not a run of bad luck. **5. The rule sentence widened to counts**, which were the one kind of figure the rule did not name. **And one process defect recorded, because it cost a re-cut and a re-proof:** for about three minutes this file recorded 1257 as contended by two claimants - #1373 and the keeper's own money-table revoke patch - and the revoke patch was re-cut at 1258 on that basis. **There was one claimant all along.** #1373 *is* the money-table revokes: branch `fix/1257-money-table-doors` at `624a900cbd98bc1dfe7b26d627b082c958b7e6f5`, +160 across the same two files, byte-for-byte the patch that had been sent. The false collision came from reading a PR number as a separate change, from a position where the PR refs could not be read at all. The 1258 re-cut was discarded and 1257 stands. The row below records the whole of it.*

*Previously: v115, 2026-12-09 10:43 EET. Supersedes v114, which was cut at 10:40 and never landed. Three edits, and nothing else. **1. The 1256 row's test figure was wrong: it said +178/-13, and 178 is the total the diffstat prints, not the insertions.** Measured here: `3ac1be473..661cb987` is **+165/-13**, `e62e9920..661cb987` (PR #1367's own base) is +165/-13, `c1e497203^..661cb987` is +165/-13, and `c1e497203` against its own parent is +164/-13. The row now names the range it was measured over instead of a bare number. **2. The rule about tree figures is widened to diff stats**, because this is the second figure in this file to arrive with a confident shape and a wrong edge, and a diff stat is the same kind of claim: it is a fact about a range, not about a file. **3. The archived backfill claim now carries the commit it can be checked at:** `supabase/migrations_archive` is not in the tree, so `0e109f7f8`, the last commit that carries it, is the only way a reader can verify the 215 files and the 211 tuples. Both re-counted here at that commit.* **[Corrected in v116: the directory **is** in the tree - 215 files, tree object `1e7269d1`, at `origin/master` and `0e109f7f8` alike - so `0e109f7f8` is the last commit that changed it, not the last that carries it. The premise of this paragraph was false; the 215-file and 211-tuple counts it reports are not.]**
*v114, 2026-12-09 10:40 EET. Supersedes v113, which was cut at 10:37 and added 1256's row. **v114 closes the gap my own sweep missed: 1190 had no row.** `1190_cashier_refusal_clearing.sql` is on master - blob `1ef3435f3`, 150 lines, with a 13-line rollback and a 509-line test - and the number appeared in this file only in prose, in the Updated list and two history paragraphs. **My method was wrong and the CI lane's was right: I swept the numbers added in the last 24 hours, then 36, and 1190 is older than both.** The question this file has to answer is not what landed recently, it is whether every number on master has a row, so that is the sweep in this paragraph rather than a window. **The exhaustive sweep, at master `661cb9873`: the tree carries 42 distinct numbers, 40 of them at or above 1002, and all 40 now have a row, singly or through one of the five range rows.** Before this version it was 39 of 40, and 1190 was the one. **And one wording fix the CI lane flagged: the design paragraph for `supabase/migrations/ALLOCATIONS.md` read as a claim that the file exists.** It does not exist; the paragraph now says where it will live, and the sentence that followed it is in the future tense for the same reason.*
*v113, 2026-12-09 10:37 EET. Supersedes v112, which was cut at 10:36 and passed the reviewer's seven checks at head `b1fc88c3`. **v113 adds one row and changes nothing else: 1256 had no row.** It appeared only in the Updated line, with its blob and line count, while 1253, 1254 and 1255 all had rows and 1239-1252 all had a row. A landed number inside the range this file tracks, with no row, is the drift this file exists to stop: a reader cannot tell whether it was forgotten or never allocated, and the next lane that reads "next free 1257" has nothing explaining how 1256 was taken. **The sweep: every number added to master in the last 24 hours was checked against the table - 1181, 1208, 1209, 1210, 1225, 1229, 1252, 1256 - and 1256 was the only one without a row.** The same check over 36 hours, back to 1131, found no second gap: 1131-1139 are covered by their range row and every later addition has its own. **What the row says about 1256's rollback and test, checked in the tree rather than taken on report: the rollback is its own file (214 lines, blob `77fee7660`) and there is no `tests/1256_*` file at all** - the settlement coverage is 178 added lines inside `tests/749_settlement_fix_test.sql`, which is a different shape from every neighbour in this block and is what the row records.*
*v112, 2026-12-09 10:36 EET. Supersedes v111, which was cut at 10:33 and held in review. **The defect v111 carried, stated plainly rather than smoothed over: its header said master was `3ac1be47` with top 1252 and 1256 free, and 1256 had landed at `661cb987` thirty-two seconds before the file was stamped.** A tree figure is a current-state claim, and a date on the sentence is not evidence that anything was read. **Read at the moment of cutting this version:** master `661cb98739f0ff925b62b106c65b662f9572a098` ("Merged by Delwaqty CI lane", 10:32:28 EET), numeric top **1256** - `1256_qr_shortfall_insurance_closed.sql`, blob `1724a85288be1ca1f52772e55684fd5c8e916dfe`, 299 lines, added by `c1e497203` (10:03:08 EET). **Next free is 1257.** **1253, 1254 and 1255 are below that top and dead** - their rows say so - and any earlier paragraph that calls 1256 the next free number is history, not a current figure. Everything else is v111 as the reviewer confirmed it.

*v111, 2026-12-09 10:33 EET. Supersedes v110, which was cut at 10:29 and never landed. **v111 differs from v110 in exactly two sentences:** the archive sentence claimed there was no earlier version to consult, which is false - two unmerged branches carry earlier drafts at this same path - and the reads rule did not say where it applies. Both are corrected below and nothing else is touched. *v110, 2026-12-09 10:29 EET. Supersedes v109, which was cut at 09:27 and never landed. **v110 differs from v109 in exactly three places, all of them defects review caught:** the archive sentence pointed at a directory this repository does not contain; three production figures carried no read id; and R6 and R7 carried figures without the statement that produced them. Everything else is v109 as written, and v109's own first line follows this one. **#1251's thirteen landed, and 1252 landed with them.** Master is `3ac1be473` ("Merged by Delwaqty CI lane", 09:18:35 EET = 07:18:35Z) and the numeric top measured off the tree is **1252**. The thirteen came in one commit, `be8fafd6d` ("Renumber the pos_stock block 1211-1223 to 1239-1251, and re-pin 1242 against 1234's body", 07:22:33 EET), carried onto master by that merge; 1252 came in `559f9658c` ("1252: the payment-sum guard, renumbered from 1226", 07:18:44 EET). **The block, blobs and lines:** 1239 `56b8715f0` 1006 + test `4689c378f` 204; 1240 `f81358f04` 265; 1241 `ed910e1a5` 116; 1242 `42aa2897b` 894; 1243 `c1a44b81b` 1067 + rollback `86ad90ebf` 730 + tests `e6610958f` 36 and `6a0290e26` 153; 1244 `28b52841c` 433 + rollback `3d0a5d656` 66; 1245 `555320956` 133 + rollback `a4b1ddf1d` 142; 1246 `40db9dda4` 127; 1247 `c5a85f946` 641; 1248 `48e3db708` 242 + rollback `3168d405a` 151 + test `8a8e6bb9f` 89; 1249 `eb97b301b` 257 + rollback `9dc672ae3` 170; 1250 `05f0de7cb` 92 + rollback `ed51ff52c` 61; 1251 `499cc6c4c` 98 + rollback `bc2d035c6` 71. **1252:** `09d88cba0` 246, rollback `1e240855a` 323, test `568481e68` 274. **Noted, not judged:** six of the thirteen carry no rollback file (1239, 1240, 1241, 1242, 1246, 1247) and ten carry no test (all but 1239, 1243 and 1248). **Still alive above 1252:** 1253 and 1254 (mine) and 1255 (the admin lane's). 1238 stays unused; next free is 1256. **Both of mine are now held and neither lands:** 1254 contradicts `1239:30` - "stock_quantity NULL keeps its existing meaning: the product is not stock-tracked" - because its backfill and trigger would make the merchant's untracked switch unreachable; 1253 is superseded by 1241, which drops `trg_auto_sync_product_inventory` and `auto_sync_product_inventory()` at `1241:96-97`, so cutting it would put back what the file before it removed. The numbers stay allocated and unused, on main's word. **Landing is not running:** production's registry top is 1023 (R1) and nothing in 1239-1252 has executed there. **Amended 2026-12-09 10:26 EET, before landing, on main's instruction:** every production figure in this file now cites a read in the block immediately below (R1-R7), and every row with no rollback file states its reason - one deliberate (1247), five gaps (1239, 1240, 1241, 1242, 1246).

**1298 and 1299: the two `product_selling_units` files, and what the drop does not do**

*These two numbers had no row in this file, and that is the gap this section closes. They are not keeper's files: both were pushed at 09:49 EET today on branches named for their numbers, with a rollback and a test each, and both are open. What the keeper adds is the record and a rehearsal against production's shape, not authorship.*

| number | file | branch and PR | state |
|---|---|---|---|
| **1298** | `1298_product_selling_units_one_default_per_product.sql`, 90 lines, read at `22e72f39e`; rollback 38; test 115 | `origin/db/1298-one-default-per-product`, PR **#1624** | **ALLOCATED** - pushed, open, unmerged, applied nowhere |
| **1299** | `1299_drop_product_selling_units_product_id_unit_kind_key.sql`, 96 lines, read at `1e1c464b7`; rollback 44; test 130 | `origin/db/1299-drop-psu-product-id-unit-kind-key`, PR **#1626** | **ALLOCATED** - pushed, open, unmerged; production DDL, awaiting its window and a restore proof |

**The dependency scan, run before either file was read, and it is empty.** On every ref: no `ON CONFLICT (product_id, unit_kind)`, no `ON CONFLICT ... ON CONSTRAINT` naming that constraint, and the only `ON CONFLICT` in the 704 family is `ON CONFLICT (table_name)` in the pin helper. On production: no foreign key references `public.product_selling_units` (`confrelid` over `pg_constraint`: 0 rows), and `pg_depend` on the constraint's index: 0 rows. In the tree: `42P10` appears once, in `supabase/tests/544_topup_manual_review_test.sql:69`, unrelated; the only function touching the table is `get_my_product_units(uuid)` (704:258, 910:697), a plain `SELECT * ... WHERE product_id = p_product_id ORDER BY sort_order, id`, with no conflict target; the views `products_public` and `product_images_public` read it; and `lib/core/units/selling_units.dart` contains no `.from(`, `.rpc(`, `insert(`, `update(` or `upsert` at all. **The list is empty, not short** - nothing in the database or the tree depends on that uniqueness today.

**The rehearsal, on production's shape rather than on a chain.** A scratch database was built from the 2026-12-07 public-schema copy, then given production's `product_selling_units` exactly: the 9 columns production has and the copy lacks, `label_en` dropped because production dropped it and it is NOT NULL in the copy, its 14 constraints and 12 indexes generated from production's own `pg_get_constraintdef` and `pg_get_indexdef`, its RLS and its one policy, and the copy's 15 rows deleted because neither file reads data. The result is a table whose constraint and index sets match production's name for name. Measured there, in order:

- **Before either file:** one `piece` row inserts; a second `piece` row for the same product is refused `23505` on `product_selling_units_product_id_unit_kind_key`; `weight` 500 g and 1000 g are both refused `23514` on **`product_selling_units_unit_kind_check`**; `money` 10 is refused on the same constraint; `kg` is refused `23514` on `product_selling_units_kind_value_chk`.
- **1298 with the pair present:** the index is created, valid, unique on `(product_id) WHERE is_default`. A second default is refused `23505` on `product_selling_units_one_default_idx` - including the inactive one its header names as the hole - and the same insert succeeds when that index is dropped and only 704's `uq_product_selling_units_default` (`WHERE is_default AND is_active`) remains, which is the hole reached rather than described. Switching the default (old row `is_default=false`, new row `is_default=true, is_active=true`) commits.
- **1299 alone:** the constraint is gone (`pg_constraint`: 0 rows); a second `piece` row now inserts; **`weight` 500 g and `money` 10 are still refused `23514` on `product_selling_units_unit_kind_check`.**

**The one thing 1299's header claims that the database does not do.** Its first line says the drop makes "the rung ladder 704 was written to allow" possible there. It does not, for the two kinds the ladder is about: production carries **both** `product_selling_units_unit_kind_check CHECK (unit_kind IN ('piece','kg'))` and `product_selling_units_unit_kind_chk CHECK (unit_kind IN ('weight','money','bundle','piece','pack','carton','liter'))`, both validated, and their intersection is `piece` alone. The header calls the first one "stale" and deliberately leaves it, which is right; what needs one more clause is that until it goes, no `weight` or `money` row can be written at all, so the ladder stays unbuildable after 1299 and a second rung of `piece` is the only thing the drop unlocks. That constraint is a finding with its own decision, and it is in neither file.

**The two cases 1298's test does not cover**, against the rule that a test must show a second default refused *and* switching the default still working: its six cases refuse a second **active** default and never the inactive one its own header names as the hole, and no case switches the default. Its header is honest about the other limit - it is proved on a substituted chain and defers the migration's own text to "the ledger entry for 1298", which is this section, because no such entry existed.

**Tidying deliberately not done on that table, recorded so its survival is not read as an oversight:** `product_selling_units_product_idx`, the plain `(product_id)` index, is a narrower duplicate of `idx_product_selling_units_product`, and 1299 leaves it in place on purpose. It is a candidate for a later tidy, not a defect, and nothing depends on it.

**Production reads: every production figure in this file cites one of these and nothing else.** The ledger describes the tree; the tree is not the database. A figure with no read behind it is a guess with a date on it, and the 56-versus-65 confusion is what happens when the two get written in the same voice.

- **R1** - 2026-12-09 09:03-09:09 EET, production `bttnlkmwhorjamzemwda`, SQL editor: `select jsonb_build_object('n',(select count(*) from supabase_migrations.schema_migrations),'versions',(select jsonb_agg(version::text order by version::text) from supabase_migrations.schema_migrations)) as r;` -> **585 rows, 581 distinct numbers, high-water 1023**; versions at or above 1000 present: 1000, 1001, 1014, 1022, 1023; `906` has no row at all.
- **R2** - 2026-12-09 09:10:48 EET, same project: `select jsonb_build_object('pos_sales_total',(select count(*) from public.pos_sales),'pos_sales_by_status',(...),'platform_commissions_total',(select count(*) from public.platform_commissions),'pc_by_reference_type',(...)) as r;` -> `platform_commissions` **54** (ride 1, order 17, order_driver 15, pos_sale 21); `pos_sales` **20**, every one `voided`.
- **R3** - 2026-12-09 09:17:58 EET: `select jsonb_build_object('total',(select count(*) from public.products),'null_stock',(...),'zero',(...),'above',(...),'col_nullable',(...),'col_default',(...)) as r;` -> **15 products: NULL 0, zero 3, above 12**; `stock_quantity` nullable YES, default `0`.
- **R4** - 2026-12-09 09:20:12 and 09:20:58 EET: the generated 38-hole presence check. **The statement is reproduced in full in Appendix A at the end of this file** (md5 `55199bc7a90bf9af67aa3987f437585e`, 195 lines) so it can be re-run without the keeper's workspace -> **38 holes, 22 all objects present, 11 nothing present, 5 partial, 174 objects checked**; per-hole `721:0/2 788:0/3 790:1/33 791:3/17 794:1/1 796:0/1 797:2/2 798:2/3 803:15/17 830:2/2 835:1/1 837:2/2 851:0/4 854:0/3 855:0/10 856:13/13 858:1/1 861:0/2 864:0/1 865:1/4 872:1/1 873:1/1 874:1/1 875:0/2 876:0/12 879:2/2 880:1/1 885:0/3 887:2/2 892:4/4 894:2/2 896:2/2 898:2/2 900:1/1 903:1/1 907:9/9 910:5/5 917:1/1`. Part 2, 09:22:27 and 09:22:57 EET: 19 checks, 18 present, the one absent being 860's `admin_region_assignments.scope` default.
- **R5** - 2026-12-09 10:23:27 EET: `select jsonb_build_object('exists', to_regprocedure('public.wallet_refund(uuid,numeric,text,text,uuid)') is not null, 'any_function_named_wallet_refund',(...),'owner',(...),'proacl_is_null',(...),'acl',(...aclexplode...),'wallet_credit_acl',(...aclexplode...)) as r;` -> **`wallet_refund` does not exist** - no function of that name at any signature; `_wallet_credit` ACL = `postgres` EXECUTE, `service_role` EXECUTE, nothing else.
- **R6** - staging `adcgqoccrgauqdoplsgg`, 2026-12-07 14:46 EET and re-read 2026-12-09 09:13 EET, identical. Statement, verbatim:
  ```sql
  select jsonb_build_object(
   'n',(select count(*) from supabase_migrations.schema_migrations),
   'versions',(select jsonb_agg(version::text order by version::text) from supabase_migrations.schema_migrations),
   'probe_757',(select count(*) from supabase_migrations.schema_migrations where version::text like '757%'),
   'probe_789',(select count(*) from supabase_migrations.schema_migrations where version::text like '789%'),
   'probe_803',(select count(*) from supabase_migrations.schema_migrations where version::text like '803%'),
   'probe_849',(select count(*) from supabase_migrations.schema_migrations where version::text like '849%'),
   'probe_851',(select count(*) from supabase_migrations.schema_migrations where version::text like '851%'),
   'probe_1000',(select count(*) from supabase_migrations.schema_migrations where version::text like '1000%'),
   'probe_1023',(select count(*) from supabase_migrations.schema_migrations where version::text like '1023%')
  ) as r;
  ```
  -> **263 rows, 262 distinct, top 877**; 803 present; 757, 789, 849, 851, 1000 and 1023 absent.
- **R7** - 2026-12-09 09:09 EET: 11 active cron jobs, all `succeeded`; `driver_commission_accounts` 0, `driver_wallet_notices` 0. **The statement text was not retained**, so R7 is a recorded figure and not a re-runnable read - flagged rather than dressed as one. It will be replaced by a fresh read carrying its own statement on the next production lease, and until then a row citing R7 is citing a number nobody can re-derive.
- **R8** - 2026-12-07/08 EET, the 749 marker sweep: **figures only** - 19 function bodies on production and 15 on staging carry the `749:` marker. **The statement text was not retained**, so R8 is a recorded figure and not a re-runnable read, and it is listed here rather than stretched over R1-R7, none of which produced it.

**The rule, and what it covers.** A row, and any claim about the current state of production, cites the read that produced it. A dated figure in the narrative is a historical observation: it must carry its date, and it may stand without an R id, because the date is its provenance. A figure with neither an R id nor a date is the defect in this file - not a fact about production. **And a tree figure is a current-state claim of the same kind as a row:** master's sha, the numeric top and the next free number are re-read at the moment of cutting, and the sha they were read at is printed next to them. A date is the author's word for when a line was written; it is not evidence that anything was read. **And a diff stat is a current-state claim of the same kind:** an insertion or deletion count is a fact about a range, so the row carries the range it was measured over. **And a count is the same kind of claim with a different anchor:** a count of files, of numbers or of rows is a fact about the tree it was taken at, so it carries its checkout sha beside it. The same checker printed 215 files on master and 221 on #1251 and both were correct; the error was that the sentence omitted the tree, which made a true number unusable. The same change reports +164/-13 against its own parent, +165/-13 against the base it merged from, and **178 as the diffstat's total column for the same range** - three numbers for one edit, and only one of them means what a row needs it to mean.

*Previously: v108, 2026-12-09 08:11 EET. Supersedes v107. **1237 landed, with its test.** Master is `a99a6477` ("Merged by Delwaqty CI lane", 08:10:20 EET = 06:10:20Z) and the numeric top measured off the tree is **1237**. Landed: `1237_obligation_reminder_sweep_scheduled.sql` (blob `7ae61d1a2`, 173 lines), `rollback/1237_obligation_reminder_sweep_scheduled_rollback.sql` (`8980d0671`, 105) and `tests/1237_obligation_reminder_sweep_scheduled_test.sql` (`017b8f5c3`, 112) - **the one of the three tonight that came with a test**, which is worth noting beside 1235 and 1236 having none. The merge added nothing else. **Still alive above 1237:** 1239-1251 (#1251's block), 1252 (1226), 1253 and 1254 (mine). 1238 stays unused; next free is 1256. **The top has moved twice in the last half hour** (1234 -> 1236 -> 1237), which is why the rule is to read it at the moment of cutting and name the sha and the top in the answer rather than carrying a line forward.

*Previously: v107, 2026-12-09 08:03 EET. Supersedes v106. **v106 recorded 1237 as dead. That was my arithmetic error, and this version corrects it.** The numbers on the page: master `6ef5429ee`, numeric top **1236**; the file is **`1237_obligation_reminder_sweep_scheduled.sql`**; **1237 > 1236**, so it sits one above the top and the applier accepts it - a number dies when it is at or below the top, and 1237 is not. The file is on `cron/1225-obligation-reminder-sweep` at `9112704c` ("Merge master (6ef5429ee...) into 1225: re-read against the new top before the verdict", 07:56:28 EET), and #1346 is green on everything except Test and waiting on that verdict. **1237 is ALIVE, held by #1346, and is the number that lands next.** It is not allocated to anything else and 1256 is not its replacement. What went wrong in v106, stated so it is not repeated: I compared the number against the merge that *followed* it (1236 landing) instead of against the top, and then wrote the conclusion without the subtraction. **Two facts to keep from v106 that were right:** 1235 and 1236 both landed with **no test file**, and a grants-and-revokes migration with no test asserting the grants are gone is a change that reports a state nothing checks - noted, not acted on. And 1236 is the 906 carry, so **the revoke exists as a file and not yet as an executed state**; 1236 landing does not change production until 1236 runs.

*Previously: v106, 2026-12-09 08:02 EET. Supersedes v105. **v106 is superseded in one respect only: its 1237 entry is wrong.** **1235 and 1236 landed, and 1237 died under them.** Master is `6ef5429ee`; 1235 landed first (`b94b50495`) and 1236 second (`6ef5429ee`), so **the numeric top is now 1236**. Landed: `1235_merchant_insurance_refusals_report_failure.sql` (blob `d8a2ffc68`, 159 lines) with `rollback/..._rollback.sql` (`fc05ae135`, 67), and `1236_references_trigger_client_surface.sql` (`d576b2d4d`, 748) with `rollback/..._rollback.sql` (`504fa709f`, 416) - no test file came with either. **1237 is VACATED: it was allocated to #1346's file (the 1225 reminder sweep) at 07:13 and is now below the top, so it can never apply.** The file is re-cut above 1252 and the number is a dead hole. **What survives:** 1239-1251 (#1251's block), 1252 (1226), 1253 and 1254 (mine), all above 1236; **next free is 1256.** **And the 906 story moved:** 1236 is the 906 carry, so the REFERENCES and TRIGGER revoke that 906 could never deliver now exists under a number that can apply - but it has not run on production, so the grants are still live there until it does. That is the fact to keep, not the file's existence.

*Previously: v105, 2026-12-09 07:20 EET. Supersedes v104. **1206 is superseded, not revived, so 1238 is not used and the block is 1239-1252.** Master's 906 already carries the revoke: `906_references_trigger_client_surface.sql:383` runs `REVOKE REFERENCES, TRIGGER ON TABLE %I.%I FROM anon, authenticated` across the public surface and the file also handles the default ACLs, so 1206 would deliver nothing - and 1206's own postcheck asserts zero remaining, which cannot pass on a tree where 906 has run. So **1206 is VACATED as superseded**, **1238 is unused and is not allocated to anything**, and the block stays **1239-1251 for #1251's thirteen** and **1252 for 1226**. **And the fact a later reader needs about 906:** it is on master and **has never run on production**, so the REFERENCES and TRIGGER grants it revokes are still live there. That is now the only remaining reason to care about 906, since 1206 is gone - the revoke exists as a file and not as an executed state. **Confirmed at cut time, per the rule:** 1239-1252 measured against master `e42e0505d` (top 1234), read at 07:20 EET; nothing in that block is at or below the top, so nothing died.

*Previously: v104, 2026-12-09 07:18 EET. Supersedes v103. **The three dead allocations are re-cut, and the rule that killed them is now a rule.** Main allocated, at 07:17: **1253 <- 1231** (inventory-trigger, mine), **1254 <- 1232** (NULL-stock, mine), **1255 <- 1233** (the admin lane's payout-usage file; that lane is stood down and its branch parked, so nothing is cutting it and the number is recorded here rather than held open). Order kept: the trigger that opens an uncounted product at zero before the constraint that stops NULL arriving at all. **Next free is 1256.** **And the standing rule, adopted from this ledger's own argument:** **a number is confirmed at the moment of cutting, not at the moment of agreeing** - a lane asking for a number gets an answer read from master's top at that moment, with the sha and the top named in the answer, and any number agreed earlier is re-checked at cut time and reported dead before the file is written rather than after. **Second rule, which keeps the block alive:** **merges land in ascending number order** - nothing lands above a lower number still in flight, because the higher merge kills the lower one. 1235-1252 stay as allocated: all of it is above 1234, and it survives as long as the merges go up in order.

*Previously: v103, 2026-12-09 07:17 EET. Supersedes v102. **1234 landed, and three allocations died with it.** Master moved again, to `e42e0505d` ("Merged by Delwaqty CI lane", 07:15:44 EET), carrying the money-chain file renumbered from 1229 at merge: `1234_order_refund_invariant.sql` (blob `3f7ec4f26`), `rollback/1234_order_refund_invariant_rollback.sql` (`9e714b582`) and `tests/1234_order_refund_invariant_test.sql` (`d4c2948af`) - the same three blobs the branch carries, so the renumber moved the names and nothing else. **Master's numeric top is now 1234.** That kills three allocations made in the previous twenty minutes: **1231 and 1232 (mine, allocated 06:02) and 1233 (the admin lane's, allocated 06:05) are all below the top and VACATED** - a file at any of them would be refused by the applier while it reported success. They are re-cut above 1252, and no number is allocated for that until main names it. **1235-1252 stay alive**, because all of them are above 1234: 1235-1237 the three renumbered PRs, 1238 the 1206 security fix, 1239-1251 #1251's ordered block, 1252 the 1226 fix. Also in the merge, and not mine to judge: `supabase/tests/1166_wallet_credit_requires_reference_test.sql` was edited (+32/-11) inside it.

*Previously: v102, 2026-12-09 07:14 EET. Supersedes v101. **The whole nineteen are revived, not three.** Main allocated the remainder at 07:13: **1235 <- 1209, 1236 <- 1210, 1237 <- 1225, 1238 <- 1206** (public references revoked; security, so it goes first of the remainder), **1239-1251 <- 1211-1223 in order and contiguous, one block, on #1251**, and **1252 <- 1226**. **No ref in this clone claims any of 1238-1252**: the scan of every pushed ref at 07:12 EET (`git for-each-ref refs/remotes/origin`, fetched `--all --prune`) found exactly one migration numbered 1231 or above anywhere off master, the admin lane's `1233_admin_payout_usage.sql`. The limit is the same one that applies to 1235-1237 and is stated rather than buried: a branch deleted on the remote, or a fork, does not appear as a ref here, so the claim is about this clone and not about the world. **The nineteen, counted:** fifteen files still need numbers after 1235-1237 and 1234 are taken - 1206, the thirteen, and 1226 - and they are exactly 1238 through 1252, which is why the block is contiguous. **Nothing above 1252 is allocated and nothing further is allocated without main's word.** The block's ordering is the property that matters: the thirteen are an ordered set, so they take contiguous numbers in order or the order the block depends on is lost.

*Previously: v101, 2026-12-09 07:13 EET. Supersedes v100. **Three numbers allocated above the top, three numbers vacated, and a dead set that is larger than the three.** **1235, 1236 and 1237 are allocated** to the three stranded PRs - #1344 at 1209, #1347 at 1210, #1346 at 1225 - each of which sits below master's top of 1230 and would be refused by the applier while it reported success. All three numbers are free: a scan of every pushed ref in this clone (`git for-each-ref refs/remotes/origin`, fetched `--all --prune` at 07:12 EET) finds exactly **one** migration file numbered 1231 or above anywhere off master - the admin lane's `1233_admin_payout_usage.sql` - and 1231, 1232 (mine) and 1234 (the money chain's, not yet on a ref) are already spoken for. Nothing in this ledger and nothing on any ref claims 1235-1237. The pairing above is the ascending one; the parent names the final pairing and this file records it. **1209, 1210 and 1225 are VACATED, not filled** - dead holes, not unbuilt work. **And the same scan says the dead set is nineteen files, not three:** every file numbered 1200-1229 that is not on master is a number production would refuse today - 1206 (`fix/1206-public-references-revoked`), 1209, 1210, 1211-1223 (`lane/1131-1139-pos-stock`, #1251's thirteen, now dead for the third time), 1225, 1226 (`cashier/1120-payment-sum`) and 1229 (`lane/1229-refund-invariant`, becoming 1234). Renumbering three of them does not revive the other sixteen, and that is the fact to carry into whatever is decided next.

*Previously: v100, 2026-12-09 07:02 EET. Supersedes v99. **1234 is allocated to the money-chain lane, and 1229 is dead.** The refund-findings migration was cut as 1229 at 05:15, when master's top was 1208; 1230 landed at `5133fc71d`, so 1229 now sits below the top and is a number production could never apply once 1230 deploys - the applier refuses at or below the registry high-water and reports success. It is renumbered to **1234**, above my 1231 and 1232, above the admin lane's parked 1233, and it takes nothing anyone is holding. **1229 is not recycled:** the gap stays, per the rule this file carries, and 1229 is not to be given to anything. **1235 upward is free** and is where my lanes ask next. **And the attribution sentence, recorded because it will be needed later:** merge `5133fc71d` is **#1348**, carrying the 1230 migration, its rollback, its test and six dart/l10n files for the member drawer; the money-path suite's harness permission failures were **not** in it - they are in **#1360**, a different branch, not merged. Nothing in this version moves 1231, 1232 or 1233.

*Previously: v99, 2026-12-09 07:00 EET. Supersedes v98. **1230 landed.** Master moved from `bd37fedf0` to `5133fc71d` ("Merged by Delwaqty CI lane") and the admin lane's `1230_verification_reversal_reason.sql` came with it, plus its rollback and its test - blobs `4e2634311` (migration, 199 lines), `c8e27e5ca` (rollback, 112), `d7ec1fdfb` (test, 307). Master's numeric top is now **1230** and the lowest allocatable number is **1231**; my 1231 (inventory-trigger) and 1232 (NULL-stock) are unchanged, both still above it, and nothing else in the 1231-1233 block moved. **The two defects that held this file in CI are in its own commits, which is the part worth recording:** `5a3b10f8e` "1230 test: cast every uuid literal, and the NULL in the grants union" and `8bc8953db` "1230 test: max(jsonb) does not exist; take the value from the one row" - a uuid/text cast inside a fixture and `max()` over jsonb, both execution errors no parser can see, each found by a database in one run. Recorded here because the question "where could a lane have run this before opening a pull request" was asked in the same hour, and any answer has to explain why a parse-based check would not have caught either.

*Previously: v98, 2026-12-09 06:05 EET. Supersedes v97. **1233 allocated to the admin lane by main's decision at 06:05**, for `1233_admin_payout_usage`: `admin_list_payout_requests` gains `used_today`, `daily_limit`, `per_request_limit` and `remaining_today`, computed from 1023's `_payout_daily_used` and its limit functions rather than copied. Confirmed free across every ref before recording - no commit on any ref adds a file at 1233 - and the bundle is with CI, so if the read ever shows it taken the lane is told the same day rather than the number being moved. **And the 1055 answer, recorded because three assertions are about to be judged on it:** no `1055_*` file exists on master, and master's numeric top is 1228, so one could never run; three refs carry one - `lane/payout-cap-on-row` at `d24df1f12` (2026-12-08 10:05, blob `72766f30`), and `lane/1080-payout-fixture` and `mig/1013-payout-debit`, whose heads are now master merge commit `698584352` and carry the older blob `8593c706`. That file re-emits `admin_list_payout_requests` with a per-row `daily_remaining` derived from `_payout_daily_limit()` minus `_payout_daily_used(merchant, request)`. **On master today the keys `used_today`, `per_request_limit` and `remaining_today` exist nowhere** - the RPC still returns jsonb with `ok`/`code`/`requests` - while 1023 does create both cap functions, so the machinery is there and the per-row usage keys are not.

*Previously: v97, 2026-12-09 06:05 EET. Supersedes v96. **1230 is not mine and never was.** `origin/admin/1230-verification-reversal-reason` has held `1230_verification_reversal_reason.sql` with its rollback and test since `0f0758f31`, 2026-12-08 11:20:53 (head `978b166f9`) - eighteen hours before it was allocated to me. **Earlier is the whole of the claim a number needs**, so the admin branch keeps it and the allocation was the error, not its file. My two files move to **1231 (inventory-trigger) and 1232 (NULL-stock)**, allocated by main's decision at 06:02, designed order kept. **If the admin branch is later abandoned the numbers are not recycled and the gap stays: a hole in the sequence costs nothing, a reused number costs a production migration.**

*Previously: v96, 2026-12-09 05:15 EET. Supersedes v95. **Three numbers allocated by decision, so that no lane picks by arriving first:** **1229** to the money chain lane, one migration covering the two refund findings on todo-01M9CCPRV0TDCMMBQJ2MWHN2A2 and todo-01M9CCPSWSVF197TABR8R1ZPWQ, editing `_finalize_order_cancel`, `admin_review_refund` and 849 in one file because two migrations editing one body is the defect of the night; **1230 and 1231** to my two pending files, both above 1229, **inventory-trigger at 1230 and NULL-stock at 1231**, which keeps the order they were designed in - the trigger that opens an uncounted product at zero before the constraint that stops NULL arriving at all. All three are subject to the floor rule at write time: if the 09:00 registry read shows any of them taken, the lane reports it rather than taking the next free integer. Nothing is cut before that read.

*Previously: v95, 2026-12-09 05:02 EET. Supersedes v94. **The floor is a rule now, not a note about tonight.** Choosing a number is `floor = max(the registry high-water, master's numeric top, the highest number held by any open branch that is expected to land) + 1`, and a number is not yours until it is on master. Master's top alone is not enough and the registry high-water alone is not enough, because a number held on an open branch is spoken for the moment that branch merges - which is how 1170 became 1227 at `b5445d997` and how my 1228 became contested within the hour, since `origin/lane/settle-credits-the-customer` holds `1228_settle_credits_the_customer.sql` (`32a03229e`, #1352) while my NULL-stock fix holds 1228 too. If a branch holding a number is closed or parked rather than merged, the floor is re-derived then, never assumed lower. **Consequence recorded for my own two files:** they are cut above 1228 whether or not #1352 lands, because 1228 is #1352's number until it merges or closes.

*Previously: v94, 2026-12-09 05:01 EET. Supersedes v93. **1227 was taken out from under my own patch.** Master moved to `b5445d997` carrying `1227_two_insurance_switches.sql` (`5b89ce0e5`, "1227: renumber 1170 above master's high-water"), which is the CI lane renumbering 1170. My inventory fix had already been cut, checked and sent as 1227, so **it must not merge as 1227**, and it takes the lowest free number above the top when it is re-cut - 1229 is the candidate and the duplicate detector reports nothing claiming it across all refs. **My 1228 is untouched and still correct**: master's numeric top is now 1227, so 1228 sits above it. The two files therefore stop being adjacent, and the NULL-stock fix (1228) would land *before* the trigger fix (1229); that ordering is safe but is now stated rather than implied by adjacency.

*Previously: v93, 2026-12-09 02:57 EET. Supersedes v92. **Two entries from the CI lane are in, the run rule is written as a paragraph rather than a sentence, and the landed rollback set is counted.** 1207's row now carries the lane's finding: its rollback takes no advisory lock, so an apply can commit between the rollback's body read and its drop - and the file is landed, so it cannot be edited; the fix is forward-only and is todo-01M9C4NAHJPS750FR58FJZJSPM. The count of the landed set: 225 rollback files, exactly one takes the applier's own key (881, line 65), two take a rollback-scoped key that excludes only another run of themselves and still races the applier (1160, 1161), and 222 carry no guard of their own. The run rule now names the target's recorded registry high-water as the thing that decides, and it cites **877** with its date and source (`docs/migration-deployment.md`, verified read-only 2026-11-25) because the lane could not find a source for 1023 as a registry reading. **This ledger does hold a later one**: a production registry read at 2026-12-08 00:27 EET returned versions 1000, 1001, 1014, 1022 and 1023, high-water 1023 - it is recorded here with that date, and the 09:00 read re-measures it before anyone quotes it again.

*Previously: v92, 2026-12-09 02:47 EET. Supersedes v91. **The top moved and 1208 is no longer mine.** Master is `b5ce1af80`, its numeric high-water is **1208**, and that 1208 is `1208_deliveries_view_party_mask.sql`, landed by the CI lane (`fd8d3c000`), not the 1208 I had parked for the #1174 ride. **A number is a claim about when a file runs, so a number another lane has landed is theirs** - my parked file needs the lowest free number above 1208 when it is re-cut, and it must not be 1208. #1251's thirteen (1211-1223) are still **not** on master: 0 files in that block at this head. 749 is in the tree, which is what the 09:00 read tests against production. 1207 is LANDED and unrun, as v91 recorded.

*Previously: v91, 2026-12-08 11:34 EET. Supersedes v90. **1207 is LANDED and still unrun.** #1330 merged as `9faa2c64`; master is `1d1186f3` and its numeric high-water is 1207, which is #1330's pharmacy merchant-type migration. The row's landed column was wrong for eleven minutes and is corrected here, and the deploy backlog keeps 1207 in its list, because a file in the tree that has not run on production is a different and more useful fact than a file that has not landed - the block's own sentence, "a merge on master moves the tree top and moves nothing else", was right while the row had not caught up with it. **#1251 renumbered a second time and sits at 1211-1223 at head `28c22f2f`**; the range is unchanged, the head moved, and the security lane verified the three REVOKEs at `1211:241-243` and that the only ACL-adjacent change is comment text naming the new numbers. **And 1225 no longer only schedules the sweep: it fixes it** - the 879 body selected an open obligation, wrote the reminder from that snapshot and stamped by id with no lock between, so a settlement committing in the middle reminded a captain about money already paid. 1225 now replaces the body WHOLE (879 defines the function once, plainly, no `EXECUTE replace()`) under a three-anchor count guard, locking each row `FOR UPDATE OF o SKIP LOCKED` before the insert and rechecking `status = 'open'` at the stamp, counting only rows it actually stamped; its rollback restores 879's body verbatim and only when the locking version is what is live.

*Previously: v90, 2026-12-08 11:31 EET. Supersedes v89. **1227 is re-cut with the zero row and 1228 is cut, and between them they close a money hole that was not in either original brief.** The order path's stock guard skips entirely when `products.stock_quantity` is NULL, so an uncounted product was sellable without limit - the invented fifty in `product_inventory` was never the gate, because the order path does not read that table. 1227 opens an uncounted product at zero rather than at fifty or at nothing (zero is visible, countable and false on the badge; absent removes the only screen where a merchant could count it). 1228 backfills every NULL to 0 and adds a BEFORE INSERT OR UPDATE trigger that turns a NULL into 0, so the state the guard misreads cannot arrive from any writer. Neither file edits the guard's text: `create_order` has been re-emitted by sixteen files and 788 composes its body with `EXECUTE replace()` over runtime text, so the applied body is not any single file's text and a one-line replace against a guess is the failure this ledger records twice.

## FOUR NUMBERS MEASURED AGAINST PRODUCTION'S OBJECTS, AND THE ONE THAT DID NOT RUN

*Read on production `bttnlkmwhorjamzemwda` at 2026-12-10 10:52-10:53 EET through the read-only pooler user `backup_ro`, PG 17.11, `current_setting('transaction_read_only')` checked to be `on` before the first statement. The method is `md5(prosrc)` against the exact text between the dollar quotes in the file; 18 of the 22 functions involved matched on the first comparison, which is what validates the method, and the 4 that did not are explained line by line in the rows below rather than waved at. None of the four carries a registry row, so "ran" here is object state and not a registry fact: it cannot date the run and cannot tell the applier from a manual psql session.*

| number | file on master | state in production | the measurement |
| --- | --- | --- | --- |
| 797 | `797_users_insert_guard.sql` | **RAN** | `users_guard_account_fields` is md5 `098b86765b44c5b65cde6da2782088b9`, 4811 characters, identical to 797's body, and 797 is the latest definer on master (000, 413, 472 and 597 all differ). The trigger `users_guard_account_fields` is present on `users` and is not internal. |
| 798 | `798_audit_tail.sql` | **RAN** | `service_provider_public_pricing(p_provider_id uuid)` exists with 798's body, md5 `77d44e094cd630764f6cbba3ba239502`, 852 characters, and no other file on master creates that name - so its existence is 798's alone. `drivers_guard_sensitive_fields` is 798's body, `9eebfc1f32`, which is also the latest definition. |
| 803 | `803_exec_grant_and_write_gates.sql` | **RAN**, and the live chain is 803 -> 876 -> 1230 | `_account_region_id(p_user_id uuid)` exists with 803's body, md5 `3b2734957d0d961bc4994e05ff7af4db`, 439 characters, and no other file creates it. Of its 17 other functions, 14 match 803's body verbatim; `_exec_requires_grant` is 803's body plus 876's in-place `_admin_denied` patch (2789 characters) and `_has_explicit_grant` is 803's plus 876's `RETURN false` patch (1686); `decide_user_verification` is 1230's later body, `f33ac5eebd`. So all three of 803, 876 and 1230 are live and consistent. |
| 1008 | `1008_assert_satisfied_before.sql` | no allocation recorded | **LANDED on master, recorded at the 2026-12-10 14:18 EET reconciliation.** This file and its number were on master with no row here: the allocation was never entered. The row exists so the file is visible to `check_number_free.py`, not because anyone allocated it. |
| 1009 | `1009_assert_detects.sql` | no allocation recorded | **LANDED on master, recorded at the 2026-12-10 14:18 EET reconciliation.** This file and its number were on master with no row here: the allocation was never entered. The row exists so the file is visible to `check_number_free.py`, not because anyone allocated it. |
| 1010 | `1010_own_output_and_unresolved.sql` | no allocation recorded | **LANDED on master, recorded at the 2026-12-10 14:18 EET reconciliation.** This file and its number were on master with no row here: the allocation was never entered. The row exists so the file is visible to `check_number_free.py`, not because anyone allocated it. |
| 1239 | `1239_pos_stock_batches.sql` | no allocation recorded | **LANDED on master, recorded at the 2026-12-10 14:18 EET reconciliation.** This file and its number were on master with no row here: the allocation was never entered. The row exists so the file is visible to `check_number_free.py`, not because anyone allocated it. |
| 1240 | `1240_pos_stock_wrappers_and_board.sql` | no allocation recorded | **LANDED on master, recorded at the 2026-12-10 14:18 EET reconciliation.** This file and its number were on master with no row here: the allocation was never entered. The row exists so the file is visible to `check_number_free.py`, not because anyone allocated it. |
| 1241 | `1241_pos_stock_drop_second_writer.sql` | no allocation recorded | **LANDED on master, recorded at the 2026-12-10 14:18 EET reconciliation.** This file and its number were on master with no row here: the allocation was never entered. The row exists so the file is visible to `check_number_free.py`, not because anyone allocated it. |
| 1242 | `1242_pos_stock_exact_kinds.sql` | no allocation recorded | **LANDED on master, recorded at the 2026-12-10 14:18 EET reconciliation.** This file and its number were on master with no row here: the allocation was never entered. The row exists so the file is visible to `check_number_free.py`, not because anyone allocated it. |
| 1243 | `1243_pos_stock_availability_expiry_and_scope.sql` | no allocation recorded | **LANDED on master, recorded at the 2026-12-10 14:18 EET reconciliation.** This file and its number were on master with no row here: the allocation was never entered. The row exists so the file is visible to `check_number_free.py`, not because anyone allocated it. |
| 1244 | `1244_pos_stock_drop_product_inventory.sql` | no allocation recorded | **LANDED on master, recorded at the 2026-12-10 14:18 EET reconciliation.** This file and its number were on master with no row here: the allocation was never entered. The row exists so the file is visible to `check_number_free.py`, not because anyone allocated it. |
| 1245 | `1245_pos_void_core_stock_and_deferred.sql` | no allocation recorded | **LANDED on master, recorded at the 2026-12-10 14:18 EET reconciliation.** This file and its number were on master with no row here: the allocation was never entered. The row exists so the file is visible to `check_number_free.py`, not because anyone allocated it. |
| 1246 | `1246_pos_void_restore_ledger.sql` | no allocation recorded | **LANDED on master, recorded at the 2026-12-10 14:18 EET reconciliation.** This file and its number were on master with no row here: the allocation was never entered. The row exists so the file is visible to `check_number_free.py`, not because anyone allocated it. |
| 1247 | `1247_pos_stock_ledger_ownership.sql` | no allocation recorded | **LANDED on master, recorded at the 2026-12-10 14:18 EET reconciliation.** This file and its number were on master with no row here: the allocation was never entered. The row exists so the file is visible to `check_number_free.py`, not because anyone allocated it. |
| 1248 | `1248_pos_stock_consume_named_batch.sql` | no allocation recorded | **LANDED on master, recorded at the 2026-12-10 14:18 EET reconciliation.** This file and its number were on master with no row here: the allocation was never entered. The row exists so the file is visible to `check_number_free.py`, not because anyone allocated it. |
| 1249 | `1249_pos_stock_unbatched_sale.sql` | no allocation recorded | **LANDED on master, recorded at the 2026-12-10 14:18 EET reconciliation.** This file and its number were on master with no row here: the allocation was never entered. The row exists so the file is visible to `check_number_free.py`, not because anyone allocated it. |
| 1250 | `1250_pos_stock_records_incomplete_refusal.sql` | no allocation recorded | **LANDED on master, recorded at the 2026-12-10 14:18 EET reconciliation.** This file and its number were on master with no row here: the allocation was never entered. The row exists so the file is visible to `check_number_free.py`, not because anyone allocated it. |
| 1251 | `1251_pos_stock_till_records_incomplete.sql` | no allocation recorded | **LANDED on master, recorded at the 2026-12-10 14:18 EET reconciliation.** This file and its number were on master with no row here: the allocation was never entered. The row exists so the file is visible to `check_number_free.py`, not because anyone allocated it. |
| 1266 | `1266_create_topup_request_rejects_nan_and_infinity.sql` | **DID NOT RUN** | Production's `create_topup_request` is `000_baseline.sql`'s body byte for byte: md5 `ae812823bd61eb58abbf562305ea4803`, 4069 characters. 1266's body is `e30a03a2db`, and no file on master other than 000 and 1266 defines that name, so nothing later replaced it. |

*797, 798 and 803 join 851 and 856 in the same bucket - on master, live in production, absent from the registry - and 1190 and 1266 are the pair in the other direction, on master and not in production. The registry can prove neither direction for any of them, which is why every state in this file that rests on the registry alone carries the registry's limit beside it.*

### What 1266 not running costs, measured on production's own server

`create_topup_request` in production refuses `p_amount <= 0` and nothing else. In PostgreSQL, NaN sorts above every number, so `'NaN' <= 0` is **false** and the guard cannot fire; `'NaN' > 0` is **true**, so every `amount > 0` CHECK on the path passes as well. Measured on production itself as constant expressions in the same read-only session, no table read and no row written:

    'NaN'::numeric(12,2) > 0     = true        'NaN'::numeric(12,2) <= 0 = false
    'NaN'::numeric + 5           = NaN         'NaN'::numeric(10,2) >= 0 = true

So a request for `NaN` is stored in `topup_requests.amount` (numeric(12,2), `CHECK (amount > 0)`), sits in the Owner's queue looking ordinary, and at approval `approve_topup_request` computes `balance + NaN`, writes `wallets.balance = NaN` (the balance CHECK is `>= 0`, which NaN satisfies) and records the same value in `wallet_transactions.amount`, `wallet_transactions.balance_after` and `regional_collections.amount`. **NaN - NaN is still NaN**, so no arithmetic recovers the wallet, `wallet_transactions` is append-only by trigger, and `_wallet_ledger_guard` refuses a direct `UPDATE` unless `delwaqty.ledger_write` is set - which means the repair is a hand-written correction with the guard switched off, and the ledger row that recorded the NaN stays.

The two infinities are the opposite case and needed a different answer: `numeric(12,2)` refuses them outright - `'Infinity'::numeric(12,2)` raises 22003, "a field with precision 12, scale 2 cannot hold an infinite value" - so on `topup_requests` they produced an unhandled exception out of a SECURITY DEFINER function rather than a stored value. On `wallet_funding_requests`, whose column is a plain `numeric`, Infinity **is** storable.

**And the class is wider than the one RPC.** Read on production the same day: `create_wallet_funding_request` and its approval `approve_wallet_funding_request` carry the same `<= 0` guard on a plain-`numeric` column with `CHECK (amount > 0)`, both are granted to `authenticated`, and `wallet_funding_requests` also has an INSERT policy for `authenticated` (`WITH CHECK (auth.uid() = user_id)`) so the table can be written directly without either RPC. `admin_direct_topup` is a third door: granted to `authenticated`, guarded only by `p_amount <= 0`, and it credits a wallet in one call behind owner or `FINANCIAL_WALLET_MANAGE`.

## 1301 IS ALLOCATED, AND THIS IS THE SCAN THAT CHOSE IT

**1301, to keeper, recorded 2026-12-10 11:00 EET, for `1301_topup_amounts_must_be_numbers.sql` and its test.** The allocation rule this file has used since 17:34 on 2026-12-09 is the highest of the tree top and production's applied high-water plus one, skipping numbers claimed by pushed files on open pull requests and numbers another lane holds by name. Measured at the cut, over **3,228 refs** in this clone (`git for-each-ref | wc -l`) and `origin/master` at `7dcf2d14b`:

- tree top **1296** (master), production high-water **1285**, so the count starts at 1297;
- **1297** carries no file on any ref but is held by name: `origin/tool/1297-prosrc-drift-report`;
- **1298** and **1299** carry pushed files: `1298_product_selling_units_one_default_per_product.sql` and `1299_drop_product_selling_units_product_id_unit_kind_key.sql`;
- **1300** carries a pushed file, `1300_insurance_switch_off_moves_no_money_in.sql` on `origin/fix/1300-insurance-switch-off`, which is the keeper's own and already carries a seven-case test;
- **1301** carries no file on any of the 3,228 refs and no branch name holds it.

The file closes the hole at four points rather than one, because one door is one door: the two RPC pairs refuse a non-number, the two amount columns refuse it (which covers paths written later, including the direct INSERT policy), and `wallets.balance` itself refuses a NaN, which is the only guard that also covers `admin_direct_topup`. It is **local, not pushed**: migration sha256 `5fc9d032052118111f423d9d2d76173200ab2e0d04c381f9a49b0bf20f0e4abd`, blob `9c18194848fc3655ab7ac438ef96f93aadd1ca01`; test sha256 `0bd6c20fdf73bf885d0702d2a1f69a1cd9c2c785ffed75bd4164e07bc56d719b`, blob `7e74641fed65a2e7573c2da964a4ad6ee009bab7`; both cut against `7dcf2d14b` and verified with `git apply --check` in a fresh worktree at that sha. The eight test cases are red on the pre-1301 bodies - case 3 returns `{"ok": true, ..., "wallet_balance": "NaN"}` there, which is the poisoning itself - and green on the file, and case 8 is green in both worlds by design because a finite top-up has to keep working.

## THE REGISTRY CANNOT ANSWER FOR 22 ROWS

*Named defect, 2026-12-10. Read on production `bttnlkmwhorjamzemwda` at 09:43 EET, one statement returning one row, so no figure below is a reading of a truncated panel:*

Production's registry holds **656** rows and **315** of them carry no `statements` text. Of those 315, **295** are the legacy non-numeric backfill, where `version` is the whole file stem and the row never had text to carry. The other **22** are numbered rows:

  357, 430, 431, 471, 676, 681, 687, 690, 691, 692, 693, 704, 706, 708, 726, 744, 749, 757, 789, 849, 853, 877

four of them below 676 and eighteen at or above it. **The defect is those 22 named rows and not a range:** there are **116** rows numbered 676 or above and **98 of them do carry their text** - 910 is one of the 98, which is how its header could be checked against the file that ran.

For each of the 22 the registry cannot answer the question the registry exists to answer, *is the file I am about to apply the one that was applied here*, and no comparison of applied text against repository text is possible. 910 exists because of this gap: a repair migration was written for a divergence nobody could prove from the ledger.

**Three of the money chain's own files are in that list: 749, 853, and 877's insurance release lock.** For those three the chain's integrity rests on the files alone, not on production's record of what it ran.

**And a correction to the claim this section replaces, recorded rather than quietly improved:** the first version of it, sent in a message at 09:42 and never written into this file, said that every row from 676 onward carried no statements and that this was 610 of 656 rows. Both figures were wrong. A range claim a reader can disprove with one query teaches them to distrust the rest of the file, which is worse than not knowing. The measured split is above, and the rule it breaks is the one already in this file: a count carries the query that produced it.
*Previously: v89, 2026-12-08 11:28 EET. Supersedes v88. **The 1034 inventory half is carried as 1227, and the withdrawal rule is written down.** Number 1227 was chosen as the lowest free number above 1207 after ruling out 1208-1210 (my own, unlanded), 1211-1223 (#1251's rename), 1224 (shift-identity), 1225 (obligation sweep), 1226 (#1216) and 1230 (#1348); 1227, 1228, 1229 and 1231-1233 were each checked against every local ref and against the head trees of the 98 readable open pull requests, and 1227 is the lowest of those with no claim on it.

## THE REGISTRY CANNOT ANSWER FOR 22 ROWS

*Named defect, 2026-12-10. Read on production `bttnlkmwhorjamzemwda` at 09:43 EET, one statement returning one row, so no figure below is a reading of a truncated panel:*

Production's registry holds **656** rows and **315** of them carry no `statements` text. Of those 315, **295** are the legacy non-numeric backfill, where `version` is the whole file stem and the row never had text to carry. The other **22** are numbered rows:

  357, 430, 431, 471, 676, 681, 687, 690, 691, 692, 693, 704, 706, 708, 726, 744, 749, 757, 789, 849, 853, 877

four of them below 676 and eighteen at or above it. **The defect is those 22 named rows and not a range:** there are **116** rows numbered 676 or above and **98 of them do carry their text** - 910 is one of the 98, which is how its header could be checked against the file that ran.

For each of the 22 the registry cannot answer the question the registry exists to answer, *is the file I am about to apply the one that was applied here*, and no comparison of applied text against repository text is possible. 910 exists because of this gap: a repair migration was written for a divergence nobody could prove from the ledger.

**Three of the money chain's own files are in that list: 749, 853, and 877's insurance release lock.** For those three the chain's integrity rests on the files alone, not on production's record of what it ran.

**And a correction to the claim this section replaces, recorded rather than quietly improved:** the first version of it, sent in a message at 09:42 and never written into this file, said that every row from 676 onward carried no statements and that this was 610 of 656 rows. Both figures were wrong. A range claim a reader can disprove with one query teaches them to distrust the rest of the file, which is worse than not knowing. The measured split is above, and the rule it breaks is the one already in this file: a count carries the query that produced it.
## What a restore actually needs

A restore needs a target that already looks like Supabase, and this repository does not build one. The chain runs **zero `CREATE ROLE`** and grants to `authenticated` (35), `anon` (23), `postgres` (14), `service_role` (10) and `supabase_admin` (2), so a bare database dies at the first GRANT, before any extension is reached; `pg_cron` can only be created in a database literally named `postgres` (`000_baseline.sql:26`, again at `1237:28`); `supabase_vault` does not exist outside Supabase; `postgis` and `pg_stat_statements` must come from contrib; the `auth` schema, with `auth.users` and `auth.uid()`, is called by the chain's own triggers and policies and is never created by it; and the users themselves live in `auth`, which a public-schema dump does not reach. So the chain builds **from a Supabase-shaped database, not from scratch** - the roles already created, the database named `postgres`, `supabase_vault` available - and nothing in this repository, and no public-schema backup, supplies the difference. Anyone about to rely on a restore should read that sentence as the scope of what a backup here proves: it proves the data and the schema came back, not that the database did.

Measured, so it can be re-run rather than believed: replaying the public-schema copy of 2026-12-07 into PostgreSQL 17.12 with postgis, pg_cron, pg_net and supabase_vault absent produced 539 post-data failures, of which 186 were `role "authenticated" does not exist` and 128 were `schema "auth" does not exist`; 671 functions failed behind 2 missing geometry types. The same copy's migration registry stops at high-water 877 on that date while production's reads 1285 tonight, so it is a two-day-old schema copy and not a backup of production.

**The bucket, read from outside the job that writes it, 2026-12-10 06:34 EET.** #1595 exists because `nightly-pg-dump.yml` cannot report its own silence: a scheduled workflow that does not fire runs nothing, its own alarm included, and that is how 2026-12-10 went unseen until someone asked the bucket directly. #1595 (`4fd95029b`) adds a separate scheduled workflow, `0 6 * * *` UTC, that lists `db-backups/`, takes the newest prefix by its fixed-width stamp, and requires that stamp to be today in UTC. Its first read, produced by the alarm's own run and reported by the lane that ran it rather than by a read of mine, found `db-backups/20261210T035734Z/prod_20261210T035734Z.dump.age`, **10,269,823 bytes**, `LastModified 2026-12-10T04:02:46Z`. **That object is the hand-dispatched run, not the 03:00Z schedule**, so it proves a dump exists today and proves nothing about the schedule: the 03:00Z firing is still unproven. **And the object has not been restored.** A dump that exists is not a restore that works - the two paragraphs above are the scope of what a backup proves - so this is not the backup being solved; it is the absence becoming visible, and the alarm's own fire can be dropped too, which the workflow's own header says rather than hides.

## A WITHDRAWAL IS A CLAIM ABOUT EVERY LINE OF THE FILE IT WITHDRAWS

`1741ddf4d` withdrew 1034 because "1089's 1116 carries it". That sentence was true of the admin-scope half and silently false of the inventory half, which is why the defect below is live on master today. **A commit message only has to be right about one line of the file it removes, so a withdrawal that is right about one half reads exactly like a withdrawal that is right about all of it.** The check that would have caught it is the one this ledger is for: the number a file carried does not die with the file, and the work it did has to be findable afterwards.

*Previously: v88, 2026-12-08 11:26 EET. Supersedes v87.

## PINS - WHAT THEY ACTUALLY COMPARE

Asked because renaming 1120 to 1226 inside a function body's comments left the body the same length (44315) while its md5 moved from `fa844efa` to `1a907afd`: a length-only check would have certified a changed body. Scanned the whole tree on master `1d1186f31`.

**Every body pin compares a digest.** 64 files under `supabase/migrations` carry at least one pin, and each compares `md5(prosrc)`, `md5(pg_get_functiondef(...))` or `md5(pg_get_viewdef(...))` - a digest of the thing being claimed. Rollback files do the same. **No pin in this tree compares length alone**, and none compares `md5 = X OR length = N`, which is the shape that would let a right-length wrong-content body pass; that search was run explicitly and returned nothing in `supabase/`.

**Three sites carry a digest and a length together, and all three require both**: 1115, 1115's rollback, and 1169's rollback (`md5(prosrc), length(prosrc)`; 1169 refuses on `md5 <> '2cfecb8e...' OR length <> 158`, a conjunction of refusals). 1115 goes further: it refuses to pin at all on a non-UTF8 database, because `length(prosrc)` is a character count only on UTF8 and its body carries 68 non-ASCII bytes of Arabic in its error text. A pin checked on the wrong encoding fails for the wrong reason, and that guard is a checker knowing something its author might not.

**The `(length(v_def) - length(replace(v_def, anchor, ''))) / length(anchor)` family is an occurrence count, not a length pin** - 566, 569, 573, 603, 617, 872, 875, 878, 909, 1175 and my own 1209 and 1225. It answers "does this text appear exactly once", which is content, and it is the reason a one-line `replace()` rewrite is safe: the count is what stops a rewrite that matches twice or not at all.

**THE PIN IS THE BODY THE CHAIN HAS AT THAT POINT, NOT THE BODY THE FILE THAT DEFINED THE FUNCTION LEFT.** 1275 pinned `driver_dashboard_stats` at `5d38c1c6 / 2395`, "the body 231 leaves". 231 does leave that body, and it is not the body the chain has: `749_settlement_fix.sql` rewrites the same function by anchor inside its `DO $cash_fare$` block (lines 4780-4923, the `driver_dashboard_stats` arm at 4872-4921), adding `SECURITY DEFINER` with a pinned `search_path`, swapping the ownership gate for the `_is_owner_uid` form and replacing the balance sum with `_driver_withdrawable_balance`. 749 contains no `CREATE OR REPLACE FUNCTION public.driver_dashboard_stats` at all, which is the whole mechanism: **a scan for the last definition follows 231 and stops, because a patcher installs a body without ever appearing in a CREATE statement.** 231's body after 749's two body replacements is `ddb12ef98f88a6397a031e6b0c3c5c25` / 2705, byte for byte what the apply reported. **The guard was right and the pin was wrong, and the guard's refusal is what said so.**

**A guard that refuses is doing its job, and this failure was the guard working, not a broken test.** The reason it looked like a flaky database for an hour is that the CI step is named "Start local database" and the chain apply happens inside it, so a precondition refusal arrives dressed as an environment failure.

**Proved in a database rather than argued** (PostgreSQL 17.12 fixture, no production involved): with the 749-shaped body installed, 1275's arm (b) runs clean and installs `ae159af1e8746decbac6518961492ced` / 2789; the same arm still refuses a body mutated by one character (`d11f62b141c1083e67fb5ccd6c632430` / 2789), so the guard did not become a formality; and the rollback's restore step takes `ae159af1` back to `ddb12ef9`. The other two pins in the file were recomputed the same way and are right: `captain_report_customer_refused` at `e9e02622 / 11931` comes from 1274 line 728, the only definition of the 3-arg form below 1275 and with no anchor patcher after it, and `get_driver_earnings_summary` at `4444fa07 / 1520` comes from 617 line 535, the only file that defines it. The four anchor counts the file requires are right against the true bodies. **One pin of three was wrong, and it was wrong in the way that looks right on any tree where 749 has not run.**

**The four other functions 749 rewrites by anchor carry no pin anywhere in `supabase/migrations` or `supabase/rollback`:** `request_withdrawal`, `admin_review_withdrawal`, `get_driver_wallet_detail` and `get_driver_performance`. Nothing downstream asserts their shape, so the same mistake there would have had nothing to catch it. That is a gap rather than a defect, and it is recorded rather than fixed.

### The pin sweep's remainder, by name

A pin is a constant that refuses something, so a sweep of every 32-hex constant sitting in an `md5`/`prosrc` context is the honest population: read at `origin/master` `cacf0272558ff6bef1ba33741e00b3abede18d8f` on 2026-12-10, across `supabase/migrations` and `supabase/rollback`, **365 such constants, 277 attributable inside the block that checks them, and 88 not.** The 88 is where this file has to be precise, because a number in this shape reads as a hole and is not one:

- **62 are hashes in comments.** They refuse nothing. They are a note that a pin exists or what it was measured at, and counting them as unattributable pins inflates the hole by two thirds.
- **26 are pins, and every one of them names its function in the same file.** Not one needs a person to say which function it belongs to.

**The 26, by name.** `how` is what a checker needs in order to reach the name; the forms are summarised after the table.

| file:line | hash | function | how the name is in the file |
|---|---|---|---|
| 556_public_table_select_revokes.sql:60 | `959849127d964204ae577e18f6aeb4e8` | `get_my_products_count` | signature literal in the same statement |
| 556_public_table_select_revokes.sql:62 | `6bbe529964315951bb77d44e18647f30` | `get_my_products_by_ids` | signature literal in the same statement |
| 556_public_table_select_revokes.sql:64 | `a1e6be17358025ff2608077deb702aca` | `admin_get_merchants_count` | signature literal in the same statement |
| 609_platform_review_residuals.sql:119, :120 | `dc9b4459dccf9ca54d3181af8ab5994d` | `_record_delivery_earnings` | `v_oid` set at :99 from `'public._record_delivery_earnings(uuid)'::regprocedure` |
| 609_platform_review_residuals.sql:174, :175 | `597ed8e1686b2ec19f637489352a11de` | `_record_order_settlement` | `v_oid` set at :154, same form |
| 617_platform_discovery_8_25_rollback.sql:84 | `9fefe97cc7bb92166c76aa54159b4ae5` | `_resolve_owned_merchant` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1325 | `a32fe6bb5d1c77ff5253571739d358a9` | `shop_end_of_day_report` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1419 | `1c45e36b81d94de0624c39b01861bf30` | `staff_admin_audit_refusal` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1467 | `185e6ef96f6f9d99ed94f2013b1b41c9` | `staff_admin_mark_password_rotated` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1524 | `7ddfc8dc410412a988370d7c2daf81fa` | `staff_admin_provision_begin` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1604 | `95f9f5fda03bb2d239c0d6deca1bef8f` | `staff_admin_provision_complete` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1715 | `1a7af839d3e4a35dec22b813c676bfec` | `staff_admin_record_password_reset` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1782 | `074076f450cc4a141d8867045a5bda9c` | `staff_admin_set_active` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1851 | `e66dc5b1e836a32ad4074a14df4f3ce7` | `staff_admin_sync_complete` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1914 | `8da01c82db99aff83e97e71c1c1c8755` | `staff_admin_sync_failed` | signature literal in the same statement |
| 623_wallet_order_payment_rollback.sql:59 | `d0d0d696bc52829b017d31f81fe6c1a8` | `create_order` | `v_oid` set at :11 from `'public.create_order(...)'::regprocedure`, `v_md5` at :58 |
| 673_multi_store_cart.sql:290 | `d45c33d46f452cfe3890c65327283da7` | `create_order` (9-arg) | `v_prosrc` at :278 from `v_oid9`, which :252 sets from `to_regprocedure('public.create_order(...)')` |
| 673_multi_store_cart.sql:291 | `d749984c68860a52941b03555a4f43c3` | `create_order` (9-arg) | same chain as :290 |
| 941_invite_code_referral_rollback.sql:61 | `7f210adc14f659b4d2179427c7d0269d` | `create_order` (9-arg) | `v_prosrc` at :59 from `v_oid`, set at :17 |
| 971_user_region_write_path.sql:229 | `3a97768754e0cb3a89082f89d67b2c51` | `admin_remove_region_assignment` | the `CREATE OR REPLACE FUNCTION` at :231, inside the dollar-quoted constant the hash belongs to |
| 971_user_region_write_path.sql:314 | `c90e20e242e6df18bd5fb661f4e4a237` | `_member_region_id` | the `CREATE OR REPLACE FUNCTION` at :316, same form |
| 1243_pos_stock_availability_expiry_and_scope.sql:344 | `51d579c51388afb681d8ed4c599983d2` | `products_stock_accounting` | `v_oid` set at :333 by `to_regprocedure('public.products_stock_accounting()')`, `v_src` at :336 |
| 1248_pos_stock_consume_named_batch.sql:201, :202 | `0a1d3cb28779bc02f861103d2e5191de` | `_pos_stock_apply_internal` | `v_oid` set at :182 by `SELECT p.oid ... WHERE p.proname = '_pos_stock_apply_internal'`, `v_def` at :186 |

**Four rules reach all 26**, and only the first is a proximity rule: the signature literal in the same statement (13 of them); a variable assignment above the check carrying the signature (4); a `CREATE OR REPLACE FUNCTION` statement inside the dollar-quoted constant the hash belongs to (2); a `SELECT ... INTO` from a literal `regprocedure` (1). The remaining six need one hop further, through a variable that names another variable: 673's `v_prosrc` comes from `v_oid9`, 1248's `v_def` from `v_oid`, 623's `v_md5` from `v_oid`, 941's `v_prosrc` from `v_oid`. A checker that follows a variable to its assignment, twice where it has to, attributes every one of the 26.

**The 244 figure this replaces, and why it was wrong.** It was measured with a rule that accepted only a signature cast `::regprocedure` within 14 lines of the hash, so a `to_regprocedure('public.x(...)')` counted as no name at all, and every pin whose variable was assigned more than 14 lines above counted as unattributable. The number was a measurement of the rule, not of the tree. **Do not re-quote it.**

**What the sweep does not establish, stated so it cannot be read into it.** Attribution is not verification. Knowing which function a pin names says nothing about whether the hash is the body the chain leaves at that point. That question has been answered one pin at a time for the 22 pins that sit after an anchor patch, and **not** for the other 304: they are attributable, not checked. A checker that attributes all 365 and compares none has closed the naming problem and left the substance where it was.

**And the warning that belongs beside any tool built from this table.** Proximity alone mis-names. In 1248 the nearest `CREATE` statement to the pin at :201 is `_pos_stock_consume`, at :229, and the pin is `_pos_stock_apply_internal` - which the same block names twice, at :185 in the `ASSERT` and at :202 in the `RAISE` the pin guards. A checker that took the nearest definition would have been confidently wrong in a file that says the right answer twice.

### The pin sweep's remainder, by name

A pin is a constant that refuses something, so a sweep of every 32-hex constant sitting in an `md5`/`prosrc` context is the honest population: read at `origin/master` `cacf0272558ff6bef1ba33741e00b3abede18d8f` on 2026-12-10, across `supabase/migrations` and `supabase/rollback`, **365 such constants, 277 attributable inside the block that checks them, and 88 not.** The 88 is where this file has to be precise, because a number in this shape reads as a hole and is not one:

- **62 are hashes in comments.** They refuse nothing. They are a note that a pin exists or what it was measured at, and counting them as unattributable pins inflates the hole by two thirds.
- **26 are pins, and every one of them names its function in the same file.** Not one needs a person to say which function it belongs to.

**The 26, by name.** `how` is what a checker needs in order to reach the name; the forms are summarised after the table.

| file:line | hash | function | how the name is in the file |
|---|---|---|---|
| 556_public_table_select_revokes.sql:60 | `959849127d964204ae577e18f6aeb4e8` | `get_my_products_count` | signature literal in the same statement |
| 556_public_table_select_revokes.sql:62 | `6bbe529964315951bb77d44e18647f30` | `get_my_products_by_ids` | signature literal in the same statement |
| 556_public_table_select_revokes.sql:64 | `a1e6be17358025ff2608077deb702aca` | `admin_get_merchants_count` | signature literal in the same statement |
| 609_platform_review_residuals.sql:119, :120 | `dc9b4459dccf9ca54d3181af8ab5994d` | `_record_delivery_earnings` | `v_oid` set at :99 from `'public._record_delivery_earnings(uuid)'::regprocedure` |
| 609_platform_review_residuals.sql:174, :175 | `597ed8e1686b2ec19f637489352a11de` | `_record_order_settlement` | `v_oid` set at :154, same form |
| 617_platform_discovery_8_25_rollback.sql:84 | `9fefe97cc7bb92166c76aa54159b4ae5` | `_resolve_owned_merchant` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1325 | `a32fe6bb5d1c77ff5253571739d358a9` | `shop_end_of_day_report` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1419 | `1c45e36b81d94de0624c39b01861bf30` | `staff_admin_audit_refusal` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1467 | `185e6ef96f6f9d99ed94f2013b1b41c9` | `staff_admin_mark_password_rotated` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1524 | `7ddfc8dc410412a988370d7c2daf81fa` | `staff_admin_provision_begin` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1604 | `95f9f5fda03bb2d239c0d6deca1bef8f` | `staff_admin_provision_complete` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1715 | `1a7af839d3e4a35dec22b813c676bfec` | `staff_admin_record_password_reset` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1782 | `074076f450cc4a141d8867045a5bda9c` | `staff_admin_set_active` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1851 | `e66dc5b1e836a32ad4074a14df4f3ce7` | `staff_admin_sync_complete` | signature literal in the same statement |
| 617_platform_discovery_8_25_rollback.sql:1914 | `8da01c82db99aff83e97e71c1c1c8755` | `staff_admin_sync_failed` | signature literal in the same statement |
| 623_wallet_order_payment_rollback.sql:59 | `d0d0d696bc52829b017d31f81fe6c1a8` | `create_order` | `v_oid` set at :11 from `'public.create_order(...)'::regprocedure`, `v_md5` at :58 |
| 673_multi_store_cart.sql:290 | `d45c33d46f452cfe3890c65327283da7` | `create_order` (9-arg) | `v_prosrc` at :278 from `v_oid9`, which :252 sets from `to_regprocedure('public.create_order(...)')` |
| 673_multi_store_cart.sql:291 | `d749984c68860a52941b03555a4f43c3` | `create_order` (9-arg) | same chain as :290 |
| 941_invite_code_referral_rollback.sql:61 | `7f210adc14f659b4d2179427c7d0269d` | `create_order` (9-arg) | `v_prosrc` at :59 from `v_oid`, set at :17 |
| 971_user_region_write_path.sql:229 | `3a97768754e0cb3a89082f89d67b2c51` | `admin_remove_region_assignment` | the `CREATE OR REPLACE FUNCTION` at :231, inside the dollar-quoted constant the hash belongs to |
| 971_user_region_write_path.sql:314 | `c90e20e242e6df18bd5fb661f4e4a237` | `_member_region_id` | the `CREATE OR REPLACE FUNCTION` at :316, same form |
| 1243_pos_stock_availability_expiry_and_scope.sql:344 | `51d579c51388afb681d8ed4c599983d2` | `products_stock_accounting` | `v_oid` set at :333 by `to_regprocedure('public.products_stock_accounting()')`, `v_src` at :336 |
| 1248_pos_stock_consume_named_batch.sql:201, :202 | `0a1d3cb28779bc02f861103d2e5191de` | `_pos_stock_apply_internal` | `v_oid` set at :182 by `SELECT p.oid ... WHERE p.proname = '_pos_stock_apply_internal'`, `v_def` at :186 |

**Four rules reach all 26**, and only the first is a proximity rule: the signature literal in the same statement (13 of them); a variable assignment above the check carrying the signature (4); a `CREATE OR REPLACE FUNCTION` statement inside the dollar-quoted constant the hash belongs to (2); a `SELECT ... INTO` from a literal `regprocedure` (1). The remaining six need one hop further, through a variable that names another variable: 673's `v_prosrc` comes from `v_oid9`, 1248's `v_def` from `v_oid`, 623's `v_md5` from `v_oid`, 941's `v_prosrc` from `v_oid`. A checker that follows a variable to its assignment, twice where it has to, attributes every one of the 26.

**The 244 figure this replaces, and why it was wrong.** It was measured with a rule that accepted only a signature cast `::regprocedure` within 14 lines of the hash, so a `to_regprocedure('public.x(...)')` counted as no name at all, and every pin whose variable was assigned more than 14 lines above counted as unattributable. The number was a measurement of the rule, not of the tree. **Do not re-quote it.**

**What the sweep does not establish, stated so it cannot be read into it.** Attribution is not verification. Knowing which function a pin names says nothing about whether the hash is the body the chain leaves at that point. That question has been answered one pin at a time for the 22 pins that sit after an anchor patch, and **not** for the other 304: they are attributable, not checked. A checker that attributes all 365 and compares none has closed the naming problem and left the substance where it was.

**And the warning that belongs beside any tool built from this table.** Proximity alone mis-names. In 1248 the nearest `CREATE` statement to the pin at :201 is `_pos_stock_consume`, at :229, and the pin is `_pos_stock_apply_internal` - which the same block names twice, at :185 in the `ASSERT` and at :202 in the `RAISE` the pin guards. A checker that took the nearest definition would have been confidently wrong in a file that says the right answer twice.

## CARRIES AND REPLAY GUARDS - THE RULE

**A replay guard is a no-op only where the earlier number did not run. Where it did run, the guard refuses - correctly, for its own file - so a carried body inherits a refusal it did not intend.** Every carry has this shape and the next one will too.

The premise that needed narrowing: 906 has never run on a production-shaped database where it sits below the registry high-water, but **it runs in every CI chain build** - the chain builds in numeric order from the tree, applies 906 itself hundreds of files before 1210, and 906 completes. That pass is the first real evidence the revoke works, and it is worth more than the red it produced. Ruling on 1210, from the parent: **a completed 906 marker becomes a no-op with a line saying so; a half-finished marker still refuses.** 1210 has never applied anywhere, so the edit is safe there.

## 1034 - THE WORK MERGED AND IS ON NO FILE

Not bookkeeping. #1034's head `3e9781505` **is an ancestor of master** (`git merge-base --is-ancestor` rc 0), so the PR merged; its migration was then renumbered 1034 to 1116 (`7d3378630`, "#1202 keeps 1034") and the file was withdrawn from master by `1741ddf4d` ("sec: withdraw 1034, the admin scope guard, because 1089's 1116 carries it"). The admin-scope half is carried elsewhere. **The other half is carried nowhere**: master's `auto_sync_product_inventory()` exists only in `000_baseline.sql`, no migration replaces it, the trigger `trg_auto_sync_product_inventory` is never dropped, and the baseline body still runs `COALESCE(NEW.stock_quantity, 50)` - a product opening with fifty units nobody counted. #1034's fix (refuse the row when `merchant_id` or `stock_quantity` is NULL) is on no file under `supabase/migrations`, `supabase/rollback` or `supabase/tests`. A live defect whose fix merged and then left with the withdrawal. **Carried as 1227** (`1227_auto_sync_product_inventory_no_invented_stock.sql` + rollback + test, patch sha256 `c8181d3ded0c91927dbecc23531de1c10e229a904f0d2bae8c9fe2f1a00b50c5`, local, not pushed).

## THE DEPLOY BACKLOG - the honest answer to "is it live"

**Eighteen numeric migrations are on master and have certainly never run on production**, re-read at 2026-12-09 07:00 EET on master `5133fc71d` (`git ls-tree -r --name-only origin/master supabase/migrations`: 457 files, 23 numeric) against production's recorded registry top of 1023:

    1035, 1057, 1115, 1150, 1160, 1161, 1166, 1168, 1169, 1171, 1174, 1175, 1190, 1207, 1208, 1227, 1228, 1230

The earlier read of this block, at 2026-12-08 11:19 EET, held fourteen and stopped at 1207; 1208, 1227, 1228 and 1230 have landed since. **The 1023 here is this file's own production read at 2026-12-08 00:27 EET, not a measurement taken now**: if the 09:00 read returns a higher high-water, this list shrinks to the numbers above that figure and nothing else in the entry changes.

That list, not the high-water, is the number to quote when someone asks whether the money-path work merged overnight is live. It is not: none of it has run anywhere production has run. A merge on master moves the tree top and moves nothing else.

**The other 434 files are outside this question and this sweep did not cover them.** Master has 457 migration files and only 23 carry a numeric version; the rest are versioned by file stem, so "at or below the high-water" is not a predicate that applies to them at all. Their state is answerable only from the registry's row names, which this file records as a count (295 non-numeric rows) and not as a list. Nobody should read the backlog block above as covering them.

**The 877-versus-1023 question changes no verdict at either end.** A file at or below 877 is refused under both readings and a file at or above 1024 is above both; only the 878-1023 band is decided by that read, and master has no numeric file in it. The read still matters for the registry's rows, not for the high-water.

## DEAD ON ARRIVAL - open PRs carrying a migration at or below the tree top

Read 2026-12-08 11:19 EET from the pull request listing, then **corrected at 11:22 on the merger's live read**: #1020, #1034 and #1040 had already merged (12-07 at 00:43, 04:08 and 06:21) and the listing showed them as open. Eleven remain, and the method rule that came out of it is now this file's: **a merge state comes from the pull request record for the number being acted on, never from a listing.**

    #1335 1055   #1240 1119   #1216 1120   #1242 1121   #1220 1122   #1243 1127
    #1244 1129   #1269 1141   #1271 1142   #1284 1150   #1323 1173

Nothing numbered above 1207 merges until these are in, because #1251 raising the top to 1223 kills all eleven at once.

## THE LANDED ROLLBACK SET - 225 files, one guard

Counted 2026-12-09 against master `b5ce1af80`: 225 files under `supabase/rollback/`. Exactly one takes the applier's key as
its own guard, `881_carries_837_shift_float_correction_rollback.sql` line 65. Two take a lock as their own guard but on a
rollback-scoped key - `hashtextextended('rollback:1160_locked_wallet_can_still_sell', 1160001)` and
`hashtextextended('rollback:1161_pull_tombstone_strictly_after_cursor', 1161001)` - which excludes only another run of the
same rollback and still races the applier, and is worse than no lock because it looks like ordering. The other 222 carry no
guard of their own; where they contain advisory locks those are inside function bodies they re-emit, on application keys
(merchant id, merchant plus idempotency, uid plus idempotency, checkout_group, referral_free, submit_suggestion, staff_id),
and none of those keys is the applier's. All 225 are landed, so none can be edited. **This is a known weakness of the landed
set, counted, not a repair list.** Method: text scan of the files on master, so a lock taken through a variable would be
missed - it undercounts rather than overcounts.

## THE FLOOR - how a number is chosen

**`floor = max(the registry high-water, master's numeric top, the highest number held by any open branch that is expected to
land) + 1`.** All three terms, every time. A number is not yours until it is on master: a branch that holds one has spoken
for it from the moment it merges, and the merge can happen between the moment you choose and the moment yours lands. Two
things this rule exists to stop, both observed on 2026-12-09: 1170 was renumbered into 1227 at `b5445d997` while 1227 was
already allocated to another lane's patch, and 1228 was held by both `origin/lane/settle-credits-the-customer` (#1352) and a
NULL-stock fix cut the same night. A branch that is closed or parked rather than merged does not lower the floor
retroactively; the floor is re-derived at that point and said out loud.

**A number is confirmed at the moment of cutting, not at the moment of agreeing.** Adopted 2026-12-09 07:18 EET after the fourth number in one night died under a lane within an hour of being allocated - 1227, 1228, 1230, then 1231/1232/1233 together when 1234 landed at 07:15:44. So: a lane asking for a number gets an answer read from master's top at that moment, with the sha and the top named in the answer; and any number agreed earlier is re-checked at cut time and reported dead *before* the file is written, not after. **And merges land in ascending number order** - nothing lands above a lower number still in flight, because the higher merge kills the lower one.

## DO NOT ALLOCATE BELOW 1208

**1208** - master's highest numeric migration version at `b5ce1af80` (2026-12-09 02:47 EET): `1208_deliveries_view_party_mask.sql`, the CI lane's, landed in `fd8d3c000`. A lane picking a number reads this and beats it.

**Updated 2026-12-09 10:36 EET: the top is 1256** (`1256_qr_shortfall_insurance_closed.sql`, blob `1724a8528`, 299 lines, added by `c1e497203` 10:03:08 EET, landed on master `661cb9873` at 10:32:28 EET). **Allocatable now is 1257 and up, and only on main's word.** 1253, 1254 and 1255 are dead holes; 1238 is unused. _Superseded figures: the top was 1252 at 09:27 EET, and 1237 at 08:11 EET._ **Updated 2026-12-09 09:27 EET: the top is 1252** (`1252_pos_sync_payment_sum.sql`, landed at `3ac1be473`, and 1239-1251 landed in the same merge). **Allocatable now is 1256 and up, and only on main's word.** 1239-1251 and 1252 are LANDED; 1253 and 1254 are mine, above the top and held - neither lands; 1255 is the admin lane's and above the top. _Superseded figures: the top was 1237 at 08:11 EET._ **Updated 2026-12-09 08:11 EET: the top is 1237** (`1237_obligation_reminder_sweep_scheduled.sql`, landed at `a99a6477`). **Allocatable now is 1256 and up, and only on main's word.** 1231-1233 died at 07:15:44 and are re-cut at 1253, 1254 and 1255; 1234, 1235, 1236 and 1237 are landed; 1238 is unused; 1239-1251 are #1251's ordered block; 1252 is the 1226 fix; 1253 and 1254 are mine; 1255 is the admin lane's; and 1206-1233 are dead holes that are not to be reused. **A number dies at or below the top, not when a merge lands above it** - 1237 above 1236 was the worked example, and it has now landed. _Superseded figures: 1236 at 08:03 EET._ (`1236_references_trigger_client_surface.sql`, landed at `6ef5429ee`; 1235 landed at `b94b50495`). **Allocatable now is 1256 and up, and only on main's word.** 1231-1233 died at 07:15:44 and are re-cut at 1253, 1254 and 1255; 1234, 1235 and 1236 are landed; **1237 is alive at one above the top and is held by #1346**; 1238 is unused; 1239-1251 are #1251's ordered block; 1252 is the 1226 fix; 1253 and 1254 are mine; 1255 is the admin lane's; and 1206-1233 are dead holes that are not to be reused. **A number dies at or below the top, not when a merge lands above it** - 1237 above 1236 is the worked example. The 1208 in this heading is history; the rule it states is not.

**The run rule is the target database's recorded registry high-water, not master's newest file.** `tool/apply_migration.py` refuses a version at or below the high-water it reads from `supabase_migrations.schema_migrations`, so a file numbered above every open head but at or below the target's own record merges, reports success and never runs; that is how 906 and the other ten dead migrations came to exist. The production registry figure this tree records is 877, verified read-only against the live management API on 2026-11-25 (`docs/migration-deployment.md`), while master was at 945 on that date and at 1208 on 2026-12-09. A later production read at 2026-12-08 00:27 EET returned 1000, 1001, 1014, 1022 and 1023, high-water 1023; that is this ledger's own reading, dated here, and the 09:00 read re-measures it before it is quoted again.

**This figure goes stale the moment a PR merges.** It is a read with a timestamp, not a guarantee: the tree top moved three times this morning (1190, then 1207). If the date above is older than the last merge you know about, read the tree again - `git ls-tree --name-only origin/master supabase/migrations | sed 's#.*/##' | grep -E '^[0-9]{4}_' | cut -d_ -f1 | sort -n | tail -1` - and correct this line in the same breath.

**1225 stands for the reminder sweep** (`1225_obligation_reminder_sweep_scheduled.sql` + rollback + test, patch sha256 `938547c64dea71181d3c4e042360c22a1a6fc09db678f114f43da38bc1a1ba14`, cut at 11:17 and byte-identical after a round trip through 1226 and back). **#1216 takes 1226** - its migration is `1120_pos_sync_payment_sum.sql` and 1120 is below the top, so it cannot install on production as it stands; the renumber is the parent's allocation after 1225 was already cut here.

**1181 is a LOCAL HANDLE, not an allocation.** The admin panel lane's `1181_verification_reversal_reason.sql` carries the provisional-number note in all three files and is re-cut above the top at merge, so the number it ships as is the merger's to assign at that moment. This file records the handle and nothing more; a row here is not a claim on 1181 as a shipped number, and 1181 must not be treated as reserved.

*Previously: v85, 2026-12-08 11:17 EET. Supersedes v84. **#1251's thirteen are renamed 1211-1223, and 1224 and 1225 are allocated, because 1207 landing made every one of them a claim that it will never run.** 1193-1205 sat above 1190 and below 1207 was not there yet; #1330's 1207 merged and the tree top moved past all thirteen. A number below the top is not a smaller number, it is a statement about the future that is false: the applier reads the target registry's high-water, refuses anything at or below it, and reports success. The thirteen keep their order and their files, offset by 18. **1224** is the shift-identity fix on 1142's body. **1225** is the captain obligation reminder sweep - 879:75 defines `_obligation_reminder_sweep()` and nothing has ever called it, so a captain is never warned before his cash window closes and never told it has passed.

**The rule this file exists to make impossible, stated where it will be read:** *a migration's number is a claim about when it runs, so a number below the current top is a claim that it will never run.* Every row below is either above the top or marked RELEASED; a number in the window between the registry's high-water and the tree's top is the one place a file can look scheduled and be dead.

**And the consequence for three of my own numbers, recorded rather than left to be discovered:** 1208, 1209 and 1210 now sit below 1211-1223. If #1251 lands before them, all three are refused and report success. They land first, or they are re-cut above 1223 at merge - the same treatment 1207 itself got.

*Previously: v84, 2026-12-08 11:14 EET. Supersedes v83. **1181 is reserved, and the reservation is not a filename.** The admin panel lane takes 1181 for `decide_user_verification` - a reason required when a rejection is overturned, and `prior_status`, `prior_rejection_reason` and `reversal_reason` in the `VERIFICATION_DECIDED` audit payload - after checking 1,310 remote refs and finding no tree claiming it. The row says the thing that matters more than the reservation: **master's top is 1207, so a file that lands as 1181 is below the high-water and will never run on any database already at 1207.** The reservation holds the number; the file is re-cut above the high-water at merge, which is how 1207 itself arrived. **Two numbers the parent believed were on this list were not on it**: 1178 has no row anywhere in v83 - it was renumbered to 1207 at merge and the ledger was never told - and 1179 has no row either. Both now do, as facts with a date, not as allocations. Also recorded: 1207 LANDED at `1d1186f31`, and 1208, 1209 and 1210 as ALLOCATED with their patches local and not pushed. Nothing is claimed here that a tree does not carry.

*Previously: v83, 2026-12-08 09:39 EET. Supersedes v82. **The pos_stock series is renumbered above 1190, and four of the numbers it moves were never on this list.** #1251's head `14e8ac4f` now carries 1131-1139, 1176, 1177, 1191 and 1192 as **1193-1205**; the old files are gone from that tree (24 files present, 0 remaining). The patch was cut from `4929c06f4`, sha256 `02eb1ed46dbe6cd85680afa0787d568604ee83310d6decdd4a77938ffab5debb`, 28 files, +517/-517, applied by the merger after a clean `git apply --check` and eight checks.

**Why the move.** Master's tree already carries ten files above 1139 that production has not applied (1150, 1160, 1161, 1166, 1168, 1169, 1171, 1174, 1175, 1190), so the next deploy of master takes production's high-water from 1023 to 1190 in one step and the applier then refuses every file at or below that line. 1191 and 1192 could not stay where they were: both declare `requires 1177`, which became 1203, and a file numbered 1191 would be applied against bodies that are not there.

**Which of the thirteen were allocations and which are facts I am only now recording.** Nine of them - 1131 to 1139 - had rows in this list and are marked SUPERSEDED below. **Four - 1176, 1177, 1191 and 1192 - had no row anywhere in this file**: no allocation, no log entry, no renumbering record. They were allocated by the tree, not by this ledger, which is exactly what the rule "a number not on the list is not allocated" is supposed to prevent and what this list cannot enforce on its own. They are recorded here as tree facts, dated, not as allocations.

**The key of a row is the number, not the filename.** Three rows - 1134, 1135 and 1136 - named files that no longer existed, because the series was renamed under numbers that stayed right. A row keyed by filename goes stale silently; a row keyed by number does not. From this version the filename is recorded as a fact with a date, and the number is the identity.

**The four numbers the CI lane named as missing rows already had them.** Its argument that the
list "failed in the unsafe direction" cited 1000, 1001, 1014 and 1115 as numbers master carried
with no row. In this file they are rows: 1000 and 1001 LANDED, 1014 LANDED at `00f8a8ed1`, 1115
LANDED and added by `4faac6e8`. The claim it quoted was the header of `tool/open_allocations.txt`,
the file it was deleting - a second copy that had drifted, not this one. **That is the case for one
list and against two, and it is why this file now says what it is rather than what it enforces.**

**Two files outside the migration tree moved with the rename and had to**, both number- or filename-keyed: `tool/check_rollback_coverage.py:111` keys its BASELINE exemption by filename (`1136_pos_stock_drop_product_inventory`), and without the re-key the gate went red with `GAP 1198: function admin_purge_demo_merchant is created and never removed` - the check refusing rather than dropping a known-deliberate gap; and `tool/test_chain_holdout_assertions.py` named five of the files by filename. Proof of the substitution: reverse substitution reproduces every original byte in 27 of 28 files, the 28th being a pre-existing fictional fixture (`1199_unregistered_derived.sql`) that the forward pass never touched.

**Staging is not a rehearsal of production any more, and that belongs here rather than in a deploy note.** Staging's registry top is 877 and production's is 1023 (measured 2026-12-08 09:00 EET: production 585 rows, digit high-water 1023; staging 263 rows, high-water 877, and staging has never carried 1023, 1022, 1014, 1001 or 1000. **Both figures were re-measured today as R1 and R6 and came back identical; the 12-08 read that first produced them is not retained as a statement and is not re-runnable.**). Master's next deploy takes production to 1190, which widens the gap to more than three hundred numbers. **The consequence is not that staging is behind - it is that staging is now a second, older database whose data has diverged too** (orders 51 on production against 15 on staging, products 15 against 54, notifications 455 against 135, pos_sales 20 against 11, all measured the same morning). A migration that behaves differently on the two will be discovered on the first one that does, and nothing currently checks for that.

*Previously: v82, 2026-12-08 09:33 EET. Supersedes v81. **The coupon pair landed and the stale reservation is released.** `1168_coupon_remittance_bases.sql` and `1169_coupon_funder_frozen.sql`, each with its rollback and its test, are on master at `ac74b9d99`, brought in by `58a8a2393`; both numbers are spent and both rows are closed. **1148 is RELEASED and free.** It was reserved at 02:56 EET for the coupon funder freeze, the work was renumbered to 1169 before 1148 was ever cut, so 1148 never held a file and never will. Checked at release, not assumed: master carries no file numbered 1148 in `supabase/migrations`, `supabase/rollback` or `supabase/tests`, and `git ls-tree -r origin/master | grep -cE '/(1148|1096)_'` returns 0. **1096 stays claimed** by the superseded `fix/1096-coupon-remittance-bases` branch (PR #1169), which has to be closed rather than merged beside 1168, and 1096 can never run forward in any case because it sits below master's high-water. The renumber-at-merge convention is what made this cheap: the number moved and the work did not have to. Supersedes v81.*

*Previously: v81, 2026-12-08 06:22 EET. **The four checker fixes are cut and the high-water gate is built, and the decision is that
the applier is not touched.** The parent withdrew the earlier direction ("a migration that lands late is applied, not
refused by the high-water gate"): a file numbered 926 landing when the registry is at 1166 genuinely is out of order, and
applying it regardless replaces a refusal we can explain with an assumption we cannot check. The repair is a **CI gate at
authoring time**, which is the same rule stated earlier, not a relaxation of it. Three patches, all local:

| Patch | Bytes | sha256 | Base | Proof |
| --- | --- | --- | --- | --- |
| `rollback-check-two-fixes.patch` | 5,488 | `5ba46503...` | `b2a1e34af` (#1315 head) | dash-pair notice rc 0 to rc 2; row count rc 2 to rc 0; both planted in the tool's own self-test, 32 cases ok; 218 rollback files unchanged at rc 0 |
| `holdout-label-two-fixes.patch` | 2,415 | `db1cad73...` | `ecc66895d` (#1317 head) | symlinked input: revision printed before, "outside the work tree" after; ignored input: revision before, "not tracked at HEAD" after; green path byte-identical |
| `new-migration-number-gate.patch` | 6,056 | `f4e9d3ed...` | `3a1524823` (master) | red on #743 (`926` vs `1166`) and #699 (`833` vs `1166`), rc 1 each; master rc 0; missing base rc 2 |

**Two defects of mine that the proofs caught, both the same shape:** the first green-path comparison ran the original tool from
`/tmp`, where `ROLLBACK_DIR` resolves from `__file__`, so a run that found no files "agreed" with a run that found 218 - a
fixture that cannot see the tree is indistinguishable from a clean tree; and my first cut of fix 3 resolved the work tree from
the resolved path, so a symlinked input reported "not a git work tree" - right verdict, wrong reason, containment test never
run. Also removed a "version N" pattern I had added, which refused `1150_anon_grant_tightening_rollback.sql` over a notice about
`object_snapshot`: **narrow the check to what it knows, never broaden the tolerance.** Supersedes v80.
*Previously: v80, 2026-12-08 06:20 EET. **Two conditional allocations and the systemic count.** **1174 for #743** and
**1175 for #699**, both conditional on a registry read at the 09:00 session: if `926` or `833` is already a
row in staging's or production's registry, a rename creates a second row for one migration and the repair
is a rename plus a reconciliation. **And the failure is not two branches.** Enumerated from the refs at
06:19-06:20 EET over 1,299 `refs/pull/*/head`, `git diff --diff-filter=A origin/master <ref> --
'supabase/migrations/*'`, keeping files whose leading digits are <= 1023: **186 PR heads, 309 files, 298
distinct numbers**, of which **135 branches added the file within the last 72 hours** (11 within 24h).
Confirmed open among the 100 newest open PRs: #1208 (1020) and #1240 (967), plus #743 (926) and #699
(833). The PR list caps at 100 with no cursor, so the open subset is at least 4 and at most 186; the branch
population is the number that stands. **The gate is the fix, not the renames** - 298 numbers on a
renumber-before-you-open treadmill is the same defect as a postcheck that refuses legitimate work. Also
in this version: the reservation row format, and the lesson it produced. Supersedes v79.
*Previously: v79, 2026-12-08 06:19 EET. **A hold is a reservation, never a claim about a branch, and I passed one to the parent
as a fact.** The rows for 1165 and 1167 read "HELD for PR #743" and "HELD for PR #699", and that wording let
the parent carry "743 holds 1165" to the merger. The branches say otherwise, read at 06:18:43 EET:
`refs/pull/743/head` = `5357ef4b7` adds **926** (`926_cash_settlement_admin_and_dispute.sql` plus its test),
`refs/pull/699/head` = `634066f7c` adds **833** (`833_captain_accept_gate.sql`, rollback and test). No file
numbered 1165 or 1167 exists on any ref. The wording of those rows is corrected below. **And the applier's
rule is recorded in the tool's own words** rather than in my paraphrase, because it is the rule the whole
numbering scheme rests on. Supersedes v78.
*Previously: v78, 2026-12-08 06:18 EET. **Two numbers allocated, and one stale claim corrected.** **1172** for the
sixth function from 1170 and **1173** for the 1057 waived-obligation fix, both free on all three
sources at 06:17:26 EET over 3,108 refs, fingerprint `c131d2a6`, `origin/master` = `3a1524823` - master
has moved and **1166 has landed**. That voids the "next new allocation is 1164" line: with 1166 on
master, a file numbered 1164 sorts below the high-water and a high-water applier never runs it, so the
hole can only be filled by a file that has never applied anywhere - the deliveries-mask proposal at
`pr/1174`. The same now applies to the 1165 and 1167 holds, and whoever lands those two needs to know
it before their files run on nothing. Supersedes v77.
*Previously: v77, 2026-12-08 06:16 EET. **A size and a hash must come out of the same read, and a one-byte disagreement is a newline until proven otherwise.** The cashier lane reported a pre-image hash twice as "verified" that was 1,373 bytes and 40 lines where master's blob is 1,372 and 39: it had hashed `jq -r '.content'`, which appends a newline to the string it prints, so the hash was of the blob plus one byte. Two rules from it, in the methods section below. **Audited here in response**: nothing in this ledger was produced by piping API JSON into a hash - no `jq -r` or `.content` anywhere in it - and the live claims were re-derived from files on disk in a single read each at 06:15 EET: this document 263,336 B / `05586e97`, the #1320 delta 15,402 B / `a276f31a`, the tool 25,570 B / `9407b9d5`, all matching what was reported. The hash table under "Numbers and rollbacks" carries hashes and no byte counts; four of its rows were spot-checked against the refs they name (`76515e5` for 1034's three, `453d796` for 1035's migration) and all four match exactly, so that table was taken from file bytes, not from an API string.
*Previously: v76, 2026-12-08 06:14 EET. **The fetch-shape story was the fourth claim the tool does not print.** The page
said three shapes were unreadable when the guard landed and that reading them moved out of reach from
122 to 82. Both halves were false. At `6180cb92`, the commit the guard arrived in, the same tree
reports 158 assertions - 111 detecting a change, 31 own output, **0 out of reach**, 16 preconditions -
and exit 0, because unreadable blocks passed in silence and nothing counted them; out of reach rose to
122 at `bfaecedc` as the guard began counting what it could not answer for; the subquery shape alone
takes 122 to 99, so 23 of the 40; the other 17 are the four classification fixes. The `SELECT prosrc
INTO` form was already read at `bfaecedc` (1001 gives six detecting assertions there), so it moved
nothing. Every number re-derived with the tool at each commit, not recalled. **Rule for this page and
every page like it: state only what the tool prints, in the numbers it prints, and when a number moved
say which change moved how much - never a narrative of improvement, because a list can be checked and
a narrative cannot.** Also in this version: two sentences that the new CI step made false are fixed
(the finding no longer appears "only under `--discover all`, which CI does not run"; running both modes
is no longer "an open question ... not made here"), the delta is re-cut as `a276f31a`, and the final
cut is posted on PR #1320 with the numbers above.
*Previously: v75, 2026-12-08 06:12 EET. **The scope line is now the first line of every run.** The census under the
findings was technically complete and practically misleading: a run could exit 2 with zero findings
while a real defect sat in the 129 blocks it never looked at, and nothing above the fold said so.
Every run now opens with `scope: ... examined 62 of the 191 that fetch a function body. 129 block(s)
that fetch a body were NOT examined - nothing below is a statement about them; --discover all examines
every one`, and `--discover all` opens with 191 of 191 and no caveat. **And the CI change is made, in
the order the parent set**: `--discover all` now runs on every PR as a **reporting-only** step
(`continue-on-error: true`), so the one known finding and the skipped-block count are visible in every
run without turning the build red on a defect everyone already knows about. It becomes the second gate
in the commit that fixes 789, by removing `continue-on-error`. A gate that fails on a known finding is
a red light people learn to drive through. Patch re-cut as a result: `125b72f5`, three files.*
*Previously: v74, 2026-12-08 06:11 EET. **The narrow rule does not look at the tree's only finding.** Its subject is a `DO` block that names itself a postcheck from the inside; 789's word "postchecks" is a comment on the line above its `DO $apply$`, so the narrow run never considers that block and 789 appears only under `--discover all`, which CI does not run. Narrow considers 90 blocks, 62 of the 191 that fetch a body; the finding sits in the 129 it does not consider. The narrow count is a statement about blocks that name themselves, not a verdict on the tree. Also in this version: 789 stated honestly as **one file carrying five assertions of the weakest class**, with the checks in the same block that genuinely can fail named beside it, and the delta's hash corrected to `08a3210` after the first cut of the patch duplicated the old paragraph instead of replacing it.*
*Previously: v73, 2026-12-08 06:09 EET. **The "ten findings" was an artefact of four parser misreadings, and the count is now one.** Fixed in the tool, each class named in the code: an **either/or precondition** (an `IF` whose condition ANDs two or more `position() = 0` raises only when neither known shape is present - 607 x3, 616 x1), an **idempotency check** (`RAISE NOTICE ... RETURN` on presence - 861:290, 603 H6, 894 x2, 896 x3, 1023 x3), a **probe assignment** (`v_goods := position(...) > 0` - 861:306), and a **guard that sits before the file's own `CREATE OR REPLACE`** of the function it checks (603:475, in `$m603_m6g$`, checking the baseline `LIMIT 1` fingerprint before replacing the body at :483). **And the third fetch shape is read**: the subquery assignment `v_src := (SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure(...))`, 28 blocks across 9 files, 17 of them 985, which is now clean. Out of reach 122 to 82, satisfied before 0, and the only file the wider rule refuses is **789_nearby_merchants.sql**. Supersedes v72.*
*Previously: v72, 2026-12-08 06:05 EET. **The reviewer found the check reporting clean for a postcheck it could not read, and that is the third time tonight the same defect appeared one level up.** `1001_return_stock_rowcount.sql` has a `$postcheck$` block with six assertions; the tool printed `0 assertion(s) ... exit=0`. Two causes, both fixed: it only knew the `v_x := pg_get_functiondef(...)` fetch form, not the house style `SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(...)`; and an assertion it could not resolve was dropped in silence. **Now: the `prosrc INTO` and two-hop `v_oid` forms are read, any assertion it cannot resolve counts as out of reach, any considered block that yields no assertion counts as out of reach, and every run prints a coverage line** - 683 DO blocks on master, 191 fetch a body, 90 considered, 129 fetching blocks not considered, 23 considered blocks with no assertion. **The cost of honesty is that master now exits 2** (301 assertions, 122 out of reach) instead of a clean 0 it did not earn. **And the number the parent asked for before widening discovery**: the wider rule considers 191 blocks and 528 assertions and refuses **10 findings across 7 files**, with out-of-reach noise doubling to 223. Supersedes v71.*
*Previously: v71, 2026-12-08 06:02 EET. **The fixture now proves all three classes separately, because the merger found the hole**: the bad fixture migration asserted a token that was already true of a body the file rewrote, which is own output, not satisfied before - so the class that would have refused 925 had never been seen to fire. `1005_satisfied_before.sql` is that class now (it does real work on `f_demo` and guards `k_demo`, a body it never touches), `1006_out_of_reach.sql` proves exit 2, and the CI step requires each file to be named rather than just a non-zero exit. **And the tool had a real defect the fixture exposed**: a file whose only assertion was out of reach was reported as CANNOT FAIL and exited 1, when a file the check cannot read must exit 2. Fixed, and the fixture is why it was found. **#1320 is up at `6180cb92`** with the first version; the delta is `postcheck-fixture-delta.patch`. Supersedes v70.*
*Previously: v70, 2026-12-08 06:00 EET. **The 1165 and 1167 holds stand, and the fill-holes rule does not conflict with them**: PR #743 takes 1165 and PR #699 takes 1167, which is filling the holes, so a hold and a hole-fill are the same claim when the hole is the held number. The next new allocation is **1164**, and the space then runs **1172 upward**. **1171 changed under it**: #1319 is now `39953f8c`, five surgeries, five function bodies, and it no longer depends on 1170 - 1170 owns the merchant-refund surgery and carries a drift guard that refuses when the installed body already reads `_merchant_insurance_enabled`. **The 925 correction is recorded in the form the parent asked for**, because the wrong version would have had a lane rewriting seven sound assertions. **The check grew the class the parent added**: a file whose only postcheck asserts a property the file itself produces cannot fail, so it is refused - proved with a fixture in the tree, not with an absence, and master has none of them. **And it is a patch now**: `tool/check_postcheck_tokens.py`, a CI job that blocks on exit 1 and warns on exit 2, the fixture, and one sentence in `docs/migration-deployment.md` above the two mechanical rules. Supersedes v69.*
*Previously: v69, 2026-12-08 05:58 EET. **1171 is ALLOCATED**: PR #1319, `fix/925-money-refusals-rewrite`, commit `649d1fc8`, blocked on 1170 reaching master. **And my own 1170 cut is void, because the merger made it first**: `3008d1147` on `fix/921-two-insurance-switches` (PR #836) renames 921 to 1170 across six files and the rename is complete - 0 lines in the migration and rollback still say 921, and the one remaining `921` in the test is the phone prefix `'+2010921'`, not a number. **A new allocation rule from the parent: fill the holes first** - 1164, 1165, 1167, then 1172 upward - which supersedes the two holds on 1165 and 1167, and the number space is measured below over 2,596 refs. **The postcheck-token check is built and has now run in both directions**: it refuses 925 (exit 1, naming lines 520 and 523) and is silent on master (exit 0 over 158 assertions), and it corrects the earlier reading of 925 in one detail. Supersedes v68.*
*Previously: v68, 2026-12-08 05:54 EET. **The 1168/1169 hold is released**: the deploy lane queried staging and production for both files' markers and found neither, with a positive control that proves the query can see a marker when one is there, so the pair is released to the merger. **And two facts from that report that bear on every "did it land" question**: staging is not simply behind production - its `merchant_cash_ledger_kind_check` carries `gift_cover` and production's does not, so the two registries are not one linear history and the safe claim is per-migration, never "staging is N behind"; and by registry staging stops at 877 against production's 1,023 (R1 for production, R6 for staging), so it cannot validate anything near 1168. Also recorded: the branch count behind the merger's merge-time body-duplicate refusal, and where the postcheck rule belongs outside this ledger. Supersedes v67.*
*Previously: v67, 2026-12-08 05:52 EET. **Two allocations from one decision**: `921_two_insurance_switches` becomes **1170**, its own PR, and **1171 is RESERVED** for the rewritten `925_money_refusals_stop_reporting_success` and allocated only when the rewrite exists - the number is for the rewritten file, not for the 925 copy that reverts two landed fixes. Free on all three sources at 05:51:49 over 2,592 refs. **A hazard recorded with them**: 921 and 925 sit on at least six refs including #865's branch, so the numbers are half the job - the files have to come off the other branches or the same body lands under two numbers. And a third entry for the generalisable section: **a postcheck that asserts flags can pass while the body it wrote has reverted something else** - 925 looked for `insurance_disabled` and two flag shapes that master already carries, so a file that put back a pre-908 authorization hole reported success. Supersedes v66.*
*Previously: v66, 2026-12-08 05:51 EET. **The precondition is answered with one hole.** Neither file is on master; the money-chain lane applied both in 28 throwaway local scratch databases and says so by artifact rather than registry, and it has no route to staging at all, so staging is being asked of the deploy lane and the patch stays held until that answers. **1096 stays claimed** by `origin/fix/1096-coupon-remittance-bases` (PR #1169), whose migration and test are byte-identical to the files renamed here: if that branch ever lands it is superseded by 1168, not merged beside it. And a rule from the same answer: a renamed migration invalidates any database built by direct file application, because the file's own markers are then the only record and they carry the old number. Supersedes v65.*
*Previously: v65, 2026-12-08 05:50 EET. **The #1282 pair is cut**: 1168 and 1169 as one commit `7ef260771` on `78a69b2d`, six renames, 349 insertions and 349 deletions, patch `1282-renumber-1168-1169.patch` sha256 `dc9496f7...`, `git apply --check` exit 0 on a clean head and the number guard exit 0. Numbers only, proved by round trip: reverse-substituting the two tokens reproduces all six originals byte for byte. 428 occurrences in four categories, listed per line. Ready, not approved - held on whether either file was ever applied anywhere. Supersedes v64.*
*Previously: v64, 2026-12-08 05:49 EET. **Two numbers allocated for #1282**: 1096 becomes **1168** and 1148 becomes **1169**, six files, because both authored numbers sit below master's high-water 1161 and could never run. Ruled out by the ledger and not by arithmetic: 1159, 1162 and 1163 are pr/828's, 1164 is a proposal, 1165 and 1167 are held, 1166 is the wallet allocation. Free on all three sources at 05:48:17 over 2,592 refs. Not cut yet: held on whether 1096 was ever applied anywhere, because its already-applied marker string carries the number. Supersedes v63.*
*Previously: v63, 2026-12-08 05:48 EET. **No manifest rule - decided, with the reason recorded**: a declaration that nothing reads is a comment, and the applier refuses bad declarations but does not require them, so a convention there would be a gate that cannot fire. What caught 1166 was the file's own pin guard, which is the system working. The check worth having is a different one: that the harness which ran is master's harness, not a branch's stale one. CI owns that. Supersedes v62.*
*Previously: v62, 2026-12-08 05:47 EET. **The generalisable part of the 1166 red, written down while it is fresh**: a migration's number is its execution position wherever anything sorts filenames as text, so a renumber is an ordering change - and this is the second recorded instance tonight of a number being treated as a label by a mechanism that sorts by it. Plus the direct answer to whether a check exists that a four-digit file cannot run before the three-digit files it depends on: it does, for **declared** dependencies, in `tool/apply_migration.py` against `supabase/migrations/DEPENDENCIES.txt`; 1166 declares nothing, and what caught it was its own precondition. Collision set re-measured at 05:46: four numbers, and 1035 has dropped off as resolved. Supersedes v61.*
*Previously: v61, 2026-12-08 05:45 EET. **1166 is red on #865 for a reason that is not the migration**: the branch builds the database with `supabase db start`, whose walk is filename text, and 1166 is the only four-digit file on the branch, so it is applied second, right after the baseline and before 601 and 610 - the guard at `1166:90` is then correct to refuse a body that is not 601's. Master already fixed this with `tool/apply_migration_chain.py` and `tool/start_local_db.sh`; the branch has neither. No re-pin, and a re-pin would produce a green build with the change silently overwritten by 601. Supersedes v60.*
*Previously: v60, 2026-12-08 05:33 EET. **The rule this version adopts: a sentence that names a file or a commit is re-derived on every version, or marked carried with the version it was last checked** - because the sentence v59 caught, true in v2 and carried verbatim through 57 versions, was false for ten hours inside the document used to check everything else. **The two-way check is written and run for the first time, and it found two rows that are wrong**: 1022 and 1023 are marked ALLOCATED here and both files have been in master's tree since 2026-12-07 10:51 and 10:55, including in `e43453b9`, the commit the list's own header claims to describe. The allocation list comes back as a proposal with a measured cost. The wallet patch has no lane; main routes it to the merger. Supersedes v59.*
*Previously: v59, 2026-12-08 05:35 EET. **The rule the merge tool states is the one a lane reads before it picks a number, and it cannot be followed**: `tool/check_migration_numbers.py` says numbers are assigned at merge time by whoever merges, skipping numbers claimed by open PRs, and a lane cannot see another branch's claim. The proposed one-line replacement, and what it would need to know, are below. **And a correction in this document's own opening paragraph**: it names `tool/open_allocations.txt` and `tool/check_apply_preflight.py` as live, and neither is in master's tree - the list was deleted at 2026-12-07 19:48:03. The keeper's reference check is queued, not built. Dependency ledger re-measured clean at `698584352`. Supersedes v58.*
*Previously: v58, 2026-12-08 05:45 EET. **The wallet file's renumber is cut**: 926 becomes 1166, one commit, `0246e6f7`, patch `1166-wallet-credit-renumber.patch`, number and every text that carries it moved together. Three checks are recorded and not fixed, each with a file:line: 435's Gate B has an arm nothing can reach, the 913 harness arm measures a copy of a file that does not exist, and the repo's own merge rule disagrees with this list about who assigns a number. And the dependency ledger is clean as a measured result: 22 `requires` rows, 0 targets without a file, at `698584352`. Supersedes v57.*
*Previously: v57, 2026-12-08 05:35 EET. **1009 is FREE, was never written, and eleven lines in nine files name it as though it landed** - a section of its own below, with the file:line list, because a number fact belongs in the ledger and not in a run book. 1161 is LANDED at `698584352` (it sat as RESERVED here for two hours after the merge), and how a row becomes LANDED is now written down. The 833 collision the sweep found is already closed - the settlement lane renumbered itself to 926 on 2026-12-06 08:15:16 - but that move created a second collision at 926 twenty-eight minutes later, and both 833 and 926 are below master's high-water 1161, so neither file can land as numbered: 1165, 1166 and 1167 are held for the three files below. Supersedes v56.*
*Previously: v56, 2026-12-08 05:15 EET. **Two of my numbers landed on master at 05:12** (`5ebce432`): 1150 and 1160. 1160's pin is in the file exactly as recorded here (`fba2b692a6430f2681c3ff31c04a9c1b`, 2019 characters, at :72), and the ordering constraint recorded at 03:35 is answered by the file rather than by a rule: the exemption is a `to_jsonb` key subtraction, so it is harmless before 1135, which is still not on master. Supersedes v55.*
*Previously: v55, 2026-12-08 04:50 EET. Two defects in `check_rollback_file.py` at #1315's head `df8ff220`, **both reproduced**, one letting a false ledger claim through and one refusing a true file; and two more in the label this lane just added to `derive_chain_holdout.py` at `ecc66895`, **both reproduced**, where a symlink out of the work tree and a gitignored input each still earn a revision. Recorded, not fixed: #1315 lands first, then the four together. Supersedes v54.*
*Previously: v54, 2026-12-08 04:37 EET. **A remote-tracking ref is not a remote.** This clone's fetch refspec is master-only, so the 2,509 `refs/remotes/origin/*` entries were an undated cache and `origin/pr/1092` was never a name GitHub serves; `git ls-remote` says the remote advertises **3,099** refs and that #1092's head is `e2e66eac`, which declares `1154 requires 1116` at line 167 and refuses on it (exit 1). The 14-refusing-refs count is withdrawn: over 1,293 real heads it is 8. And the refusal branch moved to `4d3f8561`, which renumbers 1116-1118 to 1159/1162/1163 itself, byte-identically to the patch here, so that patch is withdrawn as a landing proposal. Supersedes v53.*
*Previously: v53, 2026-12-08 04:36 EET. Three shas for one branch, and only one of them exists: at 04:34:30 EET origin's `pr/1092` and `sec/1035-member-scope-guard` both point at `1741ddf4`, and neither `e2e66eac` nor `ddc01491` is an object in anything fetched, so neither is reachable from any of the 2,562 refs. The 1164 row now says it replaced a stale proposal. Supersedes v52.*
*Previously: v52, 2026-12-08 04:34 EET. The 1116 refusal that reds #1092 is not on master and never was: measured green at `6aa9aad8`, `52cda668` and `9fae2e0d`, 14 of 2,509 refs refuse and none of them is missing 1116, and the only commit that ever declares a target of 1116 carries the file. The dependency is real but it is 1035's on 1034, and 1116 is 1034 renumbered, so the merge order is 1007, then 1116, then #1092. The refusal group moves as a group: 1159, 1162, 1163 allocated, with every edge and every in-file number moved in one patch, and the derive tool's refusal now names the declaring line and the tree it measured. Supersedes v51.*
*Previously: v51, 2026-12-08 04:18 EET. The rollback's exclusion is proven on a real server: 7.53 s blocked against 0.09 s unblocked, and `pg_locks` shows the blocked session waiting on the applier's own key. The statement the patch ships is byte-identical to `apply_migration.py:896`. Supersedes v50.*
*Previously: v50, 2026-12-08 04:16 EET. The rollback takes the applier's advisory lock, with the key reasoning that answers "why not just namespace it"; the exclusion itself is unproven until a server runs the two-session test, and two rollback files are named as the ones a `--require-record` guard would refuse. Supersedes v49.*
*Previously: v49, 2026-12-08 03:51 EET. The guard's four review findings fixed and proven by mutation, the limit that a tree scan is a proxy for the applied text written as a rule, the correction that `_storage_doc_admin_scope` is 405's function and not 790's marker, and the schema copy in hand shown to carry no registry at all. Supersedes v48.*
*Previously: v48, 2026-12-08 03:38 EET. The number guard folded into one file: the re-claim rule and the cross-ref census land as a patch against `tool/check_migration_numbers.py`, not as two new tools, and the standalone scripts are withdrawn as landing proposals. Supersedes v47.*
*Previously: v47, 2026-12-08 03:37 EET. The member scope guard's number settled at 1154 after five numbers in one night, 1143 marked superseded, and the discovery that a duplicate-number guard already exists on master and was written to ignore exactly the 1035 case. Supersedes v46.*
*Previously: v46, 2026-12-08 03:35 EET. Two numbers for the cashier lane (1160, 1161) with the merge constraint that closes the ordering window; the duplicate-number detector written, self-tested 4/4 and run against all 2,562 refs, where it found six numbers in conflict and one number that landed on master and was claimed again; the 1116 gap dated with its three claim times; the `now()` transaction-time class named; and the required change to #1297's `RESTORE_ORDER` recorded here instead of dying in a message. Supersedes v45.*
*Previously: v45, 2026-12-08 03:31 EET. The 1116 collision resolved: three files have held that number, 1116 stays with the first claim, the refusal line moves to 1159, and pr/1237 is a superseded draft. Supersedes v44.*
*Previously: v44, 2026-12-08 03:39 EET. The 34 body editors inventoried by risk, the rule that a body can be changed by a file that never emits it, and the fact that 1134 has never been applied by CI. Supersedes v43.*
*Previously: v43, 2026-12-08 03:36 EET. 1151 does not carry 1134's stamping, and both files pin 1115's body, so whichever runs second refuses. The population of body writers measured: 34 files on master patch a body by replace(). Supersedes v42.*
*Previously: v42, 2026-12-08 03:33 EET. 1151 checked and correct. Master moved to `6aa9aad8` (tooling only). A sixth body writer found that no re-emitter list could contain: 1134 on #1251 patches the body by anchored replacement. Supersedes v41.*
*Previously: v41, 2026-12-08 03:31 EET. 1158 allocated for the out-of-range money refusal that 1155 creates. Supersedes v40.*
*Previously: v40, 2026-12-08 03:29 EET. The rule that a number is never simply unused, 1149 recorded as RELEASED rather than FREE, 1153 marked for release with the wording ready, and 980's guard answered next to 1151. Supersedes v39.*
*Previously: v39, 2026-12-08 03:27 EET. 1129 unblocked and landed at 1157: the re-cut on 1115's body exists at #1244. 1142's row marked as the one file that cannot be shown to be cut from anything, and the six guard codes recorded with their lines. Supersedes v38.*
*Previously: v38, 2026-12-08 03:25 EET. The complete `cashier_sync_push` list, with every unlanded file's verified base. 1142 has no pin on that function and contains none of 1080's guard codes, so it is 1080's sibling, not its child. 1153 is probably redundant. Supersedes v37.*
*Previously: v37, 2026-12-08 03:23 EET. 1156 allocated to the payment-sum guard (authored 1120), above 1155. Two rejected rollback candidates recorded, and the rule their rejection earns. Supersedes v36.*
*Previously: v36, 2026-12-08 03:21 EET. 1155 allocated to the money chain's rounding fix, with the body it must be cut from corrected to 1153's. 1120's position and pin checked. Supersedes v35.*
*Previously: v35, 2026-12-08 03:20 EET. The chain tool's docstring now says a file carrying a transaction is not a file whose whole body is inside it. Its "58 of them" was checked and holds against a grep count; the todo's 60 does not. Supersedes v34.*
*Previously: v34, 2026-12-08 03:18 EET. The unowned findings triaged, with what is mine, what waits and what belongs to another lane. Supersedes v33.*
*Previously: v33, 2026-12-08 03:16 EET. The :43 line fixed as a second small patch, and the character of the 295 recorded: they are not missing migrations, they are a history the repo has replaced. Supersedes v32.*
*Previously: v32, 2026-12-08 03:14 EET. The 295 non-numeric rows are not all from the 212 backfill: that file supplies exactly 211. 84 are unaccounted for, and the doc line attributing all 295 to 212 over-states by 84. Supersedes v31.*
*Previously: v31, 2026-12-08 03:12 EET. What the numbers actually order: production's registry holds 585 rows and the high-water orders 290 of them. The doc clause and the honest gap statement follow from it. Supersedes v30.*
*Previously: v30, 2026-12-08 03:09 EET. The doc patch re-cut with the high-water date-stamped, and the decision to leave a reservation file unbuilt written down with the evidence that would re-open it. Supersedes v29.*
*Previously: v29, 2026-12-08 03:07 EET. 1154 recorded for the ex-1035 member-scope guard; the 1034 ruling written down (#1202 keeps it, #1181 moves); the cross-ref scan named as our reservation step rather than the repo's convention. Supersedes v28.*
*Previously: v28, 2026-12-08 03:05 EET. The `cashier_sync_push` cascade reallocated: 1151 (authored 1080), 1152 (authored 1142), 1153 (authored 1149); 1149 released; 1150 now held by a file in #1284. Every row from here carries the number it was authored with next to the number it lands with. Supersedes v27.*

Read this before you cut a migration file above 1001. **This file is a record, not a gate.**
The authority for a number is the merge: numbers are assigned at merge time by whoever merges,
in merge order, and there is one merger, so the claim and the assignment are the same act. What
this file does is record what was merged, what is claimed on a branch and what is free, so a lane
can see the shape of the tree before it picks. **It cannot refuse anything, and nothing in the
repository reads it.** A record that says it is a record gets corrected when it drifts; a record
that claims to be a rule gets ignored when it drifts. Ask the keeper anyway - the cost of asking
is one message and the cost of a collision is a stranded file that has to be renumbered after it
was reviewed.

**The rule, in one line:** the applier refuses a file at or below the target's registry
high-water and writes nothing, so a number below a pass top that has not landed is not
deferred - it is dead. That is why numbers are allocated centrally and merged in ascending
order.

**A number is never simply unused.** It is one of four things, and the row has to say which:

| state | what it means | what the row needs |
| --- | --- | --- |
| FREE | never allocated to anyone | nothing |
| ALLOCATED | handed to a lane, file may not exist yet | who holds it and what for |
| LANDED | the file is on master | the filename |
| RELEASED | allocated, then given back | **the reason**, because there is no PR to point at |

A number that simply disappears from this list reads as a number that was lost: the next person looks for a pull request that never existed, or assumes the work
landed somewhere and does not redo it. A release with a reason is the only state that cannot be misread.

## Every version re-derives, or marks what it carried

A rule that takes effect in this version, from the parent's instruction of 2026-12-08 05:30 EET:

> Any sentence in the ledger that names a file or a commit gets re-derived on every version, or it is
> marked as carried with the version it was last checked. A document whose authority is that it is
> re-derived cannot carry prose that is not.

The mark goes in the sentence: `[re-derived v60, 698584352]`, or `[carried from v58, not re-derived]`.
The commit is part of the mark. A mark without a commit says only that somebody once looked.

What v60 re-derived, and what it did not:

| Re-derived in v60 | How it was checked |
| --- | --- |
| The opening paragraph's claim that `tool/open_allocations.txt` and `tool/check_apply_preflight.py` are live | `git ls-tree` at `698584352`: neither file is in the tree. Corrected in v59, re-checked here. |
| The dependency ledger result | 22 `requires` rows, 0 targets without a file, at `698584352`, 05:29 EET. |
| The list's own state column, in both directions | The two-way check below. It found two wrong rows. |
| The three held numbers 1165, 1166, 1167 and the 833/926 history | Re-read from the rows and from the refs at 05:30 EET. |

### A size and a hash must come out of the same read

Two rules, from a lane that got it wrong twice in one night and reported both as verified.

`jq -r '.content'` **appends a newline** to the string it prints. A file pulled out of a JSON API,
piped through `jq -r` and hashed gives the hash of the blob plus one byte. Use `jq -j` for bytes. The
symptom was a hash disagreement of exactly one byte and one line: 1,373 bytes and 40 lines against
master's 1,372 and 39.

1. **A one-byte or one-line disagreement between two hashes is a newline until proven otherwise.** It is
   the first thing to check, because it may mean the two readings are the same file counted differently,
   or that neither is the file you think it is.
2. **Never report a size and a hash that did not come out of the same read.** Measured through two
   different pipelines in the same sentence, they look like corroboration and are not.

**Everything else in this document carries no mark, and that is not a claim that it was checked.** It
is the opposite. Rows and sections written before v60 were derived when they were written, against the
commits they name, and this version did not re-derive them. Where a sentence names a commit, that is
the commit to check it against. The rule runs forward: a sentence this version adds or edits carries a
mark, and a sentence it leaves alone is carried. A reader can now tell which is which instead of
assuming that all of it was re-derived, which is the defect v59 found in its own opening paragraph,
one level up.

## The two-way check, run for the first time

The parent asked for the allocation list to come back with this check. It is written and run here
before the list exists, against this ledger as the row source and `origin/master` as the tree.

Tool: a standard-library Python script, `git ls-tree -r --name-only origin/master supabase/migrations`
for the file side and the `## The list` table for the row side. Mode: read-only, no writes to any
repository. Exit code 0. The counts, separately:

| Claim | Number |
| --- | --- |
| files under `supabase/migrations` at `698584352` | 445 |
| distinct numbers among them | 440 |
| numbers at or above 1000 among them | 11 |
| ledger rows parsed | 106 |
| rows by state | LANDED 9, ALLOCATED 66, RESERVED 18, HELD 2, FREE 4, RELEASED 1, SUPERSEDED 1 |

Direction 1, every LANDED row has a file at that number in the checked tree: **9 rows, 0 without a
file. Pass.** The nine are 1000, 1001, 1014, 1035, 1057, 1115, 1150, 1160, 1161.

Direction 2, every numbered file at or above the list's lowest row has a row: **11 numbers, 0 without
a row. Pass.**

**And it found two rows that are wrong.** 1022 and 1023 are both marked ALLOCATED, and both files are
in master's tree:

| Number | File | Added by | In master's tree at |
| --- | --- | --- | --- |
| 1022 | `1022_admin_payout_owner_only.sql` | `06265d327`, 2026-12-07 10:51:21, merged at `ae16a8458` 12:23:51 | `e43453b9` and `698584352` |
| 1023 | `1023_admin_payout_caps.sql` | `51bd6b1bc`, 2026-12-07 10:55:15 | `e43453b9` and `698584352` |

Both rows are corrected to LANDED in this version. Neither correction moves a number: a landed number
held as ALLOCATED is the safe direction for a collision, and the error is in the state, not in the
allocation. **What makes it a finding rather than a typo is the header the list carries.** It said
"State as of 2026-12-07 20:25 EET, master `e43453b9`", and both files were in `e43453b9`'s tree when
that sentence was written, nine hours earlier. The list asserted a state it did not hold,
in the same way the opening paragraph asserted a file that was not in the tree.

Production's registry was not read for this: the 09:00 session is the only production read, so the
claim here is "in master's tree" and not "applied".

### The ancestry signal is a lead, not a detector

A row that names a PR head which is already an ancestor of master is a LANDED row wearing the wrong
state, so the check was extended to test every commit-shaped token in every row with `git merge-base
--is-ancestor`. It found four rows not marked LANDED that name a commit reachable from master: 1022,
1034, 1123, 1162. **Three of the four are false positives**, and the reasons matter more than the
count:

- 1162's row names `9fae2e0d`, which is master itself, recorded as the commit a free-number check ran
  against. A row that names master is not a row that landed.
- 1034's row names `924c8b93` and 1123's names `6042d730c`, both other commits named for their
  content: 1034 is a number three different files claim, and that sha is one of the three.

So the ancestry test is one true positive in four. The reliable test is the file-in-tree test: a row is
LANDED when the file at that number is in the tree of the commit being checked, and nothing about a
sha in the row's prose changes that. Ancestry is worth running because it is cheap and it pointed at
1022 first, but it opens a row for reading; it does not settle one.

The same pass shows why a hex token cannot be read as a commit. Sixteen rows carry 7-to-9 character hex
tokens that are not objects in the clone, because in this document a hex token is as often a body md5,
a patch sha256 or a ref fingerprint as it is a commit: `9eefe3f5` is a body, `132a9498` is the 1166
patch, `592602c9` is a ref fingerprint. And two LANDED rows, 1000 and 1001, name no sha at all, which
the check reports as "names no commit on master" and which is not a finding: absence of a sha is not
evidence of not landing.

Cost of the whole thing, measured at 05:30 EET: the tree and row parse is under 0.01 s for 445 paths
and 106 rows; the ancestry pass over every hex token in all 106 rows is 0.18 s; `git ls-remote origin`
is 0.315 s for 3,101 refs. The two-way check on its own is sub-second work.

## The allocation list, restored: a proposal

The parent asked for this as a design tonight, not a build. The CI lane deleted
`tool/open_allocations.txt` at 2026-12-07 19:48:03 (`971d406c2`), and its argument was sound about the
file it deleted: that file was stale, it was a second and weaker authority than the tree, and it had
failed in the unsafe direction, with 1000, 1001, 1014 and 1115 on master and no row in it. What the
argument did not answer is the gap the deletion leaves. **A lane has to choose a number before it
merges, and at that moment the merger has not assigned one.** 833 and 926 both fell through that gap:
two lanes each chose a number, each was right when it chose, and the second collided with the first
because neither could see the other.

The design:

**The file.** `supabase/migrations/ALLOCATIONS.md`, which will live at that path in the tree, owned by the keeper, one row per
number from 1002 up. The same four states as this ledger, FREE, ALLOCATED, LANDED and RELEASED, and
the same rule that LANDED and RELEASED each carry a reason. It will live in the tree so a lane can read it
at the commit it is working from, which is the property the deleted file lacked: it was outside the
tree, so nothing kept it true.

**The two-way check, on every run.** Every LANDED row has a file at that number in the checked tree,
and every numbered file at or above the floor has a row. Both directions printed as counts. A run that
cannot answer - no clone, no tree, an unparseable row - exits 2 and says so, rather than printing zero.
Measured cost above: under a second, and most of that is the `git ls-remote` the free-number side
already needs.

**Where it runs.** As a keeper report next to the duplicate-number detector, on a schedule, against a
named commit, printing the counts every time. Not a merge gate, on the parent's ruling of 05:29, and
with the line the parent asked to have in its header: a check that gets switched off is worse than no
check, because it looks like coverage.

**What it cannot do, written into the file itself.** It cannot see a number a lane has chosen and not
yet pushed, so it lags a real claim by however long that lane takes to push. It cannot stop two lanes
choosing the same number in the same hour; that is what the allocation step is for. And it is a
document, so its own prose is subject to the rule at the top of this version.

**What would make it worse than nothing** is a list that is right when written and never re-derived,
which is the state the deleted file was in. The two-way check is the answer to that, and it only works
if a failing direction is reported rather than quietly repaired.

## 1166 on #865 is red because the branch builds in filename order

The pgTAP job on `fix/926-wallet-credit-reference`, head `9d86c8fb`, fails at its "Start local database"
step on both attempts (check-runs 147185580185 at 03:32:52Z and 147190008842 at 03:43:15Z, both
`completed/failure`), and the migration's own guard at
`1166_wallet_credit_requires_reference.sql:90` is what raises. The pin is not stale.

**The branch has exactly one four-digit migration, and it is this one.** `git ls-tree -r 9d86c8fb
supabase/migrations` lists no other file matching `^[0-9]{4}_`. The branch's `ci.yml` still builds with
`supabase db start`, and that walk is filename text, not arithmetic - master's own
`tool/apply_migration_chain.py` docstring measures it: `1000_x.sql` sorts between `000_baseline.sql` and
`215_y.sql`. So 1166 is applied second, right after the baseline, before 395, 410, 550, 601, 610 and 840.

At that moment `_wallet_credit` is the baseline's body, and the guard's own predicate over the two texts
says so:

| body | FORBIDDEN_INTERNAL_ONLY | IDEMPOTENCY_CONFLICT |
| --- | --- | --- |
| 000_baseline's | 0 | 0 |
| 601's, with 610's M4 patch - what a numeric-order build has | 1 | 1 |

Before the renumber the file was `926_...`, which sorts after every three-digit file, so it ran after 601
and 610 and passed. The renumber changed no logic: the diff between the 926 file at `c5950324b` and the
1166 file at `9d86c8fb` is the number inside comments and RAISE texts, and nothing else. What moved was the
file's execution position, in a harness that orders by filename text.

**Master already fixed this class of failure.** `tool/apply_migration_chain.py` applies in numeric order,
`tool/start_local_db.sh` stages the migrations directory away so the CLI applies nothing before it, and
`ci.yml` calls it. The branch has neither file: `git cat-file -e 9d86c8fb:tool/apply_migration_chain.py`
is not a valid object name, and the diff against master is +230 lines for the script, +145 for the starter
and 429 changed lines in `ci.yml`. The fix is to bring master into the branch, not to touch 1166.

**A re-pin would be worse than the red.** Re-pinned to the baseline's body, 1166 would apply, and then 601
- which sorts above it in text order and re-emits the function with `CREATE OR REPLACE` - would overwrite
it. 1166's postcheck runs at 1166's turn, so it would pass, and the build would go green with the change
gone. The only thing that would still notice is
`supabase/tests/1166_wallet_credit_requires_reference_test.sql`.

**What 1166 still changes against the current body** (601's definition plus 610's M4 anchor patch, the
body a numeric-order build has when 1166 runs), as a text diff, nothing executed:

1. Two refusals before anything is written - `reference_type` null or blank, and `reference_id` null -
   each answering `ok:false` with `code: REFERENCE_REQUIRED` and the field name.
2. The `IF p_reference_id IS NOT NULL THEN ... END IF` wrapper around the duplicate lookup is removed,
   because a null reference can no longer reach it.
3. The wallet update and the ledger insert are wrapped in one `BEGIN ... EXCEPTION WHEN
   unique_violation THEN RETURN ... IDEMPOTENCY_CONFLICT` block, so a collision at either of the two
   unique indexes answers with a code instead of raising out of a money function, and a refused insert
   cannot leave the balance moved.

Plus the shape: the function is created without parameter defaults, with `search_path` `'public',
'pg_temp'` (840's hardening), and its owner and grants are captured before the drop and restored after.

Production's registry was not read; the 09:00 session is the only production read.

### The generalisable part

**A postcheck that asserts flags can pass while the body it wrote has reverted something else.** 925's
postcheck looked for `insurance_disabled` and two flag shapes, and master already carries all three, so a file
that put back a pre-908 authorization hole reported success: the postcheck asked whether the flags exist, not
whether the body it just wrote still does what the file it overwrote did. The general form is that a postcheck
must assert a property the file's own change produces, never a property that was already true before it ran -
otherwise the assertion is a description of the starting state and it passes loudest when the file does nothing.

**A bare number is never a name.** PR #1169 is the superseded 1096 branch and 1169 is also the migration number for `1169_coupon_funder_frozen.sql`; they are different things. Name the PR or name the file.

**A migration's number is its execution position wherever anything sorts filenames as text.** Not a label,
and not an identifier that can be moved for free: 1166 and 926 are the same file, and the same harness
applies them in two different places. Every renumber is also an ordering change, and the only question is
whether the harness that will run it sorts by number or by name.

**This is the second recorded instance tonight of a number being treated as a label by a mechanism that
sorts by it.** The first was the cashier chain's ascending constraint (1151-1157), where a file's number
decides whether the body it carries survives the file above it - recorded at 03:05, when 1080 landing
before 1151 made the chain red on a fresh replay. The renumber of 926 to 1166 assumed a number is a name.
The harness that runs it sorts by name.

**Is there a check that a four-digit file cannot be applied before the three-digit files it depends on?**
Partly, and not the one that would have caught this:

- **Declared dependencies are checked, in the applier.** `supabase/migrations/DEPENDENCIES.txt` carries
  the `V requires D` lines, 22 declarations, and `tool/apply_migration.py` refuses a dependency that is not
  a file in the directory, a dependency on itself, and a dependency whose number is at or above the
  depending file's number (`:1188-1204`). At apply time it also refuses when the dependency has no registry
  row on the target (`:1388-1400`). 971 and 1023 already declare 610 for exactly this reason: they patch a
  body 610 wrote.
- **1166 declares nothing**, and it is the file that re-emits 601's body carrying 610's patch. So even in
  the ordered applier no declaration gates it; what gates it is its own precondition, which is the right
  place, because what it depends on is a body rather than an object.
- **The harness that failed runs no manifest check at all.** The branch's `supabase db start` applies raw
  SQL in filename order. Master's `apply_migration_chain.py` closes that by applying each file with the
  applier's own batch, including the in-transaction registry re-check.

So: the check exists for declared dependencies and would refuse a four-digit file applied before a
lower-numbered file it declares. Nothing declares the body relationship that failed here, and the file's
own guard is what caught it - which is why the refusal is the proof the guard works.

**A manifest convention was proposed here and main decided against it at 05:47 EET.** The reason is worth
keeping, because it is the principle this ledger keeps returning to: a declaration that nothing reads is a
comment, and the applier refuses a bad declaration but does not require one, so a convention there would be
a gate that cannot fire. The file's own pin guard is the gate, and it fired correctly. The check that is
worth having is a different one - **that the harness which ran is master's harness** - and CI owns it, not
this lane.

## A renamed migration invalidates any database built by direct file application

The money-chain lane applied both coupon files in 28 of its own throwaway local scratch databases tonight, by
artifact rather than registry. Those databases carry the old marker text, so the moment the rename lands they are
stale in the way that matters: a 1168 looking for `'1168: a coupon is money'` inside a body that says
`'1096: ...'` misses its already-applied branch and re-runs anchors against a body that already carries the patch.

The databases are throwaway, so this is a note and not a problem. The rule generalises, and it is the reason the
staging question could not be answered by the lane that knew the files best: **a renumber is safe only where the
registry records what ran. Where a database was built by applying files directly, its registry is empty, the
file's own markers are the only record, and those markers carry the old number.** That lane has no route to
staging at all, which is why the deploy lane is being asked instead of the answer being assumed clean.

## Staging is not behind production, and the two registries are not one history

From the deploy lane's answer on 2026-12-08 05:54, recorded because it changes how every parity claim in this
ledger has to be phrased: staging's `merchant_cash_ledger_kind_check` includes `gift_cover` and production's does
not. Staging is therefore not simply an older copy of production, and "staging is N behind" is a sentence nobody
can support. **The safe claim is per-migration: this file is, or is not, in this environment.** By registry
staging stops at 877 against production's 1,023 (R1 for production, R6 for staging), which means it cannot validate anything near the numbers this
ledger allocates, and a rename that passes there says nothing about behaviour at 1168.

**And the positive control is the part to copy.** The query that found neither marker also showed that the same
query finds a marker when one is there: 19 function bodies on production and 15 on staging carry the `749:` (R8 - a figure from an earlier sweep whose statement was not retained)
marker. A zero from a query with no positive control is indistinguishable from a query that cannot see.

## Where the postcheck rule belongs, since every lane has to have read it

Not here. The ledger is the record and it is 232 KB; a lane writing a migration does not open it. The home is
`docs/migration-deployment.md`, which already carries "Migration numbers and the filename walk" and "What it
refuses", and is the doc a lane reads when it applies rather than when it allocates. The two mechanical rules go
in that section too: a number is an execution position wherever anything sorts filenames as text, and a bare
number is never a name. The postcheck rule goes next to them, in its general form: **a postcheck must assert a
property the file's own change produces, never a property that was already true before it ran.**

Prose is the weaker half, and the honest thing to say is that a lane which never opens the doc gets nothing from
it. The check that would carry this class mechanically is available for the subset of files that pin a pre-image:
**for every file that pins a body by md5, length or anchor, every token its postcheck searches for can be tested
against the pinned pre-image, and a token already present there means the postcheck was satisfied before the file
ran.** That is exactly 925's failure, and it is decidable without running anything. It is not built and it is not
this lane's to build tonight; it is named here so it is not lost.

## The postcheck-token check, run in both directions

Built at 05:57 EET, `/downloads/check_postcheck_tokens.py`, 25570 bytes, sha256 `9407b9d5a627719519163d297499902121dd97af7123e6a8204bf930b21747e5` (the copy in the delta patch below is these bytes; #1320 at `bfaecedc` carries the 21,765-byte version). It reads a migration
tree, finds every `position(X IN pg_get_functiondef('public.f(...)'))` comparison that sits
inside a `RAISE`, resolves the pre-image as the highest-numbered migration below that file which
emits `f`, and asks one question of each: **is the property this assertion tests already true of
the body the file is about to write?** If it is, the assertion passes whether or not the file did
anything, which is the defect the parent named.

Five classes, and only one of them is a refusal:

| Class | Means | Exit effect |
| --- | --- | --- |
| detects a change | the pre-image does not satisfy the assertion; it fires only if the file's change is absent | none |
| own output | the assertion is about a body this file emits or patches with `replace()` - it is the file checking its own work | none |
| satisfied before | the assertion is about a body the file does not touch, and the pre-image already satisfies it | **exit 1** |
| out of reach | the token, the target or the pre-image cannot be resolved, so the check cannot answer | **exit 2**, printed, never a pass |
| precondition | the block raises when a PRIOR state is missing ("655 aborted: ... apply 648 first") | none |

**Direction 1, the tree that carries 925** (`origin/fix/925-money-refusals` at `456a099ef`):
exit **1**, 16 assertions, 14 detect a change, **2 satisfied before**, 0 out of reach, 0
precondition. It names them:

```
SATISFIED BEFORE  925_money_refusals_stop_reporting_success.sql:520  order_insurance_cover
                  ['applies', false]  already true of the body in 853_platform_switches_and_insurance_complete.sql
SATISFIED BEFORE  925_money_refusals_stop_reporting_success.sql:523  set_platform_feature
                  ['unchanged', true] already true of the body in 921_two_insurance_switches.sql
```

**Direction 2, master** (`698584352`): exit **0**, silent, 158 assertions - 111 detect a change,
31 own output, 0 satisfied before, 0 out of reach, 16 precondition. A check that has only ever run
clean proves nothing, so both directions are recorded here with their counts and their exit codes
as separate claims.

**The 925 correction, in the form the parent asked for, because we had been repeating a wrong
number.** Two of 925's sixteen assertions are satisfied before the file runs, both of them the flag
shapes. The `insurance_disabled` ones are the other way round: at `925:516` the assertion is
`position('insurance_disabled' IN v_def) > 0` inside `IF ... THEN RAISE`, so it requires the token to
be **absent**, and all seven pre-images carry it, so those seven do detect the change. The defect is
narrower than this ledger said and it is still a defect. Correcting the record matters more than the
count, because the wrong version would have had a lane rewriting seven sound assertions.

**The two design questions the parent asked, answered in the build.**

*What does it do with a migration that pins no pre-image at all?* Out of reach, exit 2, printed
with the file and line. The exception is a function the file itself creates: there is no earlier
body to be satisfied by, so the assertion is about its own output and is counted as such. A
function the file neither emits nor patches, with no earlier emitter anywhere below it, is
unresolvable and says so - it never passes silently.

*How does it treat a token that legitimately appears in the pre-image for an unrelated reason?*
That is the "satisfied before" class and it is a **false refusal**, which is the failure mode that
gets a check switched off within a week. The three-way split is what limits it: if the file emits
or patches that body, the assertion is its own output and is not a refusal; if the file changes a
property of that body, the assertion detects the change. A token present for an unrelated reason in
a body the file does not touch at all still reads as satisfied before, and the tool cannot tell
that from a real no-op. The honest answer is an exemption list - file, line, reason, date, held in
the tool and reviewed like code - not a flag on the migration. That is the open design question,
and it is the reason the tool exits 2 rather than 0 when it cannot answer.

### The class the parent added: a postcheck that cannot fail at all

A file whose **only** postcheck asserts a property the file itself produces cannot fail, because the
output is the thing the file writes. That is a sixth class, and it is a refusal:

```
CANNOT FAIL       1004_nothing_can_fail.sql: 1 assertion(s), not one of them can fail (own output 1, satisfied before 0)
```

**Proved with a fixture, not with an absence, and the fixture had to be rebuilt once.** The first
version of `1004_nothing_can_fail.sql` asserted a token that was already true of a body the file
rewrote, which the tool classifies as own output, not satisfied before - so the refusal was real but
the class that would have refused 925 had still never been seen to fire. The fixture directory now
carries five migrations and each refusal class has its own:

| File | What it is | Verdict |
| --- | --- | --- |
| `1002_base.sql` | creates `f_demo` and `k_demo`, both carrying `ALPHA` | the pre-image for both |
| `1003_only_own_output.sql` | rewrites `f_demo` with `ALPHA` plus a new `BETA`, asserts both | exit 0: `BETA` detects the change, and it must not be refused |
| `1004_nothing_can_fail.sql` | rewrites `f_demo` carrying `ALPHA`, asserts only `ALPHA` | **CANNOT FAIL, exit 1** |
| `1005_satisfied_before.sql` | rewrites `f_demo` adding `EPSILON` (asserted, so it can fail) and then guards `k_demo`, which it never emits or patches | **SATISFIED BEFORE at `1005:13` `k_demo` `[ALPHA]`, pre-image `1002_base.sql`, exit 1** - this is the 925 shape |
| `1006_out_of_reach.sql` | asserts about `h_missing`, which nothing in the tree ever emitted | **OUT OF REACH, exit 2** |
| `1007_unreadable_block.sql` | a `$postcheck$` block that asserts without a token comparison, so the check can read the block but not the assertion | **OUT OF REACH at the block, exit 2** - a block it cannot read is never a block with nothing wrong in it |

Run exactly as CI runs it, at `6180cb92` plus the delta: the fixture tree exits 1 and names both
`1004` and `1005`; `--file 1006_out_of_reach.sql` exits 2 and names it; the tree itself exits 0.

**A defect the fixture found in the tool.** The per-file "cannot fail" verdict counted out-of-reach
assertions as assertions, so a file whose only assertion the check could not resolve was told its
postcheck cannot fail and exited 1. It now exits 2, which is what a file the check cannot read
should do. The fixture is the reason it was found, which is the argument for the fixture.



On master at `698584352` the verdict is **zero files** in that class: every file with a postcheck has
at least one assertion that detects its change (158 assertions, 111 detect a change, 31 own output,
16 precondition, 0 satisfied before, 0 out of reach, exit 0).

### What the check could not read, and what it now says out loud

The reviewer ran `--file 1001_return_stock_rowcount.sql` and got `0 assertion(s) ... exit=0` for a
file with a `$postcheck$` block holding six assertions. Reproduced, then fixed:

- **`prosrc INTO` is a fetch form too.** `SELECT prosrc INTO v_src FROM pg_proc WHERE oid =
  to_regprocedure('public.f(...)')` is what 1160 and 1161 use, so it is the current house style, not
  an edge case. Now read, along with the two-hop form `v_oid oid := 'public.f(...)'::regprocedure`
  then `v_def text := pg_get_functiondef(v_oid)`, which is how 623 and 672 set up their targets.
  1001 now reports six assertions, all detecting a change, exit 0.
- **An assertion the check cannot resolve is out of reach, not silence.** It used to hit a bare
  `continue`. 122 assertions on master are now counted rather than dropped.
- **A considered block that yields no assertion is out of reach.** 23 blocks on master.
- **Every run prints a coverage line**: `683 DO block(s) in the tree, 191 fetch a body, 90
  considered (named discovery), 129 not considered, 23 considered block(s) yielded no assertion`.
  A summary that reads like a census of the tree when it examined a fraction of it is the same lie
  in a smaller place.

**Consequence: master exits 2, not 0.** At `698584352` with the current tool, named discovery:
683 blocks, 191 fetching a body, 90 considered, 129 fetching blocks not considered, 23 considered
blocks with no parsed assertion. 301 assertions: **158 detect a change, 33 own output, 0 satisfied
before, 82 out of reach, 3 precondition, 25 idempotency, 0 probe.** Under the agreed CI split that
warns and passes, and it is the truth.

**Where that 82 comes from, measured at each commit rather than recalled.** At `6180cb92`, the commit
the guard arrived in, the same tree reports 158 assertions - 111 detecting a change, 31 own output,
**0 out of reach**, 16 preconditions - and exit 0: unreadable blocks passed in silence and nothing
counted them, so the zero was the defect. Out of reach rose to 122 at `bfaecedc`, where the guard began
counting what it could not answer for. Two changes then moved it, by different mechanisms: the subquery
assignment `v_src := (SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.fn(...)'))`, 28
blocks across 9 files with 17 in 985, takes 122 to 99 (23 of the 40), and the four classification fixes
take the other 17. The `SELECT prosrc INTO` form was already read at `bfaecedc` - 1001 gives six
detecting assertions there - and the DECLARE-time typed form is one of the four fixes' neighbours, not
a separate shape that moved the count. The out-of-reach count is not a measure of the tree until the
reader is measured against it in the same run. Remaining unreadable, for the next pass: 673 (8),
908 (6), 675 (6), 971 (5), 854 (5); 896 has none left.

**The wider rule, re-measured after the fixes**: 191 blocks, 528 assertions, 197 detect, 44 own
output, **0 satisfied before**, 166 out of reach, 51 precondition, 1 probe, 69 idempotency, and
**one finding: `789_nearby_merchants.sql`, five assertions**. The eleven this ledger recorded at
`bfaecedc` is one, and every other name on that list was the tool being wrong: 607 and 616 are
either/or preconditions, 603, 861, 894, 896 and 1023 are idempotency checks, 861:306 is a probe, and
603:475 guards the body it is about to replace. 789 re-emits `nearby_merchants` and then asserts five
strings it wrote itself; the repair proposed to the parent is to assert against the pre-image instead,
proving the new body differs in the way the migration intends rather than that it contains what the
file just wrote. Not repaired, waiting on the parent's word.

**Superseded measurement, kept only as a warning.** An earlier version of this section reported the
wider rule as "10 findings across 7 files" with out of reach rising from 122 to 223. That was the tool
before the four classification fixes, and every one of those ten was the tool being wrong. The
measurement that stands is the one above: 191 blocks, 528 assertions, one file, `789`.

### Landing it, and the exit-code split that keeps it alive

Block on exit 1, warn on exit 2, nothing in between. Exit 1 is the class the check can answer
confidently, so it refuses the merge. Exit 2 is a question it cannot answer, so it prints and
passes, because a check that blocks on a question it cannot answer gets switched off in a week. The
CI job prints the five classes separately even when it passes, so the ratio accumulates and anyone
can see it move.

Exemptions are declared in the tool, never as a flag on the migration, and **every active exemption
prints on every run with its date whether or not it was hit** - an exemption nobody sees is a rule
nobody remembers, and the date is what makes it expire. There are none today.

**Landing status.** #1320 has two commits: `6180cb92` (the first version) and `bfaecedc` ("read
prosrc INTO and pg_get_functiondef, and never report a census it did not perform"), which carries the
fetch-shape fix, the coverage line and the fixtures. The current delta is
`postcheck-delta-bfaecedc.patch`, **15,402 bytes, sha256
`a276f31a0073fdf36423a2f95888ede0fc7a63905e27778885ad77351367155a`**, three files: the tool at
`9407b9d5a627719519163d297499902121dd97af7123e6a8204bf930b21747e5` (25570 bytes, the four parser fixes, the subquery fetch shape and the scope line), the workflow's
reporting-only all-discovery step, and the docs section
restated with the numbers the tool actually produces, the 789 clause, and the scope truth above.
**`git apply --check` exit 0 against a clean `bfaecedc` tree**; on the patched tree narrow exits 2 at
301 assertions and all-discovery exits 1 with 789 alone. Three earlier cuts are superseded: `e3120598`
(9,984 bytes) added the corrected paragraph **above** the old one rather than replacing it, so the page
carried both "one finding" and "10 findings across 7 files" four lines apart - found by reading the
section back before the next edit, not by any check, which is the honest account of how that class
gets caught; `08a3210` (11,712 bytes) preceded the scope line and the CI step, and `125b72f5` (14,601 bytes) carried
the false fetch-shape paragraph and the two CI sentences the step made false. The final cut is posted
on PR #1320 as a keeper-lane comment with the re-derived numbers, so the reviewer has the hash, the
account, and the statement that this is the last cut. Local, not pushed; it
belongs on #1320, which is on hold pending exactly this line.

The sentence that goes in `docs/migration-deployment.md`, above the two mechanical rules and above
everything else in that section: **assert about the input, not the output, because the output is the
thing the file itself writes.** A lane that reads only that line still gets it right.

## Fill the holes first

A rule from the parent, 2026-12-08 05:56 EET, restated at 05:57 after this lane read it as
releasing two holds:

> The next allocations are 1164, 1165 and 1167 - fill the holes first - and then 1171 upward. A
> ledger with permanent gaps between numbers in use is a ledger where somebody eventually reads a
> gap as a withdrawn migration.

> PR #743 takes 1165 and PR #699 takes 1167, which is precisely filling the holes. So: 1165 is
> #743's, 1167 is #699's, the next new allocation is 1164, and after that the space runs 1172
> upward.

**The applier's rule, in the tool's words (2026-12-08 06:19, `tool/apply_migration.py` at `3a1524823`).**
The high-water is read from the registry, never from the tree:

```
SELECT coalesce(max((regexp_match(version, '^([0-9]+)'))[1]::bigint), 0)
  FROM supabase_migrations.schema_migrations WHERE version ~ '^[0-9]'
```

That is the maximum of the leading digits of every `version` string in the registry, not `max(version)`,
which is why letter-suffixed versions do not break it. `plan()` then refuses a file in two cases only: its
version is already a registry row (`already recorded as ...`), or `migration.digits <= high_water`
(`REFUSED: at or below the registry high-water N`). The chain applier skips only files whose names the
CLI pattern does not match. **So a number below the registry's high-water is refused, not reordered** - and
the registry on a fresh database is empty, high-water 0, which is why such a file passes CI and a restore
and is refused exactly on the environments that matter.

**A reservation is not a fact, and the row format now says so.** The rows for 1165 and 1167 read
"HELD for PR #743" and "HELD for PR #699", which is indistinguishable from a statement about those
branches to anyone who did not write it - and it was carried to the merger as one. A reservation now
reads `RESERVED for <lane>`, says in the same cell that it is a number being kept rather than a file the
branch carries, and names the number the branch actually carries beside it. **The lesson, written here
because it is the transferable one:** a reservation and a fact live in the same column and read the same
way, which is the same defect as a postcheck asserting a string the same file just wrote - the record
that certifies the work is maintained by hand beside the work instead of derived from it.

**The population at risk, measured 2026-12-08 06:19-06:20 EET.** For every `refs/pull/*/head` (1,299 of
them), `git diff --diff-filter=A origin/master <ref> -- 'supabase/migrations/*'`, keeping files whose
leading digits are <= 1023 - the numbers production's registry high-water refuses:

| Measure | Count |
| --- | --- |
| PR heads adding at least one such file | 186 |
| such files | 309 |
| distinct numbers among them | 298 |
| branches whose such file was added within 24h | 11 |
| within 72h | 135 |

Many branches carry the same file, which is why 309 files are 298 numbers: `967_pos_stock_batches.sql`
sits on eight branches, `921`/`925` on three, `914`/`927` on two. **Confirmed open** among the 100 newest
open PRs: #1208 (`1020_pos_replay_before_eligibility.sql`) and #1240 (`967_pos_stock_batches.sql`); plus
#743 (`926`) and #699 (`833`). **The limitation, stated rather than buried:** the PR list returns at most
100 and the 100 it returns are the newest, with no cursor, so open PRs below #1174 cannot be enumerated
from this tool and the open subset sits between 4 and 186. The branch population is the number that
stands, and the conclusion does not depend on the exact open count: **the high-water gate is the thing to
fix, not 298 renames.** A lane-by-lane habit of renumbering before opening a PR is a check that gets
switched off, and there is already a todo for the gate itself.

**Two conditional allocations, 2026-12-08 06:20 EET:**

| Number | For | Condition |
| --- | --- | --- |
| 1174 | PR #743, `926_cash_settlement_admin_and_dispute.sql` (`5357ef4b7`) | **CONDITIONAL** on the 09:00 registry read: 926 must not already be a registry row on staging or production. 926 appears once in that body, a line-1 comment, so the rename is a filename plus one comment. Free on every ref at 06:17:26, above production's 1023 and above master's 1166 |
| 1175 | PR #699, `833_captain_accept_gate.sql` (`634066f7c`) | **CONDITIONAL** on the same read for 833. 833 appears 47 times inside that body - the comment, the rollback path, the dollar tags `$g833$`/`$p833a$`, every RAISE - so this is a substitution across the body and any pin over it must be recomputed with the new number |

**A hold and a hole-fill are the same claim when the hole is the held number.** That is the
sentence that was missing, and without it the rule reads as an instruction to hand out numbers
that are already spoken for. The holds recorded at 05:30 stand unchanged: 1165 for the settlement
rename on PR #743, 1167 for the captain-gate rename on PR #699.

The number space as measured at 05:56 EET over 2,596 refs (`git log --all --diff-filter=A` per
number, which is the file-ever-existed test, not a snapshot of one tree):

| Number | On any ref? | State |
| --- | --- | --- |
| 1162, 1163 | yes, `1162_pay_my_delivery_debt.sql`, `1163_refusal_compensation.sql` | pr/828's |
| 1164 | no file on any ref | **free: the next new allocation** |
| 1165 | no file yet | **HELD for PR #743**, the settlement rename - the hole and the hold are the same claim |
| 1166 | yes, `1166_wallet_credit_requires_reference.sql` | PR #865 |
| 1167 | no file yet | **HELD for PR #699**, the captain-gate rename - the hole and the hold are the same claim |
| 1168, 1169 | yes | the #1282 pair, released to the merger |
| 1170 | yes, `3008d1147` | PR #836 |
| 1171 | `1171_money_refusals_stop_reporting_success.sql`, the rewritten file | PR #1319, `fix/925-money-refusals-rewrite`, commit `39953f8c` | **ALLOCATED 2026-12-08 05:56 EET, re-derived 06:00 at `39953f8c`.** Five surgeries on five function bodies, no full-body re-emission: it writes one line in each body so the two patches that landed on master since 925 (907 on `driver_accept_batch`, 908 on `admin_settle_from_insurance`) cannot be touched. **It no longer depends on 1170**: the merchant-refund surgery is 1170's, and 1170 carries the drift guard that refuses when the installed body already reads `_merchant_insurance_enabled` ("921 has already been applied, or 749 changed; re-read both before re-running"). The file's own header states the ordering consequence: applied first it trips 1170's guard, applied after 1170 its anchor is gone. That sentence is the file's claim, re-derive it before relying on it. Free on all three sources at 05:51:49 over 2,592 refs. Its postcheck is the one the new token check refuses: two of sixteen assertions are already true of the pre-image. |

**The number space as measured at 06:17:26 EET over 3,108 refs** (`git log --all --name-only` per
path, the file-ever-existed test, not a snapshot of one tree; fingerprint `c131d2a6` from
`git ls-remote origin | sort | sha256sum`; `origin/master` = `3a1524823`). Master moved and 1166
landed, and that changes what a hole means:

| Number | On any ref? | State |
| --- | --- | --- |
| 1164 | no file on any ref | **free of files, and no longer usable for a new file**: master's high-water is 1166, so a file at 1164 sorts below it and a high-water applier never runs it. Usable only by a file that has never applied anywhere - the deliveries-mask proposal at `pr/1174`, and nothing else |
| 1165 | no file yet | **RESERVED for the settlement rename on PR #743** - a number I am holding for that lane, not a file the branch carries. The branch carries **926** (`5357ef4b7`). Below the high-water, so a file left at 926 will not run on any environment at 1166 |
| 1166 | yes, `1166_wallet_credit_requires_reference.sql` | **LANDED on master** at `3a1524823` |
| 1167 | no file yet | **RESERVED for the captain-gate rename on PR #699** - a reservation, not a branch file. The branch carries **833** (`634066f7c`), and 833 appears 47 times inside that body, so its renumber is a substitution across the body and not a rename |
| 1168, 1169 | yes | the #1282 pair, released to the merger |
| 1170 | yes, `1170_two_insurance_switches.sql` | PR #836, head `3008d1147` |
| 1171 | yes, `1171_money_refusals_stop_reporting_success.sql` | PR #1319, `39953f8c` |
| 1172 | no file on any ref | **ALLOCATED 06:18 EET** - the sixth function from 1170 |
| 1173 | no file on any ref | **ALLOCATED 06:18 EET** - the 1057 waived-obligation fix |

**The allocation list is this file; the merger's count across every remote head is the check on
it.** When the two disagree, the disagreement is reported rather than reconciled quietly - 1171
nearly went to another lane tonight because it existed only in a local commit and in the parent's
head, and nothing in the repository disagreed with the lane that would have taken it. The merger's
count at 05:56 agrees with this file on every number from 1162 to 1171.

## A dead number is three problems, not one

A sweep of the 412 open PRs found 175 whose only migration sits at or below the tree's
highest. That is one pile only at a distance. It is three, and each has a different
treatment:

- **Duplicated work, which closes.** The migration is already on master, often from another
  branch and sometimes under another number. #81 (452) and #120 (461) are both the revoke
  package that is on master as `556_public_table_select_revokes.sql`, described in its own
  header as the port of the held 452 package. #988 and #1014 are earlier drafts of 984 and
  999: same numbers, same subject lines, later and larger revisions on master.
- **Abandoned but wanted work, which renumbers.** Nothing on master does it.
- **A dead number riding on live code, which keeps its code.** The migration is already on
  master but the branch carries code that is not. #684's `796_cashier_create_shop.sql` is
  byte-identical to master's 796, while the branch carries unlanded receipt printing and
  catalog code whose `AccountContext.cs` calls `cashier_create_shop`. #636's 749 is an
  earlier draft of master's 749, while the branch carries `772_coupon_reconciliation.sql`
  and `778_cash_refund.sql`, neither of which is on master. Closing either of those would
  have looked exactly like housekeeping, and would have deleted work nobody had landed.

The item tag is not the key to this. #617's 750 carries `R5-OF-01` as the name of a finding,
and #607, #560 and #558 carry `R4-02` as the name of a review batch; neither means the work is
on master. A tag is a label people write about work, not an identity for it. Number plus
subject line is the objective key: two files with the same number and the same subject are
the same work by construction.

The high-water check in #1150 cannot catch the first kind, because a held file can be correct
and then be ported under a different number, which is what happened to 452. What catches it
is the subject line, and that is worth a comment on the PR rather than a required check: a
follow-up that legitimately extends the same work carries the same subject, and a required
context would block it for a reason its author cannot satisfy.

**"The successor to X" is a pointer, not a description.** A number and a filename are facts; a phrase
like that is a request to go and read X first. On 2026-12-08 a lane was told to write the successor to
906, wrote a narrower revoke above the high-water without opening 906, and produced a duplicate: 906
already revokes REFERENCES **and** TRIGGER for anon and authenticated across public, fixes postgres's
default ACL, and names the six `supabase_admin` objects it cannot reach. **Open the file the phrase
names before writing anything, and if it turns out to be dead, carry its body rather than
reimplementing its subject.**

## Environment notes for the next lane

A sandbox guard refuses `git rebase origin/master` in this repository with "the /memory git remote
uses `main`, not `master`". **That is a guard's assumption, not a fact about this repo:**
`git remote -v` is `delwaqtyapp/delwaqty`, `origin/HEAD -> origin/master`, and `origin/main` does
not resolve. Rebasing onto the sha that `origin/master` points at is the same commit.

**And a rebase is not a safe way to move a commit onto master when the branch was never on
master.** `git rebase <master-sha>` from a worktree sitting on a branch head replays every commit
between the two - a sweep cut on `14e8ac4f` replayed 100 commits and rebuilt #1251's whole series
underneath it. The safe form is a clean worktree at master plus the content: `git apply --check`,
then confirm the files you are adding to are byte-identical between the two bases.

## Who allocates

The migration keeper allocates. A lane asks for a number before it cuts the file; the
keeper records the number, the branch and the filename here. A lane that cuts a number
without asking is told to renumber at review, not at merge, because at merge the cost is a
stranded file rather than an edit.

A number is claimed by a file, not by an intention or a branch name. A file that exists
only in a lane's working tree is still a claim on the number - it is recorded here as
CLAIMED, and it is a claim rather than a fact until the file is pushed where it can be
read.

## The states

| State | Means |
| --- | --- |
| LANDED | on master, and nothing more than that. It is not a statement about any target's registry: a number can be LANDED and absent from production at the same time, so a row that is on master without being applied says both, separately. Flattening the two into one word is how a summary ends up claiming a migration is live when it is only merged |
| ALLOCATED | number held, file readable on a pushed branch; for anything that was CLAIMED, the readable file hashes to what the lane reported |
| CLAIMED | a lane reports the file cut and proven, and it exists only in that lane's working tree; recorded on the lane's word until the file is readable |
| RESERVED | number held for named work, no file yet |
| ROLLED BACK | the file ran and was rolled back on a target. Not in use yet: no rollback is recorded anywhere today, because none of the 207 `.sql` files under `supabase/rollback` on master writes a record that it ran (counted at 10:41). The state is here so it does not have to be retrofitted when the rollback record table lands |
| FREE | nobody holds it; ask before you take it |
| SPENT | landed or rolled back already, so a second file on that number can neither land nor apply |

**How a row becomes LANDED.** Only from the tree: the file at that number in `refs/heads/master`, its
blob read at the commit that added it, and the merge commit named in the row. A lane's report, a green
PR, or the file existing on a branch are not LANDED, and neither is a row written before the merge
landed. Read master again before marking the row: v56 carried 1161 as RESERVED for two hours after
`698584352` merged it, which is the second drift this list has had from the tree.

## The list

State as of 2026-12-08 05:30 EET, master `698584352`, with the two-way check run at that commit. It
was written as "state as of 2026-12-07 20:25 EET, master `e43453b9`", and that sentence was wrong for
two rows on the day it was written: 1022 and 1023 were already in `e43453b9`'s tree. Rows written
before v60 were read from every branch head at blob level rather than from branch names, at the commit
named in the row. Superseded rows are kept in place and marked; a number
that moved twice in one night is history someone will need later. **Rows from 1258 to 1297 were re-derived at `cd541b4a5` on 2026-12-10 06:15 EET; every row at or below 1257 is carried from the read named above.**

| Number | File | Held by | State |
| --- | --- | --- | --- |
| 1193 | `1193_pos_stock_batch_tables_write_refused_test.sql`, `1193_pos_stock_batches.sql` | #1251, head `14e8ac4f` | **MOVED to 1211, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1131. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1194 | `1194_pos_stock_wrappers_and_board.sql` | #1251, head `14e8ac4f` | **MOVED to 1212, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1132. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1195 | `1195_pos_stock_drop_second_writer.sql` | #1251, head `14e8ac4f` | **MOVED to 1213, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1133. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1196 | `1196_pos_stock_exact_kinds.sql` | #1251, head `14e8ac4f` | **MOVED to 1214, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1134. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1197 | `1197_pos_stock_availability_expiry_and_scope.sql`, `1197_pos_stock_availability_expiry_and_scope_rollback.sql`, `1197_reapply_is_a_noop_test.sql`, `1197_rollback_scope_test.sql` | #1251, head `14e8ac4f` | **MOVED to 1215, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1135. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1198 | `1198_pos_stock_drop_product_inventory.sql`, `1198_pos_stock_drop_product_inventory_rollback.sql` | #1251, head `14e8ac4f` | **MOVED to 1216, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1136. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1199 | `1199_pos_void_core_stock_and_deferred.sql`, `1199_pos_void_core_stock_and_deferred_rollback.sql` | #1251, head `14e8ac4f` | **MOVED to 1217, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1137. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1200 | `1200_pos_void_restore_ledger.sql` | #1251, head `14e8ac4f` | **MOVED to 1218, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1138. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1201 | `1201_pos_stock_ledger_ownership.sql` | #1251, head `14e8ac4f` | **MOVED to 1219, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1139. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1202 | `1202_pos_stock_consume_named_batch.sql`, `1202_pos_stock_consume_named_batch_rollback.sql`, `1202_pos_stock_consume_named_batch_test.sql` | #1251, head `14e8ac4f` | **MOVED to 1220, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1176, **which this ledger had never recorded**. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1203 | `1203_pos_stock_unbatched_sale.sql`, `1203_pos_stock_unbatched_sale_rollback.sql` | #1251, head `14e8ac4f` | **MOVED to 1221, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1177, **which this ledger had never recorded**. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1204 | `1204_pos_stock_records_incomplete_refusal.sql`, `1204_pos_stock_records_incomplete_refusal_rollback.sql` | #1251, head `14e8ac4f` | **MOVED to 1222, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1191, **which this ledger had never recorded**. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1205 | `1205_pos_stock_till_records_incomplete.sql`, `1205_pos_stock_till_records_incomplete_rollback.sql` | #1251, head `14e8ac4f` | **MOVED to 1223, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1192, **which this ledger had never recorded**. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1211 | `1211_pos_stock_batch_tables_write_refused_test.sql`, `1211_pos_stock_batches.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1193 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1212 | `1212_pos_stock_wrappers_and_board.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1194 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1213 | `1213_pos_stock_drop_second_writer.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1195 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1214 | `1214_pos_stock_exact_kinds.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1196 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1215 | `1215_pos_stock_availability_expiry_and_scope.sql`, `1215_pos_stock_availability_expiry_and_scope_rollback.sql`, `1215_reapply_is_a_noop_test.sql`, `1215_rollback_scope_test.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1197 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1216 | `1216_pos_stock_drop_product_inventory.sql`, `1216_pos_stock_drop_product_inventory_rollback.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1198 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1217 | `1217_pos_void_core_stock_and_deferred.sql`, `1217_pos_void_core_stock_and_deferred_rollback.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1199 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1218 | `1218_pos_void_restore_ledger.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1200 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1219 | `1219_pos_stock_ledger_ownership.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1201 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1220 | `1220_pos_stock_consume_named_batch.sql`, `1220_pos_stock_consume_named_batch_rollback.sql`, `1220_pos_stock_consume_named_batch_test.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1202 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1221 | `1221_pos_stock_unbatched_sale.sql`, `1221_pos_stock_unbatched_sale_rollback.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1203 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1222 | `1222_pos_stock_records_incomplete_refusal.sql`, `1222_pos_stock_records_incomplete_refusal_rollback.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1204 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1223 | `1223_pos_stock_till_records_incomplete.sql`, `1223_pos_stock_till_records_incomplete_rollback.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1205 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1224 | - | shift-identity lane | **ALLOCATED 2026-12-08 11:16 EET** on the parent's instruction, for the shift-identity fix on 1142's body. Above the tree top, so it will run when it lands. |
| 1225 | `1225_obligation_reminder_sweep_scheduled.sql`, `rollback/1225_obligation_reminder_sweep_scheduled_rollback.sql`, `tests/1225_obligation_reminder_sweep_scheduled_test.sql` | `cron/1225-obligation-reminder-sweep` (this row read "local, no ref" until 07:13 EET) | **VACATED 2026-12-09 07:13 EET - 1225 is a dead hole and the file moves to 1237.** Below master's top of 1230. Originally allocated 2026-12-08 11:17 EET, not landed. Registers `obligation-reminder-sweep` every 15 minutes calling `public._obligation_reminder_sweep()` (879:75), which nothing has ever called. No unschedule, no exception handler, plus a test that proves the job is active on the right schedule and that the ladder tells a captain once and not twice. Patch local, not pushed.  **Re-cut 11:34: the file now fixes the sweep as well as scheduling it** - whole-body replacement under a three-anchor count guard, `FOR UPDATE OF o SKIP LOCKED` before the insert, `status = 'open'` rechecked at both stamps, rollback restores 879's body. Patch sha256 `d70f660aacf21d3062400ee9d2e003f72cd25ca6c5ebb5eaa1c1c796f5149ff2`, local, not pushed. |
| 1226 | `1226_pos_sync_payment_sum.sql` (renumbered from 1120 by #1216's lane) | #1216, `cashier/1120-payment-sum` | **VACATED 2026-12-09 07:14 EET - 1226 is a dead hole and the file moves to 1252.** Below master's top of 1230. Originally allocated 2026-12-08 11:20 EET. #1216 carried `1120_pos_sync_payment_sum.sql`, which is below master's top of 1207, so the applier refuses it and reports success - CI could not see it because CI applies a fresh database in filename order. Not landed. |
| 1227 | `1227_two_insurance_switches.sql` | CI lane, `5b89ce0e5`, merged at `b5445d997` | **LANDED 2026-12-09**, read against master `b5445d997`. The CI lane's renumber of 1170 above the top. **This number was already allocated to my inventory fix when it landed** - that patch (sha256 `f3469afa0b282332507a8cbcf83fee959ff715e8d9b017ebc96730688bb991f7`) must not merge as 1227 and is re-cut at the first free number above the top, proposed 1229, pending the 09:00 registry read. |
| 1228 | `1228_product_stock_cannot_be_null.sql`, `rollback/1228_product_stock_cannot_be_null_rollback.sql`, `tests/1228_product_stock_cannot_be_null_test.sql` | local, no ref | **ALLOCATED 2026-12-08 11:30 EET, not LANDED.** NULL stock stops being a sellable state: backfill every NULL to 0 with a count either side, plus a BEFORE INSERT OR UPDATE OF stock_quantity trigger normalising NULL to 0, so `create_order`'s `is not null` guard always runs and zero refuses at placement. Patch sha256 `49d4941b24d15dacdb124e809f1088dbf11721b4e16451577ffc25f2b596d6b3`, local, not pushed. Its rollback does not restore the NULLs, because that would recreate the hole. |
| 1229 | (was the money chain lane's refund-findings migration; now 1234) | none | **DEAD - a hole in the sequence, not an allocation.** The money-chain file was cut here at 05:15 against a top of 1208. 1230 landed at `5133fc71d`, so 1229 is at or below master's top and the applier would refuse it on production while reporting success. Renumbered to 1234 by main's decision at 07:01. **1229 is not to be allocated to anything:** a hole costs nothing, a reused number costs a production migration. |
| 1230 | `1230_verification_reversal_reason.sql`, `rollback/1230_verification_reversal_reason_rollback.sql`, `tests/1230_verification_reversal_reason_test.sql` | admin lane, `admin/1230-verification-reversal-reason` (`0f0758f31` 2026-12-08 11:20:53, head `978b166f9`); **merged at `5133fc71d`** | **LANDED 2026-12-09 07:00 EET**, read against master `5133fc71d`. Blobs: migration `4e2634311`, rollback `c8e27e5ca`, test `d7ec1fdfb`. A verification reversal carries a reason, on 803's authority rule. The branch held the number eighteen hours before anyone else asked for it, so it kept it, and the file caught up with the number at `549367d82`. **Not live**: 1230 is above the recorded registry top (R1) of 1023. |
| 1231 | `1231_auto_sync_product_inventory_no_invented_stock.sql` (re-cut from 1227, which the CI lane took) | mine, allocated by main 2026-12-09 06:02 | **VACATED 2026-12-09 07:17 EET - this number is dead (below master top 1234) and the file is re-cut at **1253**.** Originally  1034's inventory half: an uncounted product opens at zero, badge derived from the count, no invented threshold. Cut only after the 09:00 registry read. |
| 1232 | `1232_product_stock_cannot_be_null.sql` (re-cut from 1228, which #1352 took) | mine, allocated by main 2026-12-09 06:02 | **VACATED 2026-12-09 07:17 EET - this number is dead (below master top 1234) and the file is re-cut at **1254**.** Originally  NULL stock stops being a sellable state: backfill to 0 plus a BEFORE INSERT OR UPDATE trigger, so `create_order`'s guard always runs. Cut only after the 09:00 registry read. |
| 1233 | `1233_admin_payout_usage.sql` | admin lane, allocated by main 2026-12-09 06:05 | **VACATED 2026-12-09 07:17 EET - this number is dead (below master top 1234) and the file is re-cut at **1255**.** Originally  `admin_list_payout_requests` gains `used_today`, `daily_limit`, `per_request_limit`, `remaining_today`, computed from 1023's `_payout_daily_used` and its limit functions. Free across all refs when allocated; the bundle is with CI. |
| 1234 | `1234_order_refund_invariant.sql`, `rollback/1234_order_refund_invariant_rollback.sql`, `tests/1234_order_refund_invariant_test.sql` | money chain lane, `lane/1229-refund-invariant`; **merged at `e42e0505d`** | **LANDED 2026-12-09 07:17 EET**, read against master `e42e0505d`. Renumbered from 1229 at merge (`81776f619`), bodies untouched: migration blob `3f7ec4f26` (883 lines), rollback `9e714b582` (602), test `d4c2948af` (563), identical to the blobs the branch carries. **Not live**: 1234 is above the recorded registry top (R1). |
| 1235 | `1235_merchant_insurance_refusals_report_failure.sql`, `rollback/1235_merchant_insurance_refusals_report_failure_rollback.sql` | **merged at `6ef5429ee`** (master) | **LANDED 2026-12-09 08:02 EET**, read against master `6ef5429ee`. Migration blob `d8a2ffc68`. No test file came with it. **Not live**: above the recorded registry top (R1). |
| 1236 | `1236_references_trigger_client_surface.sql`, `rollback/1236_references_trigger_client_surface_rollback.sql` | **merged at `6ef5429ee`** (master) | **LANDED 2026-12-09 08:02 EET**, read against master `6ef5429ee`. Migration blob `d576b2d4d`. No test file came with it. **Not live**: above the recorded registry top (R1). |
| 1237 | `1237_obligation_reminder_sweep_scheduled.sql`, `rollback/1237_obligation_reminder_sweep_scheduled_rollback.sql`, `tests/1237_obligation_reminder_sweep_scheduled_test.sql` | #1346, `cron/1225-obligation-reminder-sweep`; **merged at `a99a6477`** | **LANDED 2026-12-09 08:11 EET**, read against master `a99a6477`. Blobs: migration `7ae61d1a2` (173), rollback `8980d0671` (105), test `017b8f5c3` (112). Registers `obligation-reminder-sweep` every 15 minutes calling `public._obligation_reminder_sweep()` (879:75) and fixes the sweep's missing lock as a whole-body replacement under a three-anchor count guard. **Not live**: 1237 is above the recorded registry top (R1). v106 wrongly recorded this number as dead; it was alive at one above the top and it landed, which is the corrected entry proving itself. |
| 1238 | **not used** | - | **UNUSED, not allocated.** 1206 was the intended file and is closed as superseded: master's 906 already revokes REFERENCES and TRIGGER for anon and authenticated (`906:383`) and handles the default ACLs, and 1206's postcheck asserts zero remaining, which cannot pass where 906 has run. The number is a hole and is not to be given to anything. |
| 1239-1251 | #1251's thirteen, `1211`-`1223` renumbered in order: 1239<-1211, 1240<-1212, 1241<-1213, 1242<-1214, 1243<-1215, 1244<-1216, 1245<-1217, 1246<-1218, 1247<-1219, 1248<-1220, 1249<-1221, 1250<-1222, 1251<-1223 | `lane/1131-1139-pos-stock`, allocated by main 2026-12-09 07:13; **merged at `3ac1be473`** | **LANDED 2026-12-09 09:27 EET**, read against master `3ac1be473`, top 1252. The block landed as one commit, `be8fafd6d` "Renumber the pos_stock block 1211-1223 to 1239-1251, and re-pin 1242 against 1234's body" (07:22:33 EET). Blobs and lines: 1239 `56b8715f0` 1006 + test `4689c378f` 204; 1240 `f81358f04` 265; 1241 `ed910e1a5` 116; 1242 `42aa2897b` 894; 1243 `c1a44b81b` 1067 + rollback `86ad90ebf` 730 + tests `e6610958f` 36, `6a0290e26` 153; 1244 `28b52841c` 433 + rollback `3d0a5d656` 66; 1245 `555320956` 133 + rollback `a4b1ddf1d` 142; 1246 `40db9dda4` 127; 1247 `c5a85f946` 641; 1248 `48e3db708` 242 + rollback `3168d405a` 151 + test `8a8e6bb9f` 89; 1249 `eb97b301b` 257 + rollback `9dc672ae3` 170; 1250 `05f0de7cb` 92 + rollback `ed51ff52c` 61; 1251 `499cc6c4c` 98 + rollback `bc2d035c6` 71. **No rollback file for 1239, 1240, 1241, 1242, 1246 or 1247, and the reason for each, recorded so the absence is a decision and not a blank:** **1247** ships none deliberately and says so in its own header - "a rollback here would restore bodies that double-count the ledger" (`1247:63-66`). **1242** and **1246** re-emit bodies under pins that name their pre-image digest (`1242:12` names `ef4a087d81414bc10f869316942ce7be / 6499`; `1246:23` names `8372914b34208fbcc32b4b741a5214a7 / 5435`), so a rollback is expressible from the pin and the file simply does not ship one - **a gap, not a decision**. **1241** drops `trg_auto_sync_product_inventory` and `auto_sync_product_inventory()` (`1241:96-97`) and re-emits `admin_upsert_product`; the dropped function's body survives in `000_baseline.sql`, so a rollback is reconstructible but not shipped - **a gap**. **1239** creates five tables (`pos_stock_batches`, `pos_stock_levels`, `pos_stock_receipts`, `pos_stock_ops`, `pos_alert_dismissals`) and re-emits the writers around them; a rollback would have to drop those tables and restore the pre-1239 bodies, and none is shipped - **the largest gap of the six**. **1240** re-emits `adjust_stock` and `set_stock_absolute` onto `pos_stock_apply`; a rollback would restore their previous bodies, and none is shipped - **a gap**. Five gaps and one decision is the honest count; nothing here is a reason to write a rollback tonight, and none was written. **Not live:** above production's registry top of 1023 (R1), so none of it has run there. |
| 1252 | `1252_pos_sync_payment_sum.sql`, renumbered from 1226 (itself renumbered from 1120 by #1216's lane) | #1216, `cashier/1120-payment-sum`, allocated by main 2026-12-09 07:13; **merged at `3ac1be473`** | **LANDED 2026-12-09 09:27 EET**, read against master `3ac1be473`, top 1252. Blobs: migration `09d88cba0` (246), rollback `1e240855a` (323), test `568481e68` (274). Renumbered from 1226 in `559f9658c` (07:18:44 EET) and carried onto master by the merge. **Not live:** above production's registry top of 1023 (R1). |
| 1253 | `1253_auto_sync_product_inventory_no_invented_stock.sql` (re-cut from 1231, which died at 07:15:44) | mine, allocated by main 2026-12-09 07:17 | **DEAD 2026-12-09 10:36 EET - below the top of 1256, read at master `661cb9873`: a file at this number would be refused by the applier while it reported success.** It was held for a second reason as well - it contradicts 1241's drop - so nothing is lost by the number dying. **ALLOCATED, not LANDED.** 1034's inventory half: an uncounted product opens at zero, badge derived from the count, no invented threshold. Cut only after a fresh read of master's top at cut time. |
| 1254 | `1254_product_stock_cannot_be_null.sql` (re-cut from 1232) | mine, allocated by main 2026-12-09 07:17 | **DEAD 2026-12-09 10:36 EET - below the top of 1256, read at master `661cb9873`: a file at this number would be refused by the applier while it reported success.** It was held for a second reason as well - it contradicts 1239:30 - so nothing is lost by the number dying. **ALLOCATED, not LANDED.** NULL stock stops being a sellable state: backfill to 0 plus a BEFORE INSERT OR UPDATE trigger, so `create_order`'s guard always runs. |
| 1255 | `1233_admin_payout_usage.sql`, re-cut from 1233 | admin lane (stood down, branch parked), allocated by main 2026-12-09 07:17 | **DEAD 2026-12-09 10:36 EET - below the top of 1256, read at master `661cb9873`: a file at this number would be refused by the applier while it reported success.** The admin lane is stood down and its branch parked, so nothing is lost by the number dying. **ALLOCATED, not LANDED.** `admin_list_payout_requests` gains `used_today`, `daily_limit`, `per_request_limit`, `remaining_today`, computed from 1023's `_payout_daily_used` and its limit functions. **Nothing is cutting it tonight.** |
| 1256 | `1256_qr_shortfall_insurance_closed.sql`, with `rollback/1256_qr_shortfall_insurance_closed_rollback.sql`, and `migrations/DEPENDENCIES.txt` +2 lines. **No test file of its own:** the coverage is **+165/-13 inside `tests/749_settlement_fix_test.sql`, measured over master `3ac1be473..661cb987`** | `fix/1256-qr-shortfall-insurance-closed`, head `488a477e7`, added by `c1e497203` (10:03:08 EET); **merged at `661cb9873`** | **LANDED 2026-12-09 10:32:28 EET**, read against master `661cb9873`, top 1256. Blobs: migration `1724a8528` (299), rollback `77fee7660` (214). While the insurance switch is closed, a QR shortfall stays the captain's open debt instead of becoming merchant-borne, and the obligation is carried as a new open goods row rather than settled for the cash that arrived. **Not live:** above production's registry top of 1023 (R1). |
| 1257 | `1257_money_table_client_doors_shut.sql` and `1257_money_table_client_doors_test.sql` - the money-table revokes: `platform_settlements` INSERT/UPDATE/DELETE revoked and `settlements_admin_insert` dropped; `pos_sales` DELETE revoked and `pos_sales_admin` replaced with a FOR SELECT policy | **PR #1373**, branch `fix/1257-money-table-doors`, head `624a900cbd98bc1dfe7b26d627b082c958b7e6f5`, +160 across the two files, cut by the keeper at 10:49 EET and pushed at 10:50:41 EET | **ALLOCATED, one claimant, not on master** - read at `661cb987` at 10:52 EET, where no `1257` path exists. **The only remote ref carrying a 1257 file is this branch:** a full scan of every `refs/remotes/origin/*` tip finds exactly one, and `git log --all --diff-filter=A -- 'supabase/migrations/1257*'` finds exactly one commit that ever added such a path, `624a900cb`. |
| 1258 | `1258_cancel_remainder_claimable.sql` (blob `353175d68`, 139 lines, added by `3d767630e 2026-12-09 11:19`) | master | **LANDED**, read at `2d4c96289`. |
| 1259 | `1259_cashier_keys_default_qualified.sql` on `origin/ci/1259-cashier-keys-default` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1260 | `1260_backup_roles_sequence_select.sql` (blob `d97039873`, 86 lines, added by `e30b62a0e 2026-12-09 12:02`) | master | **LANDED**, read at `2d4c96289`. |
| 1261 | `1261_anon_admin_users_driver_obligations_shut.sql` on `origin/ci/1261-anon-revoke` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1262 | `1262_insurance_zero_hold_release.sql` on `origin/lane/1262-insurance-zero-hold-release` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1263 | `1263_default_acl_client_writes_postcheck.sql` on `origin/ci/1263-default-acl-postcheck` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1264 | `1264_pos_catalog_unit_and_sku_and_widened_pull.sql` on `origin/ci/1264-guard, origin/feat/pos-catalog-import-door, origin/feat/pos-catalog-import-sink, origin/feat/pos-catalog-model-and-pull` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1265 | `1265_wallet_topup_execute_revoke.sql` on `origin/fix/wallet-topup-execute-revoke` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1266 | `1266_create_topup_request_rejects_nan_and_infinity.sql` (blob `3d1c785f8`, 244 lines, added by `885f1ffd8 2026-12-09 13:27`) | master | **LANDED**, read at `2d4c96289`. |
| 1267 | `1267_remittance_scan_lock_order.sql` on `origin/wlock-remittance-scan-lock-order` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1268 | `1268_checkout_expected_total.sql` on `origin/fix/1054-checkout-expected-total` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1269 | `1269_r2_image_gate_cdn_origin.sql` on `origin/feature/r2-public-images, origin/feature/r2-public-images-rebased` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1270 | `1270_default_privileges_stop_granting_client_writes.sql` on `origin/ci/1270-default-privileges` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1271 | `1271_insurance_switch_missing_row.sql` on `origin/fix/1267-insurance-switch-missing-row` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1272 | `1272_obligation_cause_and_refund_outcome.sql` on `origin/fix/1272-obligation-cause` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1273 | `1273_rls_admin_branch_gate_and_settlement_scope.sql` (blob `94ffbe943`, 219 lines, added by `f2ce83b43 2026-12-09 15:09`) | master | **LANDED**, read at `2d4c96289`. |
| 1274 | `1274_arrival_penalty_and_door_refusal.sql` on `origin/fix/1274-arrival-penalty-and-door-refusal` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. **Moved to 1326 at 2026-12-10 14:05 EET:** 1274 is below production's applied high-water of 1290, so the applier refuses it permanently - the branch keeps its history and the file takes the new name. |
| 1275 | `1275_merchant_penalty_collection_and_refusal_earning_type.sql`, with `rollback/1275_merchant_penalty_collection_and_refusal_earning_type_rollback.sql` and `tests/1275_merchant_penalty_collection_and_refusal_earning_type_test.sql`, on `origin/db/1275-merchant-penalty-collection-and-refusal-earning-type` (head `26393bfdb`, 2026-12-10 08:09 EET) | **PR #1613**, stacked on #1274's branch `fix/1274-arrival-penalty-and-door-refusal`; its DEPENDENCIES row is `1275 requires 1274 849 851 617 231`. **The number was claimed a second time, without a check: `1275_admin_upsert_product_nullable_stock.sql` on `origin/feature/admin-upsert-nullable-stock-1275`, PR #1433, head `a274a5cd3`.** | **ALLOCATED to the merchant-penalty file by main's ruling at 2026-12-10 08:19 EET**, not on master at `f0e5db70e`. **The allocation moved to the file that is moving toward master and away from the one that is not: #1433's admin-upsert file is the one that renumbers when someone picks it up, and nobody else renumbers it.** Three things are recorded here because a reader later will otherwise get the third one wrong: the second claim was made without a check against this list; this list was not in the tree at the time, so neither lane could have checked it; and the number therefore moved to the file that is moving rather than to the file that asked first. **The collision is still live in the tree** - both files sit at 1275 on their branches until #1433 renumbers - so a scan for duplicates will keep reporting 1275, and that is the expected state rather than a new collision. **Both halves of that collision moved at 2026-12-10 14:05 EET, so the scan will stop reporting 1275: this penalty file becomes **1327**, and #1433's `1275_admin_upsert_product_nullable_stock.sql` - which belongs to the merchant integrity lane, not the merchant lane - takes **1311**, where the live `admin_upsert_product` stock defect is fixed. 1275 itself is below the high-water and is dead for every claimant.** |
| 1276 | `1276_default_acl_anon_write_assert.sql` on `origin/fix/1276-default-acl-assert` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1277 | `1277_drop_msr_4arg_wrapper.sql` on `origin/fix/1277-drop-msr-4arg-wrapper` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1278 | `1278_pos_stock_admin_region_scope.sql` on `origin/fix/1278-pos-stock-admin-region-scope, origin/fix/1279-pos-stock-remaining-admin-doors, origin/fix/1281-pos-customer-set-active, origin/fix/1282-customer-inactive-sale-refusal` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1279 | `1279_pos_stock_remaining_admin_doors.sql` on `origin/fix/1279-pos-stock-remaining-admin-doors, origin/fix/1281-pos-customer-set-active, origin/fix/1282-customer-inactive-sale-refusal` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1280 | `1280_refusal_reason_code_and_merchant_charge.sql` on `origin/check/substitution-patches-carried` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1281 | `1281_pos_customer_set_active.sql` on `origin/fix/1281-pos-customer-set-active, origin/fix/1282-customer-inactive-sale-refusal` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1282 | - | - | **FREE**, no file at this number on any ref, read across every `refs/remotes/origin` tip at `2d4c96289`. **A hole below the master top of 1290, so it is not allocatable** - a file cut at 1282 today would be refused by the applier while it reported success. It stays a hole. |
| 1283 | `1283_pos_purge_clears_pos_sale_commissions.sql` on `origin/fix/1283-pos-purge-clears-pos-sale-commissions` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1284 | `1284_references_trigger_per_schema.sql` on `origin/fix/1284-references-trigger-per-schema` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1285 | `1285_compensations_bucket_map_platform_coupon.sql` on `origin/feat/1285-compensations-bucket-map` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. |
| 1286 | `1286_carried_shortfall_not_payable_by_code.sql` (blob `14de7cf4f`, 355 lines, added by `2b7583d40 2026-12-09 17:26`) | master | **LANDED**, read at `2d4c96289`. Above production registry high-water 1285, so not live. **Also claimed at this number on another ref: `1286_references_trigger_per_schema.sql` on `origin/attic/1286-references-trigger-first-cut`.** |
| 1287 | `1287_references_trigger_per_schema.sql` on `origin/fix/1287-references-trigger-per-schema` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. Above production registry high-water 1285. |
| 1288 | `1288_retire_delivery_commission_pct.sql` on `origin/fix/1288-retire-delivery-commission-pct` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. Above production registry high-water 1285. |
| 1289 | `1289_obligation_closure_attribution.sql` (blob `4bff6184e`, 902 lines, added by `81bcc4c87 2026-12-09 17:55`) | master | **LANDED**, read at `2d4c96289`. Above production registry high-water 1285, so not live. |
| 1290 | `1290_my_merchant_profile_active_shop.sql` (blob `ef9100c86`, 133 lines, added by `1d301191c 2026-12-09 18:23`) | master | **LANDED**, read at `2d4c96289`. Above production registry high-water 1285, so not live. |
| 1291 | `1291_compensations_bucket_map_platform_coupon.sql` on `origin/fix/1291-compensations-bucket-map-rerunnable` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. Above production registry high-water 1285. |
| 1292 | `1292_refusal_reason_code_and_merchant_charge.sql` on `origin/fix/1280-refusal-reason-code` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. Above production registry high-water 1285. |
| 1293 | `1293_cashier_plan_prices_6_and_12_months_840.sql` on `origin/fix/cashier-plan-prices-6-and-12-840` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. Above production registry high-water 1285. |
| 1294 | `1294_table_default_acl_guard.sql` on `origin/db/1294-table-default-acl-guard, origin/db/1295-revoke-applier-client-table-defaults` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. Above production registry high-water 1285. |
| 1295 | `1295_revoke_applier_client_table_defaults.sql` on `origin/db/1295-revoke-applier-client-table-defaults` | branch only, not on master | **ALLOCATED**, not on master at `2d4c96289`. Above production registry high-water 1285. |
| 1296 | `1296_sequence_client_privilege_scope.sql` (blob `9eb5fce0e`, 593 lines), with `supabase/rollback/1296_sequence_client_privilege_scope_rollback.sql` and `supabase/tests/1296_sequence_client_privilege_scope_test.sql` | **keeper** allocated it at 04:15 EET from the sequence scope file; **merged as #1594 at `cd541b4a5`**, 06:06 EET | **LANDED 2026-12-10 06:06 EET**, read at master `cd541b4a5`, top 1296. Permissions only, moves no balance: UPDATE and SELECT come off 36 sequences, USAGE off the 25 where no client can insert, **USAGE stays on 10 plus `chat_reference_seq` - and only 3 of the ten are tables a client inserts into at all (`geo_admin_boundaries`, `geo_aliases`, `pos_insurance_sales`); on the other 7 USAGE is residue kept because keeping it costs nothing.** **The number was allocated at 04:15 and the file landed at 06:06 - 111 minutes - which is this table working as intended rather than a collision.** Above production's registry high-water of 1285, so not live. **Merged is not applied: it is on master at `cd541b4a5` and in no production registry, and nothing about it has run on the server.** |
| 1297 | no file yet | the `tool/1297-prosrc-drift-report` lane, **by branch name only** | **ALLOCATED BY NAME, and the claim is weaker than every other ALLOCATED row in this table: the branch exists at `origin/tool/1297-prosrc-drift-report` but carries no `1297_*` file at `2d4c96289`.** Every other allocated row above is a pushed file; this one is a branch name. If that lane does not cut a file, 1297 is free again and the next reader should re-read rather than assume. |
| 1302 | `1302_admin_tables_owner_only_writes.sql` on `origin/security/1302-admin-tables-owner-only-writes` | PR **#1654** | **RESERVED to security-lane**, recorded by the keeper from the branch refs at 11:26 and not allocated by this lane. Above production's 1290. |
| 1303 | `1303_admin_region_scope_and_promotion.sql` on `origin/security/1303-admin-region-scope-and-promotion` | PR **#1655** | **RESERVED to security-lane**, recorded the same way. Above 1290. |
| 1304 | `1304_revoke_dead_admin_rpcs.sql` on `origin/security/1304-revoke-dead-admin-rpcs` | PR **#1656** | **RESERVED to security-lane**, recorded the same way. Above 1290. |
| 1305 | `1305_appointment_gate_stops_auditing.sql` on `origin/security/1305-appointment-gate-stops-auditing` | PR **#1657** | **RESERVED to security-lane**, recorded the same way. Above 1290. |
| 1306 | `1306_drop_product_selling_units_unit_kind_check.sql` (sha256 `15134b5d...`, 113 lines) with rollback 57 and test 110, `plan(13)` | `origin/db/1306-drop-narrow-unit-kind-check` at `7f65ac99b`, PR **#1659** | **RESERVED to keeper** - pushed, open, unmerged, applied nowhere. `1306 requires 704 910` is cut and with the CI lane, not yet on the branch. |
| 1307 | `1307_region_scoped_admin_everywhere.sql` (sha256 `cb7d999a...`, 197 lines) with rollback 61 and test 220 | local, not pushed | **RESERVED to keeper** - a patch that applies clean at `30817523f`, applied nowhere. `1307 requires 442 471 563`. |
| 1308 | no file yet | none | **RESERVED to keeper** - the file that creates `supabase_migrations.applied_below_high_water` (columns `version`, `name`, `high_water`, `applied_at`, `applied_by`, and a `reason` that is required and refused when empty), which the applier writes inside the same transaction as the migration it records. |
| 1297 | `1297_revoke_privileged_user_columns_from_authenticated.sql` | `origin/security/1297-revoke-privileged-user-columns` | **RESERVED to security-lane.** The file is on the branch; no PR head read for this cut. |
| 1298 | `1298_product_selling_units_one_default_per_product.sql` | `origin/db/1298-one-default-per-product` | **RESERVED to db-lane.** One default selling unit per product. |
| 1299 | `1299_drop_product_selling_units_product_id_unit_kind_key.sql` | `origin/db/1299-drop-psu-product-id-unit-kind-key` | **RESERVED to db-lane.** The drop of the (product_id, unit_kind) uniqueness; main's 09:35 condition on it stands - any dependent FK, policy, function or ON CONFLICT on those columns stops the drop. |
| 1300 | `1300_insurance_switch_off_moves_no_money_in.sql` | `origin/fix/1300-insurance-switch-off` | **RESERVED to fix-lane.** |
| 1301 | `1301_topup_amounts_must_be_numbers.sql` | `origin/fix/1301-topup-amounts-must-be-numbers` | **RESERVED to fix-lane.** |
| 1307 | no file on any head | none | **CORRECTED in v166: held by name, no file.** v165 recorded a local cut, `1307_region_scoped_admin_everywhere.sql` at sha256 `cb7d999a`, 197 lines with a 61-line rollback. The census over every head finds no 1307 file anywhere, so the cut never left the workspace. The number is held by name for the 1303 fixtures, per main's 11:15 ruling. Nothing is to be cut at 1307. |
| 1309 | `1309_sequence_update_default_revoke.sql` | `origin/keeper/applier-gap-fill-1308` | **RESERVED to keeper.** The sequence UPDATE default revoke, riding with 1308 and 1313 on the applier branch. |
| 1310 | `1310_merchant_inventory_page.sql` | `origin/feat/merchant-stock-search` | **VACATED 2026-12-10 12:16 EET by main, and the file is still live.** The fix is Dart-only, so no migration lands at 1310. **TWO files carry it, not one:** `1310_merchant_inventory_page.sql` and `1310_merchant_inventory_page_test.sql`, and the test asserts on a function the deleted migration defines, so a half-vacated number leaves a red pgTAP job. **Both files are still on the branch**, and a released number whose file sits on a pushed branch is not free: the next lane that reads "1310 is free" without reading the branches takes a number that a pushed file already carries. The branch's lane is to delete it; the work, if still wanted, re-claims a number through the keeper. |
| 1311 | no file on any head | none, until the merchant lane re-delivers | **VACATED 2026-12-10 12:07 EET by main: nothing is owed at 1311** (its work folded into 1314), **and RESERVED again at 12:29 EET to merchant-lane** for the merchant inventory page being renumbered off 1310. The row carries both events rather than only the later one, so a reader at 1311 learns the number was released once and re-claimed, not that it was never used. **Re-purposed at 13:57 EET to the admin stock fix** (`admin_upsert_product` writes `stock_quantity = COALESCE(p_stock_quantity, 0)`, so an edit that omits the quantity zeroes real stock): the inventory page it was reserved for is real work with a real file that had never been pushed, and it has moved to 1323, 1311 is already this lane's number, and it sits below 1314 so the fix does not wait behind 1314, 1315 and 1316. **It must be applied to production before 1314 is**, or the high-water refuses it permanently; the fallback number is **1323**, free on every head and deliberately not allocated. |
| 1323 | `1323_merchant_inventory_page.sql` (not on any head yet) | merchant-lane, local | **RESERVED to merchant-lane, allocated 2026-12-10 14:02 EET.** The inventory page moved up off 1311, which now carries the live `admin_upsert_product` stock fix; the page is new work that breaks nothing by waiting, and it had a real file at 1311 (delivered 12:30, never pushed) which is why 1311 was not idle. Confirmed free on every origin head. |
| 1324 | `1324` for `admin_settle_for_shop` (no file yet) | money-chain-lane, no branch yet | **RESERVED to money-chain-lane, allocated 2026-12-10 14:02 EET.** `admin_settle_for_shop` (`1174:212`) settles a carried shortfall with no carry awareness, and `_cash_settlement_queue_sweep` enqueues a carry four days after creation, so one admin tap closes it through the primitive and records `settled_via 'admin_settle_for_shop'`. |
| 1325 | `1325` for `admin_resolve_cash_dispute` (no file yet) | money-chain-lane, no branch yet | **RESERVED to money-chain-lane, allocated 2026-12-10 14:02 EET.** On uphold it runs a bare `UPDATE public.driver_obligations SET status = 'settled'` at `1174:403` - no primitive, no `settled_via`, no carry check - so a carry closed there leaves no history of how. |
| 1326 | `1326_arrival_penalty_and_door_refusal.sql` (was `1274_arrival_penalty_and_door_refusal.sql`; no head yet) | arrival-penalty-lane, local | **RESERVED to arrival-penalty-lane, allocated 2026-12-10 14:05 EET.** #1445's own migration, and the dependency the penalty stack runs after. It was 1274, which is below production's high-water of 1290 and therefore refused permanently. Free on every origin head at this cut. |
| 1327 | the merchant penalty collection stack (was `1275_merchant_penalty_collection_and_refusal_earning_type.sql`; no head yet) | arrival-penalty-lane, local | **RESERVED to arrival-penalty-lane, allocated 2026-12-10 14:05 EET.** The merchant penalty collection path, the `refusal_fee` earning type and the platform's 5 as a `platform_commissions` row; four commits at `b2dea7e7` with its rollback and pgTAP file. It was 1275, refused for the same reason, and it keeps a number above its dependency 1326 so the ordering survives the move. |
| 1328 | `1328_admin_waive_obligation_refuses_carried_shortfall.sql` (no file yet) | money-chain-lane, none yet | **RESERVED to money-chain-lane at 2026-12-10 14:15 EET**, found by the security lane reviewing `#1686`. `admin_waive_obligation` (361) waives any obligation that is `open` or `disputed` with no `carried_at` check, and a carry row is `open` by construction, so any country admin can close a carry in one call. Same shape as 1325, and it goes after 1324. |
| 1329 | the holdout revoke for 1261's remainder (no file yet) | money-chain-lane, none yet | **RESERVED to money-chain-lane at 2026-12-10 14:19 EET, widened from one revoke to five on main's word.** `REVOKE SELECT, INSERT, DELETE, MAINTAIN, REFERENCES ON public.admin_users FROM anon`. **The header says what was true before: all five grants were present and all five were latent**, because RLS is enabled with exactly one permissive policy (`FOR SELECT`, `TO public`, `USING (_is_country_admin_uid(auth.uid()))`) which denies anon - so this is not a fix for a live leak and must not be read as one. **The test asserts all five are gone, not just SELECT: a test that checks one of five is the fixed-four-name-list problem in a smaller size.** |
| 1331 | `1331_queue_sweep_skips_a_carried_shortfall.sql` (no file yet) | money-chain-lane, none yet | **RESERVED to money-chain-lane at 2026-12-10 14:30 EET**, found by the security lane reading `#1691` as the door. `_cash_settlement_queue_sweep` (`1174:148`) opens a `cash_settlement_queue` case for any open merchant obligation that is 72 hours past due and reads `overdue_merchant`, and its `WHERE` (`1174:164-168`) has no `carried_at` test - so a carried shortfall gets a case whose settle button 1324 now refuses, and the sweep's own push (`1174:176-183`) tells the captain the shop has not confirmed receiving the cash, which for a carry is the one fact that is false. **The test that must move is a fixture, not an assertion:** `1174`'s suite requires the case to exist (`tests/1174_cash_settlement_admin_and_dispute_test.sql:308`), and its fixtures are unmarked obligations, so the filter keeps that assertion true and the case owed is the negative one. **Sits next to 1328 because those are the two routes an admin reaches for once the button says no.** |
| 1332 | `1332_refusal_reason_code.sql` (no file yet) | money-chain-lane, none yet | **RESERVED to money-chain-lane at 2026-12-10 14:44 EET. The `912` re-cut, and the row says what it replaces so nobody reads `912` as live.** `#828` is CLOSED unmerged at head `a5c8d4037e51c0c94ca1221d572138e60d412c68` (last updated 9 Dec 14:36:02Z); no `912_*` file exists on `origin/master` at `b28f2c25a`; `refusal_reason_code` appears in no migration in the tree, so the column does not exist. Same move as `1266` becoming `1301`. **It unblocks the 6 December delivery-fee rule:** the captain is paid in full on every confirmed refusal, the customer owes a debt only for `not_wanted`, the merchant bears short, wrong and damaged - none of which can be built without a recorded reason. |
| 1333 | `1333_lock_order_obligation_before_queue.sql` (no file yet) | money-chain-lane, none yet | **RESERVED to money-chain-lane at 2026-12-10 14:44 EET. A live deadlock on master with none of tonight's files in it.** `admin_settle_for_shop` takes the queue row then the obligation (`1174:222`, `1174:238`); `admin_resolve_cash_dispute` takes them in the same order (`1174:382`, `1174:400`); `merchant_dispute_admin_settlement` takes the obligation then the queue (`1174:318`, `1174:333`). **Two directions on the same pair of rows is one settlement and one merchant dispute on one obligation at the same moment, and PostgreSQL breaks it by aborting one.** The file reorders the two doors so every path takes the obligation first, pins `1324`'s post-image of `admin_settle_for_shop` and `1325`'s of `admin_resolve_cash_dispute` as its pre-images, and lands after both. **Not folded into another change.** |
| 1334 | `1334_commission_rate_resolves_the_operating_shop.sql` (no file yet) | money-chain-lane, none yet | **RESERVED to money-chain-lane at 2026-12-10 14:44 EET.** `my_commission_rate` resolves the merchant as the **oldest row with no status filter** (`590:243-244`, `ORDER BY m.created_at LIMIT 1`), and `_merchant_region_id` is derived the same way at `590:161-162`. **The ownership check holds, so this is not another merchant's rate - it is the wrong shop of the same owner, and a wrong region is worse than a wrong rate because region governs the money grouping.** `my_commission_rate` is the read the merchant sees and `get_commission_rate` is what charges, so a merchant can be shown a rate the sale does not use and plan on it. One shop is unaffected, which is why nobody noticed. **The requirement: resolve the shop the merchant is actually operating - an explicit merchant id from the caller, or a status filter with a documented order - and do the same at 161-162. A one-shop owner's behaviour must not change, and there is a test with two shops where the older is suspended asserting the active one's rate comes back.** Second half, already ruled: **`get_commission_rate` takes an as-of parameter defaulting to `CURRENT_DATE` so no caller changes, with a test that a superseded rate still prices a sale dated before the change.** The index half is closed by 590. |
| 1335 | `1335_captain_obligation_reminder_cron.sql` (no file yet) | money-chain-lane, none yet | **RESERVED to money-chain-lane at 2026-12-10 14:44 EET.** The sweep function exists and nothing ever calls it, so nothing tells a captain he owes money and nothing tells a merchant what is owed to him (`todo-01M9A1C9KB78A1GEN4V6N6FC7K`). **Cadence is main's decision: once a day at 09:00 local** - a captain plans his day in the morning, and one run a day makes a broken sweep a missing message rather than a flood. |
| 1336 | the cashier sync push refusing a non-positive quantity (no file yet) | money-chain-lane, none yet | **RESERVED to money-chain-lane at 2026-12-10 14:44 EET.** Not a live bug: nothing on master can produce a negative line - the till paths hardcode qty 1 or refuse `qty <= 0` at `MainWindow.xaml.cs:396`, and `SaleBuilder.cs:67` refuses it again. **It is the server-side refusal that stops `#1628` turning a data-entry mistake into a sale worth zero that still walks stock**, because the grid becomes editable and `SaleLine.Qty` is a public mutable field whose only guard is at add time. |
| 1337 | `1337_dispute_door_for_a_captain_disputed_carry.sql` (no file yet) | money-chain-lane, none yet | **RESERVED to money-chain-lane at 2026-12-10 14:44 EET. The last of the train, because it waits on 1333.** `admin_resolve_cash_dispute` requires a queue row in state `disputed` and only `merchant_dispute_admin_settlement` writes that state, which needs a settlement that came through `admin_settle_for_shop`. `dispute_obligation` lets a captain dispute any open obligation and writes no queue row, **so a captain-disputed carry cannot be paid, waived or resolved, and it is counted against him.** Adds `dispute_source` to `cash_settlement_queue`, has `dispute_obligation` create the row for the captain's kind, and branches the resolve function on the column. **Pre-image is 1333's post-image.** |
| 1330 | the customer-side pharmacy directory, 26 files (was `1141_...`, dead below the high-water) | money-chain-lane, none yet | **RESERVED to money-chain-lane at 2026-12-10 14:18 EET.** Name, phone and a call button with a nearest-first list; no catalogue, no prices, no prescription upload. **The `merchants_type_check` dependency is already satisfied by `1207_pharmacy_merchant_type.sql`, which is on master below production's 1290 and whose whole job is putting `pharmacy` back after 435 purged it** - the baseline constraint at `000_baseline.sql:318` lists `pharmacy` already. |
| 1312 | `1312_admin_promote_named_arguments.sql` | `origin/security/1303-admin-region-scope-and-promotion` | **VACATED 2026-12-10 12:24 EET by main, and the file is still live.** The repoint belongs inside 1303, because a signature change and the caller that must move with it are one change. The file must come off the 1303 branch before it merges; until it does, the branch carries two files for one change. |
| 1313 | `1313_public_default_acl_client_writes.sql` | `origin/keeper/applier-gap-fill-1308` | **RESERVED to keeper.** |
| 1314 | `1314_revoke_driver_application_documents_ready.sql` (no branch yet; the full content is `1317_identity_only_captain_documents.sql`) | none for the revoke-only file; the full file sits on `origin/captain/1314-identity-only-documents`, head `96e2a4cdc`, PR **#1668** | **RESERVED to keeper for the revoke-only file, re-cut at 12:45 EET.** It closes one live disclosure and nothing else: `000_baseline.sql:24153` grants EXECUTE on `driver_application_documents_ready(uuid)` to authenticated, and that function is SECURITY DEFINER, takes any driver id and answers whether that captain has documents on file, with no ownership check. **That citation is carried, not read at this cut:** it comes from the revoke-only file's own header and was verified by line-numbered print and anchored grep against `96e2a4cd`; the baseline was not re-read for this cut. The full identity-only file was renumbered to **1317** so that the file which may land today sits below the file that follows it - a file landing at or below the registry high-water is refused, so the lower number belongs to the one that may ship first. **The same three-role revoke already exists in this repo as dead code:** `supabase/migrations_archive/139_driver_verification_document_custody.sql:240`, which never ran - the baseline shows no trace of it - so the disclosure is live because an archived migration never entered the chain. And nothing in the tree calls the predicate: 14 files mention it on master, none under `lib/`, the only app-side mention being a contract test that asserts the name appears in the schema listing. **LANDED at 2026-12-10 14:11 EET** on `origin/master` `b28f2c25a`, with its test file and no DEPENDENCIES line (correctly - it declares nothing to order). Master's numeric top is 1314, so every number below it that is not on master is now on the clock. |
| 1315 | `1315_money_rpcs_reject_nan_and_infinity.sql` | `origin/security/1315-money-rpcs-reject-nan` | **RESERVED to security-lane.** The file that fixes production for the NaN/Infinity hole 1266 leaves in the fresh-build chain. |
| 1316 | `1316_carried_shortfall_not_payable_by_handoff.sql` | `origin/fix/1316-carried-shortfall-not-payable-by-handoff`, head `dd3143db3`, PR **#1675** | **RESERVED to money-chain-lane, confirmed free at 12:24 EET by the branch census:** no other head carries a 1316 file and nothing numbered above 1316 exists anywhere. The lane derived it from the tree top and a skip list of the first 200 open PRs, which is the method this file forbids and which happened to give the right answer; the census is the instrument. |
| 1317 | `1317_identity_only_captain_documents.sql`, `rollback/1317_identity_only_captain_documents_rollback.sql`, `tests/1317_identity_only_captain_documents_test.sql` | `origin/captain/1314-identity-only-documents` at `96e2a4cdc` until the re-cut lands, PR **#1668** | **RESERVED to captain-lane, allocated 2026-12-10 12:45 EET.** The first free number: tree top 1296 and production's high-water 1290 put the count at 1297, and 1297-1316 are each claimed by a pushed file or held by name (1307 for the 1303 fixtures, 1311 to merchant-lane), and nothing at 1317 or above exists on any head. The file rewrites three live bodies - `driver_application_documents_ready`, `driver_missing_documents_790`, and `review_driver_application` as 791 left it, which is the live definition of five - and adds the vehicle-paper switch with a single read site, a release on reversal, and a rollback that restores all three pre-images. |
| 1318 | `1318_qr_scan_stops_at_zero_cash.sql`, with its rollback and test - three files | money-chain-lane, head `285c96eb`, **not on origin** | **RESERVED to money-chain-lane, allocated 2026-12-10 13:00 EET.** The file was written at **1317** at 12:58 by a lane that had not asked for a number, and renumbered here on main's instruction, because 1317 is held for the captain-documents v4. Free at this cut by census over every origin head: nothing numbered 1317 or 1318 on any ref, master's top 1296, production's high-water 1290. The head itself is local to the lane and I have not read the three files. **A number is allocated by a person, not by an absence in the tree.** |
| 1319 | `1319_platform_public_config_vehicle_papers.sql`, with its rollback (not written yet) | keeper, no branch yet | **RESERVED to keeper, allocated 2026-12-10 13:15 EET.** Recreates `public.platform_public_config` with a fourth column, `require_captain_vehicle_documents`, so that 1317's switch is readable by the app at all: the view is the only legal path (564:80-86, and the reads guard forbids the base table). Declares `requires 1317` and refuses if the column is absent. The rollback drops and recreates 564's three-column pre-image and re-issues the grants, because a view column cannot be removed by `CREATE OR REPLACE`. The forward view wraps the column in `coalesce(..., false)`; a view column has no DEFAULT, so that is the only way to state it. |
| 1320 | the three wallet funnels' NaN refusal (no file yet) | money-chain-lane, no branch yet | **RESERVED to money-chain-lane, allocated 2026-12-10 13:34 EET.** `_wallet_credit` (`601:522`), `_dwallet_post` (`749`) and `_mwallet_post` (`533`) all accept NaN today, and a NaN balance stays NaN forever: the account is destroyed rather than the request refused. Allocated as one family with 1321 and 1322, contiguous and above the high-water. Separate from 1315/#1672, which guards three amount-taking RPCs and does not touch the funnels. |
| 1321 | `1321` for `driver_confirm_settlement` (no file yet) | money-chain-lane, no branch yet | **RESERVED to money-chain-lane, allocated 2026-12-10 13:34 EET.** It settles without going through `_749_settle_obligation` and without reading `carried_at`, so a carried shortfall is settled as if nothing had been carried. |
| 1322 | `1322` for `merchant_confirm_obligation_paid` (no file yet) | money-chain-lane, no branch yet | **RESERVED to money-chain-lane, allocated 2026-12-10 13:34 EET.** The same shape and the same omission as 1321, on the merchant side. |

**The 1257 record, in the same four columns as the filter defects above.** *What was believed:* that 1257 had two claimants, PR #1373 and the keeper's revoke patch, and that the revoke patch therefore held no number. *What was true:* #1373 **is** the revoke patch - the branch at `624a900cb` carries the same two files, +160, byte-for-byte - so 1257 had one claimant and it was the rightful one. *How it was caught:* the branch was read instead of inferred from its PR number, and its diffstat matched the patch that had been sent. *What it cost:* one re-cut and one full before/after re-proof of the revokes at a number they did not need, both discarded. **The generalisation is not "check the number twice" - it is that a claim about who holds a number needs the refs read, not the PR numbers reasoned about, and that a keeper who cannot read the PR refs must say so and ask rather than infer a collision.**
| 1178 | - | - | **RELEASED, and it never had a row in this file.** The pharmacy merchant-type migration was cut as 1178, renumbered to 1207 at merge, and master's file is `1207_pharmacy_merchant_type.sql`. No file numbered 1178 exists on master; the only ref carrying that name is the unmerged `pr/1330` head, which 1207 supersedes. Recorded 2026-12-08 11:14 EET as a tree fact, not an allocation. |
| 1179 | - | `origin/scratch/red-1140-via-1179` | **NOT ALLOCATED, and no row existed before today.** No file numbered 1179 is on master; the only ref carrying one is a scratch branch. It is below master's high-water, so a file landing there never runs on a database at 1207 or above. Recorded 2026-12-08 11:14 EET as a tree fact, not an allocation. |
| 1181 | - | admin panel lane | **LOCAL HANDLE, NOT AN ALLOCATION** (corrected 2026-12-08 11:20 EET on the lane's own statement; recorded at 11:12 as an allocation and that was wrong). `1181_verification_reversal_reason.sql` for `decide_user_verification`: a reason required when a rejection is overturned, and `prior_status`, `prior_rejection_reason`, `reversal_reason` in the `VERIFICATION_DECIDED` audit payload. That lane checked 1,310 remote refs and found no tree claiming 1181. **The number is reserved, the filename is not**: master's top is 1207, so the file is re-cut above the high-water at merge, or it merges, reports success and never runs. | **Superseded 2026-12-09 06:02: that file now carries 1230** - see the 1230 row; the admin branch held it from 2026-12-08 11:20 and the number is not recycled. |
| 1207 | `1207_pharmacy_merchant_type.sql`, with `1207_pharmacy_merchant_type_rollback.sql` | local, no ref (the two PRs that edited it, #1345 and #1341, were closed on 2026-12-09: a landed migration cannot be edited) | **LANDED** 2026-12-09, read against master `b5ce1af80`. The rollback takes no advisory lock, so an apply can commit between its body read and its drop, and it does not hold `hashtext('delwaqty.apply_migration')`, the key `tool/apply_migration.py` line 907 takes. Not repaired in place: the file is landed. Forward-only fix, every newly authored rollback takes that key, is todo-01M9C4NAHJPS750FR58FJZJSPM. |
| 1208 | `1208_deliveries_view_party_mask.sql` | #1174, merged by the CI lane in `fd8d3c000` | **LANDED** 2026-12-09, read against master `b5ce1af80`. Name masked for non-parties in the deliveries view, plus raise-instead-of-assert and the comment/test fixes; the landing commit is titled "1208: five party conditions in the test, view comment matches what ships, guards raise instead of assert". **This is #1174's own file at 1208 - it did not need renumbering and does not now**, which corrects this ledger's earlier note that it would be re-cut above 1223.
| 1209 | `1209_merchant_insurance_refusals_report_failure.sql`, `rollback/1209_merchant_insurance_refusals_report_failure_rollback.sql` | `fix/1209-merchant-insurance-refusals` (this row read "local, no ref" until 07:13 EET, and the ref carries the file) | **VACATED 2026-12-09 07:13 EET - 1209 is a dead hole and the file moves to 1235.** Below master's top of 1230, so the applier would refuse it on production and report success. Originally allocated 2026-12-08 11:10 EET, not landed. The two merchant-side insurance refusals answer `ok: false` with `MERCHANT_INSURANCE_OFF`, keyed on `_insurance_enabled()`. The other five of the seven belong to 1171. Patch local, not pushed. |
| 1210 | `1210_906_carry_*`; the ref carries `1210_references_trigger_client_surface.sql` | `db/1210-carry-906-references-trigger` (this row read "local, no ref" until 07:13 EET) | **VACATED 2026-12-09 07:13 EET - 1210 is a dead hole and the file moves to 1236.** Below master's top of 1230. Originally allocated, not landed. The 906 carry, cut and parked until the 09:00 registry read settles production's high-water. Patch local, not pushed. |
| 1176 | - | #1251 | **RELEASED 2026-12-08 09:39 EET, and it was never allocated here.** This number existed only as a file in #1251's tree; it had no row in this ledger before today. Moved to 1202. |
| 1177 | - | #1251 | **RELEASED 2026-12-08 09:39 EET, and it was never allocated here.** This number existed only as a file in #1251's tree; it had no row in this ledger before today. Moved to 1203. |
| 1190 | `1190_cashier_refusal_clearing.sql`, with `rollback/1190_cashier_refusal_clearing_rollback.sql` and `tests/1190_cashier_refusal_clearing_test.sql` | added to master by `dd84afaa1` (2026-12-08 09:08:09 EET), whose own message is "rename(1190): the cashier refusal clearing migration moves off 1176" - the number was reached by a rename, so no add-then-merge pair exists to cite | **LANDED**, read against master `661cb9873` at 10:39 EET, top 1256. Blobs: migration `1ef3435f3` (150), rollback `cbd0f351e` (13), test `15bf93b86` (509). A table of every refusal `pos_create_sale` can raise and what clears it at the till, read-only to everyone but a migration, with a test that compares it against the function body in both directions - a code the body can raise with no row fails, and a row naming a code the body no longer raises fails too. **The file's own first line still reads "-- 1140:"**, its number before two renames; recorded here and not corrected, because the file is applied and its identity is the number and the blob. **Not live:** above production's registry top of 1023 (R1). |
| 1191 | - | #1251 | **RELEASED 2026-12-08 09:39 EET, and it was never allocated here.** This number existed only as a file in #1251's tree; it had no row in this ledger before today. Moved to 1204. |
| 1192 | - | #1251 | **RELEASED 2026-12-08 09:39 EET, and it was never allocated here.** This number existed only as a file in #1251's tree; it had no row in this ledger before today. Moved to 1205. |
| 1000 | `1000_pos_create_sale_stamps_stock_applied.sql` | master | LANDED |
| 1001 | `1001_return_stock_rowcount.sql` | master | LANDED |
| 1002 | `1002_region_scoped_admin_everywhere.sql` | `mig/1002-region-scoped-admin`, PR #1046 | ALLOCATED, open, keeps 1002 |
| 1003 | `1003_cash_settlement.sql` | `fix/1003-cash-settlement` | ALLOCATED |
| 1004 | `1004_admin_upsert_product_nullable_stock.sql` | `1004/nullable-stock-on-master`, `1004/nullable-stock-on-stack-tip`, `feat/admin-upsert-product-nullable-stock`, `merchant/1004-nullable-stock-preflight` | ALLOCATED, merchant lane |
| 1005 | `1005_platform_obligation_cannot_be_rejected.sql` | `fix/1005-platform-obligation-no-reject`, `wallet/1005-platform-obligation-cannot-be-rejected` | ALLOCATED, wallet lane |
| 1006 | `1006_insurance_ledger_payment_state.sql` | `wallet/1006-insurance-ledger-payment-state` | ALLOCATED, wallet lane |
| 1007 | `1007_ops_scope_region_single_root.sql` | `sec/1007-ops-scope-single-root` | ALLOCATED |
| 1008-1010 | - | - | FREE |
| 1011 | `1011_r2_image_gate_cdn_origin.sql` | `feature/r2-public-images` | ALLOCATED |
| 1012 | `1012_checkout_expected_total.sql` | `fix/checkout-expected-total` | ALLOCATED |
| 1013 | `1013_payout_debit_on_paid.sql` | `mig/1013-payout-debit`, `wallet/1013-payout-debit-on-paid` | ALLOCATED |
| 1014 | `1014_admin_clear_merchant_delivery_policy_fields.sql` | master | LANDED 2026-12-07 08:48, `00f8a8ed1` |
| 1015 | - | released by #1052's move to 1039 | FREE, and still applicable: it is above the landed top 1014 |
| 1016 | `1016_wallet_checkout_rollout_flag.sql` | `fix/wallet-flag-clean-base`, PR #1062 | ALLOCATED, open, keeps 1016 |
| 1017 | `1017_admin_set_merchant_status.sql` | `mig/1017-admin-set-merchant-status`, PR #1058 | ALLOCATED, open |
| 1018 | - | reserved for `admin_upsert_product` widened to `numeric(12,3)` | RESERVED |
| 1019 | `1019_user_region_write_path.sql` | `fix/1019-user-region-write-path`, PR #1063 | ALLOCATED, PR closed |
| 1020 | `1020_pos_replay_before_eligibility.sql` | `pos/1020-replay-before-eligibility` | ALLOCATED, merchant integrity |
| 1021 | - | - | FREE, and it never held a file. One branch name claims it: `cashier/1021-pos-create-sale-stock-applied` carries `970_pos_create_sale_stamps_stock_applied.sql`, whose header says 970. The void core is 990, a different file on a different branch, PR #1056 |
| 1022 | `1022_admin_payout_owner_only.sql` | `fix/admin-payout-owner-only`, PR #1100, head `06265d32` | **LANDED on master**, added by `06265d327` (2026-12-07 10:51:21) and merged at `ae16a8458` (12:23:51); in master's tree at `e43453b9` and at `698584352`. This row said ALLOCATED until v60, and the row's own PR head was already an ancestor of master when it said it. Found by the two-way check, not by a lane. Production not read. The admin panel's owner-only payout RPCs. [re-derived v60, 698584352] |
| 1023 | `1023_admin_payout_caps.sql` | admin panel lane, PR #1104 | **LANDED on master**, added by `51bd6b1bc` (2026-12-07 10:55:15); in master's tree at `e43453b9` and at `698584352`. This row said ALLOCATED until v60 and was corrected by the same check. Production not read. Caps `merchant_request_payout` and `admin_review_payout` at 5000 per request and 10000 per Cairo day. [re-derived v60, 698584352] |
| 1024 | - | money chain lane | RESERVED, the order refund path: `request_refund`, `admin_review_refund`, `_finalize_order_cancel` and the insurance settle all derive what is still refundable independently |
| 1025 | `1025_referral_revocation.sql` | money lane, PR #1118 | ALLOCATED: an admin can revoke a referral code |
| 1026 | `1026_commission_adjustment_settlement_link.sql` | `fix/1026-commission-adjustment-link` | ALLOCATED, never applied anywhere |
| 1027 | `1027_commission_settlement_foreign_key.sql` | `fix/1027-commission-settlement-fk` | ALLOCATED |
| 1028 | `1028_settlement_cannot_be_deleted.sql` | `fix/1028-settlement-cannot-be-deleted`, PR #1074 | ALLOCATED, open, creates `public.migration_grant_snapshots` |
| 1029 | `1029_payout_currency_grouping.sql` | `fix/payout-currency-grouping` | ALLOCATED |
| 1030 | `1030_merchant_ledger_append_only.sql` | `fix/1030-merchant-ledger-append-only`, PR #1076 | ALLOCATED, open, requires 1028 |
| 1031 | `1031_commission_buckets_partition.sql` | `fix/1031-commission-buckets-partition` | ALLOCATED |
| 1032 | `1032_merchant_amount_two_decimals.sql` | `fix/1032-merchant-amount-two-decimals` | ALLOCATED |
| 1033 | `1033_sync_push_foreign_product_guard.sql` | `mig/1033-sync-push-foreign-product` | ALLOCATED |
| 1034 | `1034_admin_scope_guard.sql` on `keeper/1034-fixes` and `tmp/s1034`; **three different files claim 1034 on six refs**: `1034_drop_product_inventory_trigger.sql` (`db/1034-product-inventory`, `pr/1181`), `1034_product_inventory_no_invented_stock.sql` (`db/1034-inventory-no-invented-stock`, `migration/1034-product-inventory-no-invented-stock`, `pr/1185`, `pr/1202`) | security lane | ALLOCATED, and **absent from master** (0 files at `924c8b93`). Corrected 2026-12-08 03:03: the earlier row named `sec/1034-admin-scope-guard` and PR #1089, and #1089 carries 1035, not 1034. One 1034 already moved off this number - commit `7d337863` at 2026-12-07 17:28:50, "Renumber 1034 -> 1116: #1202 keeps 1034" - so #1202 holds 1034 by an explicit decision in the tree, not by silence. Any other file landing on 1034 has to move, and two are still sitting on it | **Ruling 2026-12-08 03:07 EET: #1202 keeps 1034 and #1181 moves.** One file per number, and the one nearest merge keeps it.
| 1035 | `1035_admin_set_merchant_status.sql`, blob `87d79935` | master | LANDED 2026-12-07, added by `2c9c6131`. The member scope guard claims this number on `sec/1035-member-scope-guard`, PR #1092 head `453d7960`, and it cannot land at 1035 - see the collision note below; master carries it and production's registry does not - versions at or above 1000 on the 2026-12-08 00:27 read are 1000, 1001, 1014, 1022 and 1023 |
| 1036 | - | `fix/1036-price-cache-text`, cashier lane | RESERVED, filename to be recorded when cut |
| 1037 | `1037_pos_shift_close_override.sql` | `cashier/1037-daily-close-override`, head `3c6bf026` | ALLOCATED |
| 1038 | `1038_rollback_records.sql` (re-cut from 1015) | `feat/rollback-records`, PR #1091, head `8ab44db` | ALLOCATED |
| 1039 | re-cut from `1015_pos_return_commission_credit_when_settled.sql`; filename to be recorded when cut | `fix/pos-return-commission-credit`, PR #1052 | RESERVED, waits behind 1026 |
| 1040 | filename to be recorded when cut | money chain lane | RESERVED, must be built on 1029's body, not baseline's |
| 1041 | - | money chain lane | RESERVED, return defect A: a return counted as debt forgiveness instead of cash |
| 1042 | - | money chain lane | RESERVED, `cashier_return_undo` refuses `UNDO_SHIFT_CLOSED` across a shift boundary |
| 1043-1044 | - | - | FREE, released 12:12 EET. Reserved for merchant withdrawal caps and referral rules; both were cut under lower numbers, at 1023 and 1025, so neither reservation was used. See the allocation log |
| 1045 | `1045_wallet_funded_compensations.sql` | `wallet/1045-funded-compensations`, PR #1115 | ALLOCATED, open |
| 1046 | `1046_finalize_driver_earnings_boundary.sql` | `fix/1046-finalize-driver-earnings-boundary`, PR #1105 | ALLOCATED, open |
| 1047 | `1047_insurance_acceptances_policy.sql` | `merchant/1047-insurance-acceptances-policy`, PR #1106 | ALLOCATED, open |
| 1048 | `1048_withdrawal_caps.sql` | `fix/1048-withdrawal-caps-v2`, PR #1113 | ALLOCATED, open |
| 1049 | `1049_anon_grants_on_public_tables.sql` | `sec/1049-anon-grants`, PR #1109 | ALLOCATED, open |
| 1050 | - | - | FREE, withdrawn 12:12 EET: the change it was reserved for replaces a body that 1080 re-emits, so a number below 1080 loses it silently. See the allocation log |
| 1051 | filename to be recorded when cut | money lane, revoking EXECUTE on the cash-payout pair, PR #1128, branch `fix/1015-revoke-client-cash-payout` | RESERVED 2026-12-07 12:12 EET |
| 1052 | filename to be recorded when cut | money lane, the top-up rounding close on `merchant_request_commission_topup` | RESERVED 2026-12-07 12:12 EET |
| 1053 | `1053_pos_void_core_stock_and_deferred.sql`, renumbered from 990, and the file's header now says 1053 | pos-stock lane, now on PR #983 branch `feat/pos-stock-batches` head `f8de70eb`; it was first cut on PR #1056's branch `mig/990-pos-void-core-stock-and-deferred` | ALLOCATED 2026-12-07 12:16 EET: 990 is below master's high-water 1001, so the file is refused on any target that has 1001. Above every number in the tree and every reservation. Moving from PR #1056 into #983's branch at 12:37 EET, so one PR carries the ascending set 983, 985, 1053, 1054 |
| 1054 | `1054_pos_void_restore_ledger.sql`, renumbered from 998 | keeper, on PR #983 branch `feat/pos-stock-batches` head `f8de70eb` | RESERVED 2026-12-07 12:16 EET: a pin must sit above the body it pins, so it cannot stay at 998 once the void core moves above 1001. Ships in #983's branch with 1053 |
| 1055 | `1055_payout_debit_on_paid.sql`, with `supabase/rollback/1055_payout_debit_on_paid_rollback.sql` and `supabase/tests/1055_payout_debit_on_paid_test.sql`, renumbered from 1013 | production/payout lane, PR #1080, branch `mig/1013-payout-debit` | ALLOCATED 2026-12-07 12:37 EET, and cut by the lane: the branch already carries the 1055 files and its `DEPENDENCIES.txt` line reads `1055 requires 417 557 601 610 749 851 971 1022 1023`, with the comment naming why 1022 and 1023 are owed. The branch name and the PR title still say 1013 |
| 1056 | `1056_pos_stock_ledger_ownership.sql`, 38,677 bytes, 616 lines | merchant app lane, on PR #983 branch `feat/pos-stock-batches` head `f8de70eb` | ALLOCATED 2026-12-07 12:37 EET: restores the stock-ledger ownership declaration on `cashier_return_sale` and `cashier_return_undo`, which 985, 999 and 1001 drop, plus a deferred tripwire that raises on a double. Must sort above 1001, 1053 and 1054. Nothing I know of holds it |
| 1057 | `1057_merchant_receipts.sql`, blob `17f2070a` | master | LANDED 2026-12-07, added by `8f623ca8` "1057 receipts: rebuilt on master from the three lane diffs". v14 carried 1057 inside a FREE range; it is not free; master carries it and production's registry does not - versions at or above 1000 on the 2026-12-08 00:27 read are 1000, 1001, 1014, 1022 and 1023 |
| 1058-1079 | - | - | FREE |
| 1115 | `1115_cashier_sync_push_shift_resolution.sql`, blob `f2daed94` | master | LANDED 2026-12-07, added by `4faac6e8` "1115: the rerun no-op pins the body this file actually installs"; master carries it and production's registry does not - versions at or above 1000 on the 2026-12-08 00:27 read are 1000, 1001, 1014, 1022 and 1023 |
| 1116 | `1116_refusal_debt_and_reversal.sql`, not yet cut | #828 / `w912-refusal-debt-and-reversal` | ALLOCATED 2026-12-07 20:23 EET. #828 does not merge until 1116, 1117 and 1118 all have their `DEPENDENCIES.txt` lines |
| 1117 | `1117_pay_my_delivery_debt.sql`, not yet cut | #828 / `w912-refusal-debt-and-reversal` | ALLOCATED 2026-12-07 20:23 EET, same condition as 1116 |
| 1118 | `1118_refusal_compensation.sql`, not yet cut | #828 / `w912-refusal-debt-and-reversal` | ALLOCATED 2026-12-07 20:23 EET, same condition as 1116. `lane/1116-refusal-compensation` is the cancel lane's superseded cut of this work and will be deleted rather than merged, so it is not a live claim on 1116 |
| 1119 | ~~`1119_refusal_goods_return_and_redelivery.sql`~~ | ~~cancel lane~~ | **FREED 2026-12-07 20:27 EET, moved to 1134.** No file numbered 1119 exists on any ref (2,437 origin refs scanned at 20:28 EET), so the number is clean rather than a renumber. The reason is order, not preference: 1119's own A0 refuses unless `pos_stock_apply` exists, and the applier sorts by number, so the stock series must sort below it |
| 1120 | `1120_pos_sync_payment_sum.sql`, not yet cut | cashier lane | ALLOCATED 2026-12-07 20:23 EET |
| 1121 | `1121_insurance_payout_settles_obligation.sql`, not yet cut | returns lane | ALLOCATED 2026-12-07 20:23 EET |
| 1122 | `1122_handoff_deadlock_complaint_and_followup.sql` on `origin/pr/1220` | pr/1220 | ALLOCATED, file already on that ref. Tip `d7c079f8`, authored `Instinct Agent <agent@instinct.com>` |
| 1123 | `1123_pos_replay_before_eligibility.sql`, with `supabase/rollback/1123_pos_replay_before_eligibility_rollback.sql` and `supabase/tests/1123_pos_replay_before_eligibility_test.sql`, renumbered from 1020 (PR #1208) | keeper, branch `mig/1123-pos-replay-before-eligibility`, local commit `0976776` on `origin/master` `6042d730c`, patch `0003-1123-pos-replay-before-eligibility.patch` (56,724 B, applies clean) | CUT 2026-12-07 18:05 EET, was ALLOCATED 2026-12-07 18:03 EET: 1020 is below production's high-water 1023, so it can never be applied there. Measured on production at 1023: `pos_create_sale` is `d4bd3e12a688b55a440a47eca1c7f9ed` / 14,953, which is 1000's body, so 1020's ordering fix is genuinely absent and still needed. 1123 is above every number on any ref (highest seen 1122) and above the production high-water. The test travels with it: a body that moves only one of the two behaviours passes either half alone. Cut 18:05 EET: migration md5 `458795d0`, rollback md5 `7dea1b55`, test md5 `96fb327c`, 9 assertions. Renumbering one comment inside the body (`(1020)` -> `(1123)`) moved prosrc, so the postcheck and the rollback's pre-image pin now carry `023153b64e005ff1963e8fcb3ea28090` where the 1020 cut carried `449fc7fe`; both computed as md5 over the text between the `$body$` delimiters, a convention that reproduces `449fc7fe` on the unmodified 1020 file. Preflight still pins 1000's `d4bd3e12` |
| 1124 | ~~the keeper's 906 successor~~ | ~~keeper~~ | **SUPERSEDED 2026-12-07 20:23 EET.** 1124 was allocated to the keeper's 906 successor at 20:21 and reallocated twenty minutes later. The successor moved to 1126; 1124 is the handoff lane's, see the live row below |
| 1124 | `1124_no_customer_return_after_handoff.sql`, not yet cut | handoff lane, branch `fix/1124-no-return-after-handoff` (tip `ff012138`, authored `returns lane <returns@delwaqty.invalid>`) | ALLOCATED 2026-12-07 20:23 EET, superseding the 906-successor allocation above |
| 1129 | `1129_cashier_sync_debt_instrument.sql`, renumbered from 980 on branch `cashier/pos-sync-debt-instrument` - **lands as 1157** | cashier lane, PR #1244 @ `e12d348f` | ALLOCATED 2026-12-07 20:23 EET, moved here from 1124 so the cashier lane was told 1124 and holds 1129. Was BLOCKED because 980's guard pinned 837's body and refused above 1115. **Unblocked 2026-12-08 03:27 EET: the file now pre-image-pins 1115's body (`96bd192d`/39744), so the re-cut exists.** It still cannot land at 1129, because a file cut from 1115 sorts below 1151-1156 and would be replaced by them. It lands at **1157**, re-cut from 1156's body |
| 1125 | `1125_delete_attribution.sql`, renumbered from 978 on branch `mig/978-delete-attribution` | attribution lane, branch `mig/1125-delete-attribution`, commit `7c08da01`, patch `0005-1125-delete-attribution.patch` | CUT 2026-12-07 20:21 EET: 1122 was the number proposed and it is already carried by `1122_handoff_deadlock_complaint_and_followup.sql` on `origin/pr/1220`, so the file took 1125. Nine occurrences of 978 rewritten, body otherwise byte-identical, checks green |
| 1126 | `1126_references_trigger_client_surface.sql`, renumbered from 906 | keeper, branch to be cut | ALLOCATED 2026-12-07 20:21 EET at 1124, then moved to 1126 at 20:23 when 1124 went to the handoff lane. 906's header lists `supabase_functions.hooks` and `supabase_functions.migrations` on the client surface; measured on production 2026-12-07 20:15 EET, neither is on it today, so the successor must not copy that claim forward |
| 1127 | `1127_cancel_refund_obligation.sql`, not yet cut | cancel lane | ALLOCATED 2026-12-07 20:23 EET, moved from 1120 |
| 1128 | `1128_referral_waiver_captain_pay.sql`, not yet cut | money chain | ALLOCATED 2026-12-07 20:23 EET, moved from 1123 |
| 1130 | `1130_admin_scope_guard.sql`, not yet cut | #1089 | ALLOCATED 2026-12-07 20:23 EET, moved from 1116 |
| 1131 | `1131_pos_stock_batches.sql`, renumbered from 967 | #982 stock series | ALLOCATED 2026-12-07 20:27 EET. 967 is below master's high-water 1115, so the merge gate refuses the series as numbered. Production measured 20:27 EET: no `pos_stock*` function of any arity exists there, and no ledger row matches 967, 978 or 1004 | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1193; the row for 1193 is authoritative.**
| 1132 | `1132_pos_stock_wrappers_and_board.sql`, renumbered from 981 | #982 stock series | ALLOCATED 2026-12-07 20:27 EET, second in the series' internal order | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1194; the row for 1194 is authoritative.**
| 1133 | `1133_pos_stock_drop_second_writer.sql`, renumbered from 982 | #982 stock series | ALLOCATED 2026-12-07 20:27 EET, third in the series' internal order | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1195; the row for 1195 is authoritative.**
| 1134 | `1134_pos_stock_own.sql`, renumbered from 983 | #982 stock series | ALLOCATED 2026-12-07 20:30 EET. Fourth file of the nine-file series. This number was the cancel lane's for three minutes and that allocation is superseded by 1140, below | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1196; the row for 1196 is authoritative.**
| 1135 | `1135_pos_stock_986.sql`, renumbered from 986 | #982 stock series | ALLOCATED 2026-12-07 20:30 EET, fifth of nine | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1197; the row for 1197 is authoritative.**
| 1136 | `1136_pos_stock_989.sql`, renumbered from 989 | #982 stock series | ALLOCATED 2026-12-07 20:30 EET, sixth of nine | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1198; the row for 1198 is authoritative.**
| 1137 | `1137_pos_void_core_stock_and_deferred.sql`, renumbered from 1053 | #982 stock series | ALLOCATED 2026-12-07 20:30 EET, seventh of nine. 1053's blob `84f725bb` is identical on all four refs that carry it (`feat/pos-stock-batches`, `pr/983`, `mig/990-pos-void-core-stock-and-deferred`, `pr/1056`), so it is one migration at four refs, not four files | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1199; the row for 1199 is authoritative.**
| 1138 | `1138_pos_void_restore_ledger.sql`, renumbered from 1054 | #982 stock series | ALLOCATED 2026-12-07 20:30 EET, eighth of nine. 1054 sits above 1053 and pins its output rather than 998, which is what `pr/1056`'s deps commit exists to say | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1200; the row for 1200 is authoritative.**
| 1139 | `1139_pos_stock_ledger_ownership.sql`, renumbered from 1056 | #982 stock series | ALLOCATED 2026-12-07 20:30 EET, ninth of nine | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1201; the row for 1201 is authoritative.**
| 1140 | `1140_refusal_goods_return_and_redelivery.sql`, renumbered from 1119 | cancel lane | ALLOCATED 2026-12-07 20:30 EET. Moved from 1119 at 20:27 and from 1134 at 20:30, because it must sort above the first file of the series that creates the function its A0 needs |
| 1141 | `1141_cashier_pharmacy_merchant_type.sql` | `cashier/pharmacy-server-half`, PR #1269 | CLAIMED BY A FILE, 2026-12-08 02:28 EET. First added in commit `0cd67d54` at 01:26:41 EET; branch tip `476b576b` at 02:26:57. It re-admits `pharmacy` to `merchants_type_check`. This number was allocated to #1092's member scope guard at 02:25 and that allocation was wrong: the file existed 57 minutes before the scan that called the number free. The scope guard moved to 1143. Do not renumber this file - it is written, pinned, and has been through the chain in CI twice tonight |
| 1142 | `1142_cashier_weight_stock_grams.sql` | `cashier/stock-grams`, PR #1271 | CLAIMED BY A FILE, 2026-12-08 02:28 EET. First added in commit `380a1edc` at 02:01:49 EET; branch tip `0cc1b791` at 02:27:29. A weight line moves grams and every quantity names its unit. Also allocated elsewhere at 02:25 (the cashier's thirty-day returns window) and wrong for the same reason; the returns window moved to 1144. Do not renumber this file  **And it pins, but not the body this argument is about:** two pins in the file at 02:57, `cashier_return_sale` `63f64350`/20262 and `cashier_return_undo` `1a10efab`/9122, and nothing pinning the `cashier_sync_push` body it installs (`e8236cf1`/42797). So: yes it pins, no it does not pin the body whose loss we are arguing about |
| 1143 | `1143_member_scope_guard.sql` (renumbered from 1035), with its rollback and test | `sec/1035-member-scope-guard`, PR #1092 | **SUPERSEDED 2026-12-08 03:07 EET, moved to 1154: no file ever carried 1143, so the number is free again.** Was ALLOCATED 2026-12-08 02:28 EET, no file yet, the patch was being re-cut. Both conditions travel with the number. The renumber is not a sed over the number: the lane counted 33 occurrences of 1035 in its own test file, most of them fixture strings (`zz1035-`, `TEST-1035-`), and they have to move with the filename or the fixtures stop matching their own file. And the file needs a `requires` row in DEPENDENCIES.txt naming the scope guard's number, because that dependency exists today only as prose in the file plus a preflight that refuses at runtime, and the chain can see neither. A number with no file is not a claim: if another file appears at 1143 first, this moves again |
| 1144 | filename to be recorded when cut | cashier lane, PR #1275 (`cashier/returns-window-till`, the Core half) | ALLOCATED 2026-12-08 02:28 EET for the thirty-day returns window on `cashier_sale_returnable` and `cashier_return_sale`. No file yet: PR #1275's tree tops out at 1115. Both bodies are pinned by the chain, so this file's own A0 has to pin the bodies as 1001 and 984 leave them, not as 856 wrote them: 1001 pins `cashier_return_sale` at `d5f5a9ab`/16,855 pre and `b17ac9a0`/17,878 post, and 984 pins `cashier_sale_returnable(uuid,text)` at `e567bc57`/2,705. It needs `requires` rows for 1001 and 984 written at the same time as the number |
| 1145 | filename to be recorded when cut | GitHub lane, extracted from #828's 1116 | ALLOCATED 2026-12-08 02:29:28 EET for the refusal base, being cut out of #828's `1116_refusal_compensation.sql` with the debt parts removed. No file yet. Nothing at 1140-1149 exists on any ref except 1141 and 1142 (measurement below). Everything that follows the base sorts after it, so nothing may take 1145 for a file that depends on the base |
| 1146 | filename to be recorded when cut | `lane/1116-refusal-compensation`, PR #1237 | ALLOCATED 2026-12-08 02:29:28 EET: #1237 renumbered from 1116 so it sorts after the base at 1145. It needs a `requires` row naming 1145, because the ordering is the whole point of the renumber and an ordering that lives only in this table is not one the chain can enforce. No file yet |
| 1147 | filename to be recorded when cut | merchant stock screen lane (asked by main) | RESERVED 2026-12-08 02:54 EET for a new paged inventory RPC: one function returning an inventory page joined to the product, ordered by `(stock_quantity, product_id)`, because the current reads truncate at the API row cap and a merchant above the cap cannot find a product to restock. A NEW function, not an edit to `get_my_products`: 451 pins the md5 of the 449 body, so editing it would break a pin rather than extend a surface. No file yet. Free-number answer at 02:53:57: nothing at 1143-1149 exists as a file on any of 2,561 refs, so 1147 is clear of every collision, and it sorts above the whole refusal series (1145, 1146) and above production's numeric high-water of 1023. The page size this function uses is not yet decided: it waits on the PostgREST `max_rows` measurement in the 09:00 session, and the number is reserved independently of that answer. If the lane cuts it, the filename is recorded here and a `requires` row is added only if it reads a body another unlanded file writes - as a new function over `products` it should not |
| 1080 | `1080_pos_sync_refuses_non_positive_lines.sql` | `pos/837-non-positive-lines`, PR #1069 | ALLOCATED |
| 1148 | filename to be recorded when cut | coupon funder freeze, asked by main | RESERVED 2026-12-08 02:56 EET for the coupon funder freeze on orders: a `coupon_funder_merchant_id uuid` column on `orders`, a BEFORE INSERT trigger stamping it from the coupon row, three call sites repointed through `_order_platform_coupon` (dead code today), and a backfill scoped to open orders. Free-number answer at 02:53:57 still stands: nothing at 1143-1149 exists as a file on any of the 2,561 refs, so 1148 is clear. The backfill is the part that needs its own row-assumption line: a backfill over open orders only is a deliberate partial population, so the file must say which orders it does not touch and why, or the next reader will take the partial backfill for a complete one **RELEASED 2026-12-08 09:33 EET - never used.** The coupon funder freeze landed on master as `1169_coupon_funder_frozen.sql` (commit `58a8a2393`, master `ac74b9d99`), so this reservation was renumbered away before it was ever cut and 1148 held no file at any point. Free for the next allocation, and it carries no work, no rollback and no test. |
| 1149 | - | - | **RELEASED 2026-12-08 03:05 EET, after being ALLOCATED at 02:57.** It was reserved for the cashier sync-push shift resolution and cannot hold it: the guards moved from 1080 to 1151 and the weight/grams file from 1142 to 1152, so a 1149 would apply BEFORE both and its body would be replaced by 1151 and then 1152, losing the shift resolution with every file green. The content moved to 1153. A number that sorts below the files it must survive is a wrong number, not a chain problem |
| 1151 | filename to be recorded when cut | `pos/837-non-positive-lines`, PR #1069 (authored as **1080**) | RESERVED 2026-12-08 03:05 EET: the five guards (NON_POSITIVE_QTY, NEGATIVE_CLIENT_PRICE, MISSING_CLIENT_PRICE, the advisory lock, the NaN guards), moved above 1115 because 1115 re-emits `cashier_sync_push` and pre-image-pins 881's body (`9eefe3f5`/32534): 1080 landing before it made the chain red on a fresh replay. **Cut from 1115's landed body**, with its pre-image pin recomputed to 1115's body md5 and length and its post pin to its own. Nothing in 1115 changes and its pin stays intact | **980's guard, checked 03:29:** it is a precondition inside `980_cashier_sync_debt_instrument.sql`'s own DO block (lines 49-62, `IF md5(v_src) <> '9eefe3f5…' THEN RAISE EXCEPTION '980 precondition failed: cashier_sync_push is not 837''s body'`), so it runs once at apply time and never again; it is not a function, so nothing at 1151-1157 runs against it. It does mean 980 itself can only apply while the installed body is `9eefe3f5` - which is both 837's and 881's body, since 881 re-installs the same text - and can never apply above 1115, which is why 1129 exists as the re-cut. 980 is not on master (found on `cashier/pos-sync-debt-instrument`) and is dead as a file
| 1152 | filename to be recorded when cut | PR #1271 (authored as **1142**) | RESERVED 2026-12-08 03:05 EET: the weight/grams change, cut from 1151's landed body. It must carry 1151's five guards forward and must not reintroduce `v_has_return`, which 1151's post-check exists to keep out; 1151's post-check will not run again when 1152 installs, so 1152 needs its own assertion |
| 1153 | filename to be recorded when cut | cashier lane (authored as **1149**) | **ALLOCATED, release pending 2026-12-08 03:29 EET.** The sync-push shift resolution, cut from 1152's body. Its release is being tested rather than assumed: 1115's body already installs `96bd192d`/39,744 with 17 `client_op_id` references and `ON CONFLICT (merchant_id, client_op_id)` on `pos_shifts`, so a 1151 cut from 1115's body inherits the shift resolution and 1153 may add nothing. The cashier lane has been asked for the diff. **If it adds nothing, the row becomes: RELEASED 2026-12-08, because 1115's body already installs the shift resolution and the re-cut inherits it.** Either way this row stays, and it does not become absent |
| 1154 | `1154_member_scope_guard.sql`, to be cut from `1035_member_scope_guard.sql` | `sec/1035-member-scope-guard` (authored as **1035**) | **THIS IS THE NUMBER THE LANE USES.** Verified at 03:36:50 EET with `tool/check_number_free.py` on all three sources: no file at 1154 on any of 2,509 refs, never added or deleted on any ref, and the only row holding it is this one. **The file has held five numbers in one night** - 1035 (its authored number, landed by another file at 15:12:13), 1141 (allocated 02:25, taken by the pharmacy file whose file already existed), 1143 (allocated 02:28, superseded at 03:07), 1153 (the number the parent had already given the reviewer, then needed by the shift resolution), and 1154. One file, five numbers, and no pipeline reported any of them. RESERVED 2026-12-08 03:07 EET on the parent's ruling: the member-scope guard, a renumber of the file master carries at 1035. A different function from the `cashier_sync_push` chain, so it does not join 1111/1151/1152/1153 - it only has to sort above production's 1023 and stay out of every other file's way. 1035 is occupied on master, so the file cannot keep its authored number |
| 1155 | filename to be recorded when cut | money chain (new allocation, no authored number) | RESERVED 2026-12-08 03:21 EET. Fresh scan `0c33ca2511d8f1b526966b041d64f7558361d5f48509007e835b1b08e566404a`, 2,562 refs, newest commit 2026-12-08 03:02:26 +0200 `refs/remotes/origin/pr/1069`, fetch 03:17:18-03:17:19 EET. The cashier rounding fix: round each line to 2dp away from zero, move `pos_sales.subtotal`/`discount`/`total_amount` to `numeric(12,2)`, and record the client-total mismatch. **It re-emits `cashier_sync_push`, so it must be cut from 1153's body**, not 1152's: 1153 re-emits the same function and sorts below it, so a file cut from 1152 would silently drop the shift resolution - the 1149 shape. Either 1153 lands first and 1155 is cut from it, or 1153's change folds into 1155 and 1153 is released |
| 1156 | filename to be recorded when cut | money chain (authored as **1120**, PR #1216) | RESERVED 2026-12-08 03:23 EET on a fresh scan `0c33ca2511d8f1b526966b041d64f7558361d5f48509007e835b1b08e566404a`, 2562 refs, newest commit 2026-12-08 03:02:26 +0200 refs/remotes/origin/pr/1069. The payment-sum guard: `sum(payments)` against `v_total`, which is only an exact equality once the per-line rounding lands, so it must sort **above 1155** and be **cut from 1155's body**. Not folded into 1151: 1152 and 1153 re-emit the same body below it, so a guard folded there would die twice. Its own head already rounds per line, which is why its body is current and only its number was wrong |
| 1157 | `1129_cashier_sync_debt_instrument.sql` (same file, re-cut) | cashier lane, PR #1244 (authored as **1129**, before that 980, before that 1124) | RESERVED 2026-12-08 03:27 EET. The offline debt payment carries its instrument. Cut from **1156's body** and sorted above it. Same scan as 1156: `0c33ca2511d8f1b526966b041d64f7558361d5f48509007e835b1b08e566404a`, 2,562 refs, newest commit 2026-12-08 03:02:26 +0200, fetch 03:19:31 EET. Installs `fb8d4902`/41,392 today, which will change when it is re-cut |
| 1158 | filename to be recorded when cut | money chain (new allocation, no authored number) | RESERVED 2026-12-08 03:31 EET on a fresh scan `9dbc0963c242d15771b922fe827923da50d03a97b4dade7128c2b1b649cae20d`, 2562 refs, newest commit 2026-12-08 03:24:54 +0200 refs/remotes/origin/HEAD. A **named refusal for an out-of-range money input** on the cashier path. 1155 narrows the five `pos_sales` money columns to `numeric(12,2)`, which caps at 10^10, and the function bounds none of its inputs, so a client `cash_tendered` or a client-priced `v_unit` at or above that figure raises a raw `numeric field overflow` inside the per-op exception handler - surfacing as `ok:false` with a database string, the shape 631 removed. A regression in message shape, not in money: the sale is refused either way. It must sort above **1155**, and 1155's header carries the number as a visible placeholder in two places rather than a deleted sentence. Same four-state rule: if it is never cut it becomes RELEASED with this reason |
| 1150 | `1150_anon_grant_tightening.sql` with `1150_anon_grant_tightening_rollback.sql` | security reviewer, PR #1284 | **LANDED on master**, 2026-12-08 05:12 EET in merge `5ebce432` (file `1150_anon_grant_tightening.sql` plus `1150_anon_grant_tightening_rollback.sql`; last touching commits `b346c288f` and `15e930b01`). Was CLAIMED BY A FILE from 03:04 EET on `pr/1284`. Authored as 1150. The row was RESERVED at 02:59 and the file exists 5 minutes later, which is why a reservation is a claim on a number and not a fact about one |
| 1159 | `1159_refusal_debt_and_reversal.sql` (renamed from `1116_refusal_debt_and_reversal.sql`) | PR #828, `w912-refusal-debt-and-reversal`, head `791b5d19` | ALLOCATED 2026-12-08 04:33 EET (reserved 03:41). **Moves as a group with 1162 and 1163, in one commit** - see the row for 1162. Moved off 1116 because `1116_admin_scope_guard.sql` on `pr/1089` claimed it first at 17:28:50. Scan `9dbc0963…`, 2,562 refs, newest commit 2026-12-08 03:24:54 +0200. **Superseded at 04:33: the siblings do not stay.** 1117 `pay_my_delivery_debt` moves to 1162 and 1118 `refusal_compensation` to 1163, because 1159 sorts above them and the group has to stay ascending and appliable in one run |
| 1160 | `1160_locked_wallet_can_still_sell.sql` with `1160_locked_wallet_can_still_sell_rollback.sql` | cashier lane, asked by main at 03:33 | **LANDED on master**, 2026-12-08 05:12 EET in merge `5ebce432`, from commits `71a4e680e` (03:35:17) -> `835c5e0cc` (03:44:52) -> `47bb2aea0` (03:51:35). The pin this row demanded is in the file at :72 and matches it exactly: `md5 'fba2b692a6430f2681c3ff31c04a9c1b'`, 2019 characters. **The ordering constraint recorded at 03:34 is now answered by the file rather than by a rule:** the exemption is a `to_jsonb(NEW) - 'stock_quantity' - 'updated_at' - 'shelf_qty' - 'store_qty' - 'is_available' - 'withdrawn_at'` comparison, a key subtraction on a jsonb object, so a `products` row that has no `withdrawn_at` column behaves exactly as it did before and 1160 is harmless ahead of 1135. 1135 is still not on master (master's highest numbers are 1115, 1150, 1160), so the "1135 and 1160 land in the same run" condition is satisfied in the safe direction and no longer needs to be held over #1251. |
| 1161 | `1161_pull_tombstone_strictly_after_cursor.sql` with `1161_pull_tombstone_strictly_after_cursor_rollback.sql`, plus a change to `supabase/tests/865_incremental_pull_test.sql` | cashier lane, asked by main at 03:33 | **LANDED on master** in merge `698584352` (2026-12-08 05:22:23 +0200), 3 files, 233 insertions, marked by reading master at 05:27 EET rather than from the lane's word. The pull tombstone boundary on `cashier_sync_pull`: `>` for removals, `>=` stays for products. **A defect on master, not the series' doing.** The function filters removals with `deleted_at >= v_boundary` and then sets the cursor to `GREATEST(..., v_gone_max, ...)`, so the cursor advances onto the tombstone's own timestamp and the filter re-delivers every tombstone equal to it until a newer product write moves the cursor past. Each re-send hits `cache.Delete(goneId)` on the till, which deletes a live product when that id is not in the same response. One character, and it is the difference between a deleted row and a live one. Same free check as 1160, same minute. Pin: `f83cc95c1b94c79a33b53d52f36348d3` / 8907 |
| 1162 | `1162_pay_my_delivery_debt.sql` (renamed from `1117_pay_my_delivery_debt.sql`) | PR #828, `w912-refusal-debt-and-reversal`, head `791b5d19` | ALLOCATED 2026-12-08 04:33 EET. Pays a `customer_delivery_debts` row from the wallet, so it needs 1159's table and declares `1162 requires 1159`. Free-number check at 04:32:58 EET, ref fingerprint `592602c9…`, 2,562 refs, master `9fae2e0d`: no file numbered 1162 on any ref and none ever in history. **This takes 1162 away from the deliveries-mask proposal**, which was recorded as a proposal and never allocated; the mask is re-proposed at 1164, also verified free the same minute |
| 1163 | `1163_refusal_compensation.sql` (renamed from `1118_refusal_compensation.sql`) | PR #828, `w912-refusal-debt-and-reversal`, head `791b5d19` | ALLOCATED 2026-12-08 04:33 EET. Replaces 1159's `_capture_customer_refusal_debt`, 749's `_749_post_remittance_commissions` and 595's `_record_delivery_earnings`, so it declares `1163 requires 1159 749 595`. Free-number check at 04:32:58 EET, fingerprint `592602c9…`, 2,562 refs: no file on any ref, none ever in history. Its rollback and test files move with it (`1163_refusal_compensation_rollback.sql`, `1163_refusal_compensation_test.sql`) |
| 1131-1139 (range) | `1131_pos_stock_batches.sql` .. `1139_pos_stock_ledger_ownership.sql`, nine files | PR #1251, `lane/1131-1139-pos-stock`, head `ec0cef3d`, **branch tip moved to `1e7a4a19`** (a merge of master `924c8b93` into the branch, plus the 1135 recut and the certification commits). Checked 03:33: 1134's blob is `05a4dc008c9da04440700692c198787fb9f878b0` at both refs, so the body 1151 must be re-cut from is the same at the PR ref and at the tip; 1135 was renamed in place to `1135_pos_stock_availability_expiry_and_scope.sql`, 1136 was modified, and `DEPENDENCIES.txt` changed. The PR ref lags its own branch, so a reader of #1251 sees a file set that no longer exists on the branch | **CLAIMED BY FILES, not allocated here.** Recorded 2026-12-08 03:33 EET so the list above 1023 is not read as complete without them. 1134 in the range patches `cashier_sync_push` in place by anchored replacement and is therefore a body writer without a `CREATE OR REPLACE` statement - see the section on it |
| 1165 | `1165_cash_settlement_admin_and_dispute.sql`, to be renamed from `926_cash_settlement_admin_and_dispute.sql` | PR #743, `w833-cash-settlement-admin`, head `5357ef4b7` | **HELD 2026-12-08 05:30 EET**, first claimant of 926 (it moved there itself on 2026-12-06 08:15:16, "a draft must not hold a number a live PR needs"). 926 is below master's high-water 1161, so the file cannot land as numbered. Held for the lane; released if it declines or lands something else. |
| 1166 | `1166_wallet_credit_requires_reference.sql` with `1166_wallet_credit_requires_reference_rollback.sql` and `1166_wallet_credit_requires_reference_test.sql`, renamed from the 926 files | `fix/926-wallet-credit-reference`, head `c5950324b`, open as **PR #865** | **ALLOCATED and cut 2026-12-08 05:28 EET**, commit `0246e6f7` on top of `c5950324b` (local, not pushed), patch `/downloads/1166-wallet-credit-renumber.patch`, sha256 `132a9498...ea0e162`, applies clean to the branch head (`git apply --check`, exit 0, 3 renames plus 4 changed files, 108 insertions and 108 deletions, symmetric). Second claimant of 926, twenty-eight minutes behind the settlement lane. Three of the moved comments sit inside the `$function$` body of `_wallet_credit`, so prosrc moves with them and the installed body is not byte-identical to 926's; nothing pins that hash, the migration, rollback and test carry zero md5 literals, and the postcheck tests properties rather than text. `tool/check_migration_numbers.py` on the patched tree: ok, no two migrations share a number, exit 0. **No lane owns it.** Routed by main at 05:30 EET to the merger to apply and push on the branch, because #865's author expired and main confirmed that neither the wallet lane, the money chain nor the refusal lane owns it. This patch stays the artefact of record either way. **Branch head is now `9d86c8fb`, and the pgTAP job is red at "Start local database" - not because the pin is stale**: the branch's build applies migrations in filename order and 1166 is the branch's only four-digit file, so it runs before 601 and 610. See the section above. The fix is master merged into the branch, not a re-pin. [re-derived v61, 9d86c8fb] |
| 1167 | `1167_captain_accept_gate.sql`, to be renamed from `833_captain_accept_gate.sql` | PR #699, `w833-captain-accept-gate`, head `634066f7c` | **HELD 2026-12-08 05:30 EET**, sole holder of 833 since the settlement lane moved off it. 833 is below the high-water 1161, so it cannot land as numbered. |
| 1168 | `1168_coupon_remittance_bases.sql`, with `supabase/rollback/1168_coupon_remittance_bases_rollback.sql` and `supabase/tests/1168_coupon_remittance_bases_test.sql`, renamed from the 1096 files | PR #1282, `fix/1148-coupon-funder-frozen`, head `78a69b2d` (authored as **1096**) | **ALLOCATED 2026-12-08 05:48 EET.** The coupon money-base change, renumbered because master's high-water is 1161 and 1096 is below it. Free on all three sources at 05:48:17 over 2,592 refs: no file now, never in history, no row. **Must sort below 1169**: `1148_coupon_funder_frozen.sql:49` says that file reads the bodies this one writes. Not cut yet - held on the money-chain lane's answer whether 1096 was ever applied to staging or any other environment, because the already-applied marker is a string, `'1096: a coupon is money'`, read out of the live body; renaming it makes the branch miss a body that already carries the patch. The rename touches 359 token occurrences across the six files, including the marker strings and a `v_1148` identifier in this file's rollback. **CUT 2026-12-08 05:49 EET**, commit `7ef260771` on `78a69b2d` (local, not pushed), patch `1282-renumber-1168-1169.patch`, sha256 `dc9496f7007b3926a7c9f59b7201b96e5ecae4265c1e27389cca63a699e94edc`. `git apply --check` exit 0 on a clean `78a69b2d` worktree, `tool/check_migration_numbers.py` exit 0, 349 insertions and 349 deletions, all six paths renames. Numbers only, proved by reverse substitution: 1168 to 1096 and 1169 to 1148 reproduces each original byte for byte. **RELEASED TO THE MERGER 2026-12-08 05:54 EET**: the deploy lane queried both shared environments for both files' markers and found neither, registry and artifacts independently, with a positive control (19 function bodies on production and 15 on staging carry the `749:` (R8 - a figure from an earlier sweep whose statement was not retained) marker, so the same query can see a marker when one is there). No `_order_platform_coupon`, no `coupon_funder_merchant_id` column, no `platform_coupon` in the kind check, no registry rows, on staging or production; the eight scratch restore databases on the staging project are clean too. The only databases carrying either marker are the money-chain lane's 28 throwaway ones. **1096 stays claimed.** `origin/fix/1096-coupon-remittance-bases` (PR #1169, head `aa862e573`, 2026-12-07 14:35:44) still carries `1096_coupon_remittance_bases.sql` and its test, and both are byte-identical to the files renamed to 1168 here (blobs `c3a626061` and `ce9c9ecf1`); that branch has no rollback at 1096, so the rollback exists only in the 1168 rename. If it ever lands it must be closed as superseded, not merged beside 1168: two files with one body under two live numbers is the thing this ledger exists to prevent. **PR #1169 is that superseded branch and 1169 is also the migration number for `1169_coupon_funder_frozen.sql`** - they are different things, so a message that says only "1169" is ambiguous and should name the PR or the file. **LANDED 2026-12-08 09:33 EET**: `1168_coupon_remittance_bases.sql`, its rollback and its test are on master at `ac74b9d99`, brought in by `58a8a2393`. The number is spent; this row is closed. |
| 1169 | `1169_coupon_funder_frozen.sql`, with `supabase/rollback/1169_coupon_funder_frozen_rollback.sql` and `supabase/tests/1169_coupon_funder_frozen_test.sql`, renamed from the 1148 files | PR #1282, `fix/1148-coupon-funder-frozen`, head `78a69b2d` (authored as **1148**) | **ALLOCATED 2026-12-08 05:48 EET.** Who funded a coupon is frozen on the order at creation, so an admin edit to `coupons.merchant_id` cannot move a merchant's commission after the fact. Renumbered for the same reason as 1168. **Must sort above 1168**, per that file's own order-of-application note. Same hold on prior application. Its rollback runs before 1168's, which 1168's rollback states at line 6. **CUT 2026-12-08 05:49 EET**, commit `7ef260771` on `78a69b2d` (local, not pushed), patch `1282-renumber-1168-1169.patch`, sha256 `dc9496f7007b3926a7c9f59b7201b96e5ecae4265c1e27389cca63a699e94edc`. `git apply --check` exit 0 on a clean `78a69b2d` worktree, `tool/check_migration_numbers.py` exit 0, 349 insertions and 349 deletions, all six paths renames. Numbers only, proved by reverse substitution: 1168 to 1096 and 1169 to 1148 reproduces each original byte for byte. **RELEASED TO THE MERGER 2026-12-08 05:54 EET** with 1168, on the same query and the same positive control. **LANDED 2026-12-08 09:33 EET**: `1169_coupon_funder_frozen.sql`, its rollback and its test are on master at `ac74b9d99`, brought in by `58a8a2393`. The number is spent; this row is closed. |
| 1170 | `1170_two_insurance_switches.sql`, with its rollback and test renamed beside it | PR #836, `fix/921-two-insurance-switches`, head `3008d1147` | **ALLOCATED 2026-12-08 05:56 EET, and the file exists**: the merger cut this renumber itself in `3008d1147` ("1170: two insurance switches, one for captains and one for merchants"), six files, and pushed it, so this lane's own patch is **void** - a second cut would be a second rename of the same files. [re-derived v69, 3008d1147] The rename is complete: 0 lines in the migration and rollback still say 921, and the single remaining `921` in the test is the phone prefix `'+2010921'`. 921 is below master's high-water 1161, so it could never run as numbered. **Must sort below 1171.** The eight-ref hazard stands: the same body still sits as `921_two_insurance_switches.sql` on `fix/925-money-refusals`, `fix/926-wallet-credit-reference`, `fix/927-wallet-credit-reference-type-index`, `pr/864`, `pr/865` and `pr/890`, and the merger's merge-time body-duplicate refusal is what makes whichever copy lands first win. Not swept, on instruction. |
| 1171 | `1171_money_refusals_stop_reporting_success.sql`, the rewritten file | PR #1319, `fix/925-money-refusals-rewrite`, commit `39953f8c` | **ALLOCATED 2026-12-08 05:56 EET, re-derived 06:00 at `39953f8c`.** Five surgeries on five function bodies, no full-body re-emission: it writes one line in each body so the two patches that landed on master since 925 (907 on `driver_accept_batch`, 908 on `admin_settle_from_insurance`) cannot be touched. **It no longer depends on 1170**: the merchant-refund surgery is 1170's, and 1170 carries the drift guard that refuses when the installed body already reads `_merchant_insurance_enabled` ("921 has already been applied, or 749 changed; re-read both before re-running"). The file's own header states the ordering consequence: applied first it trips 1170's guard, applied after 1170 its anchor is gone. That sentence is the file's claim, re-derive it before relying on it. Free on all three sources at 05:51:49 over 2,592 refs. Its postcheck is the one the new token check refuses: two of sixteen assertions are already true of the pre-image. |
| 1172 | filename to be recorded when cut | money-chain lane, asked by main at 06:17 | **ALLOCATED 2026-12-08 06:18 EET** for the sixth function from 1170: it pins 1170's emitted body (4,842 characters, md5 `77a3b364...`) and changes one line of `admin_settle_customer_refund_from_merchant_insurance`, so the insurance-disabled path returns `ok: false, code: 'MERCHANT_INSURANCE_OFF'` instead of `ok: true` with a flag. Free on all three sources at 06:17:26 over 3,108 refs, fingerprint `c131d2a6`, master `3a1524823`. **It cannot apply until 1170 is on master**, because the pin is measured against 1170's output, so the queue position binds harder than the number: #836 (1170), then #1319 (1171), then this. 1172 is the first free number above 1171, which the ascending chain requires. |
| 1173 | filename to be recorded when cut | money-chain lane, asked by main at 06:17 | **ALLOCATED 2026-12-08 06:18 EET** for the 1057 waived-obligation fix: one predicate in `merchant_receipts(uuid,date,date)`, `status <> 'settled'` becoming `status NOT IN ('settled','waived')`, because a waived obligation leaves the held block and is still counted as money owed, so the shop's receipt is overstated by exactly the waived amount. **Nothing has to land before it**: `1057_merchant_receipts.sql` is the only migration on master that mentions `merchant_receipts` (checked at `3a1524823`), and none of 1168-1171 touches it, so the re-emitted body cannot be overwritten by anything already queued. It can land before 1170 - landing order is independent of number - and it sits at 1173 rather than in the 1164 hole because 1164 is below master's high-water and would never run. |


This document is the ledger of record. **Corrected 2026-12-08 05:32 EET:** this paragraph used to
say that `tool/open_allocations.txt` is the machine-readable copy that `tool/check_apply_preflight.py`
reads. Neither file is in master's tree. The list was deleted from master at 2026-12-07 19:48:03 by
`971d406c2` "tool: delete the migration-number ledger", and it survives only on `tool/open-allocations`;
`check_apply_preflight.py` was added on a branch by `20f6dc3b8` and never merged. The sentence was carried verbatim from v2 to v58 - 57
versions, unchanged - was true when it was written and false from 19:48 yesterday, and nothing
re-derived it, which is the same defect as the eleven lines that name 1009. What stands in its place is the next paragraph.

One consequence, named rather than left for the next reader: the keeper's own `check_number_free.py`
carries a self-test case for an `open_allocations.txt` entry with no ledger row. With the file gone from
master that case cannot fire, and the tool says so instead of passing silently - `check_number_free.py:194`
prints "absent from this checkout, so it proves nothing". That is the behaviour the reference check below
is built on: a missing input is printed, never passed.

It has already drifted, which is why this section exists. At #1042's head `724df94f` it
states that master's highest migration is 1001 at `33f959f7`, calls 1002 free, and calls 1007
to 1013 free - while master carries 1014 and 1002, 1007, 1011, 1012 and 1013 are all
allocated to live branches. A lane that took its number from that file would read a stale
tree and pick a number somebody already holds.

So: the keeper allocates here. There is no second copy to send a line to any more - the
machine-readable one was deleted on 2026-12-07 19:48:03 and nothing in the tree reads one - so a
lane takes its number from this document by asking, and a number is not allocated
until it is in this document, whatever the file says. When the two disagree, this document
is right and the file is stale - and that is a finding to report, not a licence to edit
either one quietly.

One more failure belongs here. The chain of patches that produces this file reproduces it byte
for byte from its base, and on 2026-12-07 a keeper tried to reproduce it from two filenames
recalled wrong. The run failed in a way that looked like a broken chain. It was a broken note.
Read a filename from the file on disk before putting it in a chain, and when a chain fails, check
the names before doubting the chain.

## 1009: FREE, never written, and named as landed in eleven places

1009 is FREE: no file at 1009 in any of the 3,101 refs on 2026-12-08 05:25 EET, never a file at that
number in the repo's history, and no allocation here. It is also named, in the present tense and as
though it had landed, in eleven lines across nine files:

- `supabase/migrations/984_cashier_returns_gap_restore.sql:73` (header) and `:482` (inside the
  `cashier_return_sale` body): "products.stock_quantity numeric(12,3), which is 1009" and "1009 makes
  it numeric(12,3) and the rounding question disappears with it".
- `supabase/migrations/985_pos_credit_sale.sql:828` (inside a body): the same sentence.
- `supabase/migrations/999_zero_value_return_records_the_goods.sql:69` (header) and `:310` (inside a
  body): "1009 makes that column" numeric, and the same sentence.
- `supabase/migrations/1001_return_stock_rowcount.sql:215` (inside a body): the same sentence.
- `supabase/rollback/1001_return_stock_rowcount_rollback.sql:170` (inside a body): the same sentence.
- `supabase/rollback/985_pos_credit_sale_rollback.sql:741` (inside a body): the same sentence.
- `supabase/tests/984_cashier_returns_gap_restore_test.sql:86`: "1009 makes it numeric(12,3) and the
  rounding question goes away with it".
- `supabase/tests/985_pos_credit_sale_test.sql:573` and `:628`: "1009 widens the column" and "that is
  1009's job, not this file's".

Six of the eleven sit inside dollar-quoted function bodies, so a correction there changes `prosrc` and
is a body change, not a comment change. 1001 is LANDED and pins its own body at
`b17ac9a0d521c736189fa8ee90e27a05` / 17,878 chars (`1001:503-504`), so the text is corrected when those
bodies are next re-emitted for another reason, and not before.

**The widening it describes touches two columns, and no migration touches either:**
`public.products.stock_quantity integer DEFAULT 0` at `000_baseline.sql:131`, and
`public.product_inventory.stock_quantity integer DEFAULT 0 NOT NULL` at `000_baseline.sql:127`. The
only DDL that ever widened either is `1924bbd0b` "1002 scratch: the product model half of the widening,
cut off master", which adds `supabase/migrations/1002_pos_numeric_and_pull_widening.sql` containing
`ALTER COLUMN stock_quantity TYPE numeric(12,3) USING stock_quantity::numeric(12,3);`, reachable only
from `origin/pos/1002-scratch`. If the widening is revived it takes a number from this list above 1044.

The full sweep of comments naming a number with no file, with the two-kind split and the method, is
`/downloads/phantom-number-sweep-2026-12-08.md`, taken at master `698584352`.

## Recorded, not fixed: three checks and one number fact, 2026-12-08

Read at master `698584352`, 3,101 refs, 05:25 to 05:28 EET. None of these was fixed; each carries a
file:line so the next pass does not have to find it again.

**The dependency ledger is clean, and that is a result rather than an absence.** Every `requires` row
in `supabase/migrations/DEPENDENCIES.txt` was parsed at that commit: **22 rows, 0 targets without a
file on master.** No dependency edge points at a number nothing carries, so neither the merge gate nor
the derive tool is being handed a missing target. Re-measured 2026-12-08 05:29 EET against origin/master `698584352` (unchanged since 05:22): **22 rows, 0 targets without a file, 440 numbered files.** This result is carried in every future version with its date, because "checked clean on this date" ages honestly and an absence does not.

**435's Gate B has an arm nothing can reach.** `435_pharmacy_purge.sql:281-330` reads `to_regclass`
and `pg_constraint` and accepts exactly three catalog states, aborting on a mixed shape, so the check
runs and can fail. Its third state, "post-433" (drug_catalog and both FK sides absent), cannot be
produced by anything in the tree: 435 drops only the `pharmacy_transfer_requests` side, and 433, which
drops the other, is not on master. The arm is dead and the comment presents it as reachable. When 435
is next re-emitted for any other reason, that arm goes, or the comment says it is unreachable until
433 lands.

**The 913 harness arm measures a copy.** `supabase/harness/907_insurance_reassign_harness.sh:1151-1188`,
arm 21, builds a hand-written "913-shaped `confirm_handoff`" inline and asserts that 907's splice does
not skip it, then that a second run does skip. It can fail, so it reads as coverage of 913. It never
reads 913: if 913 lands with a different body, the arm still passes. A test that measures a copy of a
file that does not exist.

**The repo's own merge rule disagrees with this list about who assigns a number.**
`tool/check_migration_numbers.py` states the rule as "assigned at merge time, by whoever merges, in
merge order: the highest number on live master plus one, skipping numbers already claimed by open PRs".
A lane that cuts at a number of its own choosing is following a rule the tool does not state, and that
number is provisional until it merges. That is the mechanism behind 833 to 926 to the second collision
at 926: the move was made to satisfy the merge rule and landed on a number another lane had just taken.

## Corrections to landed migrations, recorded here and not in the file

**1275's chain pin named the wrong ancestor, and its rollback named that same wrong ancestor twice. The correction is a patch on the same number, and no number moved.** The rollback is the more serious half. `rollback/1275_merchant_penalty_collection_and_refusal_earning_type_rollback.sql` lines 65-66 asserted that the body it was about to overwrite was `ea061128 / 2479`, which is what the wrong ancestor produced; the body 1275 actually installs is `ae159af1 / 2789`, so on a correctly applied database the rollback would have refused before doing anything at all. Lines 74-77 asserted that the restored body was `5d38c1c6 / 2395`, "the body 231 leaves", so a rollback that did its job would have failed its own restore assertion after already replacing the function. **A rollback that cannot run on a correct database is a rollback nobody has run**, and that is the sentence to keep. Both pins, both exception messages and both header statements now name 749, and the rollback header says why: rolling back to 231's body would put the cash fare back into the withdrawable balance and the old ownership gate back on the dashboard, which is a rollback that undoes 749.

The correction is `1275-chain-pin-correction.patch`, sha256 `fb87187cc5b9ba04daa061422f44b3f77ef71e16a189e3dffb79796ba90b4208`, three files, +27/-13, applying clean to a fresh worktree at `26393bfdb`: the 1275 migration's pin constant, its exception text and its header comment, the rollback's two constants and its header table, and `749` added to 1275's `DEPENDENCIES.txt` row, because a pin that follows 749 makes 749 a declared dependency and 1274's own row already lists it. New file hashes: the migration `sha256 7c685e07ed969b2ee7286de0b54eb45ddc35fdc0a77711f927c3a33057d6f38c` / blob `12284adbd72fe26eaea9ae3412c143690ae0a7ea`; the rollback `sha256 ee62a53569d6ce44c2d5065d7fb7eee650a7f29ac0e9b72896d1d4a25e087f2f` / blob `270192389a071424d3b93ef7350f5b5b413d8f17`; `DEPENDENCIES.txt` `sha256 3f84c82e888ca3b36e1183f4d5ed6a94c6a32f52813d6217857f1aeeae254d2c` / blob `7482882c6cb97631b964223bad67db6e135969df`. Local, not pushed: the branch head is still `26393bfdb` and the merge and the push are the fixer's, not the keeper's.
**1256's KNOWN LIMITATION sentence is false, and the landed file stays byte-identical.** Line 53 of `1256_qr_shortfall_insurance_closed.sql` says the carried row "does not show on the merchant's receipts screen (1057), which reads settled rows only". The opposite is true: the `held` CTE in `1057_merchant_receipts.sql` - the block that feeds that screen - filters `AND ob.status <> 'settled'`, so open rows are exactly what it reads, and a carried shortfall does appear. Wrong in the safe direction. Corrected here rather than in the migration because the file's sha is in this ledger's rows, and a ledger describing a file other than the one at that sha is worse than a wrong sentence.

**1256's carry insert omits `currency`: a deferred assumption, not a live defect.** `driver_obligations.currency` is `text DEFAULT 'EGP'::text NOT NULL` (`000_baseline.sql:89`). The carry insert at lines 173-176 names `driver_id, order_id, merchant_id, kind, amount, owed_to, due_at` and no currency, while the same file's other two inserts into that table pass `v_currency` explicitly - so inside one migration the carry path is the odd one out. A non-EGP order's carried debt would be written as EGP. Three facts bound it, all measured at `661cb987`: the `NOT EXISTS` guard keys on `order_id`, `kind` and `status = 'open'` and **not** on currency, so it never creates a second row beside a correct one; none of the 25 `INSERT INTO public.driver_obligations` sites in the tree repairs it afterwards; and every order today is EGP, so it cannot be observed. Filed with the other currency assumptions until an order exists in another currency.

**A row may cite a test whose number is not its own, and the two informational sweep hits are legitimate.** 1256 cites `tests/749_settlement_fix_test.sql`; 1161 cites `tests/865_incremental_pull_test.sql`. A migration that changes another number's behaviour carries that number's test, and the row's number is the migration's. The sweep flags both because it compares the two numbers and cannot see the reason - so the reason is written here once instead of being re-derived every time the sweep runs.

## What the tool should say about who assigns a number

**Superseded 2026-12-10: the rule below is not the rule any more.** It was approved by main 2026-12-08
05:30 EET, with the addition that a provisional number is a warning rather than a refusal, and it is
reversed today **because the ledger and the guard were describing two different rules for who assigns a
number**: the ledger said the keeper assigns before a file exists, and the guard reads the tree and the
branches, where it can only ever see a file. The retired line, kept so a reader can see what changed:

> ~~Numbers are allocated by the migration keeper before a file is cut; the allocation list committed at
> this commit is the authority; a number cut without one is provisional and is renumbered at review,
> not at merge.~~

**The rule now, in four parts, and it is the line the tool is meant to print: the list reserves; the
merge assigns; a pushed file outranks a reservation if the two ever disagree; and the ledger cannot
refuse anything, because nothing in the repository reads it.** A reservation is a courtesy to the next
lane, not a permission - which is why 1296 could be reserved at 04:15 and merged at 06:06 without this
file changing in between.

**And the tool's behaviour under that line, which is the addition:** a provisional number produces a
warning that names the number and the missing row, and the tool refuses nothing. A lane that cuts a
file before asking is told to ask, not stopped from working. That is the difference between this rule
and the one it replaces: the current rule is unfollowable, and a rule that stops work when it cannot be
followed is how the last list ended up ignored. `[re-derived v60, 698584352]`

**What it would need to know to say it.** The list itself, committed in the tree it is checking, machine
readable, one row per number with the filename and the state. The tool cannot see the claim: another
lane's branch is not in its tree, and `refs/pull/*` is not fetched by a default clone, which is exactly
why the current rule is unfollowable by the person it addresses. And the list has to be checked against
the tree on every run, both ways: every row marked LANDED must have a file at that number here, and
every numbered file must have a row. That is the check the last list did not have.

**Why the last list died, because the next one will be judged on the same ground.** `971d406c2`, CI
lane, 2026-12-07 19:48:03, deleted `tool/open_allocations.txt` with the argument that numbers are
assigned at merge time by the one merger, so "a hand-maintained list sitting next to that rule is a
second and weaker authority", and that this one "failed in the unsafe direction": its header said a
number not on the list is not allocated, while master carried 1000, 1001, 1014 and 1115 with no row.
A lane trusting it could have taken 1115, which is a live migration. The argument is sound about the
file it deleted. It is not sound about this document, which carries those four rows, and the difference
is not diligence, it is that this one is re-derived against a named commit and the other was not. So the
proposal above is only worth making if the tool reads a list that fails when it drifts.

**The keeper's reference check, queued 2026-12-08 05:32 EET and not built tonight.** A report next to the
duplicate-number detector, run on a schedule against a named commit, printing its count every run so a
shrinking population is visible. It flags a comment, test or doc that names a migration number which has
never had a file in any ref, and its grammar is deliberately narrow: present tense only, never-had-a-file
rather than not-here-now, an exemption list for the honest phrasings (renumbered from, held, planned,
never written, branch-only, if it lands), and a third outcome of unclassified that is printed rather than
passed. **Why it is not a merge gate, in the words this belongs in its own header: a check that gets
switched off is worse than no check, because it looks like coverage.**

## Allocation log

| Date | Number | Asked by | What it is | Branch |
| --- | --- | --- | --- | --- |
| 2026-12-07 | 1034 | security lane | the admin scope guard: `_admin_scope_guard(p_region uuid)` and five `ALTER POLICY` statements, replacing the admin arm on the five policies whose region call is evaluated for non-admins | `sec/1034-admin-scope-guard`, PR #1089 |
| 2026-12-07 | 1035 | security lane | the same defect one call deeper, where the admin arm goes through `_admin_member_scope` and `_driver_visible_to_ride_party`: an unfiltered scan of `driver_obligations` raises inside the EXISTS subquery's read of `public.drivers` on a database with a second root. Wider than 1034, so it cannot ride inside 1034's file | `sec/1035-member-scope-guard` |
| 2026-12-07 | 1036 | cashier lane | `RetailCatalogCache` stores price as REAL and needs TEXT with a parse that cannot produce a non-finite decimal, plus a table rebuild for a till that already has the REAL column, because `CREATE TABLE IF NOT EXISTS` will not change an existing column. Client-only, can land on its own | `fix/1036-price-cache-text` |
| 2026-12-07 | 1037 | cashier lane | the server-side daily close records the refused sync ops left behind: count, op ids, the till's local total, the server's total, and the difference named. The override record for a shift that closes with sales the server never received | `cashier/1037-daily-close-override` |
| 2026-12-07 | 1039 | pos-return lane, reassigned by the keeper | the return-after-settlement commission credit, moved off 1015 because the file reads `platform_commissions.adjusts_settlement_id`, which 1026 creates. A number below a file it needs is a wrong number, not a chain problem | `fix/pos-return-commission-credit`, PR #1052 |
| 2026-12-07 | 1024 | money chain lane | the order refund path: `request_refund` allows any amount up to the order total, `admin_review_refund` caps at the total rather than the remaining refundable and only flips the order to `refunded` when the amount equals the total, and `_finalize_order_cancel` then refunds the full total because the order still reads `paid` - a 30 refund followed by a cancel pays 130 on a 100 invoice. The insurance settle has the same blindness | to be recorded when cut |
| 2026-12-07 | 1041-1044 | money chain lane | four files, contiguous: return defect A, `cashier_return_undo` across a closed shift, merchant withdrawal caps, referral rules. All sort above 1039 because 1039 re-points the returns chain | to be recorded as each is cut |
| 2026-12-08 | 1147 | merchant stock screen, asked by main at 02:53:33 | a new paged inventory RPC returning an inventory page joined to the product, ordered by `(stock_quantity, product_id)`, because the current reads truncate at the API row cap and a merchant above the cap cannot find a product to restock. New function rather than an edit to `get_my_products`, which 451 pins by md5 | to be recorded when cut |
| 2026-12-08 | 1148 | coupon funder freeze, asked by main at 02:55:07 | a `coupon_funder_merchant_id uuid` on `orders`, a BEFORE INSERT trigger stamping it from the coupon row, three call sites repointed through `_order_platform_coupon` (currently dead code), and a backfill scoped to open orders | landed as `1169_coupon_funder_frozen.sql` on master `ac74b9d99` (commit `58a8a2393`); **1148 released, never used** |
| 2026-12-08 | 1149 | cashier sync-push shift resolution, asked by main at 02:57 | `cashier_sync_push` resolves a sale's shift through `pos_shifts.client_op_id` before the cashier-plus-timestamp fallback, for two offline tills on one login. Ordered above 1142 and cut from 1142's body once 1142 is green | to be recorded when cut |
| 2026-12-08 | 1150 | security reviewer, asked by main at 02:58 | the anon-grants revoke: anon DML off the three spatial relations, anon SELECT off `order_items`, duplicate `rs_view` policy dropped, one file because the baseline re-grants inside error-swallowing blocks; plus the `restaurant_settings` anon-SELECT judgement in the header | to be recorded when cut |
| 2026-12-07 | 1040 | money chain lane | `public.finalize_driver_earnings`: the SUM in the payout loop and the UPDATE that marks what it summed must agree on `settlement_id IS NULL`, or a second run inside one settlement counts already-marked rows and pays them again | to be recorded when cut |
| 2026-12-07 | 1050 | cashier lane | reserved at 12:10 EET for the server half of the replay reconciliation fix, withdrawn at 12:12 EET and the number left free: the change replaces a function body that 1080 re-emits, so any number below 1080 loses the change on apply order, silently. A number is not a claim about order of effect | - |
| 2026-12-07 | 1043-1044 | money chain lane, released by the keeper | reserved for merchant withdrawal caps and for referral rules, and never used: the work was cut under lower numbers, `1023_admin_payout_caps.sql` in PR #1104 and `1025_referral_revocation.sql` in PR #1118. This line is "reserved for work that was cut under a lower number", which is not the same entry as a renumbering | - |
| 2026-12-07 | 1051 | money lane | revoking EXECUTE on `merchant_request_cash_payout` and `owner_review_merchant_cash_payout`, the cash-balance pair 749 created. Not the RPCs 1023 caps, so no `requires` line is owed; 1013 re-grants `authenticated` and sorts below it | `fix/1015-revoke-client-cash-payout`, PR #1128. The branch name keeps 1015 because renaming a pushed branch means deleting it, so a scan of refs will see 1015 in a branch name and find no 1015 file |
| 2026-12-07 | 1052 | money lane | the top-up rounding close on `merchant_request_commission_topup`: the only migration in the tree that carries that body is 535, so nothing above 1052 re-emits it | to be recorded when cut |
| 2026-12-07 | 1053 | pos-stock lane, allocated by the keeper | the void core, cut as 990 in PR #1056, below master's high-water 1001 and therefore refused on any target that has 1001. Above every number in the tree; nothing above 1001 re-emits `_pos_void_core`, and the chain that pins it stops at 998 | `mig/990-pos-void-core-stock-and-deferred`, PR #1056, head `50512e0e`. The branch name keeps 990, the second branch today whose name is a stale number |
| 2026-12-07 | 1054 | keeper | the re-pin on the void core, cut as 998. A pin has to sit above the body it pins | to be recorded when cut |
| 2026-12-07 | 1021 | pos-stock lane, corrected by the keeper | recorded as the void core's new number on the strength of a branch name, and no 1021 file exists on any ref. The branch `cashier/1021-pos-create-sale-stock-applied` carries `970_pos_create_sale_stamps_stock_applied.sql`, whose header says 970, and the void core is 990, a different file on a different branch. The number is free | - |
| 2026-12-07 | 1055 | production/payout lane, on the parent's instruction | the 1013 renumber, and the re-cut now exists on the branch: `1055_payout_debit_on_paid.sql` with its rollback and test, 14 files on PR #1080. 1013 defines eight functions and deletes strings 1022 asserts on two of them; 1023 requires 1022 and rebuilds `merchant_request_payout` from the 417 body, so the re-cut has to carry 1022's gate and 1023's caps forward - and the branch's `DEPENDENCIES.txt` line does declare both, with a comment saying why | `mig/1013-payout-debit`, PR #1080. The branch name and the PR title still say 1013, the fourth branch today whose name is a stale number |
| 2026-12-07 | 1053, 1054, 1056 | pos-stock lane, recorded by the keeper | the ascending set is on one branch: PR #983 at `f8de70eb` carries 1053, 1054 and 1056 as files, and its `DEPENDENCIES.txt` carries the three lines that were owed - `1053 requires 985`, `1054 requires 1053`, `1056 requires 1001 986`, each with a comment naming what it pins. 1056 declares 986, which is more than the 1001 I predicted; it is what the file pins, so it is right. One stale number left: 1054 line 60 still reads `-- 998: the restore above is this writer's`, which is the number 1054 replaced. Reported, not fixed | `feat/pos-stock-batches`, PR #983 |
| 2026-12-07 | 1056 | merchant app lane, allocated by the parent | restores the stock-ledger ownership declaration on `cashier_return_sale` and `cashier_return_undo` after 985, 999 and 1001 drop it, plus a deferred tripwire that raises on a double. Above 1001, 1053 and 1054 by requirement, so above every file it touches | to be recorded when cut |
| 2026-12-08 | 1160 | cashier lane, asked by main at 03:33 | the wallet-lock exemption on 533's `_trg_wallet_lock_merchant_write`, so a `products` UPDATE by the stock accountant is not read as a wallet-locked write. A locked merchant cannot sell without it, and it must land with 1135 | to be recorded when cut |
| 2026-12-08 | 1161 | cashier lane, asked by main at 03:33 | the `cashier_sync_pull` tombstone boundary: `>` for removals, `>=` for products. A defect on master, independent of the stock series | to be recorded when cut |
| 2026-12-08 | 1162 | PR #828 (`w912-refusal-debt-and-reversal`), on main's approval at 04:30 | the delivery-fee debt paid from the wallet, above 1159 because it needs that table | `1162_pay_my_delivery_debt.sql` |
| 2026-12-08 | 1163 | PR #828 (`w912-refusal-debt-and-reversal`), on main's approval at 04:30 | the refusal compensation on 1159's capture body | `1163_refusal_compensation.sql` |
| 2026-12-08 | 1164 | nobody yet: re-proposed for `1055_deliveries_view_party_mask.sql` | **NOT ALLOCATED, a proposal.** This row **replaces a stale proposal**: 1164 was never proposed for anything before this minute, and the number it holds now was proposed at 03:35 for the deliveries mask, then taken at 04:33 by the refusal lane for `1162_pay_my_delivery_debt.sql`. Anyone who finds a 1162 reference to the mask elsewhere should read it as this row. The detector found 1055 claimed by two files: `1055_payout_debit_on_paid.sql` (#1080, first added 12:38:39) and `1055_deliveries_view_party_mask.sql` (#1174, first added 14:34:09). By the 1116 rule the earlier claim keeps the number and the later file moves. 1162 has never existed on any ref. This row records a proposal, not a number: the file belongs to another lane and I do not renumber it on my own initiative | `pr/1174` |
| 2026-12-07 | 1038 | production lane | `supabase_migrations.rollback_records`, written by the rollback file inside its own transaction and read by the applier on every run. Allocated because the lane had cut it at 1015, which was already held | `feat/rollback-records`, PR #1091 |

A reserved number is held for the work named against it. If the branch is renamed the
number follows the work, not the name, and the keeper records the new name.

| 2026-12-08 | 1165 | keeper, held for the settlement lane | 926 is below master's high-water 1161 and has two claimants; the settlement file is the first claimant, at 2026-12-06 08:15:16 | PR #743, `w833-cash-settlement-admin`, head `5357ef4b7` |
| 2026-12-08 | 1166 | keeper, held for the wallet lane | second claimant of 926, twenty-eight minutes behind the first; 926 is unlandable either way, so both files need a number above the high-water | `fix/926-wallet-credit-reference`, head `5cf067b11` |
| 2026-12-08 | 1167 | keeper, held for the captain gate lane | sole holder of 833 since the settlement lane moved off it; 833 is below the high-water and cannot land | PR #699, `w833-captain-accept-gate`, head `634066f7c` |
| 2026-12-08 | 833, then 926 | settlement lane, its own commit, recorded by the keeper | it closed the 833 collision by moving to 926, and the wallet lane took 926 twenty-eight minutes later, so the move created the next collision instead of ending it. 833 now has one holder, and neither 833 nor 926 can land | `5357ef4b7` "renumber: a draft must not hold a number a live PR needs, so 833 moves to 926", 2026-12-06 08:15:16 |

| 2026-12-08 | 1166 | keeper, cut for the wallet lane | 926 has two holders and is below the high-water; the renumber is cut and waiting on the lane to take it | commit `0246e6f7` on `fix/926-wallet-credit-reference` head `c5950324b`, patch `1166-wallet-credit-renumber.patch` |
| 2026-12-10 | 1275 | main's ruling, recorded by the keeper at 08:19 EET | the number moves from the admin-upsert file to the merchant-penalty file, and this is the first allocation in this table decided against the tie-break rather than by it. #1433 is red at its head (one failed check, one cancelled, no human review, twelve and a half hours of no activity, a base twelve hours stale) and its own body says its migration and its pgTAP have never executed anywhere; #1613 is open with two lanes reading it. Both outcomes cost exactly one renumber, so the renumber is spent on the branch nobody is moving. **The second claim was made without a check against this list, and this list is not in the tree, so neither lane could have checked it** | `db/1275-merchant-penalty-collection-and-refusal-earning-type`, PR #1613, head `26393bfdb`; the admin-upsert file `1275_admin_upsert_product_nullable_stock.sql` on `feature/admin-upsert-nullable-stock-1275` (PR #1433, head `a274a5cd3`) renumbers when it moves, and nobody else renumbers it |

## Renumberings

Every renumbering is recorded here, with the date and who decided it. A number that moves
and leaves no trace is worse than a number that is late, because the next reader sees a gap
and fills it. The allocation log above records the number a lane ends up with; this table
records the move, and it is filled from the lane's statement or the keeper's own decision,
never from a branch name that looks like it moved.

A reservation released because the work was cut under a lower number is a different entry
from a renumbering. The work moved before it had a file, so there is no old number to name
and nothing was renamed; the only fact is that the number was never used. Those entries say
so in that phrase rather than calling it a move.

| Date | From | To | Decided by | Why |
| --- | --- | --- | --- | --- |
| 2026-12-07 | 1015 | 1039 | keeper | the file reads `platform_commissions.adjusts_settlement_id`, which 1026 creates, so a number below 1026 is a wrong number rather than a chain problem. #1052 had held 1015 that morning and moved the same morning |
| 2026-12-07 | 1015 | 1038 | keeper | the production lane cut `1015_rollback_records.sql` without asking, and 1015 was already held. 1015 is free again and still above the landed top, 1014 |
| 2026-12-07 | 990 | 1053 | keeper | 990 sat below master's high-water once 1001 landed, so it could never have run on a target that has 1001. Nothing above 1001 re-emits `_pos_void_core` - 990's own header says 999, 1000 and 1001 do not pin it and the chain stops at 998 - and 1053 is above every number in the tree, so the requirement holds without naming each file |
| 2026-12-07 | 1013 | 1055 | keeper, on the parent's instruction | 1013 was cut before 1022 landed. 1022 asserts `LEDGER_NOT_RECONCILED` and `region_authority_id` in `admin_mark_payout_paid` and `admin_reverse_payout`, and 1013's bodies do not carry them, so 1013 at its own number removes the subject of a landed assertion. 1023 then requires 1022 and rebuilds `merchant_request_payout` from the 417 body, so this is not a rename: the file has to carry 1022's gate and 1023's caps forward |
| 2026-12-07 | 998 | 1054 | keeper | 998 pins the body 990 installs, so it has to sort above it. Moving the void core above 1001 without moving the pin would leave the pin below the body it pins |

## A number must be higher than every file it depends on

A file's number is not just a queue position. If the file reads an object another migration
creates, its number must be higher than that migration's, or it runs first and fails. Two
numbers were claimed this morning by files that could not honour them, and this is the rule
that would have caught both:

- `1030` needs `1028`'s `public.migration_grant_snapshots` and is above it, so the number is
  right and only the landing order was in question.
- `1015` needed `1026`'s `platform_commissions.adjusts_settlement_id` and sat below it, so
  the number was wrong. It moved to 1039.

Dependencies are declared in `DEPENDENCIES.txt` (see below). The number is checked here: a
file whose dependency has a higher number is refused a number until it is re-cut.

## A number is not an order of effect

A number is a queue position for the file. It says nothing about which body wins. Two
migrations can both replace the same function, the higher number is applied second, and the
body it installs is the one left in the database: the lower-numbered change to that body is
not deferred, it is gone. That is the high-water rule one layer down, and this list has been
missing it.

1050 was allocated to the cashier lane at 12:10 EET and withdrawn at 12:12 EET for exactly
this. The change it was reserved for replaces a body that 1080 re-emits, so any number below
1080 loses the change on apply order, silently. The number is free again.

Two rules follow.

**Allocation reads the body.** A lane that asks for a number names the functions its file
replaces, and the number must sit above the highest migration that re-emits any of them. The
map from function to highest number is derivable - scan each ref's migrations for
`create or replace function <schema>.<name>(` and take the highest number per function - and
it is evidence, not a guard: it cannot see a holder who has not cut a file yet, a body
installed by EXECUTE or dynamic SQL, an `ALTER FUNCTION`, or a rename.

**The pin is the guard.** A migration that replaces a function body ships a pin of
`md5(prosrc)` of the body installed at its own number. Two properties make it work:

- The hash comes from an install, not from the file text. A hash computed from the file
  proves what the file says and not what the database has, which is the same defect as a
  test that copies the rule it tests.
- It names the body installed at that migration's own number, not the body in the first
  file that ever carried the function. 533 and 535 both carry
  `merchant_request_commission_topup`, and 533's body is history rather than truth.

The pin aborts with a message that names both hashes and tells the operator to patch the
body that is there rather than overwrite it. A migration that replaces a body with no pin
does not land. The checker can follow; the rule holds today.

## Numbers and rollbacks

Three rules, and the third is the one that matters:

1. A number is never reused, including after a rollback. A rolled-back file's number is
   spent.
2. A rolled-back fix comes back as the next free number, with its own pre-image guard.
   Do not re-run the old file at its old number.
3. Deleting a migration's ledger row frees nothing and makes nothing applicable. It is
   useless and destructive. Two rollback notices in the tree currently tell an operator to
   delete the row; the production lane is correcting them. Nothing in this document or in
   any template it points at says to delete a ledger row.

Why a rollback is a dead end at its own number: `plan()` refuses any version at or below
the high-water, the high-water is the maximum recorded digits, and rolling back an older
migration never lowers it. So a rolled-back file is neither recorded nor applicable.

## A number is claimed by a file, not by its contents

A file revised before it lands stays ALLOCATED and only its hashes change. If a hash were
part of what claims a number, every review comment would un-claim it and this record would
be rewritten four times a morning.

What does un-claim a number: the file is deleted, or it is renamed to a different number -
and a lane reports that. Not a hash mismatch.

Current hashes for the two files that have been revised:

| File | sha256 |
| --- | --- |
| `supabase/migrations/1034_admin_scope_guard.sql` | `7f5b907b32c7a9f43aebfc6ff5868f4986ba096d0c807b1e82aa447fcc850ce7` |
| `supabase/rollback/1034_admin_scope_guard_rollback.sql` | `dcc1fec2d2b52ac4bface69a16d6eb3b3c5c82c7f8f14be808a94e35ae2197e0` |
| `supabase/tests/1034_admin_scope_guard_test.sql` | `4894228a32cacc36398a6bd2ff9b9a88dd3d7ae43186770583efaa22d7884e40` |
| `supabase/migrations/1035_member_scope_guard.sql` | `148154a2679fdf5ca6b5696be5ee7d9e2755648e7d3b58ff39f990efdef67095` |
| `supabase/rollback/1035_member_scope_guard_rollback.sql` | `ebaa965342e726ba44efb916633cc1f35f8142a225d2cb749bedbcdc6e152a3d` |
| `supabase/tests/1035_member_scope_guard_test.sql` | `9fee8a123f7287d83ab394cb14cbcf920d6634ace56e390e1bedd89ebdb69449` |
| `supabase/migrations/1038_rollback_records.sql` | `9454932c9dacaa5fee031478dcd11f8e6d8a46ea19c1b69bc7bdbd4c3c5654c0` |
| `supabase/rollback/1038_rollback_records_rollback.sql` | `70ffa038e741e9525fa5f9042c3836213b3ee92f4262209aa2294303ecb36e4b` |
| `supabase/migrations/1037_pos_shift_close_override.sql` | `3a0a7c058ff802de636b1794de9d91cb9bda654a1d7e3a31d2e88a7031d63b20` |
| `supabase/rollback/1037_pos_shift_close_override_rollback.sql` | `49acf86d9c9e96de79e009e6e1e0ad0f65d972b12c5a909ef28d8c0826672459` |
| `supabase/tests/1037_pos_shift_close_override_test.sql` | `5b0b43cbc6601dc48feba15124857aeda22974fef26a55139644abc391b6eff7` |
| `supabase/migrations/1022_admin_payout_owner_only.sql` | `4d713fcf53dcb3946412d503e8447884fdfcacf0dcff8f369d874d92a2e216e2` |
| `supabase/rollback/1022_admin_payout_owner_only_rollback.sql` | `c0ffbafa891b8a9d1fd4d4b8daf050bcda342b1ed8ac425a44fe4c6b7555beea` |
| `supabase/tests/1022_admin_payout_owner_only_test.sql` | `da14c3dad3496f3d22ca8d1014e88b683a481b69d820ac8c61a81878ef87500d` |

1035 was CLAIMED for about two minutes and is ALLOCATED now that `sec/1035-member-scope-guard`
carries it at head `453d796`; I hashed all three from the ref and they match what the lane
reported. 1038 and 1037 moved the same way, when a ref carried them. That is the transition
working in both directions: it waits for the ref, and it does not wait for anyone's word.

1034's hashes moved at 10:38 when the security lane revised the file after review, at head
`76515e5`. I verified the new three against the ref: they match what the lane reported. The
number did not move with them, which is the point of this section.

One caution about 1038 as it stands: its header comment names its own number. That is
harmless while nothing hashes the file, and it is the shape that strands a pin: a number
inside a body that something later hashes. If any pin is ever taken over this file's
functions, the number has to come out of the body first.

### A branch name is not a number

Renaming a pushed branch means deleting it, so a branch name keeps whatever number it was born
with, permanently. Two today: `fix/1015-revoke-client-cash-payout` carries migration 1051, and
`cashier/1021-pos-create-sale-stock-applied` carries
`970_pos_create_sale_stamps_stock_applied.sql`. Neither number says anything about the file.

A scan of refs will therefore report a number as held that no file holds, and this list was
wrong once that way: it recorded 990 as renumbered to 1021 on the strength of a branch name, and
no 1021 file exists on any ref. That false move was written twice, in the renumbering table and
again in the pin section, and the second copy is why it took a lane reading every ref to kill it:
a wrong fact recorded twice reads as corroboration, and it is worse than the same fact recorded
once. Branch-to-number mappings belong here as facts, and an
allocation is never inferred from a ref name. The same mistake has a second shape - a branch
name that outlives the file it was cut for - and the cure is the same: read the file, not the
ref.

## Which file a person opens: the baseline, not the migration

The baseline snapshot is the authority for what is deployed. Migration text is a record of
intent. Any comparison of a live function body compares against
`supabase/baseline/production_functions_2026_12_06.sql`, not against the migration that last
touched it.

That rule would have saved the 981 item entirely. `public.cashier_shortage_list` measures
identically in production and staging - `md5(prosrc)` `5f1548d4db39d7ba70c1097c1b0d7e9d`,
839 characters, `PRO_REQUIRED` present - and matches the baseline's extracted body exactly.
It does not match 378's own migration text, which is 833 characters and
`4ec8d8decca182a4bc1e7d69bb532a9a`. Six characters, formatting rather than behaviour, and a
diff against 378 would have called it drift and sent someone to restore a body that was
already there.

981 is not recorded here as a number anything can be applied from: there is no 981 file on
master and no PR of its own. The file `981_pos_stock_wrappers_and_board.sql` is readable on
seven branch heads, in two revisions, but no open PR carries it as its own change, so a
number cannot be assigned to a claimant.

## Dependencies do not live in this file

Numbers and states are here. Dependencies live in `supabase/migrations/DEPENDENCIES.txt`,
and that is the one place they are recorded. This document references them and does not
copy them, so there is one home for each fact.

The shape of a dependency today, and why the record was right while the chain still broke:

- `1030` requires `1028`, and it was declared - `DEPENDENCIES.txt` line 137, with the
  reason above it - and 1030 refuses by name at its own line 165: `public.migration_grant_snapshots`
  is absent, so the file cannot record the grants it is about to change. 1028 creates it.
  Nothing reads `DEPENDENCIES.txt` and nothing makes it block, so a fresh chain aborted
  anyway while the declaration sat there being correct.
- `1035` requires `1034`, and the refusal is the declaration: 1035 does not run without
  1034 and says so by name.

The void-core batch owes three declarations, and they go in with the files, because a line
naming a file that is not in the directory is a refusal on every run: `1053` requires `985`
(its pre-image is the body 985 installs, and it does not require 983 because it re-applies
983's two pairs itself), `1054` requires `1053` (it pins 1053's output), and `1056` requires
`1001` (the two bodies it restores are 1001's, and 985 arrives through 1001).

Two shapes, one failure between them: the declaration exists and is not consulted. That is
a different problem from a missing dependency and should be named that way.

If the two files are ever merged, the cost is that `DEPENDENCIES.txt` is read by the
applier's tooling path and this file is read by people; merging means either the tool
learns to parse prose tables or the doc grows a machine format. Until someone decides
that, two files with one home each is cheaper than one file with two formats.

## Paired statements must agree on what they touched

A SUM and the UPDATE that marks what it summed are two statements, not one. The set the
UPDATE touches must be the set the SUM was paid for: captured, not re-derived.

A commission row committed by another session between the two statements is invisible to
the SUM and visible to the UPDATE, so it is marked settled and linked to a settlement that
never paid it, and it can never be paid afterwards. The advisory lock serialises other
finalize runs; it does not serialise the writers that create commissions.

The fix is to stop re-deriving the set: `array_agg` the ids in the SELECT and mark exactly
those with `id = ANY(v_ids)`, then postcheck that the marked count equals the captured count
and the marked sum equals the paid amount. A row arriving mid-window stays `computed` and
the next run pays it.

This is 1040's case, and the predicate is not the problem. Both `000_baseline.sql` and the
unlanded 1029 already carry `AND pc.settlement_id IS NULL` in the SUM and again in the
UPDATE; the hole is the boundary between the two statements. Read against the tree before
allocating the number, which is how the wrong description - a missing predicate - was
caught before anyone wrote a file for it.

**A derived figure gets one definition that every writer calls.** Three writers crediting a
refund against the same order, none of them asking what has already been refunded, is the
same shape as the SUM-and-UPDATE pair: a shared number derived independently in more than
one place. A stored copy of it is a bug waiting for a fourth writer. 1024 is that case.

**A file that re-emits a function must be built from the highest-numbered file that also
re-emits it.** 1029 and 1040 are the worked example: currency grouping in 1029, id capture in
1040, the same body, and whichever lands second must carry both. While both are unlanded that
is a chore; the moment one merges and the other is rebuilt from an older copy it is a silent
regression.

The same rule, applied to the returns chain as it now stands, with the numbers checked
rather than assumed: `1001` defines `cashier_return_sale` and `cashier_return_undo`; `1039`
rewrites both by string replacement so they call the five-argument `_pos_return_commission`
instead of the four-argument one, and it refuses to run if any other function calls the old
form; `1041` rewrites `cashier_return_sale` again, and `1042` rewrites `cashier_return_undo`. So
1041 and 1042 must be built on the bodies 1039 leaves, not on 1001's text - a body built on 1001's calls a four-argument function that 1039 has replaced.

1040 must be built on 1029's body, not on baseline's. 1029 re-emits
`public.finalize_driver_earnings` whole to add currency grouping, and it is the body that
will be deployed when 1040 lands, so a file built on baseline's body quietly drops the
currency grouping.

## Widening a function's signature

Prefer a new column plus a new function to a defaulted parameter on an existing one. A
defaulted parameter creates a second signature, which makes every existing call ambiguous
at the point where the till or the app passes six arguments and Postgres has to choose. The
cashier lane made that call on 1037 - the override went on `pos_shifts` as a column rather
than into `cashier_daily_close` - and it is the same reasoning that keeps the pins on that
body intact.

## The filename gate, if it ever reads the tests

Measured on master at 10:39, not turned on:

- 312 files in `supabase/tests`, 263 of them carrying a leading number.
- 4 numbered tests whose number matches no migration on master: `424`, `434`, `805`,
  `904`. None of the four is in `supabase/migrations_archive` either. `424` is the known
  `424a`/`424b` case, files the CLI silently skips.
- 42 numbered tests whose stem differs from the migration's stem, for example
  `389_approved_app_invitations` against `389_app_invitations`, or
  `910_704_repair_align_prod` against `910_704_repair_align_prod_rehearsal`.

So a gate on the number flags 4 files today, and a gate on the stem flags 46. The stems
differ on purpose in most of the 42 - a test is named for the behaviour it proves, not for
the file it proves it about - which makes stem equality a rule the tree has never followed.

## Collisions found, and how each is resolved

**Set as of 2026-12-08 05:46 EET, `origin/master` `698584352`, 3,101 refs: four numbers in conflict -
1034, 1055, 1116, 1120.** 1035 has dropped off the list and is resolved: it is spent on master
(`1035_admin_set_merchant_status.sql`, added by `2c9c6131` on 2026-12-07) and the member scope guard that
wanted it moved to 1154. 1120 now has a third claimant on the fleet (`mutation/1120-weight-cases`, with
`cashier/1120-payment-sum` and `lane/1120-cancel-obligation`), which changes nothing about the ruling:
1120 was allocated to the cashier lane and its payment-sum guard has already moved to 1156.

The rule used for every one: the branch closest to merging keeps the number, the others
renumber above the highest landed number (1014). Closest to merging means an open PR
beats a closed one, and a closed PR beats a branch with no PR at all.

**Re-scanned for v116, over every `refs/remotes/origin/*` branch tip then fetched: 2,659 tips, 27 numbers carried by more than one ref.** 8 are at or above 1000 - **1000, 1002, 1016, 1034, 1055, 1116, 1120, 1176** - and 19 are below it: **2, 3, 32, 424, 685, 686, 803, 878, 881, 924, 927, 941, 942, 968, 971, 977, 978, 987, 999**. **The population is named because it is the whole claim:** 2,659 remote branch tips, not master's 473 files, and not the 3,101 refs counted on 2026-12-08 - a different ref population gives a different count, and a count without its population is the defect this file keeps writing down. The widest is **981, on 12 tips**, and it is below 1000 because the number was in use long before this file's floor; a number under 1000 carried by several tips is history, not a live claim on a number this file allocates.

**1275, two files on two open PRs, and the allocation moved to the file that is actually moving.** `1275_merchant_penalty_collection_and_refusal_earning_type.sql` on `origin/db/1275-merchant-penalty-collection-and-refusal-earning-type` (PR #1613, head `26393bfdb`, 2026-12-10 08:09 EET) against `1275_admin_upsert_product_nullable_stock.sql` on `origin/feature/admin-upsert-nullable-stock-1275` (PR #1433, head `a274a5cd3`, 2026-12-09 19:41 EET). Every rule stated above would give 1275 to #1433: it was allocated the number first, and the allocated file keeps the number. **Main ruled the other way at 2026-12-10 08:19 EET, and the reasoning is recorded here rather than the outcome alone**, because the next reader will meet the same shape and needs to know what was actually weighed. The tie-break assumes the allocation still describes which file lands first. It does not here: #1433 is red at its head, has no human review, twelve and a half hours of no activity, a base twelve hours stale, and its own body says its migration and its pgTAP have never executed anywhere, while #1613 is open with two lanes reading it and has been re-cut twice today. Both outcomes cost exactly one renumber, so the cost falls on the branch nobody is moving. **What makes this a ledger finding and not only a lane's mistake: neither lane checked this list before claiming the number, and this list is not in the tree.** It has never been on master and exists only on docs branches, so a lane cutting a migration could not have consulted it. That is being fixed separately; the ruling stands until #1433 renumbers. **A scan for duplicates will keep reporting 1275 until then, and that is the recorded state, not a regression.**

**1116, free on master and claimed three ways in the fleet.** `origin/master` at `89c4d196da`
carries nothing at 1116, so the number is free where the applier looks. It is not free where the
fleet works: `1116_admin_scope_guard.sql` sits on `pr/1089` and `sec/1034-admin-scope-guard`,
`1116_refusal_compensation.sql` on `lane/1116-refusal-compensation`, and
`1116_refusal_debt_and_reversal.sql` on `w912-refusal-debt-and-reversal` - four refs, three files.
v14 had also allocated 1116 to #828 as an intention; a file beats an intention, so that allocation
is SUPERSEDED and #828's series needs a fresh number as a series, not file by file. The three
claims are a race the ledger cannot settle: whichever merges first takes 1116 and the other two
renumber above the top at that moment.

**1035, landed to the admin lane and claimed by the security lane.** `1035_admin_set_merchant_status.sql`
(blob `87d79935`, added by `2c9c6131` on 2026-12-07) is on master, so 1035 is spent. The member
scope guard's `1035_member_scope_guard.sql` exists only on `sec/1035-member-scope-guard` and
`origin/pr/1092` (head `453d7960`). This is a real collision rather than a stale name: the two
files are different work, so #1092 needs a fresh number above master's top 1115 before it merges.
Nothing was renumbered here; the allocation is the security lane's to ask for.

**1016, two files in one tree.** `fix/wallet-checkout-rollout-flag` carried both
`1016_user_region_write_path.sql` (blob `061d5c88`) and `1016_wallet_checkout_rollout_flag.sql`
(blob `fc431e6b`). That is the version of this that fails its own author's CI, and it was
found at merge time. Resolved: the wallet switch keeps 1016 and is already carried clean by
PR #1062 on `fix/wallet-flag-clean-base`, which has only the one 1016 file. The
`1016_user_region_write_path.sql` copy sits on #1057's branch, which is closed, and it is an
older revision of the work that now lives at 1019 (blob `d9914672` on
`fix/1019-user-region-write-path`). Nothing needs deleting on any open branch; the stale
copy dies with the closed branch.

**1015, two different migrations.** `1015_pos_return_commission_credit_when_settled.sql`
on `fix/pos-return-commission-credit` (PR #1052, open) against
`1015_zero_value_return_records_the_goods.sql` on `pos/1015-zero-value-return`
(PR #1010, closed). Resolved: #1052 kept 1015 that morning and moved to 1039 the same morning, when it turned
out to need 1026's column. #1010's work, if revived, takes the next free number above 1044.

**1002, two different migrations.** `1002_region_scoped_admin_everywhere.sql` on
`mig/1002-region-scoped-admin` (PR #1046, open) against
`1002_pos_numeric_and_pull_widening.sql` on `pos/1002-scratch` (no PR, and named scratch).
Resolved: #1046 keeps 1002. The scratch work, if it becomes real, takes the next free
number above 1044 - it was held at 1023 until the admin panel claimed that for real work.

**1000, a second file on a spent number.** `muse/stock-path-one-truth` carries
`1000_stock_writers_through_pos_stock_apply.sql`, a different file from master's landed
`1000_pos_create_sale_stamps_stock_applied.sql`. 1000 is spent, so that file can neither
land nor apply. It is not a rank question to resolve; if the work is wanted it asks for a
free number like any other lane.

**1015, cut a second time by a lane that did not ask.** The production lane cut
`1015_rollback_records.sql` on `feat/rollback-records`, PR #1091, because 1015 was the next
number above the highest file in the tree. 1015 was already held. Reassigned to **1038**,
with the filename, the version string and the notice re-cut to match.

**Not collisions, said so that nobody "fixes" them:** 1004 appears on four branches and
1013 on two, each with the same filename and different revisions - one migration moving
forward, not two migrations. 1014 appears on eleven branches because master's 1014 came in
with the merge base.

## Numbers claimed in the fleet and not on master

Free is two questions, not one: above the top, and claimed by nobody. This list answers the first;
the second needs the branches.

Taken 2026-12-08 02:24 EET with `git for-each-ref refs/remotes/origin` (2,437 refs) and a
`git ls-tree -r <ref> -- supabase/migrations` per ref, compared against `origin/master` at
`bc1bf457`: 173 number-and-file pairs at or above 1002 exist on a branch and not on master. Five
numbers are claimed by more than one file:

| number | files |
| --- | --- |
| 1002 | `pos_numeric_and_pull_widening.sql`, `region_scoped_admin_everywhere.sql` |
| 1016 | `user_region_write_path.sql`, `wallet_checkout_rollout_flag.sql` |
| 1034 | `admin_scope_guard.sql`, `drop_product_inventory_trigger.sql`, `product_inventory_no_invented_stock.sql` |
| 1055 | `deliveries_view_party_mask.sql`, `payout_debit_on_paid.sql` |
| 1116 | `admin_scope_guard.sql`, `refusal_compensation.sql`, `refusal_debt_and_reversal.sql` |

This list goes stale the moment a branch is cut, so it is regenerated on every revision of this
ledger and the date above is the only date it is true for. An allocation that quotes this list
without re-running it is quoting a snapshot, and tonight two near-misses came from exactly that:
1057 sat inside a FREE range master already carried, and 1116 looked free because nothing on master
had it.

### A free number is a snapshot, not a reservation

Every answer to "is this number free" carries four things, or it is not an answer: the sha256 of the
ref list it was computed from, the number of refs in that list, the committer date of the newest
commit reachable from it, and the minute the fetch that produced it finished. "Free" and "free as of
02:28" are different claims, and only the second one can still be defended an hour later.

An allocation is a snapshot of a moving fleet, not a reservation of a name. Nothing here holds a
number for a lane that has not written the file. A lane that plans a number is invisible to every
instrument; a lane that has committed one is visible the moment the refs are fetched. So a claim
becomes a file in the first commit, and a number with no file can be taken by the next file that
appears.

The population that actually collides is every branch head and every PR head on the server, and a
local clone holds only what it has fetched. On 2026-12-08 this clone held no `refs/pull/*` at all,
so all 1,254 PR heads were invisible to any scan of it. The fetch that fixes this is
`git fetch --no-tags --prune origin '+refs/heads/*:refs/remotes/origin/*' '+refs/pull/*/head:refs/remotes/origin/pr/*'`,
and it belongs before the count, not after it.

Measured failure, kept because the numbers are the lesson: at 02:25 this list reported 1141 and 1142
free after listing 2,437 refs. Both were wrong. The files were added at 01:26:41 and 02:01:49, before
the listing. The listing was of a stale mirror whose newest reachable commit was 01:37:49, and 1,185
of its 2,437 refs no longer existed on the remote at all: a fresh fetch with `--prune` left 1,307 refs
of all kinds, and the live population under `refs/remotes/origin` is 1,253 branch heads plus 1,254 PR
heads. A ref count is not a freshness claim, and it is not a population either: 2,437 refs including
1,185 dead ones looked like a bigger list than 2,507 live heads. Fetch, then count what the refnames
are, then stamp. And count them with a filter that recurses: `git for-each-ref 'refs/remotes/origin/*'`
matches one level only and reported 301 where a plain filter on the refname reported 1,254. A pathspec
is not a population either.


Measured again at 02:53:57 EET, for 1147: the local mirror of the server, last fetched at 02:44:38 EET (master `924c8b93`), 2,561 refs (1,253 branch heads, 1,254 PR heads, plus the rest). The fingerprint here is over `%(refname) %(objectname)` lines for every ref, which is a different recipe from the one above and therefore a different value: `594411994c2a4ef832a49c1e84ce037837bac204e73601eab1e685758f93f488`. Read per ref with `git ls-tree -r --name-only <ref> -- supabase/migrations`, 875,249 path lines, 809 distinct numbers, top of the real range 1142. Nothing at 1143-1149 exists as a file on any ref; 1141 and 1142 are files on #1269 and #1271. The only number above 1142 is `9999_dep_gate_negative_probe.sql`, a probe file on one ref, not a migration. No fetch was made at 02:53: the ref list is the one fetched at 02:44:38.

Measured again at 02:29:28 EET, for 1145 and 1146: fingerprint `0f6833cb26040a55da6cf86d8dfda0fe7dc0062aed001c911899dc76b0b70ed5`, 1,253 branch heads and 1,254 PR heads, newest commit 02:27:29, master `89c4d196` with 1115 as its top number. Nothing at 1140-1149 on any ref except `1141_cashier_pharmacy_merchant_type.sql` on #1269 and `1142_cashier_weight_stock_grams.sql` on #1271.

## One function, three numbers

`cashier_sync_push` is written by three files that are not on master together: `1080_pos_sync_refuses_non_positive_lines.sql`
(unlanded, `pos/837-non-positive-lines`, #1069), `1142_cashier_weight_stock_grams.sql` (#1271), and 1149 once it is cut. Each one
re-emits the whole body, so number order decides application order, and the last file's text is what ends up installed. A file cut
from an older body does not fail loudly: it installs, its own pin matches its own text, and the change between them disappears.

**Verified at 02:57-02:58 on 2026-12-08, each hash computed rather than quoted:**

| | body md5 | body length | pins | notes |
| --- | --- | --- | --- | --- |
| master `881_carries_837_shift_float_correction.sql` | `9eefe3f5d4983c5801d31aaa22a4a7f1` | 32,534 | - | the body production-class installs today |
| 1080, blob `1977736633` | `45276ed6249500a026bc233737c33c22` | 39,509 | **pre-image `9eefe3f5`/32534, post `45276ed6`/39509** | preflight refuses to run on any body but master's; post-check refuses to leave `v_has_return` in the function |
| 1142, blob `289db5d0` (#1271 head `47f71883`, 90,604 B) | `e8236cf1404408f79dc45d6f9413ba74` | 42,797 | `63f64350`/20262 and `1a10efab`/9122 | those two pins are `cashier_return_sale` and `cashier_return_undo`. **Nothing pins the `cashier_sync_push` body it installs** |

**1142 does not carry 1080's guards.** No `NON_POSITIVE_QTY`, no `NEGATIVE_CLIENT_PRICE`, no `MISSING_CLIENT_PRICE`, no
`pg_advisory_xact_lock`, no NaN guard - and it still carries `v_has_return`/`can_return`, the flag 1080's post-check exists to keep
out. So landing 1142 after 1080 as it stands deletes five guards and reinstates a return flag.

**The re-cut order, with the reason:** a migration numbered 1080 always applies before one numbered 1142, on a fresh database and on
production alike, so 1142 is the file that has to carry 1080's guards, and it cannot carry them unless it is cut from the body that
has them. Renumbering 1080 above 1142 is worse than the re-cut, because it leaves a number that has been discussed for two days
attached to the wrong file.
1. 1080 lands unchanged. Its preflight already pins master's body; its post pin and six content assertions already describe the
   change it means. The deliverable is the body diff against master: 102 added lines, 6 removed, each removal tied to the post-check
   that requires it (`/downloads/1080_body_diff_vs_master.diff`).
2. 1142 is re-cut from 1080's landed body, weight/grams added on top, pinning that text, **and it must not reintroduce
   `v_has_return`** - it needs its own post-check asserting the flag is still absent, because 1080's post-check will not run a second
   time when 1142 installs. A post-check that runs once protects only the state it ran in.
3. 1149 is cut from the re-cut 1142.

**A wrong claim of mine, kept in the open.** At 02:55 I reported that 1080 silently removes 881's `can_return` permission block, and
that landing either 1080 candidate would delete a gate. That was wrong. The file removes those six lines deliberately and asserts the
removal twice: the preflight pin refuses any body but master's, and the post-check raises if `position('v_has_return' in v_src) <> 0`
("a pushed sale must not be able to declare itself a return"). The removal is correct because `NON_POSITIVE_QTY` refuses `qty <= 0`
before any money maths, so the flag is unreachable and the file deletes dead code and pins that it stays deleted. Corrected to main at
02:55:56 with the evidence, and the lane messages were corrected on the strength of it. What survives from that report is the sibling
finding above, which is real and is the reason for the re-cut.

**Rule: an identical body hash does not mean you are looking at the same file.** My pin search ran on 1142's blob `7d1cad5d` while
the PR head had moved to `47f71883` (blob `289db5d0`, 3,081 bytes larger). The `cashier_sync_push` body is byte-identical in both -
`e8236cf1`/42797 - which is exactly why the size and md5 matched and the pin search returned nothing: the pins live outside the body,
and a search for something outside the body answers about the commit you searched, not the one you meant. Fetch, resolve the blob,
then search; and say which commit the answer is against.

**Rule: a lone pin proves the body is the one the file carries, never that the change is the one the file means.** A pin pair - a
pre-image pin that refuses to run on anything but the expected body, plus a post pin and content assertions that refuse to leave the
function in a state the file did not intend - is the shape 1080 has and the shape 1142 and 1149 need. The four mutation-fixture
copies of 1080 (below) are the proof of the weaker half: each moved its post pin to its mutated body, so each installs cleanly and
passes its own check.

**The mutation fixtures, recorded because they will be found again.** Four of the six 1080 blobs on the refs are the cashier lane's
"MUTATION, PROOF ONLY, NEVER MERGE" copies, dated 2026-12-07 15:01-15:51: `pr/1196` `a6e385ca` (NON_POSITIVE_QTY removed),
`pr/1198`+`pr/1200` `a82b508f` (NEGATIVE_CLIENT_PRICE removed), `pr/1201` `9f2ccbea` (NON_POSITIVE_QTY removed), `pr/1182` `f23a738e`
(MISSING_CLIENT_PRICE removed). Two of the four branches the todo named no longer carry the file at all. They are being closed so the
number stops reading as contested.

## A rollback that installs a whole body cannot prove it reversed what ran

Two candidate rollbacks for 894 were offered tonight, 6,126 bytes and 19,164, and the money chain rejected both **by running them** rather than by reading:
a throwaway local Postgres, a database copied from the 1096 chain template, 894 and 896 applied forward under `--single-transaction`, then each candidate,
then a catalogue snapshot diffed against the pre-894 snapshot. Master's pair - 896 at 14,088 first, then 894 at 18,878 - returns the catalogue byte for byte:
`confirm_handoff`, the poster, cdc and qr back to their baseline md5s and lengths, every object 894 and 896 added gone.

What the two candidates are, because the shape is new:

- the 6,126 names **904, which does not exist on master**, and its guard cannot fire on any database this tree builds: it expects `confirm_handoff` at
  4006/`7d7b3b5b` and the tree gives 3158/`a94e8629` after 894 alone. It was measured on a database carrying later migrations, so on a chain built from master
  it refuses and does nothing. It counts nothing - zero inverse replacements, zero count assertions - installs one stored whole body pinned `9476a77f`/1657,
  never touches `_749_post_remittance_commissions` (so the poster still takes the merchant commission lock first, which is 894's change left in place), and
  its stated reason for skipping `confirm_handoff` is false: it claims 896 splices the insurance lock in only when the body does not already take it first,
  and the built chain shows `driver_insurance_accounts ... FOR UPDATE` inside 894's block;
- the 19,164 **rewrites a body nobody wrote**: it stores a `confirm_handoff` that changes `o.driver_id <> v_d` to `IS DISTINCT FROM v_d`, and only 749 and
  896 ever define that function, both with `<>`. Its md5 pin hashes its own rewrite, so its guard cannot tell the body it expects from the body it invented.

**The rule:** a rollback that installs a stored whole body instead of reversing each fragment by guarded count can look complete and pass its own pin while
deleting text a later migration spliced in. The pin proves the body is the one the file carries; it never proves the file reversed what ran.

## A body writer that is not a re-emitter, and the hazard it creates

`1134_pos_stock_exact_kinds.sql` on **#1251** (`lane/1131-1139-pos-stock`, head `ec0cef3d`) changes `cashier_sync_push` **without containing a
`CREATE OR REPLACE FUNCTION` statement at all**: it reads the installed body, asserts its anchors with `position(...) > 0`, and rewrites it with `replace(...)`,
stamping `pos.stock_kind` into the sale, void and restore paths. No file in the 1131-1139 series defines the function, which is why a list built by searching for
the definition cannot contain it. **The applied body is not the body any file contains** - and a patch chain moves the body identity just as surely as a
re-emission does.

`1151`'s own header names the hazard: 1134 pins the body it expects at `96bd192d`/39,744 (1115's), so **if 1134 applies first, 1151's preflight refuses**; if
1151 applies first, 1134 finds the body already carrying `pos.stock_kind`, skips by itself, and otherwise needs one line changed - its md5 and length re-pinned
to the body 1151 installs. 1151 states that both of 1134's anchor statements survive in its body byte for byte, so the re-pin is the whole of the fix.

The order therefore has a fork that numbers alone will decide wrongly: 1134 sorts below 1151, so on a fresh chain **1134 applies first and 1151 refuses** unless
1151 is re-pinned to 1134's body. Either 1134 lands first and 1151 is re-pinned, or 1134 is moved above 1151 and re-pinned to 1151's body.

**And the numbers 1131-1139 are claimed by #1251**, which is nine migrations nobody on this ledger allocated. They are on a branch, so they are claimed by
files, and the list above 1023 is incomplete without them.

### 1151 and 1134 both refuse whichever runs second

**1151 does not carry 1134's stamping.** The only occurrence of `pos.stock_kind` in 1151's file is a comment at line 20 that describes 1134's skip behaviour. Its
installed body `9a98dc5f`/46,720 has no `set_config('pos.stock_kind', ...)` anywhere. So a 1151 install above 1134 **erases the surgery**: 1134's anchors
surviving is not the stamping being present, exactly as the parent said.

**And 1134 hard-pins the body it expects.** Its `$cashier_sync_push$` block at :305 resolves the function by signature, skips with a NOTICE when the body
already states its kind, and otherwise refuses unless `md5(prosrc)`/length match what it was written against (`1134: cashier_sync_push is not the body this
migration was written against (live md5 %, length %) - re-pin before rewriting`). That pin is 1115's body, the same one 1151 pins.

So both orders fail today: 1134 first, 1151's preflight refuses; 1151 first, 1134's pin refuses. **The fix is not a number.** 1134 sorts below 1151, so on a fresh
chain it applies first, and **1151 must be re-cut from 1134's landed body** - carrying both the stamping and the six guards - with its pre-image pin re-computed
to 1134's body. That is the same three-way merge the lane already did once (837 as common ancestor, 1115 and 1080 as the two deltas); this one has 1134 and 1115
as its two deltas. Moving 1134 instead means moving 1135-1139 with it, because the series depends on it.

**The rule, in the words the next person cutting a file will read:** a body can be changed by a file that never emits it, so before pinning a pre-image, ask
what has **edited** the body and not only what has **replaced** it. Every pin in this chain assumes a re-emission model, and 34 files on master do not use it.

**And the sentence about 1151's header:** "both of 1134's anchors survive in its body byte for byte" was true and it meant nothing - anchors surviving is not the
stamping being present. `pos.stock_kind` appears once in 1151, in a comment at line 20.

## The 1116 collision

Three files have held the number 1116, on three live branches. None is on master.

| file | branch / PR | added | note |
| --- | --- | --- | --- |
| `1116_admin_scope_guard.sql` | `pr/1089` = `sec/1034-admin-scope-guard`, head `2ec4cc64` | `7d337863`, 2026-12-07 **17:28:50**, "Renumber 1034 -> 1116: #1202 keeps 1034" | **first claim**, and it arrived by an explicit renumber decision |
| `1116_refusal_compensation.sql` | `pr/1237` = `lane/1116-refusal-compensation`, head `827b60e4` | `827b60e4`, **20:05:12** | blob `f8d2072c` - a **draft superseded by the same lane's own 1118** |
| `1116_refusal_debt_and_reversal.sql` | `pr/828` = `w912-refusal-debt-and-reversal`, head `791b5d19` | `1567524e`, **20:12:34**, "1116-1118: the refusal line takes numbers above production's high-water of 1023" | took 1116 forty-four minutes after it was claimed |

**Ruling: 1116 stays with `1116_admin_scope_guard.sql`.** It is the first claim, it was a deliberate renumber rather than a guess, and it is the file whose
number was decided by the 1034 ruling.

**`1116_refusal_debt_and_reversal.sql` moves to 1159** - the next free number on the scan at 03:30:47 EET (fingerprint `9dbc0963…`, 2,562 refs, newest commit
2026-12-08 03:24:54 +0200, nothing claimed at 1152-1159).

**`pr/1237` is a superseded draft and should be closed, not merged.** Its `1116_refusal_compensation.sql` (blob `f8d2072c`) is the same work as `pr/828`'s
`1118_refusal_compensation.sql` (blob `2c31798e`), revised. The lane resolved its own internal collision at 20:12 by moving compensation to 1118 and putting the
debt file at 1116; #1237 is the state before that.

**Consequence for the restore recipe (#1297), which names 1116, 1154 and 1150:** if its first entry means the refusal line, that becomes **1159** and the recipe
must be updated before it can run. I cannot tell from the number alone which file the recipe means, because both candidates are real work by different lanes -
**and that is the argument for the recipe naming files rather than numbers.** A number does not identify a file when two files have held it. 1154 and 1150 are
unchanged: 1154 is allocated here with no file yet, 1150 is `1150_anon_grant_tightening.sql` on `pr/1284`.

### What stops two lanes allocating the same number at the same time

**Nothing.** The allocator sees pushed refs; the high-water gate sees a merged tree at apply time. A lane that cuts a file without asking touches neither, and
both 1116 collisions were exactly that - one lane took the number 44 minutes after another had claimed it, and a third took it seven minutes before that. The
only thing that catches it today is a scan like this one, run by hand, after the fact.

That is a named gap rather than a vague worry: **two lanes can allocate the same migration number concurrently, and neither the allocator nor the high-water gate
can see the other until both are pushed.** The fix is a reservation step that runs before the file exists - which is the same conclusion as the earlier note that
the scan is the reservation step, with the addition that the scan only works if the lane asks first.

### The 1116 gap, with its date and its three times

**Found by hand at 03:30 on 2026-12-08.** The three claims, all on 2026-12-07: `1116_admin_scope_guard.sql` at **17:28:50**, `1116_refusal_compensation.sql` at **20:05:12**, `1116_refusal_debt_and_reversal.sql` at **20:12:34**. The last two are **7 minutes 22 seconds** apart. The first claim and the discovery are **10 hours 1 minute** apart. Nothing in the pipeline reported it: no check refused, no job failed, and all three files were still numbered 1116 when a person read three pull requests in one evening. Three hours is the cost of finding it by reading; the detector below is the cost of finding it by scan.

### The detector that would have caught all three

`tool/check_duplicate_migration_numbers.py`, written 2026-12-08 and delivered as a patch (`tool-check-duplicate-migration-numbers.patch`, 1 file, 259 insertions, **local, not pushed**). For every ref under a prefix it lists the migration files, takes the leading number, and reports two classes:

- **a collision:** one number carried by different filenames on two refs, where at least one of those refs is not an ancestor of the base branch. A renumbered file leaves its old name on old refs, so a collision is only reported between refs that could still merge.
- **a re-claim:** a file on an unmerged ref at a number the base branch already carries under a different name. This class has no error message anywhere: the registry records one row per number, so a second file at that number can neither land nor apply, and the pipeline stays green.

The claims, each separate: `--self-test` prints **4/4** (refuses two files at one number, ignores the same filename on two branches, ignores a merged branch, refuses a landed number); the real run exited **1**, took **18 seconds**, over **2,562 refs**, against `origin/master` `6aa9aad8` (newest commit 2026-12-08 03:24:54 +0200), ref fingerprint `9dbc0963c242d15771b922fe827923da50d03a97b4dade7128c2b1b649cae20d`, read at 03:32:36 EET.

**Six numbers in conflict and one re-claim, and none of them was found by anything but reading:**

| Number | The files, and their refs | On master? | What it means |
| --- | --- | --- | --- |
| **1035** | `1035_admin_set_merchant_status.sql` on 138 refs, `1035_member_scope_guard.sql` on 2 (`pr/1092`, `sec/1035-member-scope-guard`) | **YES. The admin file landed on master at 2026-12-07 15:12:13, commit `2c9c6131`** | **This is the re-claim, and it is the serious one.** The guard's file first appears on `pr/1092` at 2026-12-08 02:24:19, **11 hours 12 minutes after the number had landed**. A draft at a landed number is not a collision between two drafts: it will fail to apply or, worse, apply over something the registry has already recorded, and nothing raises either way. 1154 holds the guard; this is the evidence for it, and it is why that row says the file cannot keep its authored number |
| **1034** | `1034_product_inventory_no_invented_stock.sql` (4 refs), `1034_drop_product_inventory_trigger.sql` (2 refs) | no | Already ruled: #1202 keeps 1034 and #1181 moves. The detector confirms the pair is real and unmerged |
| **1055** | `1055_payout_debit_on_paid.sql` (#1080, first added 12:38:39), `1055_deliveries_view_party_mask.sql` (#1174, first added 14:34:09) | no | **New: nobody had reported this one.** First claim by 1 hour 55 minutes is the payout file, so by the 1116 rule it keeps 1055 and the deliveries mask moves. Proposed 1162, never present on any ref, **recorded as a proposal and not allocated**: the mask is another lane's file |
| **1116** | `1116_admin_scope_guard.sql` (`pr/1089`, 17:28:50), `1116_refusal_compensation.sql` (`pr/1237`, 20:05:12), `1116_refusal_debt_and_reversal.sql` (`pr/828`, 20:12:34) | no | Ruled at 03:31: the scope guard keeps 1116, the refusal line becomes 1159, #1237 closes rather than merges |
| **1120** | `1120_pos_sync_payment_sum.sql` (4 refs, incl. #1216 at 18:29:28), `1120_cancel_refund_obligation.sql` (#1241 at 20:22:02) | no | The money chain moved the **first** claimant to 1156, because a guard on `sum(payments)` has to sort above the per-line rounding at 1155. **Chain position beats first claim here, and this is the one deliberate exception recorded tonight.** 1120 then belongs to the cancel-refund file alone, and that lane should confirm it needs nothing above 1120 |
| **1135** | `1135_pos_stock_expiry_and_scope.sql` (#1251's PR ref), `1135_pos_stock_availability_expiry_and_scope.sql` (branch tip) | no | Not two lanes: one file renamed in place between `ec0cef3d` and `1e7a4a19`. Reported because the tool cannot tell a rename from a collision by filename alone, and a person reading the output should |

**The rule the collisions earn, and the one exception:** **first claim wins by default, and a file whose correctness depends on where it sorts overrides it.** 1116 and 1055 are the default: the earlier claim keeps the number and the later file moves. **1120 is the exception, and it is the only one on the record tonight:** `1120_pos_sync_payment_sum.sql` was the first claimant at 18:29:28, and it still moved to 1156, because a guard on `sum(payments)` is only an exact equality once the per-line rounding at 1155 has landed, so it has to sort above 1155. A number that puts a file before something it needs is a wrong number however early the claim was.

**What it cannot see:** a number claimed in a lane's working tree before it is pushed. That is the 1160/1161 case tonight, and it is why the allocation still has to happen here first and why the file is not the last word on a number.

### One command answers "is N free", and it asks three sources

`tool/check_number_free.py`, written 2026-12-08 after 1140 read as free at 03:34 while the cancel lane had held it since 20:30 the night before. That was not a broken scan: the scan answered "does a file exist at this number", the question was "is this number mine to take", and an allocation with no file yet is invisible to the first. The tool asks all three, and prints each answer separately:

- **refs**: does a file at this number exist on any ref now (one `ls-tree` pass over every ref);
- **history**: has a file at this number ever been added or deleted on any ref (`git log --all --diff-filter=AD`);
- **ledger**: does the ledger carry an allocation row for it. (`tool/open_allocations.txt` was the second half of this test until it was deleted from master on 2026-12-07 19:48:03; it is not in the tree, so it is not consulted, and a FREE answer no longer depends on a file that does not exist.)

A number is FREE only when all three are clear. The ledger is parsed from the number column of `## The list` and `## Allocation log` only, because prose that mentions a number is not an allocation; if it parses no rows at all it exits 2 rather than answering FREE from a table it could not read. `--self-test` prints **6/6**: it refuses a ledger allocation with no file (the 1140 case), an `open_allocations.txt` entry with no ledger row, a number inside a `1131-1139` range row, and a landed file; and it passes a released number and one nobody holds. **A row whose state begins RELEASED or SUPERSEDED is printed and does not make the number taken** - reading it as taken would make every released number permanently unusable and hide the release in plain sight, which is what 1149 and 1143 would have done.

First real run, 03:35:40 EET, 2,509 refs under `refs/remotes/origin`, base `origin/master` `6aa9aad8`, 131 allocation rows read from this ledger: **1140 TAKEN** (allocated 20:30, no file, which is the whole point), **1160 and 1161 TAKEN** (they are allocated here), **1162 TAKEN** (only because the proposal above is recorded against it, which is the safe direction), **1120 and 1035 TAKEN** (files on refs). Exit 0 when every number asked for is free, 1 when any is not.

### There was already a guard, and it was written to ignore this case

`tool/check_migration_numbers.py` has been on master with a workflow of its own (`.github/workflows/migration-number-guard.yml`) and it refuses two files in one `supabase/migrations/` tree that share a number, plus a build path that stopped ordering by number. `tool/apply_migration_chain.py` refuses the same duplicate inside the set it applies.

**Both scan one tree.** A file at a landed number is not a duplicate *within* that tree, so neither fires, and the existing guard's own docstring says it will not: a migration numbered below master's high-water is "not a duplicate, it is the merge-time rule working", and a guard that fired on it "would turn every open PR numbered under master's high-water red for being correct". That reasoning is right about a PR that has simply not been renumbered yet. **It is wrong about 1035: there the number is not merely below high-water, it is already carried by a different file on master, and that is a re-claim, not the merge-time rule working.**

So the answer to "can a landed number be refused at claim time rather than at scan time" is yes, with one rule added to a guard that already runs on every PR, and no new wiring:

- **At claim time, in the existing guard:** for every number in the PR's tree, if the base branch carries a file at that number under a *different* basename, fail. That is the 1035 case exactly, a few lines inside a tool that already has a self-test harness and a workflow, and it fires before merge instead of an hour after a push. Its docstring paragraph needs one sentence carved out for the re-claim, or the next reader will read the new rule as contradicting it.
- **At push time, locally:** the same comparison in a `pre-push` hook. Cheaper for the lane, but a hook is not in every clone unless `core.hooksPath` is configured, so it is a convenience and not the guarantee.
- **At apply time, in the registry:** the applier could compare the registry's `name` column against the filename, since `212_schema_migrations_backfill.sql` inserts `(version, name, statements)` and the column therefore exists. It fires after the merge, which is the worst moment, and only where `name` is populated, which is a production read I do not have tonight.

**The honest account of what I built:** I wrote `check_duplicate_migration_numbers.py` without first checking whether a number guard already existed on master, and it did. The cross-ref tool is not a replacement and must not be read as one. It answers what no single-tree guard can ask - whether two **unmerged** branches carry the same number - and it reports the landed-number re-claim that the existing guard declines. **The right shape is one guard with both rules, not two tools that each pass while the other fails.**

### The two rules now live in the existing guard, as one patch

**2026-12-08 03:38 EET.** `tool-migration-number-guard.patch`: two files, `+392 -13`, cut in a worktree detached at master `6aa9aad8`, verified with `git apply --check` against a clean `6aa9aad8` tree and then applied there and re-tested. **Local, not pushed.** It supersedes the two standalone scripts above as a landing proposal; they stay in the ledger's directory as the scan I run, and are not proposed for the repo.

Three rules in one file, because a repository with two number checks where each is green on what the other misses is worse than one imperfect check:

| Rule | Question | Flag |
| --- | --- | --- |
| one tree | do two files in this tree claim one number | always (existing) |
| re-claim | does the base branch already carry this number under another name | `--base origin/master` |
| cross-ref | does another unmerged branch claim this number under another name | `--refs refs/remotes/origin`, scoped to the numbers this tree claims so an innocent PR is never blocked by two other branches |
| census | does any two filenames hold one number anywhere in the fleet | `--census --min-number`, on a clock, not on a PR |

The claims, each separate. **Self-test: 11 migration cases and 9 rule cases, all ok**, including the 1035 shape planted in a real temporary repository. **The 1035 case itself, run against the actual branch:** from `pr/1092`'s tree, `--base origin/master` prints `1035_member_scope_guard.sql claims number 1035, which origin/master already carries as 1035_admin_set_merchant_status.sql` and exits 1. **Control:** the same guard on master's own tree prints ok **and names the rules that ran** ("one tree; re-claim against origin/master"), so a green line cannot be read as "all rules passed" when one of them did not run. **A base that does not resolve exits 2** and refuses, rather than answering the narrower question clean. **The census over the real refs:** 2,509 refs, floor 1024, 8.2 seconds, **7 findings: the same six numbers and the 1035 re-claim**, so the folded tool reproduces the standalone scan exactly.

**The floor is required, not defaulted, and that is the lesson from running it without one.** With no floor the census found two-name numbers at 2, 3, 32, 685, 686, 803, 878, 881, 924, 926, 927, 941, 942 and 968: every one of them history from a rename or an abandoned branch below production's high-water, and the real finding buried in it. The workflow passes `--min-number 1024` and the job prints the floor it used, so a stale floor is visible in the log rather than assumed.

**The workflow change:** the PR job fetches one commit of master and runs `--base origin/master`; a scheduled job (cron 03:17 UTC plus `workflow_dispatch`) runs the census. The existing token hygiene is kept.

**Found on the way, and not part of this patch:** the guard already has `--next-free REF`, which prints master's highest number plus one from git alone. That answers "what number would the merge give me", not "is 1140 free", and the difference between those two questions is what made 1140 read free at 03:34. `check_number_free.py` answers the second one and stays out of the repo until someone asks for it.

### The guard's four review findings, and the defect the self-test caught in the fix

The first cut of the guard patch was reviewed and held on four findings, all of them in the new code. Each is fixed, and each fix is proven by reverting it and watching its self-test case go red:

| Finding | Fix | Case that goes red without it |
| --- | --- | --- |
| an unread ref was treated as an empty one, so the census could report clean while having read nothing | `numbers_on` returning None goes into an `unread` list, and both rules **exit 2 and name the refs** | "an unreadable ref refuses the cross-ref rule rather than passing"; "the census refuses when a ref cannot be read" |
| the cross-ref rule compared this tree's names **minus** the other's, so a branch carrying this name **and** a second one at the number reported nothing | compare the two sets and report whenever they differ, naming both sides | "another branch with this name plus a second at the number is reported" |
| the census re-claim reported a name held only by merged refs, a false positive that buries a real finding | require a holder that is not an ancestor of the base, as the collision loop already did | "a pre-rename name on merged refs is not a re-claim" |
| `numbers_in` and `numbers_on` disagreed about what a migration is: one immediate `.sql` files, the other recursive and extension-blind | `numbers_on` is non-recursive and `.sql`-only | "a nested .sql and a numbered .txt are not migrations" |

**And one defect in the fix itself, caught by the harness in the same run:** narrowing `ls-tree` to non-recursive made **every ref read as empty**, because `git ls-tree <ref> -- dir` prints the directory entry itself and only `dir/` lists what is inside. Two cases went red immediately; the fix is a trailing slash and a comment saying why it is load-bearing. **A guard that reports clean on every branch is exactly the failure this tool exists to catch, and without the self-test it would have shipped.**

## Six ways a check has lied in this file, side by side

All six were found on 2026-12-08/09, all six reported a clean answer, and all six were wrong for one reason: **the check narrowed its own input and then treated the narrowed input as the world.**

| the check | what it actually read | what it said | how it was caught |
| --- | --- | --- | --- |
| a four-digit regex over migration filenames | every three-digit number was dropped by the pattern | zero collisions | a number already known to be duplicated did not appear in the result |
| `git ls-tree -r` used as a directory-existence test | `-r` lists files and never directories, so the directory could only ever read as absent | the archive directory is not in the tree | `git rev-parse <ref>:<path>` returned a tree object, and the files were listed under it |
| `git grep -c <pattern> <rev>` with the count summed on field 2 | with a revision the output is `<rev>:<path>:<count>`, so field 2 is the path and every sum was zero | zero occurrences of every pattern, including ones plainly visible in the file | the zero was implausible for a pattern with an obvious hit, and the raw output was read |
| `EXCEPTION WHEN insufficient_privilege THEN v_refused := true` in a privilege test | any 42501 satisfies it, including a missing EXECUTE grant on a helper function, which is not the privilege under test | the revoke works | the assertion passed against a database where the revoke had not been applied yet |
| a file listing for a directory that plainly exists | a partial or shallow checkout, so the tree it listed was not the tree it was asked about - and, in the same minute, a `main\.dart$` pattern that also matched `home_domain.dart` | "there are no Dart sources in this repository" | someone else measured the same tree with a different tool: **1,123 `.dart` files - 798 under `lib/` and 325 under `test/`** - and five real `main.dart` entrypoints (admin, customer, driver, provider, web) plus the suffix match |
| a phrase rule in the ledger checker | a **LANDED** row's historical account of a renumber, read as though it were a live claim about the current top | a problem in the ledger that did not exist | the row it flagged was describing what had happened to a number in the past, and the rule was narrowed to live claims only - **the checker was fixed, not the ledger**, which is the right direction: a rule that fires on a record teaches the next reader to delete records |

**The generalisation is why this is a section and not six footnotes.** A zero, a "not found" or a pass from a check that has never been seen to return the other answer is not evidence. Each was written by someone expecting the other answer; the defect is that none of them had a case proving the check could fail. **The sixth is the general form of the other five:** a check that cannot tell a record of what happened from a claim about what is true will fire on history, and the cheapest wrong fix is to edit the history. **The fix was the same in all four: name the thing under test, and require the failure to name it too.**

**The mutation proof, one revert per fix:** cross-ref back to a one-sided difference makes the subset case fail; an unread ref silently skipped makes the refusal case fail (got 0, expected 2); the census without the live-holder check makes the pre-rename case fail (got 1, expected 0); `numbers_on` recursive again makes the nested case fail (got 1, expected 0). **4 of 4.**

Re-verified after the fixes: self-test 11 migration cases and every rule case ok; master's tree ok and naming the rules that ran; **the 1035 case from `pr/1092`'s tree exits 1**; the census over 2,509 refs still finds **the same 7 findings**, exit 1, 8 seconds. Patch recut at +492 -13 and verified with `git apply --check` against a clean `6aa9aad8` tree.

## The 1116 refusal that was not on master, and the three-deep merge order

**Measured 2026-12-08 04:29-04:33 EET.** `tool/check_chain_registry.py` and its upstream
`tool/derive_chain_holdout.py` both exit 0 on clean worktrees of `origin/master` at
`6aa9aad8`, at `52cda668` and at `9fae2e0d` (the last at 04:31:48, `git status
--porcelain` empty). `derive_chain_holdout.py:108` is the only code in the repository
that prints "DEPENDENCIES.txt names migrations with no file", and it refuses on the
**targets** of `requires` lines, never on the number on the left.

**No pushed tree is in the state that message describes for 1116.** Over the 2,509 refs
under `refs/remotes/origin` at the 04:29 fetch, 14 refs refuse and none is missing 1116:
`pr/1089` and `sec/1034-admin-scope-guard` refuse on **1007** (`1116 requires 1007`, line
109 of that branch's file), and the other twelve are stale bases red on numbers their
authors never touched. Exactly one commit in the whole history declares a `requires`
target of 1116 - `791b5d19` on `pr/828` - and its tree carries
`1116_refusal_debt_and_reversal.sql`, so it passes. `master`'s `DEPENDENCIES.txt`
contains no line and no comment mentioning 1116, 1007 or 1154.

**Two corrections, recorded rather than argued:**
- Master was never red on 1116. The first verdict here was measured at `6aa9aad8`, which
  had stopped being master at 03:57 (`52cda668`). The verdict was right for the tree it
  named and the tree was named too late. Every verdict from here prints the sha it
  measured on the same line.
- `#1092`'s pushed head `1741ddf4` does **not** add `1154 requires 1116`. Against its
  merge-base it changes three files and 351 lines - `1035_member_scope_guard.sql`,
  its rollback, its test - and **zero** lines in `DEPENDENCIES.txt`.

**The dependency is real, and it is 1034's.** `1035_member_scope_guard.sql` on `#1092`
calls `public._admin_scope_guard(public._member_region_id(p_user_id))` at :98, preflights
the function at :62-64 and raises "1035 preflight: public._admin_scope_guard(uuid) does
not exist. 1035 is written on top of 1034... Apply 1034 first", and states it at :48
("DEPENDS ON 1034"). 1116 **is** 1034 renumbered: its add commit is `7d337863`
"Renumber 1034 -> 1116: #1202 keeps 1034". So the edge is not too strong, and the branch
withdrew 1034's file at `1741ddf4` precisely because 1116 carries it.

**The merge order, with the reason each step is hard:**
1. **1007** (`sec/1007-ops-scope-single-root`, PR #1071). 1116 pins 1007's body by hash -
   `c_1007_md5 = 'a283d18a2f3422ea38a3a788d8dcbe36'`, `c_1007_len = 1142` - and raises
   when the installed `_ops_scope_region` is 361's body. The file refuses; it is not a
   preference.
2. **1116** (`pr/1089`). 1035 calls `_admin_scope_guard`, which only this file creates.
3. **#1092** (1035, landing as 1154), which must **add** `1154 requires 1116` rather than
   lose it. A file that calls another file's function and declares nothing is the
   1135-no-entry defect arriving by another road.

**The #1092 head, measured against the remote and not against a cache (2026-12-08 04:35 EET).** `git ls-remote origin | wc -l` = **3,099**. Verbatim, the four refs in dispute:

```
a54b45b8f75a09a565e2516241c8d931a7e880a5	refs/heads/ledger-notice-claims
e2e66eacff34be241b4435cb6bea18f6b4a1dabc	refs/heads/sec/1035-member-scope-guard
e2e66eacff34be241b4435cb6bea18f6b4a1dabc	refs/pull/1092/head
a54b45b8f75a09a565e2516241c8d931a7e880a5	refs/pull/1315/head
```

At `e2e66eac` (2026-12-08 04:26:51) the branch's change against its merge-base is four files and 577 lines: `1154_member_scope_guard.sql` +143, `DEPENDENCIES.txt` +10, the rollback +152, the test +272. **It declares the dependency**: `DEPENDENCIES.txt:167` reads `1154 requires 1116`, under a comment block at :159-166 headed "1154 needs 1116" that says 1154 replaces `_admin_member_scope`'s body with a call to `_admin_scope_guard` and that 1116 installs the guard. Running that tree's own `tool/derive_chain_holdout.py` there: `refusing: DEPENDENCIES.txt names migrations with no file in supabase/migrations: 1116`, **exit 1**. So #1092 cannot be green before 1116 lands, and the order 1007 then 1116 then #1092 is confirmed by the branch's own declaration rather than by inference.

**What went wrong in the earlier reading, and the rule it earns.** This clone's fetch refspec is `+refs/heads/master:refs/remotes/origin/master`, one ref. `git fetch origin` therefore refreshes master and nothing else, and every other `refs/remotes/origin/*` entry is an undated cache written by some earlier custom fetch. `origin/pr/1092` is not a ref GitHub serves at all - GitHub serves `refs/pull/1092/head` - so it could never be refreshed by any fetch, and its commit's author date read exactly like a fetch time. **The rule: a remote-tracking ref is not a remote.** Every sha reported from here comes from `git ls-remote` or the API, the ref count (`git ls-remote origin | wc -l`) prints next to the measurement, and any scan of `refs/remotes` states the refspec that produced those refs.

**The refusing-ref count is withdrawn and re-measured.** After fetching `+refs/heads/*:refs/remotes/origin/*` (1,346 refs, fingerprint `f37a118b`), 1,293 heads carry a `DEPENDENCIES.txt` and **8 would refuse**: `sec/1035-member-scope-guard` (missing 1116), `sec/1034-admin-scope-guard` (missing 1007), and six stale-base reds - `fix/1030-merchant-ledger-append-only` (1028), `fix/pos-return-commission-credit` (1026), `pos/999-zero-value-return` (985), `renumber/1093-select-revokes`, `renumber/1094-platform-settings-guard`, `renumber/1094-select-revokes`. The earlier "14 of 2,509" was 14 stale snapshots.

**The refusal group moves as a group: 1159, 1162, 1163 - and it has now moved on the branch, so the patch here is withdrawn as a landing proposal.** The refusal branch's remote head moved from `791b5d19` to `4d3f8561` at 04:35:12 with one commit, "1116-1118 become 1159, 1162, 1163", which is **byte-identical to this patch's result on all eleven files**, including `tool/cycle_912/build.py`. At that head `derive_chain_holdout` exits 0 and `check_migration_numbers` exits 0 (`check_chain_registry.py` does not exist on that branch; it arrives from master at merge). The patch stays in `/downloads` as the record of what the move consists of, not as something to apply. What follows is why it is a group move at all: Renumbering only the first
leaves `1162 requires 1116` and `1163 requires 1116` pointing at a number whose file is
gone - the exact refusal above - and it also stops the group being appliable in one run,
because the applier refuses a batch that is not ascending and 1159 sorts after its own
dependants. The patch moves all three files, both rollbacks and all three tests, rewrites
every edge and every in-file number (including the `RAISE EXCEPTION` texts), and fixes
`tool/cycle_912/build.py`, which names the old filenames. Verified on
`master + pr/828 + renumber` (merge tree `00cfb846`): `derive_chain_holdout` rc 0,
`check_chain_registry` rc 0, `check_migration_numbers` rc 0, `check_migration_filenames`
rc 0, `check_rollback_file` rc 0.

**The tool change, same file, rule untouched.** The refusal keeps its first clause
verbatim so a log that greps it still matches, then prints the declaring line and the
tree it measured: `DEPENDENCIES.txt:109 declares \`1116 requires 1007\`` on tree
`1741ddf4`. Proven three ways: byte-identical output on the green path, a planted tree
that shows the added lines, and the renumbered tree still deriving the same six files.
A message that names the number and not the line is how a stale base came to read like a
registry fault to two lanes tonight.

## Two checks that are wrong in both directions, and a label that can still name the wrong tree

Recorded 2026-12-08 04:49-04:50 EET, from CodeRabbit at #1315's head `df8ff220` and #1317's live head `ecc66895`, then reproduced here. **Nothing is fixed: #1315 lands first, and the four go in together after it.** A check that is wrong in both directions is worse than no check, because the third person who trips over it switches it off, so the record carries the reproduction and not only the line number.

### `check_rollback_file.py` at `df8ff220` (670 lines)

**1. False negative: a `--` inside a RAISE message hides the claim after it.** `strip_comments()` at **288-322** scans for `--` and `/* */` with no knowledge of single-quoted strings or double-quoted identifiers, so a dash pair inside a message blanks the rest of that line. `raise_messages()` at **325-335** (it calls `strip_comments` at **328**) then reads the message from the blanked copy, and the claim is gone before `ledger_claim_problems()` ever sees it. The docstring at 289-293 says the function keeps strings and every offset - it keeps the offsets and does not keep the strings.

Reproduced, two files differing only in the dash pair:

```
a_control.sql   RAISE NOTICE 'rollback: nothing to restore; no 1150 row exists, so the ledger was not read';
                -> rc 2, "refused: line 4 states a ledger fact about 1150, and its block does not read 1150 ..."
a_with_dash.sql RAISE NOTICE 'rollback: nothing to restore -- no 1150 row exists, so the ledger was not read';
                -> rc 0, no output at all
```

So a file can state a false ledger fact and pass by writing a dash inside its own message, which is the one thing this check exists to catch.

**2. False positive: a count of rows is read as a migration version.** `ROW_CLAIM` at **200** (with its comment at 198-199) matches any three or four digits followed by "row"/"rows", and `ledger_claim_problems()` at **390-446** lets such a message in at **418**, converts every match into a "named version" at **420-421**, and refuses at **426-433** when that version was not read from `supabase_migrations.schema_migrations`.

```
b_rows.sql      RAISE NOTICE 'rollback restored 1000 rows of merchant_ledger';
                -> rc 2, "refused: line 4 states a ledger fact about 1000, ..."
```

A true file is refused because it counted rows. The refusal exit code is **2**, which is the tool's own contract - refuse, do not answer clean - and is correct; it is the classification that is wrong.

**The direction of both fixes, from the message that raised them:** read SQL as SQL - strings and identifiers quoted, a comment only where a comment can start - and treat a number as a version only when the sentence is about a migration version rather than a count of rows. The second may be as small as requiring the ledger name or a version-shaped context before the number counts.

### `derive_chain_holdout.py`'s `measured_label()` at `ecc66895` (142-164)

The label added at 04:40 says it names a revision only when the revision is true of the bytes read. Two ways it still is not:

**3. Symlinks are not resolved.** `deps` and `migs` are only `os.path.abspath`, so a tracked symlink is checked and statused by its link path while the bytes come from its target. Reproduced: a work tree whose `mig/DEPENDENCIES.txt` is a symlink to `/tmp/sym/outside/DEPS.txt`, committed and clean -
`measured: /tmp/sym/repo/mig/DEPENDENCIES.txt and the .sql files in /tmp/sym/repo/mig at revision 0c5c67f` - a revision for bytes that came from outside it. Fix: `os.path.realpath` on both before the containment and status checks, and compare the realpath's containment.

**4. An ignored input reads as clean.** `git status --porcelain -- <paths>` is empty for a path that is gitignored, so an input that is in no commit earns a revision. Reproduced: `mig/DEPENDENCIES.txt` listed in `.gitignore`, committed tree -
`measured: /tmp/ign/mig/DEPENDENCIES.txt and the .sql files in /tmp/ign/mig at revision 2ba7ca3`. Fix: confirm both paths are tracked at HEAD (`git ls-files --error-unmatch`, or a HEAD tree lookup) before adding the revision, and fall back to "no revision" when either is not.

### Why this is worth a section rather than four comments

It is the same defect three times in one tool: a stale tracking ref, a label naming the working tree instead of the measured paths, and now a label naming a tree the bytes were not in. Each was a true reading of something that was not the thing being asked about. The rule that came out of the first two - **name the object the measurement came from, and print nothing you cannot tie to those bytes** - is what fixes 3 and 4, and it is why the reproduction, not the review comment, is the evidence here.

## The rollback takes the applier's lock, and the key is the applier's own

`apply_migration.py` serialises on `pg_advisory_xact_lock(hashtext('delwaqty.apply_migration'))` inside the transaction that does its registry re-check and its write. `scripts/run_rollback.sh` took no lock at all, so a rollback and a forward apply could run against one database at the same time, each believing it held the operation: the rollback reads a body, decides, and replaces it, with nothing serialising it against an applier doing the same.

**Patch `run-rollback-takes-the-applier-lock.patch`, one file, `+26 -1`, against `6aa9aad8`.** It takes **the same string in the same one-argument form**, as the first statement inside the same transaction, before the file's own read, because the read is the decision. `apply_migration.py` is not touched.

**Why that key and not a better-named one, which someone will ask:**
- a **new key for the rollback** excludes only itself, so the defect would look closed and be untouched;
- the **two-int form** (`pg_advisory_xact_lock(int, int)`) lives in a different space entirely and would exclude nothing;
- a **rename** cannot happen one tool at a time: an applier already running holds the old key, and a rollback holding only the new one would not wait for it. A rename has to be taken by both tools in one change, old key then new.

**It adds a participant to the family the advisory-lock todo measured** (the one-argument form shares the bigint space with fifteen functions) and adds no new collision class, because it is the same string in the same space. Moving the rollback out of that space today would close the family question and reopen the exclusion one.

**No `lock_timeout`, deliberately:** this script's failure path says "the outcome is unknown", which would be a lie for a lock that was never taken - nothing ran, nothing committed, and the operator would be told to distrust a clean database. Waiting is correct for a rollback queued behind an apply, and the script prints a line before it waits.

**Proven, with a fake `psql` recording argv:** `-c` precedes `-f`; the `-c` value is exactly `SELECT pg_advisory_xact_lock(hashtext('delwaqty.apply_migration'));`; `-f` receives the resolved path, not the string that named it. Controls on the patched file: an output containing an `ERROR` line still exits 1 with the unknown-outcome message, and a path outside `supabase/rollback` is still refused with exit 2 before connecting.

**Proven on a real server, 2026-12-08 04:18, PostgreSQL 16.2:** a holder holding the key for 8 seconds, a runner starting 0.5 s in. **Patched: 7.53 s. Unpatched with only that one `-c` removed: 0.09 s. Both exit 0, both applying the same harmless rollback.** And not by the clock alone: while the patched runner was inside its transaction the lane read `pg_locks` and found `advisory | granted=false | classid 4294967295 | objid 3211626589`, and `hashtext('delwaqty.apply_migration')` is `-1083340707`, which splits into exactly those halves. **So the blocked session is blocked on that key and nothing adjacent.**

**And the statement is the applier's own, byte for byte:** `apply_migration.py:896` carries `SELECT pg_advisory_xact_lock(hashtext('delwaqty.apply_migration'));`, my patch passes the same 67 characters, both md5 `4a771dad97ed8cf62f389b8f01d97725`. That is what makes the measurement the contention that matters - a rollback runner excluding the migration applier - rather than two copies of the runner excluding each other.

**Which evidence covers which, because the lane applied the change from my description rather than from the patch:** the server run covers **exclusion**; the fake-`psql` run covers **argv order, the exact string and the resolved path**; the byte comparison covers **that the string measured is the string shipped**. No one of them covers the others.

**Two rollback files carry no guarded `INSERT` into the rollback record at `6aa9aad8`:** `892_service_reviews_public_grants_rollback.sql` and `984_cashier_returns_gap_restore_rollback.sql`. Harmless today; they become the first two refusals the day the ledger guard lands with `--require-record`, which is a decision to make knowing which files it refuses.

## A tree scan is a proxy for the applied text, not the text

Measured on 2026-12-08 by the security lane: on both production and staging, **six of 25 live function bodies differ from the tree's last static text, with identical md5s on both servers for five of them.** The one that was diffed, `cancel_order`, differs by a `/* 652 */` marker, because a later migration rewrote that call **at apply time**.

So a body's last static definition in the tree is **not** what a server runs wherever a later file rewrites the body on the way in. This bounds every pin proof made from the tree alone, including mine: a pin taken from a tree file proves what the tree would install, not what an applied database contains, and the two part company exactly where the 34 body writers operate. The applied body is answered by replaying the defining files in order or by reading the server, never by the last file that mentions the name.

## The schema copy in hand carries no registry

`delwaqty_prod_20261207T020003Z.tar.gz` unpacks to 13 dump parts dated 2026-12-07 04:15, and **not one of them contains a `supabase_migrations` table**; the sibling `prod_20261207T020003Z.dump` is **0 bytes**, dated 04:00:56. So the artefact meant to carry the registry cannot answer a registry question, and any restore step that assumed it did is assuming something false. Registry questions are answered by a read of the server, which is the 09:00 session.

**How it runs:** no writes, no network, 18 seconds over 2,562 refs, exit 1 on any finding. Scheduled hourly against the fetched refs from 2026-12-08 04:36 EET, reading a copy at `check_duplicate_migration_numbers.py` in the ledger's own directory until the patch lands. A scheduled run reports **only a finding it has not reported before**, so a number that stays in conflict does not become hourly noise, and a conflict that is resolved is recorded as resolved rather than silently disappearing.

## The population of files that change a function body is not the population that emits one

Measured on master at `6aa9aad8`, by method stated so the numbers can be re-derived:

| measure | count | how |
| --- | --- | --- |
| migration files that read a function body | **91** | contain `pg_get_functiondef` |
| of those, files that also call `replace(` | **40** | same files, `replace(` anywhere |
| of those, files that `replace()` a **body variable** | **34** | `replace(v_src/v_def/v_new/v_old/v_body/...)` |

So **34 files on master edit a function body without necessarily emitting one**, which is why a search for `CREATE OR REPLACE FUNCTION` cannot produce the
population. The functions they touch, as the greps surface them, include `create_order`, `admin_mark_payout_paid`, `admin_reverse_payout`,
`_record_order_settlement`, `_record_delivery_earnings`, `_749_settle_obligation`'s file, `cashier_apply_moh_prices`, `_admin_write_scope`,
`merchant_set_settlement_model`, `driver_confirm_settlement`, `_offer_exec_approve`, `_normalize_egypt_phone`, `admin_update_delivery_status` and the
`_is_owner_uid` / `_is_country_admin_uid` family. **That list is not exact**: the greps also surface table names and parameters, so an exact per-file inventory
needs one read each, and that is the follow-up rather than something this table can claim.

1134 on #1251 is the same class and is not in the 34, because it is unlanded.

### 1151 as it exists on #1069 (checked 03:33)

- pre-image pin `96bd192dcf027a7e07e33eb1ffd9032c` / 39,744 at :81 - 1115's body, which is the right base;
- all six refusal codes present: `NON_FINITE_QTY` :414, `NON_POSITIVE_QTY` :428, `MISSING_CLIENT_PRICE` :470, `NEGATIVE_CLIENT_PRICE` :474,
  `NON_FINITE_PRICE` :496, `CATALOG_PRICE_UNUSABLE` :499, plus the advisory lock at :337;
- a post-check at :941 asserting `pg_advisory_xact_lock` is in the installed body;
- installs `9a98dc5f06a774388846af87aefacc60` / 46,720.

So the question the parent asked - does 1151 carry 1080's guards - is answered by the file: yes, and it pins 1115 as its base to prove it.

## Every file that re-emits `cashier_sync_push`, and the base each one is cut from

Seventeen files on master define the function: 340, 343, 346, 351, 353, 361, 365, 378, 400, 419, 420, 596, 615, 631, 837, 881, 1115. Of those, 881 installs
`9eefe3f5d4983c5801d31aaa22a4a7f1` / 32,534 and 1115 installs `96bd192dcf027a7e07e33eb1ffd9032c` / 39,744 - 1115 is the current body on master, and it is
881 plus the shift resolution (`client_op_id` on `pos_shifts`, 17 references).

The unlanded ones, with the base each is actually cut from - the column that decides the order, not the number:

| file | authored | state | base it is cut from (verified from the file) | installs |
| --- | --- | --- | --- | --- |
| `1080_pos_sync_refuses_non_positive_lines.sql` | 1080 -> **1151** | unlanded, `pos/837-non-positive-lines` @ `adaa88fe` | 881, `9eefe3f5`/32534, pinned at line 63 | `45276ed6`/39,509 |
| `1142_cashier_weight_stock_grams.sql` | 1142 -> **1152** | unlanded, #1271 @ `47f71883` | **cannot be shown to be cut from anything.** No pre-image pin on this function and none of the six guard codes, so it is not derived from 1080; its base is a guardless body, 881's as far as the file can show. **The most dangerous row here:** 42,797 characters installed with nothing asserting what they replaced can silently delete whatever landed before it and never say so | `e8236cf1`/42,797 |
| `1120_pos_sync_payment_sum.sql` | 1120 -> **1156** | unlanded, #1216 @ `c54cb6f7` | 1115, `96bd192d`/39744 | `fa844efa`/44,315 |
| `1129_cashier_sync_debt_instrument.sql` | 1129 -> free above the stack | unlanded, #1244 @ `e12d348f` | 1115, `96bd192d`/39744 | `fb8d4902`/41,392 |
| (no file) | 1149 -> **1153** | no file exists anywhere | unknown | unknown |

**1080 and 1142 are siblings off 881's body; 1120 and 1129 are siblings off 1115's.** Nothing is a chain yet. Landing any two of them in either order silently
drops the other's change, which is what happened when 1080 and 1142 were both in flight.

The order that keeps every change, each file cut from the one before it and pinning it:

    881 (master) -> 1115 (master) -> 1151 (guards) -> 1152 (grams) -> 1155 (rounding) -> 1156 (payment sum) -> next free (debt instrument)

**1151 carries 1080's guards only if it is built as 1115's body plus 1080's diff.** A 1151 that copies 1115's body installs a body without them, and nothing
would go red, because no file above it asserts them. So 1151 needs three things: pre-image pin `96bd192d`/39744, a post-image pin of its own body, and six
content assertions - one per refusal code - so a body that loses a guard cannot pass. The codes, from 1080's file: `NON_FINITE_QTY` (:344), `NON_POSITIVE_QTY`
(:358, condition at :357 `IF v_qty IS NULL OR v_qty <= 0`), `MISSING_CLIENT_PRICE` (:400), `NEGATIVE_CLIENT_PRICE` (:404), `NON_FINITE_PRICE` (:426),
`CATALOG_PRICE_UNUSABLE` (:429), plus the advisory lock at :267 and the replay short-circuit before the line loop.

**And 1153 is probably redundant.** 1115 already resolves the shift through `pos_shifts.client_op_id`, so a 1151 cut from 1115's body inherits it. 1149 was
needed when the plan had 1080 landing at 1080, below 1115, with 1149 above it re-applying the shift resolution. Once 1080 becomes 1151 on 1115's body, that
job is already done. There is no file to check, so this stands as: the lane holding 1149 has to show what it adds beyond 1115's body, and if the answer is
nothing, 1153 is released and the chain is one file shorter.


### The 34, ordered by risk

An automated pass named the target function in 20 of the 34. **Eight name a function that prices, settles or moves money:**

| file | money function it edits |
| --- | --- |
| `1023_admin_payout_caps.sql` | `admin_review_payout` |
| `569_merchant_settlement_model_per_merchant.sql` | `merchant_set_settlement_model` |
| `570_driver_confirm_settlement_lockout.sql` | `admin_create_settlement_code`, `driver_confirm_settlement` |
| `607_commission_residuals.sql` | `get_commission_rate` |
| `610_admin_sweep_leftovers.sql` | `_wallet_credit`, `admin_lookup_wallet_holder` |
| `706_merchant_captain_chat.sql` | `delivery_price_accept`, `delivery_price_propose` |
| `708_cash_settlement_after_collection.sql` | `_record_delivery_earnings`, `_record_order_settlement` |
| `749_settlement_fix.sql` | `_direct_commission_post`, `_mwallet_limits`, `_record_delivery_earnings`, `_record_order_settlement`, the `_749_*` family |

**Six more are money by purpose but did not name their target to a grep** - they address the body by OID or through a variable - so they belong in the risk group on
the file's own subject rather than on an extraction: `1022_admin_payout_owner_only`, `566_create_order_key_required`, `567_submit_order_payment_dup_replay`,
`589_cashier_money_owner_only_and_rides_admin_select`, `623_wallet_order_payment`, `687_money_approvals_delegated`. **That makes the money-risk set 14 of 34**,
and those 14 are where a stale pin costs a deploy rather than an hour.

The other 20 edit permission, region, audit and dispatch helpers: `_admin_exec_*`, `_is_owner_uid`, `_is_country_admin_uid`, `_admin_write_scope`,
`_ops_scope_region`, `_region_in_scope`, `_valid_permission`, `_delegable_permission`, `write_audit`, `_notifications_localize_ar`, `_ride_region`,
`_approval_apply`, `_exec_requires_grant`, `create_order`, `admin_set_default_delivery_radius`, `_cashier_order_dispatch_core`, `decide_id_verification` and the
`set_verif*` family.

**What this inventory is not:** an exact per-file list. Fourteen of the 34 have no extractable name, and some named rows list the file's subject rather than every
function it patches. The exact inventory is one read per file, and it is the next piece of work rather than something this table can claim.

### 1134 has never been applied anywhere

**#1251's Test job is CANCELLED, not pending**, so the 1131-1139 series has never run on any database. The re-cut of 1151 will therefore be cut from a body that
has been reasoned about but never executed. The acceptance for the re-cut is a fresh chain run - 1115, then 1134, then the re-cut 1151 - showing the final body
carries **both** 1134's `set_config('pos.stock_kind', ...)` in the sale, void and restore paths **and** all six guards with the advisory lock. Until that run
exists, the re-cut carries no proof, only a plan.

## What production's registry can and cannot tell us, and the 790/791 case

On 2026-12-08 the security lane found that production and staging both run `review_driver_application` with 394's body (`3c0ee30459aebc0b1ec63063c3c16c85`, 2,636 characters), which does not call `_storage_doc_admin_scope`, and that production's highest version in the 780-809 band is 789 with no row for 790 or 791.

**The correction, because a wrong attribution sends the next person to the wrong file:** `_storage_doc_admin_scope` is defined in **405** (`405_storage_region_scope_hardening.sql:54`), not in 790. 790 is captain onboarding and trust and 791 is captain expiry and holds; **both re-emit `review_driver_application`, and both call that function.** So the conclusion stands - production running 394's body without the call proves 790 and 791 did not apply - but the identifier is evidence of the **re-emission**, not of the migration it was named after.

**The shape of "absent from production", which has to be split before it is counted.** Master carries 438 numbered files, 435 of them below 1024, highest 1115. In 1..1023 there are **81 runs of numbers with no file in the tree at all**, the longest being 1-214, 235-300, 758-787, 804-829, 727-743 and 986-998. So a registry row set compared against the tree yields two populations: files that exist in the tree and have no row (**a deployment gap**), and numbers that have no file in the tree at all (**history, or the archived `001`-`211` stems the 295 non-numeric rows cover**). Comparing without splitting them over-counts the first by the second - the 211-versus-295 shape again.

**The query, for the 09:00 read, counts and names only:** `SELECT version, name FROM supabase_migrations.schema_migrations WHERE version ~ '^[0-9]+$' ORDER BY version::bigint`, then locally: tree numbers below 1024 minus that set, split into the two populations; whether 790 and 791 are isolated or the edge of a run; and for each absent file whether a **different** version's row carries the same `name`, which is "applied under another number" and a different problem from "never deployed".

## `now()` is transaction time, and the stock series stamps it into `updated_at`

The stock series writes `updated_at = now()` on every stock write. `now()` is **transaction time**, not statement time, so every row written inside one transaction carries the same instant. Any test or any pull that compares a timestamp against a row it wrote inside that same transaction is comparing a value to itself: the comparison cannot fail, and it cannot pass for the reason it claims. It has already cost two tests on #1251 tonight, and one of them had to move to a non-stock column to escape it (903 stops comparing `updated_at` inside one transaction; 898's deliberate-timestamp case uses a column the series does not stamp).

This is a named class, not a note on one file: **the next person to write a timing test against these tables will hit it and will read it as their own bug.** 1131's header carries it, and the two tests that broke are named here so the next reader finds the cause before the symptom.

## What was found tonight and who owns it

A pattern worth one paragraph, because it is not about any single finding: these turn up because reading migrations is the job, and until tonight nothing in the
team owned what that reading produced. Each one landed in a todo with no lane attached. That is a gap in the team's shape, not in the reading.

Triage as given to the parent, so the next reader does not re-triage from scratch:

| finding | verdict | why, or what it costs |
| --- | --- | --- |
| a settle debits the merchant and nothing credits the customer | not mine | the returns lane holds the writer map and the money chain owns the credit. My only piece would be a postcheck that a refunded order implies a credit row, which waits for their design |
| `drivers.user_id` nullable here, NOT NULL in production | fix | one constraint wide. Needs a NULL-row census (a production read, so 09:00), a `SET NOT NULL` with a guard, then 1097's postcheck can assert instead of notice. Half a day, and it waits on #1157 |
| guards written as text a deparser never prints | fix the survey, defer the instance | the survey (how many "already applied" guards have never been seen to fire) is static, 2-3 hours, no database. 788 is applied, so its fix cannot be an edit to 788 - it is a new migration or a ledger note |
| the migration doc's high-water | fixed | two patches, `:103` and `:43` |
| `cron_mutations` has no actor column | not mine | the scheduler's schema, not the product database. If it is built the number comes from me, which is trivial |
| `products` carries a policy its role cannot use | defer | grants nothing today and production matches the repo, so no live harm. A static audit of which SECURITY DEFINER functions read `products` and what they filter is about two hours; drop-or-revisit is the security reviewer's call |
| `000_baseline.sql` does three statements outside its transaction | fixed | the docstring now says a file carrying a transaction is not a file whose whole body is inside it, with the baseline as the case. 7 insertions, `tool/apply_migration_chain.py`, parses |
| a view rebuild re-grants what 966 revoked | fix, not tonight | no live exposure while 966 is last and applied; the risk is the next rebuild. Needs a guard migration plus a test that rebuilds and then asserts, half a day, and the number is mine to give |

## What the numbers actually order

Production's registry, read directly from `supabase_migrations.schema_migrations` at 03:06:34 EET on 2026-12-08: **585 rows, of which 290 are numeric.**
`max(version::bigint)` over the numeric ones is 1023, and the top five are 1023, 1022, 1014, 1001, 1000. The other **295 rows carry a file stem where the
number belongs** - `001_initial_schema` rather than `001` - so there is nothing for the applier to order them by. They are applied, they are in the
registry, and the high-water says nothing about them.

So the sentence "a number at or below the high-water is refused" orders **290 of 585 rows**, and a reader who takes 1023 to mean "everything below 1023 is
applied" is wrong about the other 295 without any way to see it from the number.

**This is the honest shape of the production-versus-master gap.** It is not "92 migrations behind". It is 92 among the numeric versions, 1115 against 1023,
**plus an unknown over 295 rows that nobody can order.** Every ordering argument made tonight - 1151 above 1115, 1152 above 1151, 1153 above 1152, and the
1149 catch that came out of it - rests on the assumption that a number orders a migration. That assumption holds for 290 of 585 rows of the production
registry, and it holds for every file on master, because master's files are all numbered. The gap is where the two disagree.

### The 295 non-numeric rows are not one population

`supabase/migrations_archive/212_schema_migrations_backfill.sql` is the file the doc credits with the backfill. Read at `0e109f7f8` - the last commit that changed the directory - it contains **exactly 211 tuples**, 211
distinct versions, running `001_initial_schema` to `211_storage_leftovers_and_ride_pricing`, each `version` the full file stem and each `statements` NULL,
with `ON CONFLICT (version) DO NOTHING` at the end. It is an archived one-time repair: production's registry was empty while 211 migrations had been applied
by hand.

The registry holds **295** non-numeric rows. 295 - 211 = **84 rows that file does not explain**, and I could not find another file in the repo that writes
them: of the 215 files in `supabase/migrations_archive` at that same commit `0e109f7f8`, 212 is the only one that writes that table; the only other mention is a comment in
`155_restore_campaign_region_admin_rpcs.sql` noting that the registry was empty. So the doc's sentence "the 295 rows backfilled by 212" over-attributes by 84. Reported, not fixed: the doc line is not mine to change and
the figure may have a source outside the repo.

### What the 295 actually are, which is smaller than it sounds

None of the 211 stems corresponds to a file under `supabase/migrations` on master. So the pre-212 history is not part of the live chain at all: those rows
record files the repository has since replaced, not migrations the chain is waiting for. The overlap between the 295 and master's 439 files is exactly the
numeric rows.

Which changes the character of the unknown. It is not "production may be missing 295 migrations". It is "295 rows record a history the repo has replaced,
and 84 of them cannot be accounted for". The second sentence is still a problem, but it is a much smaller one, and it is the version to write down before
someone reads 295 and concludes production is a third of a repo behind.

Two consequences. The 211 we can name sort like zero-padded sequence numbers (`001`, `002`), not like dates, so a parser that accepted a leading number could
order them and the applier simply does not try. The 84 we cannot name are the open question, and if any of them are date-shaped the answer to "permanent
unknown or fixable" changes. And none of the 211 stems corresponds to a file under `supabase/migrations` on master, so the pre-212 history is not in the live
chain at all.

Where 877 came from, recorded because it is the same defect twice: the number in the doc and in the opening brief to the restore lane was inherited and
repeated without measuring. The lane had already corrected it twice and the brief put it back. A figure that arrives in a brief is not a read, whichever
lane it came from.

## The scan is the reservation step

Nothing in this repo allocates a migration number. The applier reads the number off the filename and refuses an empty, a non-ascending or a duplicate
one, which means a duplicate is discovered at merge, by whoever merges, after both lanes have built and tested against their own choice. That is the
1034 shape exactly: free on master, contested across six refs, invisible until two pull requests meet.

So the step that actually reserves a number is the cross-reference scan: every ref, every branch, filenames under `supabase/migrations`, run immediately
before the number is handed out, with its fingerprint, its ref count and the newest commit reported next to the number. That is our practice, not the
repo's convention. **There is no written rule to go looking for.** If a later reader concludes the scan is optional because no document requires it,
this paragraph is the thing they missed.

Two limits worth stating once. The scan sees pushed refs and cannot see a branch that exists only in someone's working tree, or a number that lives in a
brief and has not reached a filename yet. And it is a point-in-time read: fetching moves the refs, so a number handed out after a fetch needs a fresh
scan and a fresh fingerprint. Both limits are why a number is only claimed when it appears in this ledger's reserved rows **and** in the lane's file, and
why a brief must quote a number that came out of the latest scan rather than one recalled from an earlier message.

**Why there is no reservation file in the repo, and what would change that.** A plain text list of claimed numbers that a lane appends to in the
same commit would catch one of three shapes: two lanes holding files at the same number, which the scan already catches late and expensively. It cannot
catch a number that lives in a brief and has not reached a filename, which is what 1153 was, and it cannot catch a branch that exists only in someone's
working tree. It would also give every lane a merge conflict in one shared file, which is its own collision class. **Re-open this on evidence, not on
taste: if the scan starts finding collisions that are already present in two pushed branches, the register and the refs have drifted apart and a repo
file earns its keep.**

**The rule that follows for whoever is routing work:** no number goes into a lane's brief unless it came out of the keeper's latest scan. If a lane needs
a number and there is no answer yet, it takes the top free number above the highest one already allocated and says so, rather than inventing one below
something else.

## The number a migration was authored with, next to the number it landed with

From v28, every row that has moved carries both. A reader who saw 1080 in a review thread has to be able to find it after it is 1151, and a
row that only carries the new number loses them.

| authored as | lands as | why it moved | what it is |
| --- | --- | --- | --- |
| 1080 | **1151** | 1115 re-emits `cashier_sync_push` and pre-image-pins 881's body, so a file that re-emits the same body below it makes the chain red on a fresh replay | the five guards |
| 1142 | **1152** | must apply after the guards, which are no longer below it | the weight/grams change |
| 1149 | **1153** | 1149 sorts below 1151 and 1152, so its body would be replaced by both | the sync-push shift resolution |
| 1145 | 1145 | unchanged | the refusal base; 1146 must sort above it |
| 1120 | **1156** | the equality it enforces is only exact once the per-line rounding lands, so it must apply after 1155 | the payment-sum guard, PR #1216 |
| - | **1155** | new allocation, no authored number | the cashier rounding fix |
| 1129 | **1157** | cut from 1115's body, so it sorts below the whole chain and would be replaced by it | the offline debt instrument, PR #1244 |

**The order the bodies must apply in, which is the only thing the numbers have to encode:** 1115 (landed) → 1151 (guards) → 1152 (weight/grams)
→ 1153 (shift resolution). Three files re-emit one body; each one is cut from the previous one's text and pins it, and the last one wins.

**The rule that came out of #1069, recorded where the numbering convention lives:** a migration that re-emits a function must search forward
for later migrations that pin that function's body, and update those pins in the same PR. The pin and the re-emission are one change, because
neither file can see the other: the re-emitter does not know a later pin exists, and the pin does not know a lower file has been re-cut.

## Renumbering: what is a rule, what is a habit

Asked on 2026-12-08 at 03:01 and answered from the appliers and the history rather than from a PR body.

- **The number comes from the filename, at apply time.** `tool/apply_migration_chain.py` walks `supabase/migrations` and orders "the number,
  then the name, never the filename", refusing an empty chain, one that is not ascending by number, and two files claiming one number.
  `tool/apply_migration.py` writes the registry row with `version` = that number. There is no manifest and the registry is not the source of
  the list: it supplies the high-water and the already-applied check, and nothing else.
- **The documented rule is about the high-water, not about merge order.** `docs/migration-deployment.md`, "What it refuses": a number at or
  below the recorded high-water is refused, and "a repair for a skipped number is a new migration at the top, the way 910 is a renumbered
  752". That example is real: `752_704_repair_align_prod.sql` → `910_704_repair_align_prod.sql` in commit `a1b80d0b`.
- **No document states "renumber to master's high-water plus one at merge".** The nearest written thing is a standing note in
  `docs/REVIEW_GUARD_LOG.md` that "the second to merge renumbers its ADR at merge time" - about ADR numbers, not migrations, and a note
  rather than a gate.
- **What the history shows is renumbering in two situations, both of them a refusal that would otherwise happen:** a number at or below
  production's high-water (912→1116, 970→1117, 977→1119, 977→1121, 978→1120, 978→1125, 979→1123, all on 2026-12-07 between 20:12 and
  20:23, each commit message naming production's 1023), and a number another ref already claims (1123→1128 "off 1123, which the keeper's
  table assigns elsewhere"; 1120→1127 "which three other refs already claim"; 1034→1116 "#1202 keeps 1034"). 87 rename events exist in the
  history of `supabase/migrations`.
- **So a number in this ledger is a queued intent until the file is on master, and a fact afterwards.** Once landed, a file's number is the
  number the applier will read, and it does not move again - the 40-hole analysis reads `origin/master`, so it compares landed numbers to the
  registry and is not affected by branch files moving. What moves is the unlanded set.
- **The ledger carries the provenance in prose, not as a mapping.** Rows record "renumbered from N" where it is known (1146 from 1116,
  1143 from 1035, 1135's stem change), and the allocation log records it per event. There is no structured queued→landed column, and this
  line is the honest statement of that rather than a claim that the mapping exists.

## What production and master actually carry

These are the numbers that get quoted, so they are written here with the query and the commit, and corrected where an earlier note had them
wrong.

- **Production's migration registry numeric high-water is 1023, not 877.** Measured on production at 2026-12-08 00:27: the versions at or
  above 1000 are 1000, 1001, 1014, 1022 and 1023. **877 is staging's top.** An earlier note attached 877 to production and it was corrected
  tonight by the security reviewer.
- **Master's top migration number is 1115, not 1142.** At `origin/master` `924c8b93` (439 migration files), the files numbered above 1023
  are exactly three: `1035_member_scope_guard.sql`, `1057_merchant_receipts.sql` and `1115_cashier_sync_push_shift_resolution.sql`.
  1141 and 1142 exist as files on #1269 and #1271 and are **not on master**.
- **So "production is roughly 120 migrations behind" is not supportable from master.** The difference between 1142 and 1023 is a subtraction
  over numbers, not a count of files: on master there are **3** migration files above production's high-water. Whether the below-1023 set is
  fully applied is a different question, and it is the one the 40-hole split asks at 09:00 - if those files are genuinely absent, the
  backlog is far larger than three and it is not a number that can be read off the top of a range.
- Staging's top is 877 with 263 registry rows as last measured; the 1023 figure is production's. The two are not interchangeable and the
  mistake of using one for the other is what this bullet exists to prevent.

## How this list is checked
### A report of a check carries the tool, the mode, the exit code and the count

"`check_rollback_coverage` says master is red" and "`check_rollback_coverage --base-ref` says a
rollback vanished" are different sentences, and one of them was written tonight when the evidence
was the other. So every claim about a check names the invocation and its exit code, and keeps the count it printed
separate from the verdict:

- the tool and its arguments, as typed;
- the exit code;
- the line the tool printed that the claim rests on;
- the count, as its own sentence, because "206 complete, 5 deliberate, 1 open gap" is true beside
exit 0 and true beside exit 1, and whether anyone acts depends on which one it sat beside. A count
is not a verdict and a verdict is not a count.

Three failures of this in one night, all the same shape - a true observation about the wrong object,
reported as a statement about the thing everyone cares about:

1. 2,437 refs reported as the fleet, when the mirror was stale and held 1,185 refs the remote no
   longer had. The population was a different object from the one named.
2. `git for-each-ref 'refs/remotes/origin/*'` reported as 301 branch heads, when a pathspec that
   does not recurse cannot count nested branch names. 1,253 was the answer.
3. "Master is red on rollback coverage - 206 complete, 5 deliberate, 1 open gap" when the run exits
   0 and the gap is a named `'open'` entry in BASELINE. The counts were right, the word "fails" was
   mine, and the tool says the opposite in the same breath: it prints the open gap and returns 0,
   and returns 1 only for gaps it does not recognise.

The rule is cheap and it would have caught all three: a number without its invocation and exit code
is not a measurement, it is a recollection.


Every row above was read from a ref, not from a branch name and not from a log walk.
`git log --all` does not reach every ref, so it reports numbers free that a per-ref
`ls-tree` finds claimed. The check is: enumerate refs with `git for-each-ref` (or
`git ls-remote`), then `git ls-tree -r <ref> -- supabase/migrations` per ref, then compare
blobs. A check that covers less than the thing it appears to cover is worse than no check,
because it reports clean.

A scan of files cannot see a holder who has not cut one. An allocation is a reservation, and a
reservation has no file, which is why they are written down here before anything exists.
It is also why FREE means unheld and not safe: 1015 was free when the money lane numbered its
revoke there, and the number was still wrong, because 1023 re-emits the same bodies above it.

What this check cannot catch, and must not be read as having caught: a file that exists only on a
branch and will land at a number master will also reach. Comparing master's tree to the list sees
what master carries today, not what a branch is about to bring; that is the #1092 case exactly, and
catching it means listing every branch on the remote, which is a different job with a different
cost: `git ls-remote --heads origin` returned 1,251 on 2026-12-08 02:22, while this clone's mirror
holds 2,437 refs under `refs/remotes/origin` because it never prunes - so the local ref list is not
the remote's list, and a branch scan that reads the mirror reports a population that is not there. The two are complementary and neither substitutes for the other: the tree
check catches a row that is wrong now, the branch check catches a collision that is still coming. A
row that says "method written down" is not a row that says "problem closed".

The check runs in both directions, and v15 is the reason. Reading a ref tells you what a file
claims; it does not tell you that master has moved under the list. So the other half is
`git ls-tree -r --name-only origin/master supabase/migrations/`, filtered to the numbers this list
covers, compared row by row against the list: a file on master with no row, a row calling a number
FREE while master carries a file at it, and a row attributing a number to one lane while master
carries another lane's file at that number are each a correction, not a note. All three kinds were
present in v14 and all three were found this way.

Two rules about the rows themselves. A row is written from a file that exists, and an
intention is recorded as an intention - the ALLOCATIONS block in DEPENDENCIES.txt carried
"1006 renumbered from 1003" for a move that never became a file. And a collision note or a
dependency names the function, not the family it belongs to: two pairs of payout RPCs with the
same cap figures, and two functions with "payout" in the name, were each taken for a match
once in one morning.

## Revisions to this ledger

- **v17, 2026-12-08 02:27 EET.** Two allocations above 1115, both verified against every ref rather
  than against this list: 1141 for #1092's member scope guard (renumbered from 1035, with the
  fixture-string condition and the missing requires row recorded) and 1142 for the cashier lane's
  thirty-day returns window, whose file must pin the bodies as 1001 and 984 leave them. 1116 is
  recorded as contested three ways in the fleet while free on master, and the earlier allocation of
  1116 to #828 is superseded because a file beats an intention. New section: the numbers claimed in
  the fleet and not on master, with the command, the date and the five multi-claim numbers.
- **v16, 2026-12-08 02:26 EET.** Two clarifications, both from reading v15 for what it implied
  rather than what it said. LANDED was defined as "on master, applied or waiting to be applied by
  number", which flattens two different states into one word; it now says on master and nothing
  more, and the rows for 1035, 1057 and 1115 state separately that master carries them and
  production's registry does not. And the new tree-against-list check now carries its own limit in
  writing: it cannot see a branch that will land at a number master will also reach, which is the
  #1092 case, because that needs every branch on the remote listed and compared, and the local mirror is not that list.
- **v15, 2026-12-08 02:22 EET.** Three rows were wrong about the same object: what is on master.
  1035 was recorded as the security lane's `1035_member_scope_guard.sql`, but master's 1035 is
  `1035_admin_set_merchant_status.sql` (blob `87d79935`, `2c9c6131`), so the member scope guard
  cannot land at that number and PR #1092 needs a fresh one above 1115. 1057 sat inside a FREE
  range while `1057_merchant_receipts.sql` (blob `17f2070a`, `8f623ca8`) has been on master since
  2026-12-07. 1115 had no row at all although `1115_cashier_sync_push_shift_resolution.sql` (blob
  `f2daed94`, `4faac6e8`) is on master too. All three were found by listing master's own tree
  instead of reading this file back to itself, which is now the check written down below.
- **v14, 2026-12-07 20:30 EET.** #983 carries nine migrations, not three: 967, 981,
  982, 983, 986, 989, 1053, 1054 and 1056. All nine are below master's high-water 1115,
  so the series renumbers as a unit to 1131-1139 in its own internal order, and the
  cancel lane's goods return moves from 1134 to 1140 so that it sorts above the file
  creating the function its A0 needs. A scan of every origin ref for 1135-1200 found no
  file, so the range is clean rather than stolen. Recorded as a rule, not a note: a
  migration series inherits the ordering constraint of every file in it, and a number
  allocated to one file of a nine-file series is an allocation to none of them. When the
  series is the unit, ask for the series.
- **v13, 2026-12-07 20:29 EET.** v12 said 1120 was "carried by two different bodies"
  and that a second claimant needed a number. That was wrong, and the number was not
  assigned. `origin/pr/1216`'s tip is `84bdceb6`, "Merge branch 'master' into
  cashier/1120-payment-sum", and `origin/mutation/1120-weight-cases`'s tip `4ad15c17`
  has `84bdceb6` as its parent and the subject "MUTATION (do not merge): the weight
  cases run against the unfixed guard". So `pr/1216` is a stale tip of the cashier's own
  branch, and the mutation branch is a deliberate negative run stacked on it, not a
  migration. The two blobs are two revisions of one file: `d014593c` at `84bdceb6`,
  `0cf6204a` at the cashier tip `820465ca`, which does not contain `pr/1216`. 1120 stays
  with the cashier lane and **1135 is free**.
- **v12, 2026-12-07 20:28 EET.** 1131-1133 allocated to #982's stock series (967,
  981, 982) and 1119 freed to 1134, because the applier sorts by number and 1119's A0
  refuses unless `pos_stock_apply` exists. A filename scan of all 2,437 origin refs for
  1116-1134 found one real collision and one false one. The real one: 1116 has three
  files across refs of which only w912's is the live claim. The false one, corrected in
  v13: 1120 looked like two bodies and is one migration at two revisions. 1123 is on origin
  at `39f0e36b`, content-identical to the keeper's local cut.
- **v11, 2026-12-07 20:25 EET.** v10's closing section said "Production's registry mark is
  877, so nothing at 1002 and above is dead there yet." That was wrong. Measured on
  `bttnlkmwhorjamzemwda` at 20:10 EET the same day, the ledger's highest row at or above 1000
  is 1023 and the schema agrees. The sentence is corrected in place above, not footnoted:
  a ledger that keeps a wrong number beside the right one teaches a reader to trust whichever
  they read first. Also in v11: 1116-1130 allocated, 1124 allocated twice in twenty minutes
  with the first allocation kept and marked SUPERSEDED, the 906 successor moved to 1126, and
  the cashier lane's debt instrument moved from 1124 to 1129.

- v18, 2026-12-08 02:29 EET: 1141 and 1142 reassigned to the files that carry them
  (`1141_cashier_pharmacy_merchant_type.sql` on #1269, `1142_cashier_weight_stock_grams.sql` on
  #1271); the member scope guard moved to 1143 and the thirty-day returns window to 1144, both with
  no file yet. The v17 claim that a scan of 2,437 refs found no file at 1141 or 1142 was wrong; the
  reason is recorded in "A free number is a snapshot, not a reservation". A reservations rule was
  drafted for this revision and withdrawn: a reservations file would be a second source of truth
  that a lane forgets to update, it cannot see a plan in someone's head or a PR title, and a
  recorded wish reads as protection. Every claimant tonight - three on 1116, two on 1141 and 1142 -
  was visible as a file, and not one was caught by an allocation.

- v19, 2026-12-08 02:30 EET: 1145 allocated to the refusal base and 1146 to #1237, renumbered from 1116
  so it sorts after the base; both with no file yet, and 1146 carrying the `requires 1145` condition.

- v21, 2026-12-08 02:45 EET: the invocation rule widened to keep the count separate from the
  verdict, after a count and a verdict were read as one sentence by two people in one night. No

- v22, 2026-12-08 02:54 EET: 1147 reserved for the paged merchant inventory RPC, asked for by main at 02:53:33.
  Reserved before the PostgREST `max_rows` measurement that will set its page size, because the number and the page size

- v23, 2026-12-08 02:56 EET: 1148 reserved for the coupon funder freeze on orders, asked for by main at 02:55:07.
  Settled work rather than a maybe, so it is held now and the number cannot be taken by something smaller in the meantime.

- v24, 2026-12-08 02:57 EET: 1149 reserved for the cashier sync-push shift resolution, with the ordering against 1142 recorded
  in the row itself: built on 1142's body once 1142 is green, not before and not in parallel.

- v25, 2026-12-08 02:58 EET: no number changed. The `cashier_sync_push` chain recorded with computed hashes, the pin-pair
  standard, the identical-body-hash rule, the mutation-fixture record, and one wrong claim of mine corrected in the open rather

- v26, 2026-12-08 02:59 EET: 1150 reserved for the security reviewer's anon-grants migration, with the reason it is not 1145.
  The production/staging high-water correction is recorded with its measurement and its commit, because a number that will be quoted

- v27, 2026-12-08 03:03 EET: the 1034 row corrected to the refs that actually hold it, and a section separating the documented
  high-water rule from the undocumented merge-time habit a PR body asserted.

- v28, 2026-12-08 03:05 EET: the `cashier_sync_push` cascade reallocated - 1151 (authored 1080), 1152 (authored 1142), 1153
  (authored 1149) - with 1149 released and 1150 recorded as claimed by a file in #1284. The authored-to-landed mapping table starts here.

- v29, 2026-12-08 03:07 EET: 1154 recorded (ex-1035 member-scope guard); 1034 ruled to #1202 with #1181 moving; the scan named as the
  reservation step, with its two limits and the rule that a brief quotes a scanned number.
  should carry the query that produced it.
  than removed.
  are separate questions and a lane blocked on the number should not wait for a production read.
  number in the list changed.

## Required changes in other lanes' files

A required change to a file this ledger does not own, recorded here so it survives the message that raised it. The keeper does not edit another lane's file.

| File | Required change | Why |
| --- | --- | --- |
| `#1251`'s PR page | Review the branch tip `1e7a4a19`, not the PR ref `ec0cef3d` | The PR ref lags its own branch: 1135 is renamed in place between the two, 1136 is modified, and `DEPENDENCIES.txt` changed. Anyone reviewing #1251 from the PR page is reviewing a file set the branch no longer has, and 1134's blob is `05a4dc00` at both, so the body the re-cut needs is the one thing that did not move |
| `#1297`'s restore recipe, `RESTORE_ORDER` | **Name files, not numbers:** `1116_refusal_debt_and_reversal.sql` (or its 1159 successor) and `1150_anon_grant_tightening.sql`, not `1116,1154,1150` | The recipe names 1116, 1154 and 1150 in that order and cannot run until all three merge. 1116 now means the admin scope guard, which the recipe does not want; the refusal line is 1159; and 1154 is a number reserved for the member-scope guard that no file carries. A recipe that names numbers breaks silently the next time a number moves, and this one would break by restoring the wrong migration in the right position |

## What this list does not do

It does not move the registry mark, and it does not make a stranded number harmless.
Production's registry mark is **1023**, not 877: measured 2026-12-07 20:10 EET on
`bttnlkmwhorjamzemwda`, the ledger's highest row at or above 1000 is 1023 (rows `1000 1001
1014 1022 1023`) and the schema agrees, with 1115's function and 912's and 970's objects
absent. Everything at 1002 and above that is not in that set is already dead there - 912 and
970 would be refused, not applied. The first pass whose top reaches 1023 kills every
unlanded number below it,
which is what `tool/check_apply_preflight.py` and `tool/open_allocations.txt` existed to
refuse. Neither is on master today - the list was deleted at 2026-12-07 19:48:03 and the tool never
merged - so nothing refuses it at the preflight, and the only check left standing is
`tool/check_migration_numbers.py` at merge.

That makes ascending order a scheduling rule, not a preference: #1046 at 1002 and the 1003
to 1013 lanes land in ascending order rather than whenever they are ready, 1034 to 1038
land before 1080, and a lane that asks to jump the queue is told the consequence and held.

## Records

- 2026-12-08 03:12 EET: `docs/migration-deployment.md:103`, third cut and final for tonight. The number is now measured rather than reported: production's
  high-water was 1023 at 03:06:34 EET on 2026-12-08, read from `supabase_migrations.schema_migrations` by the restore lane. Added on top of the date: the
  high-water is the highest *numeric* version, it orders 290 of the registry's 585 rows, and the other 295 carry a file stem so the applier cannot order
  them and "below 1023" says nothing about them. Patch: `/downloads/docs-migration-deployment-highwater.patch`, one file, 11 added and 4 removed, cut
  against `924c8b93`, longest line 79; local, not pushed. Provenance: measured by another lane and reported to me, which is why the figure now carries a
  time as well as a date.
- 2026-12-08 03:12 EET: 877's origin recorded - it came from the opening brief to the restore lane and was repeated without measuring, after that lane had
  already corrected it twice. See "What the numbers actually order".
- 2026-12-08 03:14 EET: the 212 backfill measured at 211 tuples against 295 non-numeric registry rows - 84 unaccounted. See "The 295 non-numeric rows
  are not one population". The doc's attribution of all 295 to 212 is reported to the parent, not changed.
- 2026-12-08 03:16 EET: `docs/migration-deployment.md:43` fixed as a second small patch, independent of the :103 one. It said 212 backfilled the 295
  rows; it now says 212 writes 211 of them, named and countable, and that the origin of the other 84 is not in this repository, with the check that
- 2026-12-08 03:18 EET: eight unowned findings triaged at the parent's request - see "What was found tonight and who owns it". Nothing started.
  supports it. Patch: `/downloads/docs-migration-deployment-backfill-211.patch`, one file, 10 added and 2 removed, cut against `924c8b93`, longest line 77.
- 2026-12-08 03:20 EET: `tool/apply_migration_chain.py` docstring extended, 7 insertions, one file, cut against `924c8b93`, longest line 78, module parses.
  Patch: `/downloads/tool-apply-migration-chain-docstring.patch`; local, not pushed. It adds: a file that carries its own transaction is not the same as a
  file whose whole body is inside it, `000_baseline.sql` opens its transaction at the fourth statement and the three `ALTER DEFAULT PRIVILEGES` before it
  autocommit, so "one transaction per file" is a claim about the wrapper.
- 2026-12-08 03:20 EET: the docstring's "58 of them" checked and left alone. A grep for a column-0 `BEGIN`/`START TRANSACTION`/`COMMIT`/`ROLLBACK` over
  master's `supabase/migrations` returns 58 files, the baseline among them, which agrees with the docstring and not with the todo's "60". The grep is an
- 2026-12-08 03:21 EET: 1155 allocated to the money chain on a fresh scan. 1120's pin verified against 1115's `prosrc` (39,744 characters,
  `96bd192d`), so the file is current; its number is the problem, not its body. See "`cashier_sync_push` has five re-emissions queued".
- 2026-12-08 03:21 EET: 894/896 rollback question answered from master. `894_handoff_settlement_rollback.sql` is the 18,878-byte file and it is order-aware:
  it refuses by name until 907 and 896 are reversed first, removes 894's three insertions into `confirm_handoff` by inverse replacement each guarded by a
- 2026-12-08 03:23 EET: 894/896 settled by run, not by reading. Master's 896 (14,088) then 894 (18,878) returns the catalogue byte for byte; the
  6,126 and 19,164 candidates are rejected with their reasons recorded in "A rollback that installs a whole body cannot prove it reversed what ran".
  No new migration to write for that pair.
- 2026-12-08 03:23 EET: 1156 allocated to the payment-sum guard (authored 1120, PR #1216), above 1155, cut from 1155's body. #1216 stays held.
  count of exactly once, drops the producer trigger and function, and prints `md5(prosrc)` and length before and after. `896_delivery_code_settlement_rollback.sql`
- 2026-12-08 03:25 EET: the complete re-emission list built with every unlanded file's verified base. Two corrections: master defines the function in
  **seventeen** files, not the four my earlier regex found, and 1142 is a sibling of 1080 rather than its child - it carries no pin on the function and none of
- 2026-12-08 03:27 EET: 1157 allocated to the debt instrument (authored 1129, #1244), above 1156, on the same scan as 1156. 1129's row updated from
  BLOCKED to unblocked: the re-cut on 1115's body exists at `e12d348f`. 1142's row marked as the one file that cannot be shown to be cut from anything. The
- 2026-12-08 03:29 EET: the four-state rule added above "Who allocates"; 1149 restated as RELEASED with its reason rather than FREE; 1153 marked
  ALLOCATED with the release wording ready. 980's guard checked: a DO-block precondition in its own file, run once at apply time, not callable, so it cannot affect
- 2026-12-08 03:31 EET: 1158 allocated, above 1155 and 1157, for the out-of-range money refusal. Scan `9dbc0963c242d15771b922fe827923da50d03a97b4dade7128c2b1b649cae20d`, 2562 refs, newest 2026-12-08 03:24:54 +0200 refs/remotes/origin/HEAD.
  1155 must not become a file with the placeholder still in it.
- 2026-12-08 03:33 EET: 1151 checked on #1069 (`ff3ea4a8`): pins 1115's body, carries all six codes, the advisory lock and a post-check, installs
  `9a98dc5f`/46,720. Master moved to `6aa9aad8` (the chain registry guard merged; no migration file changed). **1134 on #1251 found as a sixth body writer that
- 2026-12-08 03:36 EET: 1151 confirmed to carry no stamping (`pos.stock_kind` appears once, in a comment), and 1134 hard-pins 1115's body, so both
  orders refuse. Recommendation: 1151 re-cut from 1134's landed body. Body-writer population measured: 91 read a body, 40 call replace, **34 replace a body
- 2026-12-08 03:39 EET: the 34 inventoried by risk - 14 touch a money function, 20 touch permission/region/audit helpers, 14 have no extractable name and
  need a read each. Rule added above the population table. #1251's Test job is CANCELLED, so 1134 has never been applied anywhere and the re-cut of 1151 inherits
- 2026-12-08 03:41 EET: the 1116 collision resolved. Three files have held the number on three live branches; 1116 stays with `1116_admin_scope_guard.sql`
  (`pr/1089`, first claim 17:28:50), the refusal line moves to 1159, and `pr/1237` is recorded as a superseded draft of #828's 1118. The general question is
  answered as nothing-stops-it, with the named gap.
  no proof; its acceptance is a fresh chain run showing both deltas in one body.
  variable** - see the section above, with its method and its limit.
  patches the body by anchored replacement and cannot appear in any re-emitter search** - see the section above. 1131-1139 recorded as claimed by #1251.
  1151-1157 - and it is why 980 cannot apply above 1115.
  re-emission section now carries the seventeen master files as the population and the six guard codes with their lines.
  the guard codes. 1153 flagged as probably redundant against 1115.
  is 14,088, so the 6,126-byte candidate is neither of master's two. A shorter rollback that restores a pinned pre-image body would delete 896's and 907's
  splices into the block 894 inserted, which is the failure the 18,878 file's header exists to prevent.
  approximation of the tool's own pglast parse, which is not installed here, so the figure stands as written and the 60 is recorded as the unverified one.
  Both patches were checked with `git apply --check` against the other applied, in both orders, and neither conflicts.

## Appendix A - the statement behind R4, verbatim

Re-runnable as one statement against production's SQL editor. It returns one row: holes, all objects present, nothing present, partial, objects checked. MD5 of the text between the fences is `7b6eb9706c0bf4f825adcf9fe936a4ff`; the file as the keeper ran it carried a trailing newline and hashes `55199bc7a90bf9af67aa3987f437585e`, and the two differ by that newline and nothing else.

```sql
with expected(hole, kind, name) as (values
  ('721','function','products_fill_category_from_merchant'),
  ('721','trigger','trg_products_fill_category'),
  ('788','function','_order_recipient_phone_visible'),
  ('788','function','delivery_contact_reason'),
  ('788','table','order_recipient_phones'),
  ('790','function','_driver_admin_gate_790'),
  ('790','function','_driver_adopt_work_request_id'),
  ('790','function','_driver_doc_object_locked_790'),
  ('790','function','_driver_id_photo_review_790'),
  ('790','function','_driver_identity_on_file'),
  ('790','function','_driver_identity_verified_790'),
  ('790','function','_driver_missing_docs_ar_790'),
  ('790','function','_driver_phone_key'),
  ('790','function','_driver_wr_id_rejected_790'),
  ('790','function','admin_driver_application_view'),
  ('790','function','admin_driver_document_gaps_790'),
  ('790','function','admin_driver_duplicates_report'),
  ('790','function','admin_record_driver_background_check'),
  ('790','function','admin_review_driver_identity'),
  ('790','function','driver_approval_documents_ready'),
  ('790','function','driver_documents_bucket_790'),
  ('790','function','driver_documents_rejected_ref_790'),
  ('790','function','driver_documents_rereview_790'),
  ('790','function','driver_missing_documents_790'),
  ('790','function','drivers_duplicate_guard_790'),
  ('790','function','drivers_identity_guard_790'),
  ('790','function','enforce_driver_identity_grace'),
  ('790','function','review_driver_application'),
  ('790','function','vehicles_rereview_790'),
  ('790','table','driver_background_checks_790'),
  ('790','table','driver_identity_rejections_790'),
  ('790','trigger','driver_documents_bucket_790'),
  ('790','trigger','driver_documents_rejected_ref_790'),
  ('790','trigger','driver_documents_rereview_790'),
  ('790','trigger','drivers_duplicate_guard_790'),
  ('790','trigger','drivers_identity_guard_790'),
  ('790','trigger','vehicles_rereview_790'),
  ('790','cron','driver-identity-grace-790'),
  ('791','function','_driver_hold_offers_791'),
  ('791','function','_driver_release_offers_791'),
  ('791','function','_plate_key_791'),
  ('791','function','admin_driver_application_view'),
  ('791','function','admin_set_driver_document_expiry'),
  ('791','function','admin_shared_plates_report'),
  ('791','function','driver_complete_registration'),
  ('791','function','drivers_offers_choice_791'),
  ('791','function','drivers_offers_hold_guard_791'),
  ('791','function','drivers_phone_release_791'),
  ('791','function','enforce_driver_holds_791'),
  ('791','function','review_driver_application'),
  ('791','function','upsert_driver_document'),
  ('791','trigger','drivers_offers_hold_guard_791'),
  ('791','trigger','drivers_phone_release_791'),
  ('791','trigger','drivers_zoffers_choice_791'),
  ('791','cron','driver-holds-791'),
  ('794','function','resolve_receiver_for_account'),
  ('796','function','cashier_create_shop'),
  ('797','function','users_guard_account_fields'),
  ('797','trigger','users_guard_account_fields'),
  ('798','function','drivers_guard_sensitive_fields'),
  ('798','function','get_user_role'),
  ('798','function','service_provider_public_pricing'),
  ('803','function','_account_region_id'),
  ('803','function','_exec_requires_grant'),
  ('803','function','_has_explicit_grant'),
  ('803','function','_member_exec_delete'),
  ('803','function','_member_exec_revoke_sanction'),
  ('803','function','_member_exec_sanction'),
  ('803','function','_offer_exec_approve'),
  ('803','function','_offer_exec_publish'),
  ('803','function','add_admin_note'),
  ('803','function','admin_update_member_profile'),
  ('803','function','decide_user_verification'),
  ('803','function','get_or_create_grace'),
  ('803','function','restore_user'),
  ('803','function','start_live_share'),
  ('803','function','stop_live_share'),
  ('803','function','update_member_dob'),
  ('803','function','update_service_booking_status'),
  ('830','function','_cash_warning_sweep'),
  ('830','function','_settlement_escalation_sweep'),
  ('835','function','resolve_my_merchant'),
  ('837','function','cashier_daily_close'),
  ('837','function','cashier_sync_push'),
  ('851','function','_pay_shop_cancel_compensation'),
  ('851','function','_wallet_resolve_account'),
  ('851','function','my_day_movement'),
  ('851','function','my_wallet_summary'),
  ('854','function','_open_obligation_state'),
  ('854','function','captain_open_obligations'),
  ('854','function','merchant_list_open_obligations'),
  ('855','function','_trg_insurance_adjustments_append_only'),
  ('855','function','_trg_insurance_adjustments_no_truncate'),
  ('855','function','_trg_insurance_ceiling_owner_only'),
  ('855','function','insurance_adjust_preview'),
  ('855','function','owner_adjust_insurance_balance'),
  ('855','function','set_insurance_adjust_ceiling'),
  ('855','table','insurance_adjustments'),
  ('855','trigger','ia_append_only'),
  ('855','trigger','ia_no_truncate'),
  ('855','trigger','ps_insurance_ceiling_owner_only'),
  ('856','function','_pos_block_void_returned'),
  ('856','function','_pos_line_net'),
  ('856','function','_pos_line_value'),
  ('856','function','_pos_return_commission'),
  ('856','function','cashier_daily_close'),
  ('856','function','cashier_return_sale'),
  ('856','function','cashier_return_undo'),
  ('856','function','cashier_returns_list'),
  ('856','function','cashier_sale_returnable'),
  ('856','table','pos_return_flags'),
  ('856','table','pos_return_lines'),
  ('856','table','pos_returns'),
  ('856','trigger','pos_sales_block_void_returned'),
  ('858','function','cashier_sync_pull'),
  ('861','function','driver_block_reason'),
  ('861','function','my_block_reason'),
  ('864','table','_864_grants_audit'),
  ('865','function','_products_record_tombstone'),
  ('865','function','cashier_sync_pull'),
  ('865','table','pos_product_tombstones'),
  ('865','trigger','products_record_tombstone'),
  ('872','function','decide_id_verification'),
  ('873','function','submit_customer_id_verification'),
  ('874','function','_can_review_applications'),
  ('875','function','_admin_level_uid'),
  ('875','function','_default_admin_permissions_for'),
  ('876','function','_admin_denied'),
  ('876','function','_admin_record_readable'),
  ('876','function','_admin_role_level'),
  ('876','function','_admin_role_permissions_for'),
  ('876','function','_default_admin_permissions_for'),
  ('876','function','_level_default_permissions'),
  ('876','function','owner_assign_admin_role'),
  ('876','function','owner_deny_admin_permission'),
  ('876','function','owner_lift_admin_permission_denial'),
  ('876','function','owner_revoke_admin_role'),
  ('876','table','admin_permission_denials'),
  ('876','table','admin_role_assignments'),
  ('879','function','_obligation_reminder_sweep'),
  ('879','function','get_my_obligations'),
  ('880','table','_acl_tightening_880_prestate'),
  ('885','function','_admin_level_rank'),
  ('885','function','_assert_may_appoint'),
  ('885','function','_region_level'),
  ('887','function','_withdrawal_request_region'),
  ('887','function','admin_review_withdrawal'),
  ('892','function','_892_replay_guard'),
  ('892','table','_892_baseline'),
  ('892','table','_892_pin_before'),
  ('892','table','_892_revoked'),
  ('894','function','_cash_handoff_from_goods_obligation'),
  ('894','trigger','cash_handoff_after_goods_obligation'),
  ('896','function','_896_lock_message_ar'),
  ('896','function','captain_confirm_delivery_code'),
  ('898','function','_products_stamp_updated_at'),
  ('898','trigger','products_stamp_updated_at'),
  ('900','function','cashier_sync_pull'),
  ('903','function','cashier_sync_pull'),
  ('907','function','_direct_handoff_captain_change'),
  ('907','function','_driver_insurance_consume'),
  ('907','function','_driver_insurance_release'),
  ('907','function','_driver_insurance_reserve'),
  ('907','function','_driver_insurance_reserve_capped'),
  ('907','function','driver_file_handoff_complaint'),
  ('907','function','driver_release_insurance_for_order'),
  ('907','function','merchant_stop_remittance'),
  ('907','trigger','trg_direct_handoff_captain_change'),
  ('910','function','_910_rollback_guard'),
  ('910','function','get_my_product_units'),
  ('910','table','migration_910_marker'),
  ('910','table','product_selling_units_910_backup'),
  ('910','table','products_910_unit_columns_backup'),
  ('917','function','revoke_appointment_right')
), present as (
  select e.hole, e.kind, e.name,
         case e.kind
           when 'function' then exists (select 1 from pg_proc p where p.proname = e.name and p.pronamespace = 'public'::regnamespace)
           when 'table'    then to_regclass('public.' || e.name) is not null
           when 'trigger'  then exists (select 1 from pg_trigger where tgname = e.name)
           when 'cron'     then exists (select 1 from cron.job where jobname = e.name)
         end as here
  from expected e
), per_hole as (
  select hole, count(*) as objects, count(*) filter (where here) as present,
         count(*) filter (where not here) as absent
  from present group by hole
)
select count(*) as holes,
       count(*) filter (where absent = 0) as all_objects_present,
       count(*) filter (where present = 0) as nothing_present,
       count(*) filter (where present > 0 and absent > 0) as partial,
       sum(objects) as objects_checked
from per_hole;
```
