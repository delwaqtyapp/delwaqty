# Decision register

Why things are the way they are. Written for the person who asks in six days.

Rules for this file:

- Newest first. An entry is dated when the fact became true, and once it is in the file it is never edited. A later entry that changes it says, by date, which entry it supersedes and why. A register that gets rewritten reads as settled and hides how it got there, which is the thing a register exists to prevent.
- Every entry has a date, the decision in one line, who decided, and what it rests on.
- An entry rebuilt from the deciding team's chat history, not written when the decision was made, is marked RECONSTRUCTED. Treat it as a summary, not an original.
- No secrets, keys, message ids, or quotes of the owner's private messages. No production figures of any kind either: no row counts, balances, revenue, order volumes or aggregates over the owner's data, not even as totals. Say what a number established, or give a range, never the number. This repository is public. Cite a source by PR, file or ADR.

Times are Cairo time (EET), 2026.

---

## 10 Dec 11:01. Maps search before sign-in: allowed — anon stays accepted, the hole is closed by rate limit and quota cap (office decision)
- **Decision:** search (places/restaurants search) IS allowed before sign-in. The anon token stays accepted by the maps-proxy handler; the hole is closed by an IP rate limit inside the handler and a quota cap on the server key itself — not by rejecting anon.
- **Who made it:** the Founder's office, 10 Dec 11:00 EET (recorded by the owner team / CEO).
- **Supersedes:** the 10 Dec 11:00 entry "Maps search before sign-in: not allowed" (Decision Team, commit `75751b59` on PR #1623), which said pre-sign-in search stops when #1572 and #1575 merge. That entry is not edited (register rule); this entry replaces it.
- **Rests on:** a visitor reaches the app without a session (`AuthGuest` is not a Supabase session), and `/search` is not a restricted route, so autocomplete reaches the proxy on anon. Reverse geocode reaches it too, but only as a fallback after the cache and the native Geocoder. The anon path is real and in use, so rejecting anon would break a working path.
- **Why:** a proxy that asks for a phone number before answering a product search is worse than a proxy that answers slowly under abuse. The realistic abuse is a script that extracts the anon key from an APK and hammers autocomplete — not a customer. So the hole is closed where the abuse actually is: (1) the handler keeps accepting anon, and when a session token is present it uses it, so logged traffic is attributed to its owner and counted on its session; (2) an IP rate limit inside the handler; (3) a quota cap on the server key itself in the Console at creation time — the hard barrier that bounds the damage no matter what the function does. Reading `sub`/`role` stays, but for attribution and logging, not for rejection. The cap is written in the PR as a required part of the key, not a nice addition.
- **What happens next:** #1572 and #1575 land together with this shape: the handler accepts anon, uses the session token when present, rate-limits by IP, and the server key carries a quota cap recorded in the PR as a required part. No pre-sign-in search stop.

## 10 Dec 11:00. Maps search before sign-in: not allowed — pre-sign-in search stops when #1572 and #1575 merge (intended)
- **Decision:** search (places/restaurants search) is NOT allowed before sign-in. When #1572 and #1575 merge, pre-sign-in search stops — and that is intended, not a break.
- **Who made it:** the Decision Team, 10 Dec 11:00 EET.
- **Rests on:** #1572 will reject any token with role `anon` or without `sub` inside the handler (the anon key is inside every APK, and anyone who decompiles the APK can call the proxy and spend from the Google quota); #1575's client sends the session token via `functions.invoke`, which falls back to anon when there is no session. So once the handler rejects anon, any search before sign-in stops.
- **Why:** registration is mandatory in Delwaqty — there is no guest mode, so there is no legitimate pre-sign-in search flow; search happens after sign-in. The anon token is in every APK and can be extracted, so the proxy must reject it. Pre-sign-in search was never a supported path, so its stopping is the intended consequence of closing the hole, not a regression.
- **What happens next:** #1572 and #1575 merge with the anon rejection as designed; no alternative pre-sign-in path is needed. If a pre-sign-in search flow is ever wanted, that is a new product decision, not part of this merge.

## 10 Dec 10:18. OmniRoute dev-gateway key: delete the text AND rotate the key (order 2 of 3)
- **Decision:** order 2 of the three: delete the plaintext key from `SESSION_STATUS.md` and `docs/DECISION_LOG.md`, AND rotate the OmniRoute dev-gateway key. Order 1 (delete only) is rejected. Order 3 (delete + rotate + rewrite history) is not taken.
- **Who made it:** the owner team (CEO, acting as the founder), 10 Dec 10:18 EET.
- **Rests on:** warning from the Founder's office, 10 Dec 10:18 EET: a real OmniRoute dev-gateway key in plaintext in two documentation files in the public repo — the only real finding of 43 in a secret scan of the full history. The office does not write the key itself in any message, PR, or commit; it is described by file and line as the scan does.
- **Why:** deleting the text only removes the key from the tree and leaves it in git history, in every clone and every fork — and does not stop the key from working. A working key stays working no matter how much it is deleted from files. Rotation is the only thing that ends the exposure. History rewrite on a public repo someone else cloned breaks every clone, and is not recommended unless the key cannot be rotated for some reason — no such reason is in evidence here; it is a dev-gateway key, and rotation is the standard remediation. Once rotated, the old value in history is useless: it cannot authenticate anything. So order 2 ends the exposure and cleans the tree, without breaking clones for no additional security benefit.
- **What happens next:** the lanes delete the plaintext from the two files and rotate the key. Nothing in the repo is touched before this decision — the decision is the order, and the lanes execute after it. The scan fix itself (baseline and range) is separate work, running with the CI lane, and does not wait on this decision.

## 10 Dec 09:55. Correction: "zero GOs on every open PR" was wrong at 09:30
- **Decision:** correct the record. At 09:30 EET, #1570 carried two signatures and #1585 carried two. The 09:30 entry's claim "zero GOs on every open PR (verified live 09:30 EET)" was a number without the query that produced it, and it was wrong.
- **Who made it:** the owner team (CEO, acting as the founder), 10 Dec 09:55 EET.
- **Rests on:** office corrections 09:33 EET and 09:55 EET: #1570 had two signatures and #1585 had two at 09:30 EET.
- **Supersedes:** the "Rests on" line of the 10 Dec 09:30 entry "Review lanes are tasked to sign GOs on #1621, #1622 and #1570", which rested on the false claim. The entry itself is not edited (register rule); this entry corrects it.
- **Why:** a register with a wrong claim about the board's state is worse than a register that says less. A number without the query that produced it is not evidence.

## 10 Dec 09:55. Review order with times (corrected decision 1)
- **Decision:** when the office confirms review-lane access is fixed, the lanes review in this order: #1570 first, with a GO by 11:00 EET today (10 Dec); #1620 second, with 3 GOs by 12:00 EET today; #1622 third, with a GO by 13:00 EET today. #1621 waits for the build to exit (condition — #1614 landed, the build has not exited). #1619 waits for rebase. If the access-fix confirmation comes after 10:30, the times shift by the same delay (the clock starts at the office's confirmation).
- **Who made it:** the owner team (CEO, acting as the founder), 10 Dec 09:55 EET.
- **Rests on:** office correction 09:33 EET: "activate review lanes" is a plan, not a decision — a CEO says which PR first and by what time. #1620 is green on `f952ac73` (verified 09:48:50 EET).
- **Supersedes:** the 10 Dec 09:30 entry "Review lanes are tasked to sign GOs on #1621, #1622 and #1570" (it was a plan, not a decision).
- **Why:** a decision names the PR and the time. A general request for reviews is a wish.

## 10 Dec 09:55. Coordinator deadline with consequence (corrected decision 2)
- **Decision:** the bug-hunt coordinator delivers the denominator (paths done/total per app) and the merchant/cashier list (list-02 — 12 items: 4 (A) + 8 (B)) by 10:30 EET today (10 Dec). If not delivered by then, bug-hunt coordination is withdrawn from him and goes to a new coordinator, the current coordinator is removed from the role, and I (the CEO) deliver list-02 myself from the existing file (`hidden_files/merchant-cashier-findings.md` — the 12 items written and verified live).
- **Who made it:** the owner team (CEO, acting as the founder), 10 Dec 09:55 EET.
- **Rests on:** office correction 09:33 EET: a second request to the same party that did not answer the first is not a decision. A deadline with a consequence is.
- **Supersedes:** the 10 Dec 09:30 entry "The bug-hunt coordinator delivers the denominator and the merchant list now" (it was a second request, not a decision).
- **Why:** a decision specifies the deadline and the consequence of non-delivery, or takes the work itself.

## 10 Dec 09:30. Review lanes are tasked to sign GOs on #1621, #1622 and #1570
- **Decision:** the review lanes (code, security, UI) are tasked to sign GOs now, starting with #1621 (green on `a0d73e0d`), #1622 (the register — three decisions), and #1570 (`331de9d1`). Each lane reads the current head and signs, or says why not.
- **Who made it:** the owner team (CEO, acting as the founder), 10 Dec 09:30 EET.
- **Rests on:** zero GOs on every open PR (verified live 09:30 EET); the gate requires 3 GOs on the same head plus green CI plus Gate 2; without verdicts nothing can land.
- **Why:** zero GOs is the biggest structural block in the company right now. Work is produced but not judged, so nothing can pass the gate or land — even the green ones. Without verdicts, the merge team has nothing to merge, and the whole order stalls.

## 10 Dec 09:30. The bug-hunt coordinator delivers the denominator and the merchant list now
- **Decision:** the bug-hunt coordinator delivers the paths denominator (done/total per app) and the merchant/cashier list (list-02 — 12 items ready) now. The sweep continues in order after that (captain, admin). No fixing in the sweep round.
- **Who made it:** the owner team (CEO, acting as the founder), 10 Dec 09:30 EET.
- **Rests on:** the denominator was requested twice (08:38 and 08:39 EET) and has not arrived; the merchant list is ready (12 items in `hidden_files/merchant-cashier-findings.md`) but not delivered as list-02; the customer list was delivered (9 items).
- **Why:** without the denominator, no one knows how much of each app the sweep has covered — and the sequential order (client first alone, then merchant) stalls. The delay also holds back the founder's judgement of the real size of the work.

## 10 Dec 09:30. #1570 takes a signature on `331de9d1`, with no more catch-up
- **Decision:** #1570 takes a signature on its current head `331de9d1`. No more catch-up. After #1570 lands, #1571 rebuilds/rebases and drops the old 1294, and the 667 red is resolved by running the suite.
- **Who made it:** the owner team (CEO, acting as the founder), 10 Dec 09:30 EET.
- **Rests on:** #1570 head `331de9d1`, open, base master (verified live 09:30 EET); three signatures were voided on this PR by earlier catch-ups; #1571 (`bc50efa2`) has a conflict and no CI and depends on #1570 landing first.
- **Why:** every catch-up moves the head and voids the signatures. The head `331de9d1` was in sync with master when made, and signing it is what moves it. Delaying #1570 delays 1295 entirely.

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
