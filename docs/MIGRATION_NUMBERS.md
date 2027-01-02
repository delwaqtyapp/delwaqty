# MIGRATION NUMBERS - the reserved list, from 1002 up

Version v276. Cut 2027-01-02 15:02 EET by the keeper. 1450 arrives in SECTION 1, in the same commit as the
migration, because this tree carries `1450_rollback_records_table.sql`. This cut sits on master `af45be701`, which
carries 1449 - merged as #2361 - so the tree here holds both 1449 and 1450 and every derived figure is one higher
than v275's. Section 2 is unchanged from v275 in the half that counts numbers on pushed refs, because neither 1449 nor 1450
is on one: 1449 is in the tree, and 1450 has never left this lane. The other half of that pair is the one figure
here that moved with the mark rather than with the tree, because 1424 and 1426 through 1431 sit at or below the 1434
high-water instead of above it - its current value is the pair THE LINE and the parity paragraph state, where v275
carried 195 at the 1422 mark, and it is not restated here: a figure typed twice is a figure that can disagree with
itself, and this cut exists because one did.
**The state column, stated because this cut turns on it.** `LANDED` means the migration is in production's registry;
`IN THE TREE, NOT APPLIED` means the file is on master and no database has run it. The boundary between the two is
production's high-water, and the rows either side of it say so: 1423 to 1434 are LANDED, and 1439, 1444, 1448 and
1449 are not applied. So 1449's row keeps its word - it merged as #2361 and production has not run it - and this cut
corrects only the half of that row that had gone stale, which named a branch that has since landed.
**What this cut does not close.** Nothing that was open. Master's push CI is green at `af45be701`, and this row is
the only change a merge would bring: `tool/check_ledger.py --tree-ref HEAD` at this cut reports no finding, which is
the state a ledger is supposed to be in. The row moves nothing else: no number is retired, none is renumbered, and
no other file in the tree changes.
**The split is 131 numbers in the tree and 204 only on refs**, derived by `tool/check_ledger.py` at this cut and
not restated by hand.
Version v275. Cut 2027-01-02 11:12 EET by the keeper. 1449 arrives in SECTION 1, in the same commit as the
migration, because this branch's tree carries `1449_shop_region_authority.sql`. This is the shape v274 used for 1448,
and it is not the shape v275 held for twenty minutes: that cut reserved 1449 in section 2 while no ref carried the
file, and it asserted both that no ref carried it and that it existed only on pushed refs. An unfetchable ref lands
in SECTION2_UNVERIFIABLE rather than SECTION2_UNBACKED, so that row could not be refuted by the instrument this file
exists to be refuted by. Withdrawn and re-cut here.
**What this cut does not close.** Until this branch merges, master's own tree does not carry 1449 while
`db/1449-shop-region-authority` does, so `tool/check_ledger.py` at master reports one finding -
`SECTION2_MISSING: db/1449-shop-region-authority carries 1449_shop_region_authority.sql at 1449 and section 2 has no
row for it` - and master's push CI is red for as long as that is true. That is the same window 1448 opened. The row
moves nothing else: no number is retired, none is renumbered, and no other file in the tree changes. Section 2's
counts stay exactly as v274 derived them, 204 and 195, because 1449 is in the tree and not on a ref.
**The split is 130 numbers in the tree and 204 only on refs**, derived by `tool/check_ledger.py` at this cut and not
restated by hand.
Version v274. Cut 2027-01-02 08:37 EET by the keeper. 1448 arrives in SECTION 1, in the same commit as the
migration, because this branch's tree carries `1448_cashier_shop_owner_lookup_by_phone.sql`. The shape is deliberate
and it is not the shape v272 used for 1444. That section is derived from the tree's distinct
numbers, and on this branch 1448 IS in the tree, so the pull request's own CI reads a tree containing 1448 and a
ledger containing its row, and they agree before the merge as well as after it. A section 2 reservation would have been true only until the merge and
would then have needed a second cut to move it, which is the drift this file exists to prevent. The row cannot drift
from the file either, because they arrive together or not at all.
**What this cut does not close, measured rather than hoped.** Until this branch merges, master's own tree does not
carry 1448 while `db/1448-shop-owner-phone` does, so `tool/check_ledger.py` at master reports one finding -
`SECTION2_MISSING: db/1448-shop-owner-phone carries 1448_cashier_shop_owner_lookup_by_phone.sql at 1448 and section 2
has no row for it` - and master's push CI is red for as long as that is true. That is the same window 1444 opened and
v272 was cut to close, and it is stated here rather than discovered on the next push. The row itself moves nothing
else: no number is retired, none is renumbered, and no other file in the tree changes. One file count moves with it:
section 10's .sql total gains the migration, 561 to 562.
**The split is 130 numbers in the tree and 204 only on refs**, derived by `tool/check_ledger.py` at this cut and not
restated by hand.
Version v273. Cut 2026-12-31 19:36 EET by the keeper. 1444 moves from section 2 to section 1 because this branch's
tree carries `1444_cashier_shop_owner_parameter.sql`. v272 below reserved it while the branch was open and said so; that
was true of master's tree and it stays as history rather than being rewritten, which is why this is a new version and
not an edit to the old one. Both section headings move with it, and so does every derived place: the split line below,
the pushed-ref claim total, the above-the-mark list, and the parity paragraph. When #2335 merges there is nothing left to move - the merged tree carries 1444 and section 1
is where it belongs - so the only thing to do afterwards is re-run `tool/check_ledger.py` against the merged head and
watch it exit 0.
**The split is 128 numbers in the tree and 204 only on refs**, derived by `tool/check_ledger.py` at this cut and not
restated by hand.
Version v272. Cut 2026-12-31 19:18 EET by the keeper. No migration lands with this cut, and no migration file is
added, changed or renumbered by it: it reserves 1444 for the branch that carries it. `db/1444-owner-is-merchant` pushed
`1444_cashier_shop_owner_parameter.sql` and this section had no row for it, so master's push CI has failed
`check_ledger: SECTION2_MISSING` on every merge since that branch opened - cf0c0560 green at 15:33:51Z before it
existed, 6d12259f failed at 16:13:50Z, 06e32e1b failed at 17:07:24Z. Neither merge caused it: the first master push
after the branch appeared did. The branch cannot make this row itself, because section 2 is a statement about master's
refs and in the branch's own tree 1444 belongs in section 1, which is why check_ledger passes on every head of it. When
#2335 merges, this row moves to section 1 as LANDED and both counts move with it - section 1's 127 becomes 128 and this
section's 205 becomes 204 - because the invariant that no row here may name a number the tree carries is enforced, and
that second edit is planned here rather than discovered on the merge push.
**The split is 127 numbers in the tree and 205 only on refs**, derived by `tool/check_ledger.py` at this cut and not
restated by hand.
Version v271. Cut 2026-12-27 17:31 EET by the keeper. No migration lands with this cut: it records work that was
pushed after v269 and had no row here. Master's push CI failed "The migration ledger agrees with the tree" on six
consecutive merges for this reason, and the migration tree was never wrong - no migration file is added, changed or
renumbered by this cut. Two rows are added below, for the branches pushed after v269 that carried a migration and had
no row here: `fix/1435-amount-scale` and `fix/1438-invalid-delivery-location`. 1439 is not one of them: v270 landed
it in the tree with #2301 and carries its section 1 row.
**The split is 127 numbers in the tree and 204 only on refs**, derived by `tool/check_ledger.py` at this cut and not
restated by hand.
Version v270. Cut 2026-12-27 15:34 EET by the keeper. 1439 lands with this cut: the first invariant
assert the post-chain hook can call. It wraps 1412's ACL residue set difference - it does not restate the
allowlist or the query - and raises when the difference returns any row. tool/chain_invariant_asserts.txt
gains its first entry at 1439, which is what the empty-list refusal needs in order to have something to
accept. The number was allocated by main at 15:33 after the keeper measured the tree at master `712f171e`,
and found the held claims above the tree's own top. **1435, 1436, 1437 and 1438 are held patches above this
number and are not in the tree**; their version blocks are drafted as v270-v273 and renumber as they land.
**The split is 127 numbers in the tree and 202 only on refs**, derived by `tool/check_ledger.py` at this
cut and not restated by hand.
Version v269. Cut 2026-12-27 09:20 EET by the keeper. 1434 lands with this cut: the zero-hold insurance release, ported from
1262, which production never applied and which sits below the 1422 high-water and so cannot land as itself. The number was
allocated by main at 09:12 and the file exists with this patch, so 1434 is spent; the migration, its rollback, its test and
this row arrive in one commit, which is the rule the v268 block below put in place.
**The split is 126 numbers in the tree and 202 only on refs**, derived by `tool/check_ledger.py` at this cut and
not restated by hand.
Version v268. Cut 2026-12-27 03:40 EET by the keeper. The check now reads the tree the pull request becomes,
so section 1's and section 2's headings say which tree they count and THE LINE's figures are re-measured at `fb1a0b734`,
where they were true. Nothing landed, nothing was retired and no number moved: this cut changes what the
document is measured against, not what it says about the numbers.
**The split is 125 numbers in the tree and 202 only on refs**, derived by `tool/check_ledger.py` at this cut and
not restated by hand.
Version v267. Cut 2026-12-26 19:11 EET by the keeper. 1433 landed with #2265: its row moves out of section 2 and
into section 1, so one number moves from refs to master and both counts move with it. This is the merge-up commit, and
it carries the ledger only - the migration and its rollback are the branch's, unchanged. The v266 block below is the
one #2269 landed and it said 1433 was a claim; that was true at 18:40 and is not true now, and a past cut stays true
about its own day rather than being edited to describe this one.
**The split is 125 numbers on master and 202 only on refs**, derived by `tool/check_ledger.py` at this cut and not
restated by hand.
Version v266. Cut 2026-12-26 18:40 EET by the keeper. Two causes, and this cut fixes both because neither of them
needs the migration they arrived with. 1423 landed: #2239 merged at `c869451e`, so its row moves out of section 2 and
into section 1. And 1433 is claimed on a branch that master had no row for: `db/retire-admin-vestigial-codes` carries
`1433_admin_vestigial_codes.sql`, so it joins section 2 as a claim. Every figure below is the one
`tool/check_ledger.py` derives at this head rather than typed - v264 was true when it was cut at 15:26 and the tree
moved at 17:54, which is the failure this document exists to make visible.
**The split is 124 numbers on master and 203 only on refs**, derived by `tool/check_ledger.py` at this cut and not
restated by hand.
This block will be superseded by #2265's own commit when that migration lands: the same 1433 row moves from section 2
to section 1 there, and a reader who sees the row move twice should read that as the rule working, not as a mistake.
Version v265. Cut 2026-12-26 17:07 EET by the keeper. One row added: 1433 is claimed by
`db/retire-admin-vestigial-codes`, which carries `1433_admin_vestigial_codes.sql` and has not merged, so the number
joins section 2 rather than section 1 and every figure that counts section 2 moves with it. The v264 block below is
not edited: a past cut stays true about its own day.
**The split is 123 numbers on master and 204 only on refs**, derived by `tool/check_ledger.py` at this cut and not
restated by hand.
Version v264. Cut 2026-12-26 15:26 EET by the keeper. 1432 landed: #2251 merged at `224e945bf`, so the number moves
out of section 2 and into section 1, and every figure that counts either section moves with it. This block exists
because the count it moves lives in the v263 block, and a past cut stays true about its own day rather than being
edited to describe this one.
**The split is 123 numbers on master and 203 only on refs**, derived by `tool/check_ledger.py` at this cut and not
restated by hand.
Version v263. Cut 2026-12-26 12:50 EET by the keeper. This cut records one thing: 1432 is claimed by
`fix/work-with-us-area-admin` in the same PR that carries its migration (#2251), so its row joins section 2 rather
than waiting for the cut that follows the merge. Every figure that counts section 2 moves with it; nothing else in
this document changes, and no other section is touched.
**The split is 122 numbers on master and 204 only on refs**, derived by `tool/check_ledger.py` at this cut and not
restated by hand.
Version v260. Cut 2026-12-26 07:50 EET by the keeper. Supersedes v259; **v259 is not to be shipped**. v260
corrects what the previous cut left behind: a migration landed on master with its claim row and nothing else moved with
it, so the heading counts, THE LINE and the file count all disagreed with the tree. This cut moves that row from the
claim list to the landed list, adds the claims the refs already carry that had no row, records the third-door note on
the fulfillment change, and marks the below-the-mark claims that cannot land as numbered. Every figure that counts a
section moves with it.
**The split is 122 numbers on master and 203 only on refs**, derived by `tool/check_ledger.py` at this cut and not
restated by hand.
Version v259. Cut 2026-12-26 04:15 EET by Zizo lane. Supersedes v258; **v258 is not to be shipped**. v259 adds one row to section 2, 1425, in the same PR that carries its migration (#2219), and moves every figure that counts that section with it - nothing else changed.
**The split is 121 numbers on master and 198 only on refs**, where the only change since v258 is 1425's row: the migration file rides on `muse/topup-rounding-reject` and its ledger row now rides in the same PR, so the number and the row land together. 1423 and 1424 are untouched, already recorded.
Nothing else in this cut moves, and no figure below is restated here: the sections carry their own numbers and the checker derives them.

Version v258. Cut 2026-12-25 12:11 EET by the keeper. Supersedes v257; **v257 is not to be shipped**. v258 adds one row to section 2, 1424, and moves every figure that counts that section with it - nothing else changed.
**The split is 121 numbers on master and 197 only on refs**, three numbers moved from a claim to a row since
v256, all three on 2026-12-23: 1414 landed as `1414_admin_region_scope_and_promotion.sql` with #1655 at
`5da4a8ec`, 1415 as `1415_merchants_fulfillment_change_cannot_strand.sql`, and 1422 as
`1422_is_admin_execute_revoked_again.sql`. One number is newly claimed: 1423, on `db/1423-stock-numeric`.
Section 2 is therefore 197 - 3 + 1 = 196 at v257, and 198 - 3 + 1 = 197 at v258, where the only change is 1424's row.
**1176's row states what section 4 records.** It said "claim stands" at a number section 4 vacates, which is a
row that states no resolution; it now says vacated on master and renumbered to 1190, and names the two scratch
refs that still carry `1176_pos_stock_consume_named_batch.sql`.
**Section 5's 1267 entry named a ref that does not carry the file.** It said the file holds on
`pr/1424, fix/1267-insurance-switch-missing-row`; the file is on `pr/1424`, and
`fix/1267-insurance-switch-missing-row` carries `1271_insurance_switch_missing_row.sql` instead. The entry names
`pr/1424` now, and the drift is recorded here rather than repaired quietly: the two rows themselves are right,
because the files are on the mirrors, and correcting them to what a runner without the mirrors can see would
have written three false rows to make a checker happy.
**The two findings this cut clears were found by the checker the cut was written to satisfy.** 1176's state and
the missing 1418 row were reported by the checker arriving behind this file, not by anyone reading it. A ledger
that goes red when its check arrives is the ordinary cost of building the check afterwards, and it is worth
saying so: neither finding means the checker is wrong, and both were true of v255.
**Every figure in this document is derived by `tool/check_ledger.py`**, and a sentence that states a figure in a
shape the checker does not recognise is unchecked even when it is correct - the sentence must match the shape
the checker reads, not merely say the right number. That is why some sentences here are phrased stiffly, and why
an editor who rewords one should run the checker rather than read the result.
**The checker is held outside this repository at this cut**, and it lands in the tree at `tool/check_ledger.py`
with #2077. The sentence that used to carry only the first half now says both, so it is true before that merge
and after it.
**A shallow or partial clone shows red that is not this file's.** The checker resolves every ref a row names,
and a clone that has master and nothing else cannot resolve them. Measured on 2026-12-24 against this cut, in a
depth-1 clone whose root is `92b077b` (2026-12-23 03:29), the ref set was two refs (origin one, heads one),
nine `pr/` refs named by the rows could not be fetched, and the run returned 213 findings: 179
SECTION2_UNBACKED, 13 SECTION5_UNBACKED, 13 RECORDED_NOT_PRESENT, 4 SECTION2_UNVERIFIABLE, 3
COLLISION_UNVERIFIABLE, and one THE LINE mismatch that comes from the clone's older tree. Every one of those
is a fact about the clone and not about this file - with the branch refs present the same file returns rc 0.
An unfetchable ref is worded differently from an absent file for this reason, and the first thing to check
before concluding this file is stale is the ref set line the checker prints: how many refs it scanned, split
into origin and heads, and how many of the `pr/` refs the rows name it could fetch.
Nothing else in this cut moves, and no figure below is restated here: the sections carry their own numbers and
the checker derives them.

Version v255. Cut 2026-12-23 03:40 EET by the keeper. Supersedes v254; **v254 is not to be shipped**.
**The split is 118 numbers on master and 196 only on refs**, because 1419 landed. It came in with #2107 at `92b077b43`, after
v254 was cut the previous afternoon, and the checker named the consequence in one pass: section 1 short by one,
THE LINE's list short by one, the file count short by one - the same three lines the cut before it was made for.
**Three rows are new claims, and two of them arrived within twenty minutes of each other.** 1416 on
`db/1416-pharmacies-public-comment-attribution`, 1417 on `db/1417-orders-debt-block` and 1420 on
`db/1420-merchants-read-closed`. 1419 was also claimed on a branch, `db/1419-money-truncate-and-pos-guard`, before
it landed - which is the reason this file is read against the refs and not only against the tree: the collision
checker's `--next-free`, which until 2026-12-23 answered about the tree it was given alone, called 1420 free while a branch already carried it.
**1421 was claimed later the same night and is burned, and it has no row here.** It was a re-sweep meant to
close a gap in 1419's own sweep: 1419 revoked a PUBLIC grant without logging it, so its rollback had nothing to
restore it from. The re-sweep could not close it, and that is structural rather than a defect in it: 1421
refused to apply unless 1419's log table exists, so 1419 had already taken the grant unlogged before 1421 ran,
and its own NOTICE on the run said "revoked TRUNCATE on 0 (table, grantee) pairs". A number after 1419 cannot
fix what 1419 does; the fix is an in-place edit to 1419. A number no ref carries a file at any more is not a section 2 claim, so
1421 is recorded here and not in the table - a burned number is prose, not a claim. It stays burned: a retired claim does not free a number, and the next free is 1451 - 1422 was spent later the same night and the lane has run to 1450 since, which is the state at the v276 cut of 2027-01-02.
**The command under THE LINE was corrected in its own commit, after the recount**: it compared the stem as text and printed 424a among the numbers above the mark. The count was right before the correction and is unchanged by it, which is why the two are separate commits.
**Nothing unrelated is tidied in this cut.** The nineteen section 2 and section 5 shape lines - thirteen
SECTION2_UNBACKED from 1193 to 1205, and the 1267/1271/1279 pairs in both directions - are recorded as found
rather than repaired here. The thirteen pass over in this run because each names its own file under the
successor number and the checker now requires exactly that; the six that remain are the 1267/1271/1279 pairs,
which print as unverifiable from this tree rather than as findings. A cut that silently repairs nineteen unrelated lines is a cut nobody can review,
and it would hide which of that night's findings were real. If any of them is a defect rather than a shape
complaint, it is its own item and it is named separately.
**The keeper's ledger checker was run at this cut, against `92b077b43` with `--version 255`, and said so**: every
count it derives is ok - the landed table against its own rows and against the tree, the version block's
split, the claimed table's heading, THE LINE, PARITY and the population pass - and the run exits zero. The exit
code is zero for one reason worth stating: the six 1267/1271/1279 items print as unverifiable from this tree
rather than as findings, because no checkout fetches the `refs/pull/` mirrors, so they are recorded above as
found and not repaired, and nothing else in the file fails. A cut that reported a clean exit without saying
which six it could not see would be reporting something untrue about the file. The checker is the keeper's and is held outside this repository:
it is not a path in the tree, so a reader cannot run it, and it is not named as one. The two figures that
carry the most weight are re-derived with the command under THE LINE and the one in section 10, both of
which print what they counted.

**A reader re-deriving the grant counts will get a different answer unless they read this line.** Six of the
445 `GRANT TRUNCATE` statements in `000_baseline.sql` are not table grants at all: they sit inside `ALTER DEFAULT
PRIVILEGES` (lines 25361-25362, and 25405-25408 inside `DO` blocks), and their subject is the word TABLES, not a
table. A parse that treats every `GRANT ... TRUNCATE ... TO` as a table grant reads TABLES as a table name and
reports 127 distinct tables where there are 126, and 96 client-granted where there are 95. Excluding default-ACL
rows gives 126 tables, 95 of them granting TRUNCATE to anon or authenticated and the other 31 to postgres or
service_role only.

Version v254. Cut 2026-12-22 15:20 EET by the keeper. Supersedes v253; **v253 is not to be shipped**.
Five rows change and no number is re-allocated. **One is a new claim**: 1415, on
`db/1415-merchants-fulfillment-third-door`, which the checker named as SECTION2_MISSING against v253 - a migration
on a pushed branch with no row, which is exactly the state this file exists to make impossible. It is the first
row above the mark since 1414 and it moves the split to 117 on master and 193 on refs.

**The other four are corrections, and the first three are this file contradicting itself on the page.** 1267, 1271
and 1279 each had a section 2 row saying a file's "claim stands" while section 5 of the same document recorded the
other file as HOLDS. Section 5 was right and section 2 was stale: the collisions are live, the files are in the
tree, and section 2 now carries both sides and points at section 5's ruling. A checker reported them as "recorded
but not present" because one side of each pair sits only on a `refs/remotes/origin/pr/` mirror, which its
enumeration does not read - so it was wrong about the reason and right that something was wrong.

**The fourth is a reason that was false, and it was written here.** 1312 was retired at v253 with "no cited ref
carries the file, and none ever did; the claim was never backed". The second half is untrue: `011865774` added
`1312_admin_promote_named_arguments.sql` on `security/1303-admin-region-scope-and-promotion`, and `6aa837ae3`
withdrew it because its pre-image pinned a body that 534 renamed away. The row stays retired - no tip carries the
file - and its reason now says what happened instead of what was assumed.

Version v253. Cut 2026-12-22 14:00 EET by the keeper. Supersedes v252; **v252 is not to be shipped**.
Two corrections, and the first is a defect in this file rather than in a number. **This block had gone stale**: it
still read "Version v245" and "115 numbers on master and 179 only on refs" four cuts after v245, while the sections
below had moved on and a paragraph eight lines under it named 1410 and 1414 above the mark. The block is the first
thing a lane reads before it picks a number, so it is written at every cut from now on rather than at the cuts that
remembered. **The split is 117 numbers on master and 193 only on refs**, and "191 of the 193" is the pair for the
claims at or below the high-water. Section 1 and section 2 both name the commands that derive their counts, because
a split between "on master" and "only on refs" is a query about the tree at a moment, not a fact a document holds.

The second is this cut's own subject. 1413 landed with #915 at `61b7c80b8` at 13:23, minutes after v248 was cut
against `fb95088c`, and the checker named the whole consequence in one pass: section 1 short by one, the 1413 row in
the wrong section, THE LINE's list short by one, the file count short by one. That is the file justifying itself,
and it is the reason the checker exists.

Version v244. Cut 2026-12-22 12:30 EET by the keeper. Supersedes v243; **v243 is not to be shipped**.
One change, and it is main's point rather than a new finding: **the 1412 row is in this cut**. v243 was cut at
`fb95088c`, a base that contains 1412, and carried no row for it - so it was stale about its own base the moment it
was cut, which is the same defect the code lane caught twice on v243's predecessor. Section 1 now carries 1412 as
LANDED (113 numbers at or above 1002), with the merge commit that carried it: #2070, `fb95088c`, 2026-12-22 10:00Z.
Everything else is v243's content unchanged.

Version v243. Cut 2026-12-22 12:25 EET by the keeper. Supersedes v242; **v242 is not to be shipped**.
Three corrections, all found by the code lane's HOLD on v242 at head 31d447e7, and one rule that comes out of them.
**The count above the mark and the tree's top were both wrong**: v242 said three migrations above production's
high-water and a tree top of 1411, and at `fb95088cac4cd1a4c0866e7d9d057b7d2dc06a72` there are four - 1407, 1408, 1411 and 1412 - with the top at 1412,
because 1412 landed with #2070 at 10:00Z after v242 was cut. **"NEXT FREE IS 1412" was wrong by one** and is the
expensive one: a lane following it writes a number that already exists and is refused after doing the work. And
**the headline count could not be re-derived from the file**, because two different populations were both called
"542 files at or below 1406" - section 10 now states the population it counts, and every count in this file that
a merge invalidates is either measured at a named head or replaced by the command that prints it.

Version v242. Cut 2026-12-22 11:45 EET by the keeper. Supersedes v241; **v241 is not to be shipped**.
What changed, all of it from main's decision of 2026-12-22 11:15-11:39: **55 and 56 are retired** - both were
measured at high-water 877 against the 2026-12-07 tree, that tree is gone, and neither is adjudicable
retroactively - and **the derived 37** takes their place, measured at the high-water of that day against a2ea6f919.
**Section 10 is new**: the object-presence pass over the 40 below-mark numbers that have no registry row, which
is the answer to the question 55 and 56 were guessing at. Everything else is v241's content unchanged.

**WHAT CHECKED THIS FILE.** `python3 /downloads/check_duplicate_migration_numbers.py --root <worktree>
--tree-ref origin/master --ledger <worktree>/docs/MIGRATION_NUMBERS.md` - rc 0, "no findings: every collision in
the tree is in the ledger, and every collision in the ledger is in the tree", printed with the collisions it
compared rather than as a bare green. **That checker is not in this repository yet.** It lives in a working
directory that the next environment rebuild deletes, so a reader should treat this line as the record of what
read the ledger and of the fact that the tool that read it is still temporary. Adopting it into `tool/`, with a
self-test, a zero-input refusal and a run line in `ci.yml`, is owed and named here rather than left to be
discovered.

Version v241. Cut 2026-12-22 09:40 EET by the keeper. Supersedes v240; **v240 is not to be shipped, and neither
is v239**. What changed, both by main's decision of 2026-12-22 09:26: **1312 is retired, not kept as a permanent
red** - no cited ref carries `1312_admin_promote_named_arguments.sql` and none ever did, and a checker that fails
every run for the same unfixable reason stops being read, which is how a real drift gets through. The row now
lives in section 9 with the reason and the condition for its return, so the drift check reads green and the next
red is worth reading. And **1279's tie is ruled**: it stays flagged, neither side renumbers until one of the two
merges, and the row is re-checked at every cut and must say which branch moved. Everything else is v240's content
unchanged.

Version v240. Cut 2026-12-22 09:35 EET by the keeper. Supersedes v239 and every docs patch handed over
before it; **the v239 docs patch is NOT to be shipped**. What changed: four numbers v239 carried as claims landed
on master and moved into section 1 - 1406 (bb892d3ae), 1407 (4fce174ae), 1408 (5aa44f499) and 1411 (3b8c45ecc,
and new to this ledger entirely: allocated on 2026-12-22, after v239 was cut, and merged the same morning);
section 2 gained 1410, which is claimed on db/1410-sequence-defaults and open as PR #2064 and for which v239 had
no row at all; section 5 now records three collisions v239 had missed - 1267, 1271 and 1279, all dated
2026-12-09 - and the total is restated as 18 rather than 15, with the correction printed under it; and THE LINE,
the parity paragraph and section 8 are re-anchored to the production high-water of that day and a tree top of 1411.

Version v239. Cut 2026-12-20 09:52 EET by the keeper. Supersedes v238 and every docs patch handed over
before it. What changed: the 09:00 production read of 2026-12-20 replaced the 1290 anchor - production's numeric
high-water is 1405, which is also the tree's top, so the line is 0 rather than 57 (see THE LINE); section 4b
gained the registry answer for 749 (the row kept no statement text, so no strict verify can compare it and
VERIFY_EXCEPTIONS.txt takes no entry); the collision total is now printed once, as 15 in three parts (section 5);
and the parity line is re-anchored to 1405 instead of 1291.

Version v238. Cut 2026-12-20 02:49 EET by the keeper. Supersedes v237 and every docs patch handed over
before it. What changed: a new section 4b records the one applied file edited in place under R17 (749,
2026-12-19); 1407 was pushed by the pharmacy lane and moved from section 3b to section 2; and the tree moved
to the head named below with no migration file in the diff, so section 1 is unchanged. Supersedes v235, v234 and every docs
patch handed over tonight: this file is the replacement, not a delta to stack. Three rulings moved into it -
1344 stays with the money chain, 1369 is unblocked, and 1408 is issued to the money chain lane.
What changed in v236: 1408 is issued to the money chain lane for the fulfillment-change guard, held as a patch,
and 1409 and up are held clear (section 5c).

What changed in v235: 1344 keeps the money chain and 1369 is unblocked, both ruled at 21:57 (section 5d).

What changed in v234: main ruled the four open collision decisions at 21:52 (section 5d). 1346 goes to the
money chain and the selling-units drop retires, because production dropped that check in 1403 and he verified
it with two rolled-back probes; 1016, 1120 and 1347 stand as the tie rule landed them; 1314 and 1354 stay with
master's file.

What changed in v233: 1016 joins the collision list (v231 and v232 both missed it - the scan paired the wrong file
with a ref, and the rewritten checker found it on its first run); 1406 is pushed as #2007 and moves to the
claim table; 1407 is allocated to the pharmacy lane after the double-booking main found at 21:46; and the
ledger now carries a section for numbers issued but not yet on any ref, which is the class that collided.

Read back from origin/master `edbe6565fbd6060266f06deb6f54a908a75a0393` (2026-12-20 10:28, after a fetch) and every pushed ref. The previous base was `6cc62cf3a99c0d3b8b0082f05801e121c9602678`; no migration file differs between the two.
A number is allocated by a person, not by an absence in the tree - and not by an absence from the refs either:
a patch sitting in a lane's /downloads is invisible to every scan of this repository. See section 3b.

## THE LINE, ON ONE LINE

**5 migrations in the tree above production's high-water of 1434: 1439, 1444, 1448, 1449 and 1450.** The high-water is the 2027-01-02 09:00 EET read of 736 registry rows, so its age is here in the sentence rather than a scroll away. Measured at this cut's head, where 1444, 1448, 1449 and 1450 have arrived with their branches; the tree's highest number is 1450. Both figures are re-derived by the two commands below rather than trusted: ``git ls-tree -r --name-only HEAD supabase/migrations/ | sed 's#.*/##' | grep -E '^[0-9]' | awk -F_ '{ n = $1; sub(/[^0-9].*$/, "", n); if (n + 0 > 1434) print n }' | sort -n -u`` prints the numbers above the mark, and ``git ls-tree -r --name-only HEAD supabase/migrations/ | sed 's#.*/##' | grep -E '^[0-9]' | awk -F_ '{ n = $1; sub(/[^0-9].*$/, "", n); print n + 0 }' | sort -n | tail -1`` prints the top. Both commands compare the digits before the underscore as a number, not the stem as text: a stem that carries letters IS its digits, so `424a_hardening_acl_and_helpers.sql` is 424, which is below the mark and is excluded by its number rather than by sort order. The earlier form compared `$1` as a string and printed `424a` among the numbers above the mark, a figure the sentence never meant; corrected in its own commit, with the count unchanged.
Neither command computes the mark itself, and the document says so here rather than leaving a reader to assume it:
`tool/check_ledger.py` takes the high-water from `LEDGER_HIGH_WATER`, defaulting to the constant written in the tool,
so the mark is an override a run supplies rather than a figure this file derives - and the production half above is a
read taken on a named date, not something any command here can print.

Both halves, with their sources, and the earlier figure came from production's own registry as it stood that day, read in the 09:00
session of 2026-12-22 (config-h lease, `max(substring(version::text from '^[0-9]+')::bigint)`, never
`max(version)`; 851 is still absent), and the migration numbered 1406 was then applied by hand on 2026-12-20 14:27.
and that read is superseded by the one dated below, quoted only for how the older sentences were made. The 4 is exact
against `fb95088cac4cd1a4c0866e7d9d057b7d2dc06a72`, where 1412 landed with #2070 at 10:00Z. **A figure on this line changes on every merge, so it is
measured at a named head rather than inherited, and the commands above are what a reader runs to refresh it.**
The production half - the high-water of 1434 over 736 rows - is a read, not a derivation, and it is dated where it is
quoted: **2027-01-02, 09:00 EET**, read-only on `bttnlkmwhorjamzemwda`. The 2026-12-26 09:15 EET session of the same
project is the earlier read, the one whose figure this line carried until today: it found 731 rows and a high-water
of 1422, and production has advanced 12 numbers since without a cut refreshing this line.

The consequence belongs on this line rather than in a footnote. **202 of the 204 pushed-ref claims in the table, at this cut's head and re-derived by the collision checker
below are numbers at or below 1434**, and `tool/apply_migration.py` refuses a file at or below the registry
high-water (its header, and the guard that raises "refused: version % is at or below the registry high-water").
A branch holding one of those numbers cannot apply to production as numbered: it renumbers above 1434 or it
never runs there. 1435 and 1438 sit above the mark today as claims; 1423, 1424, 1425, 1426, 1427, 1428, 1429, 1430, 1431, 1432 and 1433 are at or below it, and 1409 is claimed by nobody.

## Parity, second half

**204** numbers at or above 1002 exist only on pushed refs and never in the tree. **2** of them are above
production's high-water of 1434 - 1435 and 1438 - and the remaining **202** are at or below it, which is the consequence
stated under THE LINE. v238 printed 41 as the count at or above 1291; 1291 is no longer the anchor, and that
figure is kept here only as history.
Pushed branches are the closest thing to PR heads a clone can see. A PR whose branch was deleted, or never
pushed, is invisible here. So is a patch in a lane's /downloads.

## 1. IN THE TREE at or above 1002 (131 numbers)

**What this heading claims.** At a pull request head, the tree is the tree that pull request becomes, not master - so a migration and its row have to arrive in the same commit, and what reads them is `tool/check_ledger.py --tree-ref HEAD` in CI.
**The count is derived, not remembered.** The tree's distinct numbers at or above 1002 are printed by
`git ls-tree -r --name-only HEAD supabase/migrations/ | sed 's#.*/##' | grep -oE '^[0-9]+' | awk '$1>=1002' | sort -n -u | wc -l`
and this section must equal it, row for row. Measured at `fb95088c`: 115. Two numbers arrived here in v245 that
had been listed in section 2 while already being on master - 1262 and 1369 - and the command above is what found
them.

| # | file in the tree | state |
|---|---|---|
| 1014 | 1014_admin_clear_merchant_delivery_policy_fields.sql | LANDED |
| 1022 | 1022_admin_payout_owner_only.sql | LANDED |
| 1023 | 1023_admin_payout_caps.sql | LANDED |
| 1035 | 1035_admin_set_merchant_status.sql | LANDED |
| 1057 | 1057_merchant_receipts.sql | LANDED |
| 1115 | 1115_cashier_sync_push_shift_resolution.sql | LANDED |
| 1150 | 1150_anon_grant_tightening.sql | LANDED |
| 1160 | 1160_locked_wallet_can_still_sell.sql | LANDED |
| 1161 | 1161_pull_tombstone_strictly_after_cursor.sql | LANDED |
| 1166 | 1166_wallet_credit_requires_reference.sql | LANDED |
| 1168 | 1168_coupon_remittance_bases.sql | LANDED |
| 1169 | 1169_coupon_funder_frozen.sql | LANDED |
| 1171 | 1171_money_refusals_stop_reporting_success.sql | LANDED |
| 1174 | 1174_cash_settlement_admin_and_dispute.sql | LANDED |
| 1175 | 1175_captain_accept_gate.sql | LANDED |
| 1190 | 1190_cashier_refusal_clearing.sql | LANDED |
| 1207 | 1207_pharmacy_merchant_type.sql | LANDED |
| 1208 | 1208_deliveries_view_party_mask.sql | LANDED |
| 1227 | 1227_two_insurance_switches.sql | LANDED |
| 1228 | 1228_settle_credits_the_customer.sql | LANDED |
| 1230 | 1230_verification_reversal_reason.sql | LANDED |
| 1234 | 1234_order_refund_invariant.sql | LANDED |
| 1235 | 1235_merchant_insurance_refusals_report_failure.sql | LANDED |
| 1236 | 1236_references_trigger_client_surface.sql | LANDED |
| 1237 | 1237_obligation_reminder_sweep_scheduled.sql | LANDED |
| 1239 | 1239_pos_stock_batches.sql | LANDED |
| 1240 | 1240_pos_stock_wrappers_and_board.sql | LANDED |
| 1241 | 1241_pos_stock_drop_second_writer.sql | LANDED |
| 1242 | 1242_pos_stock_exact_kinds.sql | LANDED |
| 1243 | 1243_pos_stock_availability_expiry_and_scope.sql | LANDED |
| 1244 | 1244_pos_stock_drop_product_inventory.sql | LANDED |
| 1245 | 1245_pos_void_core_stock_and_deferred.sql | LANDED |
| 1246 | 1246_pos_void_restore_ledger.sql | LANDED |
| 1247 | 1247_pos_stock_ledger_ownership.sql | LANDED |
| 1248 | 1248_pos_stock_consume_named_batch.sql | LANDED |
| 1249 | 1249_pos_stock_unbatched_sale.sql | LANDED |
| 1250 | 1250_pos_stock_records_incomplete_refusal.sql | LANDED |
| 1251 | 1251_pos_stock_till_records_incomplete.sql | LANDED |
| 1252 | 1252_pos_sync_payment_sum.sql | LANDED |
| 1256 | 1256_qr_shortfall_insurance_closed.sql | LANDED |
| 1258 | 1258_cancel_remainder_claimable.sql | LANDED |
| 1260 | 1260_backup_roles_sequence_select.sql | LANDED |
| 1264 | 1264_pos_catalog_unit_and_sku_and_widened_pull.sql | LANDED |
| 1265 | 1265_wallet_topup_execute_revoke.sql | LANDED |
| 1266 | 1266_create_topup_request_rejects_nan_and_infinity.sql | LANDED |
| 1273 | 1273_rls_admin_branch_gate_and_settlement_scope.sql | LANDED |
| 1285 | 1285_compensations_bucket_map_platform_coupon.sql | LANDED |
| 1286 | 1286_carried_shortfall_not_payable_by_code.sql | LANDED |
| 1287 | 1287_references_trigger_per_schema.sql | LANDED |
| 1289 | 1289_obligation_closure_attribution.sql | LANDED |
| 1290 | 1290_my_merchant_profile_active_shop.sql | LANDED |
| 1293 | 1293_cashier_plan_prices_6_and_12_months_840.sql | LANDED |
| 1294 | 1294_table_default_acl_guard.sql | LANDED |
| 1296 | 1296_sequence_client_privilege_scope.sql | LANDED |
| 1304 | 1304_revoke_dead_admin_rpcs.sql | LANDED |
| 1311 | 1311_admin_upsert_product_keeps_stock.sql | LANDED |
| 1314 | 1314_revoke_driver_application_documents_ready.sql | LANDED |
| 1317 | 1317_captain_id_only_documents.sql | LANDED |
| 1320 | 1320_money_funnels_reject_nan.sql | LANDED |
| 1324 | 1324_queue_cannot_settle_a_carry.sql | LANDED |
| 1328 | 1328_waive_cannot_write_off_a_carry.sql | LANDED |
| 1338 | 1338_arrival_penalty_and_door_refusal.sql | LANDED |
| 1339 | 1339_merchant_penalty_collection_and_refusal_earning_type.sql | LANDED |
| 1343 | 1343_anon_admin_users_and_obligations_shut.sql | LANDED |
| 1352 | 1352_commission_single_source.sql | LANDED |
| 1353 | 1353_insurance_fail_closed_and_owner_only_grants.sql | LANDED |
| 1354 | 1354_grace_starts_at_zero.sql | LANDED |
| 1355 | 1355_pharmacy_license_gate.sql | LANDED |
| 1356 | 1356_pharmacy_license_admin_list.sql | LANDED |
| 1361 | 1361_notification_audience_role_map.sql | LANDED |
| 1363 | 1363_cashier_sync_push_rejects_negative_lines.sql | LANDED |
| 1364 | 1364_auth_methods_default_to_false.sql | LANDED |
| 1365 | 1365_storefront_views_agree_on_hidden.sql | LANDED |
| 1366 | 1366_pharmacy_license_gaps.sql | LANDED |
| 1367 | 1367_referral_rpcs_revoke_authenticated.sql | LANDED |
| 1372 | 1372_tip_recording_server_closure.sql | LANDED |
| 1374 | 1374_create_order_merchant_location_refusal.sql | LANDED - CONDITION: production carries one merchant with no coordinates, id 4c497133-129c-4047-bf65-2b334f552009 (name "owner", the owner's own row, 0 products, 0 orders). This refusal is what a customer meets there. That row must be closed or pinned BEFORE it gets its first product: the day it does, a customer can reach a shop that refuses them. Read on production 2026-12-27, not from the tree |
| 1375 | 1375_cashier_order_status_authority.sql | LANDED |
| 1376 | 1376_invoker_plpgsql_search_path.sql | LANDED |
| 1377 | 1377_order_payment_methods_switch.sql | LANDED |
| 1378 | 1378_order_payment_methods_owner_only.sql | LANDED |
| 1379 | 1379_merchant_app_pickup_scan.sql | LANDED |
| 1380 | 1380_create_topup_request_customer_gate.sql | LANDED |
| 1381 | 1381_shop_types_alignment.sql | LANDED |
| 1382 | 1382_pharmacy_license_remaining_deltas.sql | LANDED |
| 1383 | 1383_platform_delivery_fee_single_source.sql | LANDED |
| 1384 | 1384_merchant_penalty_ack_timeout_escalation.sql | LANDED |
| 1385 | 1385_cashier_keys_default_qualified.sql | LANDED |
| 1386 | 1386_captain_fee_server_flags.sql | LANDED |
| 1387 | 1387_shop_types_registry.sql | LANDED |
| 1388 | 1388_carried_shortfall_and_closure_attribution.sql | LANDED |
| 1389 | 1389_create_topup_request_rejects_nan_and_infinity.sql | LANDED |
| 1390 | 1390_wallet_accounting.sql | LANDED |
| 1391 | 1391_cashier_refusal_clearing.sql | LANDED |
| 1392 | 1392_references_trigger_client_surface.sql | LANDED |
| 1393 | 1393_delivery_recipient_contact_gate.sql | LANDED |
| 1394 | 1394_approve_topup_request_customer_gate.sql | LANDED |
| 1395 | 1395_handoff_followup_recut.sql | LANDED |
| 1396 | 1396_medicine_brand_terms_server_mirror.sql | LANDED |
| 1397 | 1397_null_comparison_guard.sql | LANDED |
| 1398 | 1398_refusal_debt_and_reversal.sql | LANDED |
| 1399 | 1399_pay_my_delivery_debt.sql | LANDED |
| 1400 | 1400_refusal_collection_required_and_fee_held.sql | LANDED |
| 1401 | 1401_order_refund_credited_counts_remainders.sql | LANDED |
| 1402 | 1402_drop_product_selling_units_product_kind_unique.sql | LANDED |
| 1403 | 1403_drop_product_selling_units_narrow_kind_check.sql | LANDED |
| 1404 | 1404_merchant_penalty_appeal_and_waiver.sql | LANDED |
| 1405 | 1405_lock_order_obligation_before_queue.sql | LANDED |
| 1406 | 1406_revoke_anon_execute_on_request_whatsapp_otp.sql | LANDED |
| 1407 | 1407_pharmacies_public_directory.sql | LANDED |
| 1408 | 1408_fulfillment_change_cannot_strand_a_basket.sql | LANDED - the third door: 1408 guards the two RPCs and keeps 673's trap at 1408:49-52 deliberately; 673:116 opens the guard for an admin (`current_user in ('authenticated','anon') and not public.is_admin()`) and 673:162 is the refusal it skips, so a direct admin PATCH through `public.merchants` could change `fulfillment_type` until 1415 closed it with a `BEFORE UPDATE OF fulfillment_type` trigger at 1415:178 that has no role test and so covers every path |
| 1411 | 1411_admin_scope_guard_region_arm.sql | LANDED |
| 1412 | 1412_client_grant_residue_tripwire.sql | LANDED |
| 1262 | 1262_insurance_zero_hold_release.sql | LANDED |
| 1369 | 1369_label_ar_normalise_dedupe_constrain.sql | LANDED |
| 1410 | 1410_revoke_postgres_sequence_defaults.sql | LANDED |
| 1413 | 1413_finalize_driver_earnings_revoke.sql | LANDED |
| 1414 | 1414_admin_region_scope_and_promotion.sql | LANDED |
| 1419 | 1419_money_table_truncate_and_pos_ledger_client_writes.sql | LANDED |
| 1415 | 1415_merchants_fulfillment_change_cannot_strand.sql | LANDED |
| 1422 | 1422_is_admin_execute_revoked_again.sql | LANDED |
| 1423 | 1423_pos_stock_numeric_stock_quantity.sql | LANDED |
| 1425 | 1425_topup_request_rejects_unrounded_amount.sql | LANDED - merged with #2219 |
| 1432 | 1432_work_request_why.sql | LANDED - merged with #2251 |
| 1433 | 1433_admin_vestigial_codes.sql | LANDED |
| 1434 | 1434_insurance_zero_hold_release.sql | LANDED |
| 1439 | 1439_acl_residue_invariant_assert.sql | IN THE TREE, NOT APPLIED |
| 1444 | 1444_cashier_shop_owner_parameter.sql | IN THE TREE, NOT APPLIED - lands with #2335 |
| 1448 | 1448_cashier_shop_owner_lookup_by_phone.sql | IN THE TREE, NOT APPLIED - lands with #2359; DEPENDENCIES.txt says 1448 requires 1444 |
| 1449 | 1449_shop_region_authority.sql | IN THE TREE, NOT APPLIED - merged with #2361; production's high-water is below it, so no database has run it |
| 1450 | 1450_rollback_records_table.sql | IN THE TREE, NOT APPLIED - creates supabase_migrations.rollback_records, which no database in this tree had; lands with its own branch |

## 2. CLAIMED on pushed refs, not in the tree (204 numbers)

**This section's count is derived too, and it is the one that went wrong for weeks.** No number here may appear in
the tree: `git ls-tree -r --name-only HEAD supabase/migrations/ | sed 's#.*/##' | grep -oE '^[0-9]+' | sort -u`
crossed against this section's first column must print nothing. Two rows failed that test until v245 - 1262, which
landed with #1387 at `a2ea6f91` on 2026-12-22, and 1369, which had been on master since `40713c123` (#2016,
2026-12-20) while this table called it a claim. Both are in section 1 now.

The resolution column is section 5's outcome. "claim stands" means no other ref claims that number.

| # | file(s) | ref(s) | resolution |
|---|---|---|---|
| 1002 | 1002_pos_numeric_and_pull_widening.sql<br>1002_region_scoped_admin_everywhere.sql | mig/1002-region-scoped-admin<br>pos/1002-scratch | HOLDS - 1002_region_scoped_admin_everywhere.sql |
| 1003 | 1003_cash_settlement.sql | fix/1003-cash-settlement | claim stands |
| 1004 | 1004_admin_upsert_product_nullable_stock.sql | 1004/nullable-stock-on-master<br>1004/nullable-stock-on-stack-tip<br>feat/admin-upsert-product-nullable-stock<br>merchant/1004-nullable-stock-preflight | claim stands |
| 1005 | 1005_platform_obligation_cannot_be_rejected.sql | fix/1005-platform-obligation-no-reject<br>wallet/1005-platform-obligation-cannot-be-rejected | claim stands |
| 1006 | 1006_insurance_ledger_payment_state.sql | wallet/1006-insurance-ledger-payment-state | claim stands |
| 1007 | 1007_ops_scope_region_single_root.sql | sec/1007-ops-scope-single-root<br>sec/1081-regions-single-root | claim stands |
| 1012 | 1012_checkout_expected_total.sql | fix/checkout-expected-total | claim stands |
| 1013 | 1013_payout_debit_on_paid.sql | wallet/1013-payout-debit-on-paid | claim stands |
| 1015 | 1015_zero_value_return_records_the_goods.sql | pos/1015-zero-value-return | claim stands |
| 1016 | 1016_user_region_write_path.sql<br>1016_wallet_checkout_rollout_flag.sql | fix/wallet-checkout-rollout-flag<br>fix/wallet-flag-clean-base | HOLDS - 1016_user_region_write_path.sql |
| 1017 | 1017_admin_set_merchant_status.sql | mig/1017-admin-set-merchant-status | claim stands |
| 1019 | 1019_user_region_write_path.sql | fix/1019-user-region-write-path | claim stands |
| 1020 | 1020_pos_replay_before_eligibility.sql | pos/1020-replay-before-eligibility | claim stands |
| 1024 | 1024_refund_cap_is_what_is_left_of_the_invoice.sql | fix/1024-refund-cap-is-what-is-left<br>fix/1036-insurance-debit-gating | claim stands |
| 1025 | 1025_referral_revocation.sql | feat/admin-scope-header<br>feat/referral-revocation | claim stands |
| 1026 | 1026_commission_adjustment_settlement_link.sql | fix/1026-commission-adjustment-link | claim stands |
| 1027 | 1027_commission_settlement_foreign_key.sql | fix/1027-commission-settlement-fk | claim stands |
| 1028 | 1028_settlement_cannot_be_deleted.sql | fix/1028-settlement-cannot-be-deleted | claim stands |
| 1029 | 1029_payout_currency_grouping.sql | fix/payout-currency-grouping | claim stands |
| 1030 | 1030_merchant_ledger_append_only.sql | fix/1030-merchant-ledger-append-only | claim stands |
| 1031 | 1031_commission_buckets_partition.sql | fix/1031-commission-buckets-partition | claim stands |
| 1032 | 1032_merchant_amount_two_decimals.sql | fix/1032-merchant-amount-two-decimals | claim stands |
| 1033 | 1033_sync_push_foreign_product_guard.sql | mig/1033-sync-push-foreign-product | claim stands |
| 1034 | 1034_drop_product_inventory_trigger.sql<br>1034_product_inventory_no_invented_stock.sql | db/1034-inventory-no-invented-stock<br>db/1034-product-inventory<br>migration/1034-product-inventory-no-invented-stock | HOLDS - 1034_product_inventory_no_invented_stock.sql |
| 1036 | 1036_insurance_debit_is_gated_by_its_own_ledger_row.sql | fix/1036-insurance-debit-gating | claim stands |
| 1037 | 1037_pos_shift_close_override.sql | cashier/1037-daily-close-override | claim stands |
| 1038 | 1038_rollback_records.sql | feat/rollback-records | claim stands |
| 1039 | 1039_pos_return_commission_credit_when_settled.sql | fix/pos-return-commission-credit | claim stands |
| 1040 | 1040_admin_default_permissions_by_level.sql | migration/1040-default-permissions-by-level<br>migration/1040-permissions-by-level-only | claim stands |
| 1041 | 1041_pos_return_debt_relief_is_the_customers.sql | fix/pos-return-commission-credit | claim stands |
| 1045 | 1045_wallet_funded_compensations.sql | wallet/1045-funded-compensations | claim stands |
| 1046 | 1046_finalize_driver_earnings_boundary.sql | fix/1046-finalize-driver-earnings-boundary<br>fix/1048-withdrawal-caps | claim stands |
| 1047 | 1047_insurance_acceptances_policy.sql | merchant/1047-insurance-acceptances-policy | claim stands |
| 1048 | 1048_withdrawal_caps.sql | fix/1048-withdrawal-caps<br>fix/1048-withdrawal-caps-v2 | claim stands |
| 1049 | 1049_anon_grants_on_public_tables.sql | sec/1049-anon-grants | claim stands |
| 1050 | 1050_scope_unresolved_token.sql | sec/1050-scope-token | claim stands |
| 1051 | 1051_revoke_client_cash_payout.sql | fix/1015-revoke-client-cash-payout | claim stands |
| 1052 | 1052_commission_topup_two_decimals.sql | fix/1052-commission-topup-two-decimals | claim stands |
| 1053 | 1053_pos_void_core_stock_and_deferred.sql | feat/pos-stock-batches<br>mig/990-pos-void-core-stock-and-deferred | claim stands |
| 1054 | 1054_pos_void_restore_ledger.sql | feat/pos-stock-batches | claim stands |
| 1055 | 1055_payout_debit_on_paid.sql | lane/1080-payout-fixture<br>lane/payout-cap-on-row<br>mig/1013-payout-debit | claim stands |
| 1056 | 1056_pos_stock_ledger_ownership.sql | feat/pos-stock-batches | claim stands |
| 1058 | 1058_exec_grant_and_write_gates.sql | chore/renumber-never-landed | claim stands |
| 1059 | 1059_admin_default_permissions_by_level_restore.sql | chore/renumber-never-landed | claim stands |
| 1060 | 1060_admin_multi_role_and_denials.sql | chore/renumber-never-landed | claim stands |
| 1061 | 1061_admin_appointment_hierarchy.sql | chore/renumber-never-landed | claim stands |
| 1062 | 1062_captain_onboarding_trust.sql | chore/renumber-never-landed | claim stands |
| 1063 | 1063_captain_expiry_and_holds.sql | chore/renumber-never-landed | claim stands |
| 1064 | 1064_incremental_pull.sql | chore/renumber-never-landed | claim stands |
| 1065 | 1065_pos_customer_balances.sql | chore/renumber-never-landed | claim stands |
| 1066 | 1066_wallet_accounting.sql | chore/renumber-never-landed | claim stands |
| 1067 | 1067_direct_payments_day_totals.sql | chore/renumber-never-landed | claim stands |
| 1068 | 1068_invite_code_referral.sql | chore/renumber-never-landed | claim stands |
| 1069 | 1069_referral_free_delivery_week_unique.sql | chore/renumber-never-landed | claim stands |
| 1070 | 1070_driver_block_reason.sql | chore/renumber-never-landed | claim stands |
| 1071 | 1071_cashier_create_shop.sql | chore/renumber-never-landed | claim stands |
| 1072 | 1072_insurance_owner_adjust.sql | chore/renumber-never-landed | claim stands |
| 1073 | 1073_delivery_recipient_contact.sql | chore/renumber-never-landed | claim stands |
| 1074 | 1074_products_category_from_merchant_type.sql | chore/renumber-never-landed | claim stands |
| 1075 | 1075_captain_open_obligations.sql | chore/renumber-never-landed | claim stands |
| 1080 | 1080_pos_sync_refuses_non_positive_lines.sql | pos/1069-lock-key-match | claim stands |
| 1081 | 1081_regions_single_root.sql | sec/1081-regions-single-root | claim stands |
| 1082 | 1082_cashier_create_shop_type_list_from_constraint.sql | cashier/1082-shop-type-list | claim stands |
| 1083 | 1083_cashier_enrol_device_for_unclaimed_shop.sql | cashier/1083-pending-device-credential | claim stands |
| 1084 | 1084_cashier_claim_local_shop.sql | cashier/1083-pending-device-credential | claim stands |
| 1088 | 1088_obligation_cash_base.sql | w886-obligation-cash-base | claim stands |
| 1092 | 1092_delivery_recipient_contact_restore.sql | db/1092-1093-carriers-v2<br>db/1092-delivery-recipient-contact-carrier | claim stands |
| 1093 | 1093_admin_default_permissions_by_level_restore.sql | db/1092-1093-carriers-v2 | claim stands |
| 1094 | 1094_public_table_select_revokes.sql | renumber/1093-select-revokes<br>renumber/1094-select-revokes | claim stands |
| 1095 | 1095_platform_settings_write_guard.sql | renumber/1094-platform-settings-guard | claim stands |
| 1096 | 1096_coupon_remittance_bases.sql | fix/1096-coupon-remittance-bases | claim stands |
| 1097 | 1097_captain_withdrawal_financial_admin.sql | fix/1097-captain-withdrawal-financial-admin | claim stands |
| 1098 | 1098_drivers_user_id_not_null.sql | fix/1098-drivers-user-id-not-null | claim stands |
| 1116 | 1116_admin_scope_guard.sql<br>1116_refusal_compensation.sql | lane/1116-refusal-compensation<br>sec/1034-admin-scope-guard | HOLDS - 1116_refusal_compensation.sql |
| 1119 | 1119_refusal_goods_return_and_redelivery.sql | lane/1119-goods-return | claim stands |
| 1120 | 1120_cancel_refund_obligation.sql<br>1120_pos_sync_payment_sum.sql | lane/1120-cancel-obligation<br>mutation/1120-weight-cases | HOLDS - 1120_pos_sync_payment_sum.sql |
| 1121 | 1121_insurance_payout_settles_obligation.sql | lane/1121-insurance-payout | claim stands |
| 1122 | 1122_handoff_deadlock_complaint_and_followup.sql | app-half-1122<br>feat/handoff-deadlock-1122<br>fix/handoff-followup-cron-schedule | claim stands |
| 1123 | 1123_pos_replay_before_eligibility.sql | mig/1123-pos-replay-before-eligibility | claim stands |
| 1124 | 1124_no_customer_return_after_handoff.sql | fix/1124-no-return-after-handoff | claim stands |
| 1127 | 1127_cancel_refund_obligation.sql | lane/1127-cancel-obligation | claim stands |
| 1128 | 1128_referral_waiver_captain_pay.sql | fix/979-referral-waiver-captain-pay | claim stands |
| 1129 | 1129_cashier_sync_debt_instrument.sql | cashier/1129-debt-instrument-recut | claim stands |
| 1131 | 1131_pos_stock_batches.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1132 | 1132_pos_stock_wrappers_and_board.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1133 | 1133_pos_stock_drop_second_writer.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1134 | 1134_pos_stock_exact_kinds.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1135 | 1135_pos_stock_availability_expiry_and_scope.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1136 | 1136_pos_stock_drop_product_inventory.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1137 | 1137_pos_void_core_stock_and_deferred.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1138 | 1138_pos_void_restore_ledger.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1139 | 1139_pos_stock_ledger_ownership.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1141 | 1141_cashier_pharmacy_merchant_type.sql | cashier/pharmacy-server-half | claim stands |
| 1142 | 1142_cashier_weight_stock_grams.sql | cashier/stock-grams | claim stands |
| 1151 | 1151_pos_sync_refuses_non_positive_lines.sql | pos/837-non-positive-lines | claim stands |
| 1154 | 1154_member_scope_guard.sql | sec/1035-member-scope-guard | claim stands |
| 1159 | 1159_refusal_debt_and_reversal.sql | w912-refusal-debt-and-reversal | claim stands |
| 1162 | 1162_pay_my_delivery_debt.sql | w912-refusal-debt-and-reversal | claim stands |
| 1163 | 1163_refusal_compensation.sql | w912-refusal-debt-and-reversal | claim stands |
| 1172 | 1172_merchant_refund_refusal_reports_failure.sql | fix/1172-merchant-refund-refusal | claim stands |
| 1173 | 1173_merchant_receipts_waived_is_not_held.sql | fix/1173-merchant-receipts-waived | claim stands |
| 1176 | 1176_cashier_refusal_clearing.sql<br>1176_pos_stock_consume_named_batch.sql | rules/section-0-thirteen-rows<br>scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | vacated on master, renumbered to 1190 (section 4); these two refs still carry 1176_pos_stock_consume_named_batch.sql |
| 1177 | 1177_pos_stock_unbatched_sale.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1179 | 1179_pos_stock_dead_raise_scratch.sql | scratch/red-1140-via-1179 | claim stands |
| 1181 | 1181_verification_reversal_reason.sql | admin/1233-admin-payout-usage | claim stands |
| 1193 | 1193_pos_stock_batches.sql | pr/1339 | file superseded by the +46 renumber - master carries 1239_pos_stock_batches.sql |
| 1194 | 1194_pos_stock_wrappers_and_board.sql | pr/1339 | file superseded by the +46 renumber - master carries 1240_pos_stock_wrappers_and_board.sql |
| 1195 | 1195_pos_stock_drop_second_writer.sql | pr/1339 | file superseded by the +46 renumber - master carries 1241_pos_stock_drop_second_writer.sql |
| 1196 | 1196_pos_stock_exact_kinds.sql | pr/1339 | file superseded by the +46 renumber - master carries 1242_pos_stock_exact_kinds.sql |
| 1197 | 1197_pos_stock_availability_expiry_and_scope.sql | pr/1339 | file superseded by the +46 renumber - master carries 1243_pos_stock_availability_expiry_and_scope.sql |
| 1198 | 1198_pos_stock_drop_product_inventory.sql | pr/1339 | file superseded by the +46 renumber - master carries 1244_pos_stock_drop_product_inventory.sql |
| 1199 | 1199_pos_void_core_stock_and_deferred.sql | pr/1339 | file superseded by the +46 renumber - master carries 1245_pos_void_core_stock_and_deferred.sql |
| 1200 | 1200_pos_void_restore_ledger.sql | pr/1339 | file superseded by the +46 renumber - master carries 1246_pos_void_restore_ledger.sql |
| 1201 | 1201_pos_stock_ledger_ownership.sql | pr/1339 | file superseded by the +46 renumber - master carries 1247_pos_stock_ledger_ownership.sql |
| 1202 | 1202_pos_stock_consume_named_batch.sql | pr/1339 | file superseded by the +46 renumber - master carries 1248_pos_stock_consume_named_batch.sql |
| 1203 | 1203_pos_stock_unbatched_sale.sql | pr/1339 | file superseded by the +46 renumber - master carries 1249_pos_stock_unbatched_sale.sql |
| 1204 | 1204_pos_stock_records_incomplete_refusal.sql | pr/1339 | file superseded by the +46 renumber - master carries 1250_pos_stock_records_incomplete_refusal.sql |
| 1205 | 1205_pos_stock_till_records_incomplete.sql | pr/1339 | file superseded by the +46 renumber - master carries 1251_pos_stock_till_records_incomplete.sql |
| 1206 | 1206_public_references_grants_revoked.sql | fix/1206-public-references-revoked | claim stands |
| 1211 | 1211_pos_stock_batches.sql | lane/1131-1139-pos-stock | claim stands |
| 1212 | 1212_pos_stock_wrappers_and_board.sql | lane/1131-1139-pos-stock | claim stands |
| 1213 | 1213_pos_stock_drop_second_writer.sql | lane/1131-1139-pos-stock | claim stands |
| 1214 | 1214_pos_stock_exact_kinds.sql | lane/1131-1139-pos-stock | claim stands |
| 1215 | 1215_pos_stock_availability_expiry_and_scope.sql | lane/1131-1139-pos-stock | claim stands |
| 1216 | 1216_pos_stock_drop_product_inventory.sql | lane/1131-1139-pos-stock | claim stands |
| 1217 | 1217_pos_void_core_stock_and_deferred.sql | lane/1131-1139-pos-stock | claim stands |
| 1218 | 1218_pos_void_restore_ledger.sql | lane/1131-1139-pos-stock | claim stands |
| 1219 | 1219_pos_stock_ledger_ownership.sql | lane/1131-1139-pos-stock | claim stands |
| 1220 | 1220_pos_stock_consume_named_batch.sql | lane/1131-1139-pos-stock | claim stands |
| 1221 | 1221_pos_stock_unbatched_sale.sql | lane/1131-1139-pos-stock | claim stands |
| 1222 | 1222_pos_stock_records_incomplete_refusal.sql | lane/1131-1139-pos-stock | claim stands |
| 1223 | 1223_pos_stock_till_records_incomplete.sql | lane/1131-1139-pos-stock | claim stands |
| 1226 | 1226_pos_sync_payment_sum.sql | cashier/1120-payment-sum | claim stands |
| 1233 | 1233_admin_payout_usage.sql | admin/1233-admin-payout-usage | claim stands |
| 1257 | 1257_money_table_client_doors_shut.sql | fix/1257-money-table-doors | claim stands |
| 1259 | 1259_cashier_keys_default_qualified.sql | ci/1259-cashier-keys-default | claim stands |
| 1261 | 1261_anon_admin_users_driver_obligations_shut.sql | ci/1261-anon-revoke | claim stands |
| 1263 | 1263_default_acl_client_writes_postcheck.sql | ci/1263-default-acl-postcheck | claim stands |
| 1267 | 1267_remittance_scan_lock_order.sql<br>1267_insurance_switch_missing_row.sql | wlock-remittance-scan-lock-order<br>pr/807<br>pr/1424<br>fix/1267-insurance-switch-missing-row | HOLDS - 1267_insurance_switch_missing_row.sql (section 5) |
| 1268 | 1268_checkout_expected_total.sql | fix/1054-checkout-expected-total | claim stands |
| 1269 | 1269_r2_image_gate_cdn_origin.sql | feature/r2-public-images<br>feature/r2-public-images-rebased | claim stands |
| 1270 | 1270_default_privileges_stop_granting_client_writes.sql | ci/1270-default-privileges | claim stands |
| 1271 | 1271_insurance_switch_missing_row.sql<br>1271_zero_amount_hold_release.sql | fix/1267-insurance-switch-missing-row<br>pr/1423<br>pr/1424 | HOLDS - 1271_zero_amount_hold_release.sql (section 5) |
| 1272 | 1272_obligation_cause_and_refund_outcome.sql | fix/1272-obligation-cause | claim stands |
| 1274 | 1274_arrival_penalty_and_door_refusal.sql | cashier/returns-window-till<br>fix/1274-arrival-penalty-and-door-refusal | claim stands |
| 1275 | 1275_admin_upsert_product_nullable_stock.sql<br>1275_merchant_penalty_collection_and_refusal_earning_type.sql | cashier/returns-window-till<br>feature/admin-upsert-nullable-stock-1275 | HOLDS - 1275_admin_upsert_product_nullable_stock.sql |
| 1276 | 1276_default_acl_anon_write_assert.sql | fix/1276-default-acl-assert | claim stands |
| 1277 | 1277_drop_msr_4arg_wrapper.sql | fix/1277-drop-msr-4arg-wrapper | claim stands |
| 1278 | 1278_pos_stock_admin_region_scope.sql | fix/1278-pos-stock-admin-region-scope<br>fix/1279-pos-stock-remaining-admin-doors<br>fix/1281-pos-customer-set-active<br>fix/1282-customer-inactive-sale-refusal | claim stands |
| 1279 | 1279_pos_stock_remaining_admin_doors.sql<br>1279_refusal_reason_code_and_merchant_charge.sql | fix/1281-pos-customer-set-active<br>fix/1282-customer-inactive-sale-refusal<br>pr/1462<br>pr/1469<br>pr/1472<br>pr/1464 | FLAGGED - exact tie, ruled 2026-12-22 09:26, neither side renumbers (section 5) |
| 1280 | 1280_refusal_reason_code_and_merchant_charge.sql | check/substitution-patches-carried | claim stands |
| 1281 | 1281_pos_customer_set_active.sql | fix/1281-pos-customer-set-active<br>fix/1282-customer-inactive-sale-refusal | claim stands |
| 1283 | 1283_pos_purge_clears_pos_sale_commissions.sql | fix/1283-pos-purge-clears-pos-sale-commissions | claim stands |
| 1284 | 1284_references_trigger_per_schema.sql | fix/1284-references-trigger-per-schema | claim stands |
| 1288 | 1288_retire_delivery_commission_pct.sql | fix/1288-retire-delivery-commission-pct | claim stands |
| 1291 | 1291_compensations_bucket_map_platform_coupon.sql | fix/1291-compensations-bucket-map-rerunnable | claim stands |
| 1292 | 1292_refusal_reason_code_and_merchant_charge.sql | fix/1280-refusal-reason-code | claim stands |
| 1295 | 1295_revoke_applier_client_table_defaults.sql | db/1295-revoke-applier-client-table-defaults | claim stands |
| 1297 | 1297_revoke_privileged_user_columns_from_authenticated.sql | security/1297-revoke-privileged-user-columns | claim stands |
| 1298 | 1298_product_selling_units_one_default_per_product.sql | db/1298-one-default-per-product | claim stands |
| 1299 | 1299_drop_product_selling_units_product_id_unit_kind_key.sql | db/1299-drop-psu-product-id-unit-kind-key | claim stands |
| 1300 | 1300_insurance_switch_off_moves_no_money_in.sql | fix/1300-insurance-switch-off | claim stands |
| 1301 | 1301_topup_amounts_must_be_numbers.sql | fix/1301-topup-amounts-must-be-numbers | claim stands |
| 1302 | 1302_admin_tables_owner_only_writes.sql | security/1302-admin-tables-owner-only-writes | claim stands |
| 1303 | 1303_admin_region_scope_and_promotion.sql | proof/1303f-forward-rollback<br>security/1303-admin-region-scope-and-promotion<br>security/1303h-strip-helper-and-control | claim stands |
| 1305 | 1305_appointment_gate_stops_auditing.sql | security/1305-appointment-gate-audit | claim stands |
| 1306 | 1306_drop_product_selling_units_unit_kind_check.sql | db/1306-drop-narrow-unit-kind-check | claim stands |
| 1308 | 1308_applied_below_high_water_record.sql | keeper/applier-gap-fill-1308 | claim stands |
| 1309 | 1309_sequence_update_default_revoke.sql | keeper/applier-gap-fill-1308 | claim stands |
| 1310 | 1310_merchant_inventory_page.sql | feat/merchant-stock-search | claim stands |
| 1313 | 1313_public_default_acl_client_writes.sql | keeper/applier-gap-fill-1308 | claim stands |
| 1315 | 1315_money_rpcs_reject_nan_and_infinity.sql | security/1315-money-rpcs-reject-nan | claim stands |
| 1316 | 1316_carried_shortfall_not_payable_by_handoff.sql | fix/1316-carried-shortfall-not-payable-by-handoff<br>mutant/1316-guard-never-fires | claim stands |
| 1321 | 1321_driver_code_refuses_carried_shortfall.sql | fix/1321-driver-code-refuses-carried-shortfall | claim stands |
| 1325 | 1325_dispute_cannot_write_off_a_carry.sql | fix/1325-dispute-cannot-write-off-a-carry<br>fix/reopen-records-only-a-closure | claim stands |
| 1332 | 1332_reopen_records_only_a_closure.sql | fix/1325-dispute-cannot-write-off-a-carry<br>fix/reopen-records-only-a-closure | claim stands |
| 1333 | 1333_lock_order_obligation_before_queue.sql | fix/1333-race-harness-identifies-loser<br>lane/1333-lock-order-obligation-before-queue | claim stands |
| 1340 | 1340_merchant_inventory_page.sql | lane/1340-merchant-inventory-page<br>merchant/1340-inventory-page | claim stands |
| 1342 | 1342_insurance_guard_zero_rows.sql | fix/1342-insurance-guard-zero-rows | claim stands |
| 1344 | 1344_null_comparison_guard.sql<br>1344_refusal_debt_and_reversal.sql | fix/null-comparison-guard<br>lane/1344-refusal-reason-model<br>lane/1345-pay-delivery-debt-recut<br>money/1351-chain-proof<br>money/1351-chain-proof-r2<br>money/1370-refund-credited-remainder | HOLDS - 1344_refusal_debt_and_reversal.sql |
| 1345 | 1345_carried_shortfall_and_closure_attribution.sql<br>1345_pay_my_delivery_debt.sql | fix/money-path-carriers<br>lane/1344-refusal-reason-model<br>lane/1345-pay-delivery-debt-recut<br>money/1351-chain-proof-r2<br>money/1370-refund-credited-remainder | HOLDS - 1345_carried_shortfall_and_closure_attribution.sql |
| 1346 | 1346_create_topup_request_rejects_nan_and_infinity.sql<br>1346_selling_units_leftover_unit_kind_check_drop.sql | db/1346-selling-units-check-drop<br>fix/money-path-carriers | HOLDS - 1346_create_topup_request_rejects_nan_and_infinity.sql |
| 1347 | 1347_confirm_handoff_lock_order_and_carried_shortfall.sql<br>1347_wallet_accounting.sql | fix/money-path-carriers<br>lane/1347-carry-mutant-proof<br>lane/1347-confirm-handoff-lock-order | HOLDS - 1347_wallet_accounting.sql |
| 1348 | 1348_references_trigger_client_surface.sql | fix/money-path-carriers | claim stands |
| 1349 | 1349_cashier_refusal_clearing.sql | fix/money-path-carriers | claim stands |
| 1350 | 1350_merchant_penalty_appeal_and_waiver.sql | lane/1350-merchant-penalty-appeal | claim stands |
| 1351 | 1351_refusal_collection_required_and_fee_held.sql | lane/1345-pay-delivery-debt-recut<br>money/1351-chain-proof<br>money/1351-chain-proof-r2<br>money/1370-refund-credited-remainder | claim stands |
| 1357 | 1357_users_guard_client_branch_without_subject.sql | security/1357-users-role-guard | claim stands |
| 1360 | 1360_work_request_why_text.sql | ui/area-admin-fourth-option<br>ui/area-admin-fourth-option-v2 | claim stands |
| 1362 | 1362_new_product_starts_untracked.sql | 1362-new-product-untracked | claim stands |
| 1370 | 1370_order_refund_credited_counts_remainders.sql | lane/1345-pay-delivery-debt-recut<br>money/1351-chain-proof-r2<br>money/1370-refund-credited-remainder | claim stands |
| 1416 | 1416_pharmacies_public_comment_attribution.sql | db/1416-pharmacies-public-comment-attribution | claim stands, cannot land as numbered - it is below the current high-water; it needs a recut above 1425 or it never runs on production |
| 1417 | 1417_orders_debt_block_takes_the_users_row.sql | db/1417-orders-debt-block | superseded - recut as 1426 on muse/recut-2105-debt-lock-1426; this number stays spent and the branch is not to be shipped |
| 1418 | 1418_wallet_lock_takes_the_account_row.sql | pr/2106 | withdrawn - the PR was closed unmerged; the v6 patch is held, not pushed |
| 1420 | 1420_merchants_table_read_closed_and_three_helper_revokes.sql | db/1420-merchants-read-closed | claim stands, cannot land as numbered - below the current high-water; needs a recut above 1425 |
| 1426 | 1426_orders_debt_block_takes_the_users_row.sql | muse/recut-2105-debt-lock-1426 | claim stands - the recut of 1417 above the high-water |
| 1427 | 1427_pharmacy_shop_type_server_gate.sql | muse/1427-pharmacy-shop-type-server-gate | claim stands |
| 1428 | 1428_carried_shortfall_message_ar.sql | muse/1428-carried-shortfall-message-ar | claim stands |
| 1429 | 1429_settlement_topup_doors_reject_unrounded_amount.sql | muse/settlement-topup-doors-reject | claim stands |
| 1430 | 1430_admin_direct_topup_rejects_unrounded_amount.sql | muse/admin-direct-topup-reject | claim stands |
| 1431 | 1431_ramadan_mode_platform_settings.sql | muse/ramadan-admin-settings-1431 | claim stands |
| 1435 | 1435_amount_scale_refusal_and_typmod.sql | fix/1435-amount-scale | claim stands |
| 1438 | 1438_create_order_invalid_delivery_location.sql | fix/1438-invalid-delivery-location | claim stands |
| 1424 | 1424_authority_reads_verified_region.sql | db/1424-authority-reads-verified-region<br>db/1424-authority-reads-verified-region-v2 | claim stands - one number, one file: -v2 is the re-cut of the first pass, whose PR (#2201) is closed, and both are held for v4. Nothing merged. | MEASURED 2026-12-26: production carries admin_lookup_wallet_holder(uuid) at md5 4f841dc9eb6b5dfef28ccb3d887c8ac5 length 1446 and wallet_adjust(uuid,numeric,text) at md5 3596fb8d38a5e95687653e82297fa67c length 2479 - exactly the md5s the v4 pins held - so those pins were production's bodies and the tree cannot reproduce them. That is why the target list is 21 and not 23.

## 3. ALLOCATED, no file on any ref (1)

| # | lane | allocated | subject |
|---|---|---|---|
| 1371 | money lane | 2026-12-11 14:09 | `captain_confirm_remittance_qr` zero-settlement fix. No file on any pushed ref. |

## 3b. ISSUED, NOT ON ANY REF - the held patches (read from main, not from the tree)

This is the class that collided on 2026-12-19. A lane can hold a number and a written patch in its own
/downloads without pushing: no ref carries it, no scan of this repository can see it, and the number is
allocated all the same. **Before every allocation the keeper reads this list back from main. It is not
derivable from the tree, and this section is the record that it was asked for.**

| # | lane | allocated | subject | state |
|---|---|---|---|---|
| 1422 | DB keeper | 2026-12-23 10:05 EET | `1422_is_admin_execute_revoked_again.sql` - restores 880's revoke of authenticated EXECUTE on `public.is_admin(uuid)`, plus `supabase/tests/1422_acl_drift_880.sql` as the drift detector | LANDED on master with #2118 at `2dfef7f90` (`1422_is_admin_execute_revoked_again.sql`) |

1422 is no longer a claim: it landed with #2118 at `2dfef7f90`, and the row above is kept here as its record
rather than as an allocation. 1423 is no longer a claim either: it landed with #2239 at `c869451e`, and its row
has moved to section 1. 1433 is no longer a claim either: it landed with #2265, and its row has moved to section 1.
The next free number is 1435, and nothing on the tree or on any ref carries it - the tree's highest number is 1434,
which this cut spent, so 1435 is the first number above it. That is the rule this section exists to enforce: a
number is spent by the ref that carries the file, not by the paragraph that allocates it.

**1408 graduated at 2026-12-19 22:12** - the money chain lane pushed
`1408_fulfillment_change_cannot_strand_a_basket.sql` on `db/fulfillment-change-guard` - and **1369 graduated at
2026-12-20 00:52**, pushed on `fix/1369-label-ar-normalise`. Both are claims in section 2 now; the numbers did
not change.

**1407 graduated out of this section at 2026-12-19 22:00.** The pharmacy lane pushed it:
`1407_pharmacies_public_directory.sql` now sits on `db/pharmacies-public-directory`, so it is a claim in
section 2 rather than a held patch. The row moved; nothing about the number changed.

The window that produced the collision, stated plainly because it will produce another one: 1406 was issued
to the keeper at 21:30 and its patch sat in /downloads until the write path pushed it as #2007 around 21:40.
For those ten minutes 1406 was exactly the kind of number this section exists for, and the keeper did not ask.

## 4. VACATED (3)

| # | vacated | why |
|---|---|---|
| 1341 | 2026-12-11 13:39 | released by main (13:39:12: "1341 is released - vacate the row."); its subject split into the label_ar data migration (1369) and the bundle-piece check drop (1346). No file ever existed on any ref. |
| 1368 | 2026-12-11 13:51 | vacated as a migration number: `supabase/tests/1368_shelf_qty_guard_refuses_a_privileged_writer_test.sql` already held it. The refund-helper fix moved to 1370. |
| 1176 | dd84afaa1 | vacated on master: the cashier refusal clearing migration was renamed off 1176 to 1190. The only other claims are two scratch harness refs carrying `1176_pos_stock_consume_named_batch.sql`; scratch refs hold nothing. Not available for reuse without main's word. |

## 4b. APPLIED FILES EDITED IN PLACE - named exceptions (R17)

An applied file is never edited; a delivered version is superseded, never swapped. R17 carries one closed
exception - a credential, or a personal identifier that should not be public - and this table is its record:
what was edited, when, what changed, why it was allowed, and what it leaves behind.

| file | edit | when | what it changed | why it was allowed | what it leaves behind |
|---|---|---|---|---|---|
| `supabase/migrations/749_settlement_fix.sql` | named exception, R17 | 2026-12-19, commit e010aa263 via #2005 | real WhatsApp message ids removed from comments; 13 insertions, 11 deletions, 0 non-comment lines changed; shipped behaviour unchanged | the alternative was reverting and re-emitting the bodies in a new migration, which re-publishes real message ids in a public repository | one real wamid remains in `v_r1` because it is passed to `replace()` and becomes the installed prosrc; removing it would change what 749 ships. Any body-identity pin over a 749 function must be measured on the chain build - production and the tree differ by comments, and that difference is not drift |

The registry answer for 749, read from production in the 09:00 session of 2026-12-20, and the sentence a reader
will misread: **the absence of a DIFFERS verdict is not evidence that the file matches what ran.** It is evidence
that production recorded nothing to compare against, and only one of those two facts is reassuring. The row kept
no statement text - `statements IS NULL`, zero statements, no digest and no length to compare. So `tool/apply_migration.py
--verify` has nothing to compare the file against, `verdict_for` cannot return DIFFERS for this row, and no entry
goes into `supabase/migrations/VERIFY_EXCEPTIONS.txt`: a disagreement cannot arise from a row that kept nothing.
That is a statement about the registry, not about the database. The edit did change the body the chain installs,
and no pin over a 749 function exists to see it, so the residue sentence in the table stands - anyone comparing
production's 749 bodies to the tree will see a difference that is not drift.

One line for a reader who finds 55 or 56 quoted anywhere else: if either was counting something other than
tree files at or below the high-water with no registry row, that definition was never written down, and a figure
whose definition is not written down is not quotable.

## 5. Collisions, resolved by main's rule of 2026-12-19 21:39

The rule, in his words: "The number goes to the branch that is still open and being worked. A branch that is
dead, superseded or abandoned renumbers above the current top or dies, and I do not care which as long as the
ledger says. Where both are live, the one closer to master keeps the number and the other renumbers."

The total, printed once so that a reader does not have to add three sections: **18 collisions**, in three
parts - **13** resolved by the rule in this section (1002, 1016, 1034, 1116, 1120, 1267, 1271, 1275, 1279, 1344,
1345, 1346, 1347), **3** that master already holds under a different name in 5b (1286, 1314, 1354), and **2** in
5c (1406, 1407, both landed since). The checker's own two categories, which is how a run of it reports, are 14
unmerged duplicates and 3 re-claimed; the extra one in its 14 is 1176, which this ledger already resolves in
section 4 (vacated on master, only two scratch refs claim it) and which is therefore counted there rather than
here.

**Correction, printed because a list whose job is completeness should say when it was not.** v239 printed 10 in
this section and 15 in total. Three collisions were missing - 1267, 1271 and 1279 - and every file behind them
is dated 2026-12-09, eleven days before that cut, so they were not new when they appeared here: they were never
seen. The scan behind v239 ran on a clone that fetched heads only, and `refs/pull/*` is 2011 of the 4020 refs
the checker reads; without them it counts 11 instead of 14. The number depended on how the clone was made rather
than on the repository. The fetch is fixed in the scan and the reason is written into it, and it is recorded
here so that a reader does not read 13 as a regression that appeared overnight.

How each limb was measured, so the rule can be checked rather than believed: liveness and deadness by branch
name (scratch/, attic/ hold nothing) and by whether a later re-cut of the same file exists; closeness to master
by `git rev-list --count origin/master..<ref>`, taking the best ref for each file. A renumbered file takes its
new number from the keeper above 1411 when its lane asks - no number is handed out by a row in this table.

**1002** - HOLDS: `1002_region_scoped_admin_everywhere.sql` on `mig/1002-region-scoped-admin` (3 commits ahead of master).
  - RENUMBERS or dies: `1002_pos_numeric_and_pull_widening.sql` on `pos/1002-scratch` - scratch branch, holds nothing.

**1016** - HOLDS: `1016_user_region_write_path.sql` on `fix/wallet-checkout-rollout-flag` (3 commits ahead of master).
  - RENUMBERS or dies: `1016_wallet_checkout_rollout_flag.sql` on `fix/wallet-checkout-rollout-flag, fix/wallet-flag-clean-base` - 3 commits ahead.
  - **RULED BY MAIN 21:52: the tie rule stands where it landed.** He is not reopening a number on a
    coin-flip, and each of these has a file behind it on the ref it was given to.

**1034** - HOLDS: `1034_product_inventory_no_invented_stock.sql` on `db/1034-inventory-no-invented-stock, migration/1034-product-inventory-no-invented-stock` (1 commit ahead of master).
  - RENUMBERS or dies: `1034_drop_product_inventory_trigger.sql` on `db/1034-product-inventory` - 3 commits ahead.

**1116** - HOLDS: `1116_refusal_compensation.sql` on `lane/1116-refusal-compensation` (1 commit ahead of master).
  - RENUMBERS or dies: `1116_admin_scope_guard.sql` on `sec/1034-admin-scope-guard` - 8 commits ahead.

**1120** - HOLDS: `1120_pos_sync_payment_sum.sql` on `mutation/1120-weight-cases` (3 commits ahead of master).
  - RENUMBERS or dies: `1120_cancel_refund_obligation.sql` on `lane/1120-cancel-obligation` - 4 commits ahead.
  - **RULED BY MAIN 21:52: the tie rule stands where it landed.** He is not reopening a number on a
    coin-flip, and each of these has a file behind it on the ref it was given to.

**1267** - HOLDS: `1267_insurance_switch_missing_row.sql` on `pr/1424`. The entry used to name `fix/1267-insurance-switch-missing-row` as a second carrier; that branch carries `1271_insurance_switch_missing_row.sql`, a different file at a different number, and the name is dropped rather than left to mislead.
  - RENUMBERS or dies: `1267_remittance_scan_lock_order.sql` on `pr/807, wlock-remittance-scan-lock-order` - 37 commits ahead, and pushed an hour before the other file.

**1271** - HOLDS: `1271_zero_amount_hold_release.sql` on `pr/1424` (4 commits ahead of master).
  - RENUMBERS or dies: `1271_insurance_switch_missing_row.sql` on `pr/1423, fix/1267-insurance-switch-missing-row` - 6 commits ahead. The same lane that holds 1267 holds this one, so the two rows are one lane's numbering to clean up together.

**1279** - **FLAGGED FOR MAIN: EXACT TIE, and neither side has landed.** `1279_pos_stock_remaining_admin_doors.sql` on `fix/1279-pos-stock-remaining-admin-doors, fix/1281-pos-customer-set-active, fix/1282-customer-inactive-sale-refusal, pr/1462, pr/1469, pr/1472` and `1279_refusal_reason_code_and_merchant_charge.sql` on `pr/1464` are both 1 commit ahead of master and both live. His rule of 21:39 breaks ties by closeness to master, and this one has no closer side, so it needs his word rather than mine. **RULED BY MAIN 2026-12-22 09:26: it stays flagged and neither side renumbers yet.** A tie is not a collision
until one of the two merges, and renumbering a live branch that might never land is work spent on a guess; what
protects the number at the moment it matters is the merge-time refusal, which is already the design. This row is
re-checked at every cut and must say which branch moved - if both are still 1 commit ahead, this section says so
rather than letting the row age into a fact.

**1275** - HOLDS: `1275_admin_upsert_product_nullable_stock.sql` on `feature/admin-upsert-nullable-stock-1275` (4 commits ahead of master).
  - RENUMBERS or dies: `1275_merchant_penalty_collection_and_refusal_earning_type.sql` on `cashier/returns-window-till` - 9 commits ahead.

**1344** - HOLDS: `1344_refusal_debt_and_reversal.sql` on `lane/1344-refusal-reason-model, lane/1345-pay-delivery-debt-recut, money/1351-chain-proof, money/1351-chain-proof-r2 +1 more` (8 commits ahead of master).
  - RENUMBERS or dies: `1344_null_comparison_guard.sql` on `fix/null-comparison-guard` - 4 commits ahead.
  - **FLAGGED FOR MAIN: NEAR-TIE.** the loser is within one commit of the winner, both live.
  - **RULED BY MAIN 21:57. The chain does not get split, and leaving 1344 with `fix/null-comparison-guard` would split it exactly as the other three would have. `1344_refusal_debt_and_reversal.sql` keeps 1344; `1344_null_comparison_guard.sql` renumbers above 1409 the next time it needs a number.**

**1345** - HOLDS: `1345_carried_shortfall_and_closure_attribution.sql` on `fix/money-path-carriers` (6 commits ahead of master).
  - RENUMBERS or dies: `1345_pay_my_delivery_debt.sql` on `lane/1344-refusal-reason-model, lane/1345-pay-delivery-debt-recut, money/1351-chain-proof-r2, money/1370-refund-credited-remainder` - 13 commits ahead.

**1346** - HOLDS: `1346_create_topup_request_rejects_nan_and_infinity.sql` on `fix/money-path-carriers` (6 commits ahead of master).
  - RENUMBERS or dies: `1346_selling_units_leftover_unit_kind_check_drop.sql` on `db/1346-selling-units-check-drop` - 3 commits ahead.
  - **FLAGGED FOR MAIN: NEAR-TIE.** the loser is within one commit of the winner, both live.
  - **RULED BY MAIN 21:52. The selling-units drop has no subject left: production dropped the leftover `unit_kind_check` in 1403, verified on production at 21:34 with two rolled-back probes (`bundle` and `weight` both insert now). The number goes to the topup subject the money chain is carrying, and `1346_selling_units_leftover_unit_kind_check_drop.sql` RETIRES rather than renumbering.**

**1347** - HOLDS: `1347_wallet_accounting.sql` on `fix/money-path-carriers` (6 commits ahead of master).
  - RENUMBERS or dies: `1347_confirm_handoff_lock_order_and_carried_shortfall.sql` on `lane/1347-carry-mutant-proof, lane/1347-confirm-handoff-lock-order` - 7 commits ahead.
  - **RULED BY MAIN 21:52: the tie rule stands where it landed.** He is not reopening a number on a
    coin-flip, and each of these has a file behind it on the ref it was given to.

### 5b. Three numbers master already holds under a different name

Not unmerged collisions: master carries a file at that number and another ref claims the number with a
different file. "Do not renumber anything already on master" settles them.

- **1286** - master `1286_carried_shortfall_not_payable_by_code.sql`; `1286_references_trigger_per_schema.sql` on `attic/1286-references-trigger-first-cut` RETIRES or renumbers above the tree's top at the moment of the renumber - the command in THE LINE prints it, and the next free is not written down here.
- **1314** - master `1314_revoke_driver_application_documents_ready.sql`; `1314_identity_only_captain_documents.sql` on `captain/1314-identity-only-documents` RETIRES or renumbers above the tree's top at the moment of the renumber - the command in THE LINE prints it, and the next free is not written down here.
- **1354** - master `1354_grace_starts_at_zero.sql`; `1354_identity_only_captain_documents.sql` on `captain/1354-identity-only-documents` RETIRES or renumbers above the tree's top at the moment of the renumber - the command in THE LINE prints it, and the next free is not written down here.
- **One file, two numbers, ruled 2026-12-19 21:52: master keeps its file at both 1314 and 1354.** The captain
  lane carries the same document under two numbers; main ruled it is that lane's to clean up when it next
  touches the file, and not worth a renumber tonight.

### 5c. 1406 / 1407 - resolved 2026-12-19 21:46, and how it happened

The pharmacy lane allocated 1406 at 20:06 for a `pharmacies_public` migration and held the patch unpushed.
The keeper allocated 1406 at 21:30 for the WhatsApp revoke, read the tree, found no pushed ref above 1405, and
was right about the tree and wrong about the allocation. **1406 stays with the keeper (pushed as #2007); the
pharmacy migration takes 1407; next free is 1408.** The rule that settles it is main's of 21:46: the number
already pushed keeps it, and the held patch moves. The durable fix is section 3b: the held-patch list is read
from main before every allocation, because no scan of this repository can see it.

**Both sides of 5c have landed since:** 1406 as `bb892d3ae` (2026-12-20, and applied to production by hand the
same afternoon) and 1407 as `4fce174ae` (2026-12-20 16:39). The collision is closed, not open.

**THE NEXT FREE NUMBER IS NOT WRITTEN DOWN HERE.** It is printed by ``python3 tool/check_migration_numbers.py --next-free origin/master``, and it is deliberately not a
literal in this file: v242 wrote "1412" one merge before 1412 landed, and a lane that reads a stale literal
writes a number that already exists and is refused only after doing the work. A document cannot hold a number
that changes on every merge. The rule the command serves, stated once: the next free number is the highest of
the tree's top, production's high-water and every pushed claim, plus one. Until 2026-12-23 `--next-free` read
`origin/master` alone and could not see a number claimed on an unmerged branch - on 2026-12-22 it printed 1413
while `origin/pr/915` carried `1413_finalize_driver_earnings_revoke.sql` and `origin/pr/1655` carried
`1414_admin_region_scope_and_promotion.sql`, which is the difference between a command and the rule it stands
for. It now reads every ref in the clone and names which of the rule's three inputs decided the answer.
Production's high-water it can only take when it is passed with `--production-high-water`, because that figure
is a read of the registry rather than anything git holds, and its output says when it was not counted.
1409 is claimed by nobody and stays clear; 1410 is claimed on `db/1410-sequence-defaults`
and open as PR #2064; 1411 landed as `3b8c45ecc` on 2026-12-22. Main's holding order of 21:57 ("keep 1409 and up
clear until I say otherwise") was spent by the allocations that followed it - 1410 and 1411 - so this ledger
records the numbers as they stand rather than promising a block: a lane that asks waits for his word, and no row
in this table hands out a number.

### 5d. Main's four decisions, 2026-12-19 21:52, and what is still open

1. **1346 goes to the money chain**, not to the selling-units drop, on the measurement in section 5: production
   dropped the leftover `unit_kind_check` in 1403, verified at 21:34 with two rolled-back probes.
2. **1016, 1120, 1347 stand as the tie rule landed them.** Not reopened.
3. **The money chain is not split.** It keeps 1345, 1346 and 1347, which is the outcome the per-number rule
   would have reached by fragmenting the lane, without fragmenting it.
4. **1314 and 1354 stay with master's file**; the captain lane cleans its own file up.

**1369 IS UNBLOCKED, ruled 2026-12-19 21:57, and it is urgent.** Its sequencing condition was "after 1346 lands",
where 1346 was the bundle-piece check drop; that drop retires because production dropped the leftover
`unit_kind_check` in 1403. The narrow check was the only thing stopping a `bundle` row from existing, and main
verified tonight that a bundle inserts now - so the hole 1369 closes, a blank `label_ar` walking past
`uq_product_selling_units_bundle_piece`'s `label_ar IS NULL` predicate, went from theoretical to reachable on
the same afternoon the guard came off. 1369 is the next thing the keeper builds, not a row without a file.

5. **1344 stays with the money chain**, ruled 2026-12-19 21:57: leaving it with `fix/null-comparison-guard` would
   split the chain exactly as the other three would have. `1344_refusal_debt_and_reversal.sql` keeps 1344 and
   `1344_null_comparison_guard.sql` renumbers above 1409 when it next needs a number. The row above records the
   rule's outcome; this line records that main overruled it, and why.

## 6. Proof: allocations carried by the transcript, not by the tree

- **1341 VACATED** - main, 2026-12-11 13:39:12: "**1341 is released - vacate the row.**" Cut as v227.
- **1368 ALLOCATED, then VACATED** - main, 2026-12-11 13:38:07: "**1368 goes to the `_order_refund_credited` fix**",
  confirmed 13:38:34. Vacated 13:51 on the test-file collision; the fix moved to 1370. Cut as v228.
- **1369 ALLOCATED** - main, 2026-12-11 13:39:12: "**So: allocate 1369 to that label_ar data migration, and I want
  it owned by you rather than by the merchant lane.**" No file on any pushed ref.
- **1370** - the 1368 subject, renumbered 13:51; `1370_order_refund_credited_counts_remainders.sql` on three refs.
- **1371 ALLOCATED** - main asked at 14:07:00 for the next free after 1370; the keeper answered 1371 and cut v229
  at 14:09. No file since.
- **1406 ALLOCATED** - main, 2026-12-19 21:30. Patch handed over 21:34:43 and pushed by the write path as #2007;
  the file on `origin/security/revoke-anon-whatsapp-otp` is byte-identical to the one delivered
  (sha256 e1c66dc1e50e7508d66ad2e29c7c42ec7a8ce59968a794f14e3916fa2091de6a).
- **1407 ALLOCATED** - the pharmacy lane, 2026-12-19 20:06 as 1406, renumbered to 1407 by main at 21:46.

Dating check, so that "no number was issued during the stop" is a proof and not an assumption: the newest
commit touching a file at or above 1291 on any of the 1963 refs is 2026-12-11 13:53:22 +0200 (1370). No number at
or above 1291 has a commit dated after 2026-12-11 14:12 on any ref. The one allocation after the stop, 1407,
has no commit at all: it is a held patch, which is exactly why section 3b exists.

## 7. What this ledger does not carry, and what reads it

- A number held as an unpushed patch is only in this file because main said so. Section 3b is that list and
  nothing else on disk corroborates it.
- The checkers that read the old format died with the 2026-12-14 reset. Rewritten against this format
  (v231 and later): `check_ledger_state.py` and `check_duplicate_migration_numbers.py`. They are held by the
  keeper and are not in the repository yet; they read sections 1-5 by their headings, so a new section must not
  rename those. Each was proven to fire on a seeded fault before it was trusted: wrong landed filename, deleted
  row, unbacked claim, allocation that has since acquired a file, vacated number present on master, and a
  collision missing from section 5.
- Production is read here exactly where a line says so, and every such line carries its date: the 2026-12-21
  09:00 session's read of the registry (721 rows, that day's high-water) behind THE LINE, and the 2026-12-20 09:41 read
  of the 749 row behind section 4b. Nothing else in this file asserts what production carries; the 2026-12-11 13:50 read
  of 1290 is history.
- A row in section 2 is a claim read from a ref. It is not evidence that a person allocated the number, and it
  is not evidence the branch is open: liveness is measured only where section 5 needed it.

## 8. A NUMBER IS SPENT BY WHOEVER LANDS FIRST - ruled 2026-12-20 10:50

Main's rule, in his words: "A migration number is allocated at cut time, immediately before the push, never at
branch creation, and any branch whose number is at or below the registry high-water is renumbered as part of its
merge-up rather than discovered by the applier."

The measurement that forced it is the one in THE LINE: of the 181 numbers section 2 claims, 180 are at or below
the production high-water of that day. They were numbered while 1405 was still ahead of them, and the number was spent
by someone else before they were pushed. A number allocated at branch creation is not a reservation; it is a
claim that expires. It is the migration equivalent of a stale base: under strict protection a stale base does
not delay a pull request, it hides it, and under a monotonic registry a stale number does not delay a migration,
it voids it.

What this changes in practice, for every lane: cut the number when the patch is ready to push, not when the
branch is opened; and when merging up, renumber anything at or below the registry's high-water as part of that
merge-up, rather than letting the applier discover it by refusing or skipping the file.

Program view, grouped by lane, from section 2: the count of distinct numbers the lane holds at or below 1434 and
the highest of them. The family is the first path segment of the ref as section 2 lists it, so a lane that pushes
under more than one prefix appears more than once - grouped rather than enumerated, as main asked on 2026-12-20
10:50. `pr` is not a family: a `pr/NNNN` ref is a pull request pulled into a local ref, a namespace rather than a
lane's name, so those numbers are counted on their own line under the table instead of being folded into a family
that does not exist. Every figure in this table and under it is re-derived from section 2's rows by the checker,
not carried from the cut that first printed it.

| lane family | numbers at or below 1434 | highest it holds |
|---|---|---|
| `fix` | 59 | 1349 |
| `lane` | 27 | 1370 |
| `chore` | 18 | 1075 |
| `db` | 12 | 1424 |
| `scratch` | 12 | 1179 |
| `cashier` | 10 | 1275 |
| `feat` | 8 | 1310 |
| `mig` | 6 | 1123 |
| `muse` | 6 | 1431 |
| `sec` | 6 | 1154 |
| `security` | 6 | 1357 |
| `pos` | 5 | 1151 |
| `ci` | 4 | 1270 |
| `money` | 4 | 1370 |
| `wallet` | 4 | 1045 |
| `keeper` | 3 | 1313 |
| `merchant` | 3 | 1340 |
| `w912-refusal-debt-and-reversal` | 3 | 1163 |
| `admin` | 2 | 1233 |
| `feature` | 2 | 1275 |
| `migration` | 2 | 1040 |
| `renumber` | 2 | 1095 |
| `1004` | 1 | 1004 |
| `1362-new-product-untracked` | 1 | 1362 |
| `app-half-1122` | 1 | 1122 |
| `check` | 1 | 1280 |
| `mutant` | 1 | 1316 |
| `mutation` | 1 | 1120 |
| `proof` | 1 | 1303 |
| `rules` | 1 | 1176 |
| `ui` | 1 | 1360 |
| `w886-obligation-cash-base` | 1 | 1088 |
| `wlock-remittance-scan-lock-order` | 1 | 1267 |

**Total: 202 distinct numbers across 33 lane families - 215 lane-number pairs**, because a number claimed by more
than one family is counted once under each - every one of them at or below 1434. **A further 14 numbers are
claimed only on `pr/` refs** (the `pr/` rows of section 2, counted by the lane view): they are real claims and they are in the total, but no lane is behind them, so
they appear here rather than in a family. The claims above the mark are 1435 and 1438: everything below them, including 1424 and 1426 through 1431, is at or below the 1434 mark now. v239 printed a distinct total and left
the family column to be added up; they are two different questions and both are printed here. This table said 180
across 32 families and 206 pairs for several cuts after section 2 had moved past it, and named 1410 as the only
claim above the mark when there were two - the checker found all three on its first run, which is the argument for
deriving a table rather than remembering it.


## 9. RETIRED ROWS - asserted, then withdrawn (3)

A row is retired when it asserts a file that nobody can produce. Retiring is not deleting: the row keeps its
number, its filename, the ref it was claimed on, the date it was withdrawn and the condition for its return, so
that a reader can see the history and the checker stops failing every run for a reason no run can fix. A future
row that turns out to assert a file nobody can produce gets the same treatment - retired with a reason, never
deleted silently.

| # | file | ref it was claimed on | retired | why | returns if |
|---|---|---|---|---|---|
| 1312 | 1312_admin_promote_named_arguments.sql | security/1303-admin-region-scope-and-promotion | 2026-12-22 | added in 011865774 on this ref, withdrawn in 6aa837ae3 because its pre-image pinned a body 534 renamed away; no tip carries it | whoever produces the file puts the row back in section 2 with the ref that carries it |
| 55 | the below-mark unrecorded count, no file | none - a figure, not a claim on a number | 2026-12-22 | measured at high-water 877 against the 2026-12-07 tree; that tree is gone and the figure is not adjudicable retroactively | a future measurement of the same quantity, stated with its date, high-water and ref. Section 10 carries today's: 37 tree files at or below 1406 with no registry row |
| 56 | the below-mark unrecorded count, no file | none - a figure, not a claim on a number | 2026-12-22 | the second of the two remembered figures, retired for the same reason as 55 | as above |

**The number itself is not freed by this.** 1312 is still spent - the rule is that a number is allocated by a
person and spent by whoever lands first, and a retirement withdraws a claim, not an allocation. Nothing may be
numbered 1312 without main's word.

## 10. BELOW-MARK NUMBERS WITH NO REGISTRY ROW - the object-presence pass (40 numbers)

The question 55 and 56 argued about, answered by measurement rather than by choosing between two remembered
figures. Measured on 2026-12-23 against origin/master `92b077b43` (tree top 1419, production high-water of that day); the counts at or below the mark are unchanged by 1419 landing above it.

**THE POPULATION, STATED, because v242 stated it twice and called both of them 542.** At that head
`supabase/migrations` holds **564** `.sql` files. **559** of them carry a number at or below 1434 across **558**
distinct numbers - the extra file is 424, which has two, `424a_hardening_acl_and_helpers.sql` and
`424b_prod_backports.sql`. Excluding `000_baseline.sql`, which carries number 000 and is the baseline rather than a
migration, that is **558 files over 557 distinct numbers**, and that is the population every count below uses.
The object-presence scan read **557** files, because its filename pattern is digits followed by an underscore and
so skips 424a and 424b while keeping the baseline: a third number, true of a third set. A reader who needs one of
these figures needs the sentence that says which set it is over.

**THE POPULATION.** The 43 numbers a 2026-12-06 production read found as repo files in 700-917 with no registry
row: 721, 788, 790, 791, 794, 796, 797, 798, 803, 830, 835, 837, 840, 851, 854, 855, 856, 858, 860, 861, 863,
864, 865, 872, 873, 874, 875, 876, 879, 880 (applied 2026-12-07 15:55Z - see below), 885, 887, 892, 894, 896, 898, 900, 903, 905, 907, 909, 910, 917.
Three of them are already accounted for by content and are not in this table: 875 is an explicit renumber to 878,
and 837 and 856 are carry-forwards to 881 and 984. That leaves the 40 below.

**A ROW THAT CITES THE DATABASE CARRIES THE DATE IT WAS READ, AND 880 IS THE REASON.** The list above is a
snapshot of 2026-12-06, not a statement about today, and 880 is the row that proves the difference: it appears
there as a repo file with no registry row, and it applied to production on **2026-12-07 at 15:55Z, once**, which
its own prestate table's `captured_at` carries - `apply_id` is a uuid identifying the apply cycle, not a
time. On 2026-12-23 a reader took the line at face value,
concluded 880 was not in effect on that database, and built a correct-looking explanation on top of it before
the row was checked against the registry. The line is dated, not wrong, and it stays in the list - deleting it
from a dated snapshot would make the snapshot lie about itself. What changes is the rule: a row here that states
something read from the database says **when** it was read, and a row whose subject has since changed says so
inline as 880 now does. No other row in this file was re-read to write this note, and this note is an amendment
to v256 rather than a re-cut: it adds a date and a marker, and it re-derives nothing.

**THE METHOD.** pglast over every migration file at or below the high-water, extracting created objects as keys -
function with its input argument types, table, view, policy, trigger, index, constraint, type, sequence - plus a
comment-stripped text pass for CREATE statements that exist only inside DO blocks as dynamic SQL, which the AST
cannot see. Then, for each number, is every object it creates also created by another file? Every row bucketed
ABSENT was then hand-checked by grepping the whole tree for a CREATE of each of its object names.

**A DEFECT IN THIS PASS, DECLARED.** The first run counted a function's RETURNS TABLE columns as arguments,
because pglast reports them as parameters: 854's two RPCs were keyed as fourteen-argument functions when the file
defines them with none and one, and a production check read both as absent. The keys are input parameters only
now. The ABSENT bucket itself is unaffected - it rests on the name-based hand check, which never looked at
argument lists - but every object count below is the corrected one, and the first run's counts are not quotable.

**THE BUCKETS.** 14 PRESENT, 11 PARTIAL, 11 ABSENT, 4 NO CREATED OBJECT. PRESENT means every object the number
creates is also created by another file; PARTIAL means some are; ABSENT means none is, so the only file in the
repo carrying that work is a number that had no registry row; NO CREATED OBJECT means the file's content is
ALTERs, grants or DO blocks and object creation cannot attribute it either way.

**WHAT PRODUCTION SAYS, read-only on bttnlkmwhorjamzemwda on 2026-12-22 in one lease.** For the nine numbers
read - 721, 788, 854, 855, 861, 885, 894, 898, 917 - every object is present AND `supabase_migrations` carries a
registry row for the number. So none of the nine is a dead label and none is a hole: they are applied, their work
is in production, and there is nothing to retire and nothing to deliver. The 2026-12-06 list no longer describes
production for them; they drained in the sixteen days since. Three of the eleven ABSENT rows were not read -
864, 880 and 892 - because their content is grants and their objects are their own scaffolding, so object
presence would not have settled them; they need the grant statements read, not the objects.

**THE DERIVED FIGURE THAT REPLACES 55 AND 56.** HISTORY, at the 1406 mark of 2026-12-22: tree files numbered at or below it with no registry row: **37**.
Registry rows with no tree file: **215**. The identity that reconciles the two directions, and the form to check
it in one step, printed at both marks because it was previously asserted at one and justified with the other.
At the **1406** mark, measured 2026-12-22 against `a2ea6f919`: **721 - 215 = 506 = 543 - 37**, with the tree carrying
543 files over 542 distinct numbers (424 has two files) and the two intersections agreeing at 506. At the **1434** mark,
measured 2027-01-02: production carries **736** rows and the tree carries **558** files over **557** distinct numbers at
or below it, both re-derived at this cut - the tree half by ``git ls-tree -r --name-only HEAD supabase/migrations/ | sed 's#.*/##' | grep -E '^[0-9]' | awk -F_ '{ n = $1; sub(/[^0-9].*$/, "", n); if (n + 0 <= 1434) print n + 0 }' | sort -n | uniq | wc -l``, which prints the distinct count and prints one more when the `sort -n | uniq` is dropped for the file count, and the registry half by counting `supabase_migrations.schema_migrations` on `bttnlkmwhorjamzemwda` at the 2027-01-02 09:00 EET read - so the left side is **736 - 215 = 521**, with one qualification that belongs in the sentence: **the 215 is a 1406-mark
figure carried**, not re-measured at 1434, and it cannot be assumed to still hold - the fifteen migrations applied since that
read are in the tree now, so any of them that had a registry row and no file has left that count. No session has
re-measured it. **The right side is owed** - no session has measured how many tree files at or below 1434 have no registry
row - so the identity is printed with its carried figure named rather than presented as measured at this mark. The
1422-mark reading this replaces, taken 2026-12-26, is kept in this file's history rather than restated here. Take the baseline out and the same identity gives 38 instead of 37, which is
the whole reason the population is stated above.
The 542 form is where the residual one appears, and it is 424's second file, not an error. Measured 2026-12-22
against a2ea6f919, at that day's high-water.

| # | file | objects | elsewhere | only here | bucket | production, read 2026-12-22 |
|---|---|---|---|---|---|---|
| 721 | `721_products_category_from_merchant_type.sql` | 3 | 0 | 3 | ABSENT | applied - every object present, registry row |
| 788 | `788_delivery_recipient_contact.sql` | 7 | 0 | 7 | ABSENT | applied - every object present, registry row |
| 790 | `790_captain_onboarding_trust.sql` | 62 | 9 | 53 | PARTIAL | not read this pass |
| 791 | `791_captain_expiry_and_holds.sql` | 28 | 9 | 19 | PARTIAL | not read this pass |
| 794 | `794_receiver_resolver_role_gate.sql` | 1 | 1 | 0 | PRESENT | not read this pass |
| 796 | `796_cashier_create_shop.sql` | 2 | 2 | 0 | PRESENT | not read this pass |
| 797 | `797_users_insert_guard.sql` | 3 | 3 | 0 | PRESENT | not read this pass |
| 798 | `798_audit_tail.sql` | 8 | 6 | 2 | PARTIAL | not read this pass |
| 803 | `803_exec_grant_and_write_gates.sql` | 34 | 30 | 4 | PARTIAL | not read this pass |
| 830 | `830_settlement_sweep_exclude_merchant_owed.sql` | 2 | 2 | 0 | PRESENT | not read this pass |
| 835 | `835_resolve_merchant_shop_lock.sql` | 1 | 1 | 0 | PRESENT | not read this pass |
| 840 | `840_search_path_hardening.sql` | 0 | 0 | 0 | NO CREATED OBJECT | not read - grant/measurement only |
| 851 | `851_wallet_accounting.sql` | 11 | 11 | 0 | PRESENT | not read this pass |
| 854 | `854_captain_open_obligations.sql` | 5 | 0 | 5 | ABSENT | applied - every object present, registry row |
| 855 | `855_insurance_owner_adjust.sql` | 16 | 0 | 16 | ABSENT | applied - every object present, registry row |
| 858 | `858_cashier_pull_available_only.sql` | 2 | 2 | 0 | PRESENT | not read this pass |
| 860 | `860_admin_region_assignments_scope_default_self.sql` | 0 | 0 | 0 | NO CREATED OBJECT | not read - grant/measurement only |
| 861 | `861_driver_block_reason.sql` | 3 | 0 | 3 | ABSENT | applied - every object present, registry row |
| 863 | `863_driver_documents_bucket.sql` | 8 | 8 | 0 | PRESENT | not read this pass |
| 864 | `864_postgis_view_grants.sql` | 1 | 0 | 1 | ABSENT | not read - grant/measurement only |
| 865 | `865_incremental_pull.sql` | 6 | 2 | 4 | PARTIAL | not read this pass |
| 872 | `872_id_card_approval_grants_badge.sql` | 2 | 2 | 0 | PRESENT | not read this pass |
| 873 | `873_id_verification_customer_only.sql` | 2 | 2 | 0 | PRESENT | not read this pass |
| 874 | `874_work_request_region_fail_closed.sql` | 2 | 2 | 0 | PRESENT | not read this pass |
| 876 | `876_admin_multi_role_and_denials.sql` | 26 | 2 | 24 | PARTIAL | not read this pass |
| 879 | `879_driver_obligations_code_hidden.sql` | 2 | 2 | 0 | PRESENT | not read this pass |
| 880 | `880_acl_tightening.sql` | 1 | 0 | 1 | ABSENT | not read - grant/measurement only |
| 885 | `885_admin_appointment_hierarchy.sql` | 6 | 0 | 6 | ABSENT | applied - every object present, registry row |
| 887 | `887_admin_review_withdrawal_region.sql` | 4 | 2 | 2 | PARTIAL | not read this pass |
| 892 | `892_service_reviews_public_grants.sql` | 4 | 0 | 4 | ABSENT | not read - grant/measurement only |
| 894 | `894_handoff_settlement.sql` | 3 | 0 | 3 | ABSENT | applied - every object present, registry row |
| 896 | `896_delivery_code_settlement.sql` | 4 | 2 | 2 | PARTIAL | not read this pass |
| 898 | `898_products_updated_at_trigger.sql` | 3 | 0 | 3 | ABSENT | applied - every object present, registry row |
| 900 | `900_incremental_pull_cursor_cap.sql` | 2 | 2 | 0 | PRESENT | not read this pass |
| 903 | `903_incremental_pull_one_snapshot.sql` | 2 | 2 | 0 | PRESENT | not read this pass |
| 905 | `905_cashier_guard_revoke_parity.sql` | 0 | 0 | 0 | NO CREATED OBJECT | not read - grant/measurement only |
| 907 | `907_insurance_reassign_ledger_and_release.sql` | 17 | 13 | 4 | PARTIAL | not read this pass |
| 909 | `909_direct_handoff_follows_order.sql` | 0 | 0 | 0 | NO CREATED OBJECT | not read - grant/measurement only |
| 910 | `910_704_repair_align_prod.sql` | 18 | 14 | 4 | PARTIAL | not read this pass |
| 917 | `917_appointment_right_revoke_version.sql` | 2 | 1 | 1 | PARTIAL | applied - every object present, registry row |

**WHAT THIS TABLE IS NOT.** It is not a statement that production lacks anything. The nine rows that were read
came back applied with rows; the rest were not read in this pass, and a number with no registry row can still
have had its work applied by hand, which is exactly how the 851/906/1236 premise went wrong. The table says what
the tree carries and, where it was read, what production carries.

**AND 1413 LANDED UNDER THIS FILE WHILE IT WAS BEING CUT.** #915 merged at `61b7c80b8` at 13:23, minutes after
v248 was cut against `fb95088c`, and the checker run against the new head named the whole consequence in one pass -
section 1 short by one, the 1413 row in the wrong section, THE LINE's list short, the file count short - with no
help from a reader. That is the file's own justification, written by the file.

**THIRTEEN NUMBERS THE TABLE WAS SILENT ABOUT, FOUND BY THE CHECKER RATHER THAN BY A READER.** `pr/1339` carries
`1193_pos_stock_batches.sql` through `1205_pos_stock_till_records_incomplete.sql`, and master carries the same
thirteen filenames at 1239 to 1252 - the +46 renumber that landed. Nothing is broken: those numbers were spent by
a renumber whose files are in production. What was wrong is that this table, which exists so a lane can see whether
a number is taken before taking it, did not say so, and the collision checker would have refused a new file at 1193
while this document called it free. They are section 2 rows now, each marked with the number master carries the same
file at. The checker found them on its first run against every ref rather than against master alone, which is the
whole argument for it in one line.

**THE THREE NUMBERS THAT PARAGRAPH NAMES: 851, 906 AND 1236.** It points at them and nothing else in this
document records them, so they are recorded here. None of the three carries a row in `supabase_migrations` on
production, read 2026-12-22 09:53 EET on `bttnlkmwhorjamzemwda` at that day's high-water, and none of them needs one.

- **851** `851_wallet_accounting.sql`, on master since 2026-12-05. It creates six objects - `my_wallet_summary`,
  `my_day_movement`, `account_wallet_balances`, `account_day_totals`, `_wallet_resolve_account` and
  `_pay_shop_cancel_compensation` - and `1390_wallet_accounting.sql` creates all six again, which its own header
  states as the point of the file: "the wallet bucket tags, carried from 851". 1390 is the carrier and is
  applied, so 851's label is dead and 851's work is not. Applying 851 would duplicate 1390.
- **906** `906_references_trigger_client_surface.sql`, on master since 2026-12-06, is where the 119 came from,
  and its own header says what the 119 was measured on: "CI job 145936333980, a database built by applying every
  migration". It was never a production figure. Production holds three relations, and the twelve tuples 1412
  allows are on those three.
- **1236** `1236_references_trigger_client_surface.sql`, on master since 2026-12-09, says in its first line that
  it is 906 carried forward, and it was renumbered from 1210. The sweep reached production through
  `1287_references_trigger_per_schema.sql` and then `1392_references_trigger_client_surface.sql`; 1236 is a third
  copy of a sweep that has already run, at a number below the high-water that can never apply as numbered.

What a reader should take from it: grepping `schema_migrations` for these three and finding nothing has found a
fact, not a hole. They are dead labels, not dead work. None is renumbered, because renumbering would land a fourth
copy of something already delivered; and none is retired, because section 9 retires a claim that was asserted and
then withdrawn, which is a different thing from a file on master whose content arrived under a later number. 906 is
pinned here rather than in the table above because that table's population is the 2026-12-06 read of 700-917, which
returned 43 numbers and did not include 906; 1236 is above that read's ceiling.
