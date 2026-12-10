# Decision register

Why things are the way they are. Written for the person who asks in six days.

Rules for this file:

- Newest first. An entry is dated when the fact became true, and once it is in the file it is never edited. A later entry that changes it says, by date, which entry it supersedes and why. A register that gets rewritten reads as settled and hides how it got there, which is the thing a register exists to prevent.
- Every entry has a date, the decision in one line, who decided, and what it rests on.
- An entry rebuilt from the deciding team's chat history, not written when the decision was made, is marked RECONSTRUCTED. Treat it as a summary, not an original.
- No secrets, keys, message ids, or quotes of the owner's private messages. No production figures of any kind either: no row counts, balances, revenue, order volumes or aggregates over the owner's data, not even as totals. Say what a number established, or give a range, never the number. This repository is public. Cite a source by PR, file or ADR.

Times are Cairo time (EET), 2026.

---

## 10 Dec. The settlement approvals rest on his word by his own rule, and the excess rule is his - the record is what is wrong, not the rule
- **The claim, and where it lives.** Section 5 of the settlement design, in a lane's local workspace and not in this repository, presents Q-1 to Q-6 as answered by the owner at named times on 4 and 5 December, and v12 as approved by him at 01:35 on 5 December. `supabase/migrations/749_settlement_fix.sql`, merged on master, carries the same attribution in its own header: lines 7-9 date v12 to an owner approval at 01:35 and v11 to 00:47, and seven comment lines record the section 4q-versus-4n excess rule as an owner decision at 01:21 (9, 110, 165, 2171, 2276, 2362, 3022).
- **What is traceable to him in words, on the settlement questions.** A voice note at 3 Dec 00:48:51 sets the delivery-confirmation window at two hours and a wallet grace of twelve hours, which is the substance of Q-1 and Q-2. A voice note at 4 Dec 16:06:33 records a verbal approval whose scope it does not name.
- **The approvals: asked for twice, never given in words, then read off a screen.** No message of his exists in WhatsApp, email or Slack between 4 Dec 21:26:53 and 5 Dec 08:50:32, and 00:47, 01:21 and 01:35 all fall inside it. What is in that window is the assistant side: at 21:03 it told him the design was approved in his name and asked him to confirm the three hours and the twelve hours, at 22:17 it asked him to reply with the numbers, and at 5 Dec 00:58:28 it recorded that v11 and 676 had been approved by a "You:" line on Zizo's site that it could not match to any message of his, and asked him for a word so it could record them. On 10 Dec at 19:22 he ruled that everything written in that thread is him, so a "You:" line in it is a message of his: the approvals of v11, 676 and v12 rest on his word by his own rule, with no citation. That is a different fact from "attributed to nobody", and this entry is where the difference is kept.
- **The excess rule is his, with a citation, and the code's date for it is wrong.** At 9 Dec 01:32:32 he set the rule: when the insurance wallet is on, the merchant is told his insurance does not cover the order, told the amount, and told there is no other delivery option in the zone for him, and that is the merchant carrying the excess. At 01:34:31 he confirmed the wallet is closed by default, that nothing is sent and no responsibility moves until he enables it, and at 01:40:49 the assistant reported that the path orders actually take - captain QR confirmation - skips that switch and charges the merchant the difference while the wallet is closed, which is recorded as its own defect. The rule 749 installs is therefore his. What 749 gets wrong is the time: it dates the decision 01:21 EET on 5 December, and his words are at 01:32:32 EET on 9 December, four days and eleven minutes later, at a moment when no message of his exists. The correction is the timestamp, not the rule.
- **What this does not establish.** That every one of Q-1 to Q-6 is his. Several are consistent with things he said and the approvals stand by his 19:22 rule, but a reader still cannot tell from either document which line is a citation, which is his word under that rule, and which is the team's. Q-3, Q-4 and Q-6 remain without a citation of his.
- **The correction goes forward, once.** 749 is applied and merged, so its header stays as the record of what was believed at the time; the next migration that touches settlement carries the corrected attribution in its own header. Editing the header of an applied migration would make a file say something the database did not run. This entry is the only version of that rule.
- **Decided by:** the decision team, on the reading that a claim which overstates its source is struck rather than added to, and on the owner's 10 Dec 19:22 ruling that the thread is him.
- **Rests on:** the message census over WhatsApp, email and Slack in the observation record; his messages at 9 Dec 01:32:32 and 01:34:31 and the assistant-side messages at 4 Dec 21:03, 4 Dec 22:17, 5 Dec 00:58:28 and 9 Dec 01:40:49; the two voice notes above by date and time; the owner's 10 Dec 19:22 ruling; `supabase/migrations/749_settlement_fix.sql` lines 7-9 and the seven lines listed above; and the Muse lane's report that the 5 Dec 00:40-01:40 thread window could not be read.

## 10 Dec 09:00. The decision team decides the work, not only the governance around it
- **Decision:** product behaviour, UX and design implementation, engineering approach, migration and sequencing calls, priorities, ship order, and how a conflict between two of the owner's own rules resolves inside the scope those rules cover are decided by the decision team and reported as decided. They are not proposed and approved. Before this entry the team settled governance and passed those calls up.
- **What the message says, and what it does not.** His instruction at 09:00 on 2026-12-10 was that the team be strong and free and able to take real decisions. That is the whole of the widening, and it is what this entry cites him for. The boundary below is not his sentence: it is the team's reading of his standing rules, which already name the things that stay his, and it is marked that way rather than attributed to a message that does not draw it.
- **What it does not widen, as the team reads his standing rules:** money, publishing a build, Google Play, his accounts, and anything that changes what he asked for stay his, and reach him through Main.
- **Decided by:** the owner, 2026-12-10 09:00 EET.
- **Owner verification:** Main confirmed the message `37e408ce43aa` on 10 Dec 2026, checked against the owner's own conversation. The message id itself is not in this file: the register forbids message ids in a public repository, so the entry carries a fingerprint of the id instead, and the gate compares the fingerprint a pull request cites against this line.

---

---

## 9 Dec 20:45. A debt nobody can see is a row: the merchant's 20 gets a collection path, and a refusal stops being booked as a trip
- **Decision:** the 20 EGP arrival penalty stays a debt on the merchant in `merchant_penalties`, outstanding until insurance exists - that shape is right, and no insurance balance is invented here to debit. What was missing is any path that could ever collect it, so a debt nobody can see was a row rather than a debt. Added: a partial index on the outstanding state, a view (`merchant_penalties_outstanding`) that lists what is still owed with the merchant's name and how long it has waited, and one admin door (`admin_settle_merchant_penalty`) that settles a named penalty and records who settled it and when. The wallet debit behind that door refuses with `INSURANCE_NOT_LIVE` until insurance is live and names the view and the door in the refusal. The collection path must exist before insurance is switched on, not after it.
- **Same message, second decision:** a refusal fee is not a trip. `driver_earnings.type` gains `refusal_fee`, and every place that groups by type is taught what it is in the same change - `get_driver_earnings_summary` (total and count, plus its own `refusal_fees` line and an honest `trip_count`), `driver_dashboard_stats` (today and week, where both refusal branches now count - the platform-borne one had never appeared in a captain's today total), and the captain's earnings label in the app.
- **Decided by:** Main, 9 Dec 20:45 EET, on the 1274 lane's report of where the four money decisions stood in code.
- **Rests on:** `merchant_penalties` as 1274 writes it (an outstanding state, the captain/platform split, no client grants), the absence of any view, index or admin RPC over it in the tree at `6da9e531`, and the trip counts in `get_driver_earnings_summary` and `driver_dashboard_stats` that read `driver_earnings.type`.
- **Implementation:** migration 1275 with its rollback and pgTAP file, on top of 1274.
- **Supersedes, in one respect:** the 15:44 entry (open as PR 1609 when this was written) says nothing in the tree moves a penalty to collected or waived and that the gap closes when the insurance switch goes on. 1275 is the collection path, and the order is the other way round: the path exists before insurance is switched on, so that switching it on is not the first time the debt is reachable. Everything else in that entry stands.

---

## 9 Dec 20:04. A new table is client-readable the moment it exists, and nobody decided that
- **Decision:** the applier's own table defaults grant `SELECT` to `authenticated` on every table it creates in `public` and in `storage`. They were written by `000_baseline.sql` and nothing has taken them back. A table created today is readable by a signed-in user unless the migration that creates it remembers to enable row level security, so the only thing between a new table and customer data is whether somebody remembered. This is recorded as a gap, not as a rule: no ADR, register entry or owner message makes it a choice, and none is claimed here.
- **The fix in flight, and what it does not cover:** PR 1570 adds a detector that names every client-granting default and a guard that refuses to create a table under one; PR 1571 revokes the applier's own table default, stacked on 1570. Neither is merged as this is written. After them, `postgres`'s SEQUENCE and FUNCTION defaults still grant to a client role and are visible only through the wider detector, and `supabase_admin`'s defaults in `public`, `graphql` and `graphql_public` cannot be revoked by anything this repository can reach - 1294's header measures that wall rather than assuming it.
- **Who made it:** nobody. The defaults came in with the baseline and survived a hardening pass that named the wrong role: 906 revoked with `current_user` and asserted the result against `current_user`, and an assertion filtered that way cannot see a default held by another role, so it reported a clean database while the rows it was meant to remove were still there. The gap was measured on 2026-12-09 and this entry records the state rather than attributing a choice to anyone.
- **Rests on:** the `ALTER DEFAULT PRIVILEGES` block in `supabase/migrations/000_baseline.sql`, "The default-ACL census, measured on production 2026-12-09" in `docs/MIGRATION_NUMBERS.md`, the headers of `1294_table_default_acl_guard.sql` and `1295_revoke_applier_client_table_defaults.sql` (both on their branches, neither on master), and PR 1570 / PR 1571.

---

---

## 9 Dec 18:23. A merchant with two active shops sees the older one, and that is a gap, not a rule
- **Decision:** `public.get_my_merchant_profile()` orders the caller's shops active first, then oldest, then id. That makes the row it returns deterministic. It does not make it a decision about what a merchant with more than one ACTIVE shop should see: the older one wins, the merchant cannot choose, and the app has no surface to reach the other. Recorded as a known gap. Whoever builds shop switching replaces this ordering, and `supabase/tests/1290_my_merchant_profile_active_shop_test.sql` section 3 asserts the current behaviour so the change has to say what it replaced.
- **What it fixed:** the previous body ordered by `created_at` alone with no status filter, so an owner whose suspended shop was the older one opened the merchant app into a closed shop - every time, not sometimes. 449's suite passed only because its two shops share one `created_at`.
- **Who made it:** the money chain lane, in commit `1d301191c`, which is what this entry can show: the ordering is stated in the migration header and asserted in section 3 of the test. No record of a separate decision about the two-active-shops gap was found when this was checked, so the entry records the behaviour and the gap rather than attributing a choice to someone who did not make one.
- **Rests on:** `supabase/migrations/1290_my_merchant_profile_active_shop.sql`, section 3 of `supabase/tests/1290_my_merchant_profile_active_shop_test.sql`, the rollback's postcheck, and the 449 body it replaces (prosrc md5 `fe66200c4aaf34bbb88dc6bd1a8ccbb1`).
- **Two corrections made before this entry landed, recorded rather than quietly dropped.** It was first dated 20:20, a time that had not arrived when it was written; it is dated here to 18:23, the time of the commit that added it. And it first rested on a "witness red at head `acaaa547`" without saying where that red lived: it is
in the `pgTAP RLS negative tests` job at that head, which concluded failure at line 99 of that
revision, with the chain 476 migrations deep and 449's body still live. The `Test` run at that head
concluded `cancelled` and is evidence of nothing either way.
- **And the first version of that second correction was itself wrong.** It said no CI run observed the red, having read a `cancelled` `Test` run and inferred from it, when this file runs in the pgTAP job and not in `Test`. A correction that is itself wrong is worse than the original, because it reads as considered and nobody re-checks it. Both versions are recorded rather than only the right one.

## 9 Dec 17:01. Production runs 1285, so master carries 1285: the ledger is the authority, not the tree
- **Decision:** production's migration ledger is the record of what ran, and it holds 1285 with a name and a digest of its statements. The file at that number lives only on `feat/1285-compensations-bucket-map`, so it merges at 1285 rather than being re-cut above the high-water. A number production has applied and master cannot explain leaves the tree unable to rebuild production, and leaves every later reader comparing two records that disagree.
- **Why not a re-cut above the high-water:** a renumbered file differs from what ran by construction - 1291 differs in its pre-image and in how it adds the constraints - so it records what should have run rather than what did. That is the same defect as an owner-approval label with no message behind it. It also spends a production money apply to fix a filing problem, and leaves two numbers for one change permanently.
- **What the merge must be:** the exact blob production ran, unedited. A defect found in review is fixed forward at a number above the high-water; an applied number is a historical fact and is never edited or renumbered. Before the merge the ledger's own record decides: `tool/apply_migration.py` stores a name and `md5(statements[1])` per version, so the recorded pair is compared against the branch blob. If they differ, the branch is corrected to match what production recorded, and it still lands at 1285.
- **Decided by:** decision team, 10 Dec 2026. No owner message is behind it and none is claimed: this is a ledger and sequencing call, not money, publishing, Play or his accounts.
- **Rests on:** the production registry read (high-water 1285, with its name and digest), `tool/apply_migration.py` (the recorded name and digest, and the refusal when a file's checksum does not match), PR 1479 (1285 at the branch blob) and PR 1513 (1291, superseded by this entry).

---

## 8 Dec 22:58. The remittance window stays 2 hours, and the extension stays the merchant's
- **Decision:** the captain's deadline to remit cash to the merchant is 2 hours from collection, and the merchant may extend it by agreement in 1-hour steps. The 3-hour window and the automatic 30-minute extension in ADR-170 Rule 1 were a team decision, not his.
- **Decided by:** the owner, asked directly on 8 Dec and answering at 22:58. Recorded by the decision team.
- **Rests on:** his own rule of 2-3 Dec, cited in ADR-170's 8 Dec correction (`docs/adr/ADR-170.md:7`) and in Rule 1 (`:19`), which now reads 2 hours and a 1-hour extension by merchant agreement; and the running code rather than the ADR: 749 on master sets 2 hours at both legs (3734 and 3749 for the order leg, 3813 and 3828 for the ride leg) and no migration on master sets 3.
- **Cost if wrong:** a captain's account pauses two hours after collection when it should have had three, on a path where the pause stops him taking orders. That is not hypothetical: 1209 was built to make it 3 hours, then reverted and withdrawn inside PR 1353, which closed unmerged on 8 Dec. The number was moved by the team and moved back because someone read his 22:58 message, not because a review caught it.

## 7 Dec 18:03. After delivery and the QR code there is no return in the app; returns are support-only
- **Decision:** once the customer has the order and has given the QR code, the customer app offers no return at all. A return from that point is a support exception handled by talking to the shop, not a screen.
- **Scope:** the return a customer starts from the app after delivery. This entry decides that path and no other surface.
- **Decided by:** the owner, by voice, delivered through Main. Not a team decision, and a later reader should be able to tell the two apart.
- **Rests on:** the app's only customer refund entry point is the refund request, which is post-delivery by construction; and delivery is marked separately from the QR being given, so the boundary is the QR having been given or the order being delivered, not the word delivered alone.
- **Cost if wrong:** a customer who is owed goods back has no route in the app, and the route becomes a phone call the shop can refuse.

## 7 Dec 10:44. Returns do not go in until the two worst defects are fixed. Not ship-then-fix
- **Decision:** both defects are closed before returns ships at all. Fixing after release was considered and refused.
- **The two, named separately:** (1) a return booked as debt forgiveness instead of cash back, where a payment that found no open sale stayed unallocated and a later return against a sale was recorded as debt relief while the customer's cash sat as credit. (2) the insurance refund debit, where the platform credits the customer part of the invoice and debits the merchant's insurance the whole of it, and the debit runs before a ledger insert that can drop on conflict, so two concurrent calls double-debit against one ledger row.
- **Decided by:** the owner, approving the batch of open items at 10:44. Recorded by the decision team.
- **Rests on:** the two defects as found in the return and refund paths, and his refusal of ship-then-fix.
- **Cost if wrong:** returns ships paying the wrong pocket, or refusing a refund that is owed, on a money surface with no undo.

## 7 Dec 00:20. CI runs every test under supabase/tests by discovery. This supersedes the 5 Dec rule
- **Decision:** `ci.yml` runs every `.sql` file under `supabase/tests` because the file exists. A new test needs no CI entry. The 5 Dec rule in the standing-rules entry ("a test not named in `ci.yml` does not run") is superseded: it was true on 5 Dec, when the workflow carried a hand-written `files=(` array, and it stopped being true when master moved to discovery. The 5 Dec entry is left as written, because that is what the rule was then.
- **What discovery skips:** two directories, `supabase/tests/quarantine/*` and `supabase/tests/vendor/*`, so a test placed in either does not run. Then the step's own exclusion list, one entry per line as `<path>|<reason>`, with `EXCLUSION_CEILING` as a hard cap and a reason enforced for every line. Then the quarantine list, for files that run on purpose and still fail for a known reason, with `QUARANTINE_CEILING` pinned to its line count.
- **Guard added in the same commit:** `ci.yml` enumerates the tests from `git ls-files -- supabase/tests`, not from the run list, so a file outside every bucket can be seen at all, and fails when one is in none of: run, excluded with a reason, `quarantine/`, `vendor/`. Both skipped directories are pinned by name rather than by count, because replacing the single file in `quarantine/` keeps a count the same and changes which test runs nowhere. A check that starts from the buckets cannot fail; a ceiling that discovery can walk around is not a ceiling.
- **Why the distinction matters:** a file in `quarantine/` is not running and is not in the exclusion list either, so a reader who only checks the lists will think it runs. It does not.
- **Decided by:** decision team, checked in the file rather than assumed.
- **Rests on:** `.github/workflows/ci.yml` at master d23145d, the step "Run every SQL test under supabase/tests", whose discovery line is `find supabase/tests -name '*.sql' -not -path 'supabase/tests/vendor/*' -not -path 'supabase/tests/quarantine/*'`. A rule about CI that is not read from `ci.yml` is a rule that goes stale silently.

## 7 Dec 00:19. Refunds settle in cash, not into the wallet
- **Decision:** a refund goes back as cash through the existing refund request: the request is approved, the admin marks it paid in cash, and no wallet credit is written. Keeping wallet credits for refunds was considered and rejected, because it leaves a balance behind a hidden page, which is the failure the wallet entry exists to prevent.
- **Three conditions, the first two not negotiable:**
  1. **Existing balances stay spendable.** The credit gate refuses increases only; debits and spending keep working. A customer holding a balance today can spend it tomorrow. A close-out that freezes a balance is theft with a migration number.
  2. **The flag does not ship until the cash path works end to end:** request, approval, admin marks paid in cash, and the customer sees it settled.
  3. **The app shows the amount as owed, in words, wherever a refund is pending.** A block that says nothing is worse than a block that names its surface.
- **Supersedes:** the refund paragraph of the 6 Dec 17:00 entry. That paragraph said a refund had no non-wallet destination and left the choice open; this entry closes it.
- **Decided by:** Main, 7 Dec 00:19, on the decision team's recommendation.
- **Rests on:** payment is cash only (the owner's rule), so what a customer is owed is cash; and every refund path today settles by crediting the wallet (`admin_review_refund`, the cancel refund in `_finalize_order_cancel`, the cashier cancel), so with the gate on a legitimate refund would error.

## 6 Dec 17:00. The cutover is ordered: credits stop, then a locked count, then the flag
- **Decision:** the order is fixed and nothing reorders it.
  1. **Gate at the write, not the screen.** `public.wallets` has one guard trigger for every balance change, `wallets_ledger_guard` calling `public._wallet_ledger_guard()` (migration 410). The gate is one rule there: a balance increase is refused while a new switch, `customer_wallet_credits` in `platform_features` (migration 853), is off. One rule covers every writer that exists or is added later: `_wallet_credit`, both `wallet_topup` variants, the funding-request approvals, and `admin_direct_topup`. A gate written into each function is the wrong shape: that list is longer than it looks and it grows.
  2. The new key ships **on**, so deploying the gate changes nothing. The cutover is the flip, and `set_platform_feature` is owner-only, so the flip is the owner's action.
  3. **Flip and count in one transaction, holding the table, and read the count only after the lock.** The transaction sets `READ COMMITTED` explicitly, then `LOCK TABLE public.wallets IN EXCLUSIVE MODE`, then flips the switch, then reads the count. The order is the whole point: a count read before the lock describes a table nobody had locked, and under `REPEATABLE READ` a snapshot taken before the lock describes it too. EXCLUSIVE blocks every writer, so a credit that already passed the gate makes the lock wait and then lands inside the count; once the lock is held no new credit can start. That count is the cutoff.
  4. Record the result here with the date and the time it was read: whether it was zero, not the figures behind it.
  5. Ship the flag only if step 4 recorded zero. If it is not zero, stop there and take it to Main before anything else moves.
- **Supersedes:** the "re-run at cutover" line of the 6 Dec 16:38 entry. That line asked for a count at cutover without ordering it against the last credit or the flag.
- **Where this stands in code, 7 Dec 01:00:** steps 1 and 2 do not exist yet. `platform_features` holds one key, `insurance`; `_platform_feature_holdings` has one arm, for insurance; `_wallet_ledger_guard` checks only the ledger-write flag. A credit can land at any moment today, which is why the flag must not ship before the gate is live and a count has been recorded after it.
- **Decided by:** decision team, on review findings. Main confirmed the locked flip and the count.

## 6 Dec 16:38. Wallet balances at cutover: settled, count zero
- **Decision:** the customer wallet is retired before launch and accepts no new customer credits once the credit gate is off (order in the 6 Dec 17:00 entry). No wallet table changes until this entry was settled. The treatment: no customer holds money in the retired wallet at cutover, and any balance that exists is test data.
- **Count, read live from production on 6 Dec at 16:38 EET:** every customer wallet row on production held exactly zero. Read by the lane that can read production, reported by Main. The figures are not written here, by this file's own rule: what the count established is that nothing was owed to anyone, and that is what the entry needs. The condition is met, so the decision stands as written.
- **What this rests on: the count.** The count of nonzero customer wallet balances on production must be zero, and it is the reason for this decision. A closed trial does not settle it, because even a trial can hold a balance. The trial is context only: Main states the platform has only run a closed family trial, and that was not verified.
- **If the count is not zero:** this is no wording problem. It means real people are owed real money by a wallet that is about to stop accepting credits. It goes to Main at once, and nothing about the wallet tables changes until those people are dealt with.
- **Cost if wrong:** owed money that nobody notices. That is why the count is the gate.
- **Decided by:** Main, from facts already known. Recorded by the decision team. The owner was not asked.

## 6 Dec 15:53. Low-stock lead time default
- **Decision:** a shopkeeper gets a visible default of 3 days of cover before he sets his own. It is shown in his settings, labelled as the default, and editable. Not silent.
- **Decided by:** decision team (فريق القرار الحر).
- **Rests on:** a silent number is a rule he never agreed to and cannot find when an alert looks wrong. If the owner names a different figure, his figure replaces 3 by a new entry. Memory was not checked for an owner figure at the time.
- **Cost if wrong:** too short misses stockouts, too long makes alerts noise. One number to edit, no data change.

## 6 Dec 15:53. Customer wallet removed from the customer app
- **Decision:** ship behind a flag, no migration window. Hide the customer wallet pages and the wallet option in checkout. Keep the wallet tables and RPCs. Dropping tables is a separate later decision.
- **Decided by:** decision team.
- **Rests on:** production was read on 6 Dec and showed nothing owed, so there is no balance to move. Payment is cash only. Old app builds keep working because the server side stays.
- **Cost if wrong:** flipping the flag restores it.

## 6 Dec 15:53. Supabase access token for the money migrations
- **Decision:** the owner supplies it, because it is his account. If he does not supply a usable one, the money migration queue waits. No workaround.
- **Decided by:** decision team, agreeing with Main's position.
- **Rests on:** the vault lists an entry for a Supabase token, but its validity and scope for production were not checked. Applying money migrations on a credential nobody holds cannot be audited.
- **Cost if wrong:** waiting costs time only.

## 6 Dec 13:38. Citation gate (PR 929) review changes. RECONSTRUCTED
- **Decision:** the baseline comparison reads key sets, not totals. The gate accepts both citation forms the policy allows (a message id with a time, or `record <uuid>` with a time). The corrections document holds locators and classifications only, with no interpretation of private messages. The checker has an adversarial test file, run before the scan in CI.
- **Decided by:** Main, on the review findings. Implemented by the decision team.
- **Rests on:** review of PR 929 at head ef71ad1e. A count cannot see a substitution. A gate stricter than its policy gets worked around. A record id says where a private message lives, and interpretation hands over its meaning.
- **Outcome:** CI green on head 2e091dc2.

## 6 Dec 13:15. Citation check rebuilt on current master as PR 929. RECONSTRUCTED
- **Decision:** PR 894 was closed and the work reopened as PR 929 from a fresh branch on current master. The corrections file carries no message ids, no timestamps tied to quotes, and no paraphrase of the owner's words.
- **Decided by:** Main.
- **Rests on:** the repository is public, so a branch is as public as master. A force-push leaves old commits reachable through the PR history, so the branch was recreated. The first head was 93 commits behind master and unmergeable.

## 6 Dec 11:02. Citation check design choices. RECONSTRUCTED
- **Decision:** a block comment is one claim with one citation anywhere inside it. The baseline ceiling is pinned to the number the regenerated file holds (144 on master 2a2e1703). The baseline only shrinks. Message times stay in the corrections file.
- **Decided by:** Main.
- **Rests on:** per-line judging inside a block would fail honest multi-line comments. A ceiling chosen before the file exists is a guess.

## 6 Dec 10:56. History is not rewritten for earlier exposed ids. RECONSTRUCTED
- **Decision:** eleven lines in the frozen 749 migration and its test already publish message ids. They stay. Nothing new joins them. A guard for the next one goes on the credential-guard lane. The known disclosure is recorded in the PR body and the corrections document.
- **Decided by:** Main.
- **Rests on:** applied migrations are byte-frozen, and this repository does not rewrite history because it breaks every clone.

## 6 Dec 10:14. Rollback review duty for the 946 package. RECONSTRUCTED
- **Decision:** every rollback in the chain is suspect until it is run and its restored md5 compared to the true pre-state. The 913 rollback restores the wrong generation. That is a wrong target, not a missing guard. Review also covers the trigger at the 913 boundary, the poster splice, and 907's wholesale re-emits. Hashes stay provisional until 913 and 946 land on master.
- **Decided by:** Main, with the decision team writing up the review list.
- **Rests on:** runner exit code 0 and a passing postcheck do not prove a restore, because the postcheck pinned the wrong values.

## 6 Dec 01:05. Three arbitrations. RECONSTRUCTED
- **ADR-159:** its number was a stale renumber. The decision becomes `docs/adr/ADR-185.md` (next number at or above 169), and the edit to the frozen decision log is reverted.
- **DT-20 annex:** the substance stands and becomes an addendum ADR to ADR-165, naming `revoke_admin_permission`, the five finance codes, and the gap that no delegate can use the kill switch.
- **PR 513:** accepted in scope, not mergeable as is. Fold onto master, regenerate the three cashier goldens, stays read-only. Owner of the work is the cashier team.
- **Decided by:** decision team; Main accepted all three.
- **Rests on:** `docs/adr/README.md` (the archive of ADRs 1 to 168 is frozen, enforced by the adr-convention CI check), the org workspace decision files, and PR 513's own red check (golden drift only).

## 6 Dec. Allocation rules stop at 168. RECONSTRUCTED
- **Decision:** a new README section states that an allocation rule cannot reach past the frozen archive boundary. PR 765.
- **Decided by:** decision team.
- **Rests on:** the ADR-159 arbitration above.

## 6 Dec 00:09. Review of Muse's first seven customer screens. RECONSTRUCTED
- **Decision:** accept with named changes. Twelve defects were listed, each with a specific fix.
- **Decided by:** decision team as design consultant. Main carried the verdict.
- **Rests on:** the owner's design rules (brand identity, app size and ABI, cash-only payments, quality bar) treated as requirements.

## 5 Dec. Cash settlement admin and dispute (833 part 3). RECONSTRUCTED
- **Decision:** the notification priority value `urgent` becomes `high`. Test fixture roles must be set on conflict. Draft PR 743 with the contract in `docs/833_rpc_contract.md`.
- **Decided by:** decision team.
- **Rests on:** `notifications.priority` allows only low, normal and high (`000_baseline.sql`), and `handle_new_user()` pre-creates customer rows.

## 5 Dec. Two driver block-reason notes both land. RECONSTRUCTED
- **Decision:** PR 742 and PR 740 touch different notes in different files. Both land, 740 first.
- **Decided by:** decision team.
- **Rests on:** the two PRs change different notes in different files, so they cannot conflict. 740 goes first so 742 folds onto it with nothing to resolve.

## 5 Dec. Standing engineering rules. RECONSTRUCTED
- Settlement goes only through `_749_settle_obligation`. No new ledger kinds. Tests assert ledger rows, not function return values.
- A server rule that blocks a person must name the surface that unblocks them. No surface, no ship.
- The platform is the bookkeeper, not the banker: commission only, no goods money to a shop wallet. Money follows the ruling, not the complaint.
- A test not named in `ci.yml` does not run. A green PR is not mergeable until its ordering condition holds.
- Push branches only, never master. Merging stays with the one merger.
- **Decided by:** the owner and Main, applied by the decision team.
- **Rests on:** the owner's standing rules for how this project is built and Main's instructions to the teams, as the decision team recorded them. The individual origin of each rule was not kept, which is why this entry is RECONSTRUCTED. CI behaviour is checked against `.github/workflows/ci.yml`.
