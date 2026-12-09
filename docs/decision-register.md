# Decision register

Why things are the way they are. Written for the person who asks in six days.

Rules for this file:

- Newest first. An entry is dated when the fact became true, and once it is in the file it is never edited. A later entry that changes it says, by date, which entry it supersedes and why. A register that gets rewritten reads as settled and hides how it got there, which is the thing a register exists to prevent.
- Every entry has a date, the decision in one line, who decided, and what it rests on.
- An entry rebuilt from the deciding team's chat history, not written when the decision was made, is marked RECONSTRUCTED. Treat it as a summary, not an original.
- No secrets, keys, message ids, or quotes of the owner's private messages. No production figures of any kind either: no row counts, balances, revenue, order volumes or aggregates over the owner's data, not even as totals. Say what a number established, or give a range, never the number. This repository is public. Cite a source by PR, file or ADR.

Times are Cairo time (EET), 2026.

---

## 9 Dec 19:12. Four merges went past a gate that said no, and the guard covers only one merge path
- **This entry replaces a draft that existed only inside the pull request that proposed it.** The draft, dated 19:10, was written into this branch before the decision it recorded was withdrawn at 19:12, and it never entered `docs/decision-register.md` on master. The rule at the top of this file governs entries that have landed; a draft inside an unmerged branch is edited like any other text in that branch. Once this entry lands, it is an entry and the rule applies to it.
- **What happened:** four pull requests merged tonight with `verdict-lanes` not `success` at the head that merged - #1490 at `2b7583d40` (`failure`), #1406 at `1e00f89c6` (`failure`), #1411 at `e49f69300` (`failure`, `failure`, `neutral`, `neutral`), #1440 at `42a009b35` (`neutral`). All four were merged by `delwaqtyapp`. #1490 is a money-path merge.
- **What protection says now:** master requires six contexts, `app_id 15368`, `strict: true`, `enforce_admins: true`, zero rulesets, and `verdict-lanes` is one of the six. Read 19:12.
- **What cannot be established:** whether those four merges went past the list as it stands, or past a list that had `verdict-lanes` removed for the length of the merge. There is no protection-history API on a user-owned repository, so neither explanation can be proven tonight. The one recorded window is #1411's, and it is recorded in the docstring of `tool/check_required_contexts.py`, which exists because of it.
- **The two lists differ, and both are real, but the gate's demand is conditional.** Protection, as recorded in `tool/required_contexts_baseline.txt`, requires `Analyze & Format`, `Test`, `Secret scan`, `pgTAP RLS negative tests`, `adr-convention`, `verdict-lanes`. The gate's `REQUIRED_CONTEXTS` in `tool/merge_gate.sh` requires `Analyze & Format`, `Test`, `Secret scan`, `pgTAP RLS negative tests`, `adr-convention`, `Harness suites`. It demands `Harness suites` only for a diff that has a path under `supabase/` or is `harness-suites.yml` itself: when that check is missing and neither holds, lines 158-178 print `NOT APPLICABLE: Harness suites (no supabase path, workflow cannot start)` and continue. So the gate does not require it of every branch, and #1429's `verdict-lanes` at `05403ce69` carries exactly one refusal - the `PRODUCED BY` disagreement - and no `Harness suites` line at all. What remains true is narrower: for a supabase diff the gate requires a context protection does not, and protection requires `verdict-lanes`, which the gate writes rather than checks. Neither list is a typo: they are two decisions that were never reconciled. Line numbers in this entry are given for `tool/merge_gate.sh` as the pull request that wrote this entry carries it, blob `be975a6f`: the conditional is the block at 158-178, with the `NOT APPLICABLE` line at 172. In master's copy, which is the script the gate runs today, the same block is 109-129 and that line is 123. Both ranges close on the same statement, the `missing` test after the loop, which is the only way two ranges are a version label rather than two different claims about where a block ends.
- **A money-path change needs two distinct non-producing lanes, one of them exactly `security reviewer`.** The gate collects the distinct `APPROVED BY` lanes among the GOs naming this head, drops the producing lane from that set (line 200), requires two to remain (the condition at line 216, refusing at the message on line 217), and requires one of them to normalise to `security reviewer` (the test at line 223, refusing at line 226). `norm` lowercases and squeezes spaces; it does not drop words, so a lane that signs `security lane` satisfies nothing. `tool/` is in `MONEY_PATHS`, so a gate change is itself a money-path change and takes the full rule. Same two versions, citing the same kind of statement at both: in master's copy the producer is dropped at line 151, the two-lane condition is at 167 and its refusal message at 168 (the line 217 above), and the `security reviewer` test is at 174 with its refusal at 177 (the lines 223 and 226 above).
- **A line number is a claim about a specific file at a specific version.** Every citation in this entry carries its version, and a range is measured the same way at both ends, because `109-127` and `109-129` are not two spellings of one thing. An entry written to make citations checkable, holding citations that do not resolve, is the worst place for this error, because the next reader trusts it for exactly what it says it is.
- **The guard covers one merge path.** `tool/check_required_contexts.py` refuses a merge while the live required contexts differ from the baseline, which is the only check that can see a window with no trace. It is invoked at `tool/merge_pr.sh:130` and nowhere else, apart from its own `--self-test` in `ci.yml`. A merge made through the web UI or the API never runs it, and the four merges above are evidence of what that looks like from outside.
- **A change to the merge gate is judged by the old gate.** `.github/workflows/merge-gate.yml` checks out `github.event.pull_request.base.sha` (line 53) and runs `tool/merge_gate.sh` from that checkout, so the script that judges a pull request is master's, not the branch's. Confirmed tonight: master's `field_of` has no `tr -d '\r'`, while the copy under review has it at line 124, and that is why a verdict edited into CRLF was unreadable even though the fix already existed in the pull request carrying it. Three consequences follow. One: that pull request cannot demonstrate its own fix in its own run, so it needs one GO per lane at one head and then a fresh `pull_request` event, which makes a label add-and-remove the mechanism rather than a workaround. Two: the CRLF defect in master's `field_of` stays live until the fix merges, so verdicts are posted through the API until then, and that rule has a known expiry rather than being permanent. Three: any future gate change inherits the same shape, so the standing procedure is GOs, then a fresh event, then read the new script's verdict.
- **`PRODUCED BY` names the lane that produced the change; `APPROVED BY` names the reviewing lane. Neither is ever the account that pushed the commit.** Verdicts at #1525 `5c6912d5`, #1500 `94a89703`, #1511 `7254423a`, #1521 `ad96c165` and #1522 `3bca70d3` say `PRODUCED BY: delwaqtyapp`. Each of those heads carries one producer value today, so none of them refuses today; each refuses the moment a second lane posts a GO at the same head naming its own lane, which is what happened on #1465, where one lane said `delwaqtyapp` and another said `money chain lane` and the gate refused for disagreement before it ever reached the two-lane rule. A verdict naming the account is a refusal with a delay fuse on it. Verdicts are posted through the API and never composed or edited in the web UI: one browser edit produced a signed verdict the gate could not read while it looked correct on screen.
- **What was not done:** no protection change, no window opened. A window was authorised at 19:00 to let #1429 merge and withdrawn at 19:12 once the measurement above existed. The entry that was going to record it is this one instead.
- **Rests on:** the four head shas and their check runs; `tool/required_contexts_baseline.txt`; the docstring and single call site of `tool/check_required_contexts.py`; the 19:12 protection read; and `tool/merge_gate.sh`'s `REQUIRED_CONTEXTS`.
- **Open, not closed:** which of the two explanations holds for each of the four merges, and whether `merge_pr.sh` should be the only path that may merge.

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
