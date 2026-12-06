# Commit identities, and what a name in this history means

One fixed identity per lane, from 2026-12-06. History before that date is not rewritten: the old names stay in the log, and this page says how to read them.

## The lanes

| Lane | Git identity | Owns |
| --- | --- | --- |
| DB lane | `Delwaqty DB lane <db-lane@delwaqty.invalid>` | Migrations, rollbacks, and the tests that exercise them |
| CI lane | `Delwaqty CI lane <ci-lane@delwaqty.invalid>` | `.github/workflows`, the guards under `tool/`, repo hygiene, and docs-only changes |
| Wallet lane | `Delwaqty wallet lane <wallet-lane@delwaqty.invalid>` | Wallet and payout money paths: balances, payouts, commission, the region gate |
| Cancel lane | `Delwaqty cancel lane <cancel-lane@delwaqty.invalid>` | Refusal, debt, write-off and reversal money paths |
| pgTAP lane | `Delwaqty pgTAP lane <pgtap-lane@delwaqty.invalid>` | The pgTAP suite itself: fixtures, harness, test-suite repairs |
| Front-end lane | `instinct <agent@delwaqty.invalid>` | Customer and merchant app screens, the tests that cover them, and the l10n keys they use |
| Inventory lane | `Cashier inventory lane <inventory-lane@delwaqty.invalid>` | The till's stock and inventory paths: batches, `pos_stock_apply`, the board the till and the phone both read |
| Merchant app integrity lane | `Merchant app integrity lane <merchant-app-integrity-lane@delwaqty.invalid>` | The merchant app's screens and the front-end changes it ships: the payout region badge, the signup invite-code flow |

The front-end lane's row is a historical identity recorded after the fact, which is what this table is for: its commits already carry `instinct <agent@delwaqty.invalid>`, that address is shared with other automation, and its authorship was not rewritten to fit the table. When that lane next commits it should take a lane-suffixed address like the five above, and the row changes then, not the history.

Two rules follow from the table:

1. A lane commits, rebases its own branch, and merges its own branch under the identity in this table. Nothing else uses it.
2. A branch update made to clear "behind master" is a merge commit made locally with the lane's identity, not a rebase, so a commit that was reviewed keeps its sha.

## Merges

Every merge to `master` goes through the API, never a push. The merge commit's first line is `Merged by <lane name>`, and the second line is the head sha that was merged:

```
Merged by Delwaqty CI lane

9138ef31945bb593a2029f225069cc9bfb65dc79
```

The author field of that merge commit is the token's account, not the lane. The message is the durable record of which lane merged, and it is the thing to read.

**A merge without a `Merged by <lane>` line is a breach.** A default-message merge is how an unattributable change looks: the commit says `... (#123)`, the author field is the token's account, and no reader can say who merged it or what they had approved. So every merge missing that line is reported to the owner's agent with the merge sha and the timestamp, and it is investigated before anything else merges that hour. The change is not reverted on sight - a revert churns history - but the content is reviewed after the fact and the PR gets a comment recording what happened and that it cannot be attributed.

That comment names the actors who can merge through the shared account: the owner, Instinct, and Muse's browser session on the same account. The account cannot tell them apart. Stating that is the finding; it is not an accusation against any of them.

## Master moving under a pull request

Standing rule, not a per-PR judgement call. When `master` moves under a pull request that already has its verdicts, the head that was reviewed no longer merges, and this is what happens every time:

1. The owning lane updates the branch locally, with its own identity from the table above: a merge commit from `master`, never a rebase, so no reviewed commit is rewritten.
2. Before pushing, it proves the reviewed code did not change: `git diff <verdict head> HEAD -- <the PR's own paths>` must be empty. An empty diff is the mechanical condition that stands in for a new verdict, and it is written into the PR so the record shows what was proved rather than who said so.
3. If the diff is not empty, the update does not merge on the old verdicts. The lane either brings the overlap back to the owner's agent with the file list and the numbers, or gets a new verdict at the new head.
4. Overlap on generated l10n files gets the key proof, not a reassurance: the keys each side added, their counts, the base plus both counts against the merged count, the set difference in both directions, and the generated `.dart` key set against the `.arb` key set. A merge that silently drops a translation key compiles and runs, and reaches a customer in Arabic looking like our mistake.
5. Only then does the lane merge, through the API, with `Merged by <lane>` on the first line and the new head on the second.

## Who writes each verdict

The verdicts on a pull request are written by the lane that owns the question:

| Verdict | Written by |
| --- | --- |
| UI GO | The UI lane |
| SECURITY GO, SECURITY OBJECTION | The security lane |
| CODE GO | The code lane |
| Gate 2 | The owner's agent, never a lane, and never a reviewer |

**The posting account proves nothing.** Every verdict comment is posted through the same token account, so the account name on a comment does not identify the lane that wrote it. The lane is named in the comment body and in the head sha it names. A verdict is void for any head other than the one it names.

A verdict naming a head does not travel to a later head by itself. It travels only through the empty-own-path proof above, and only for the paths the PR owns.

## Historical identities are not authorship by the person named

A survey of all refs on 2026-12-06 found 102 distinct author identities and 88 distinct committer identities in the previous seven days, and 53 distinct authors on `master` alone. Many of them are automation wearing a human name.

In particular, commits authored as `Elsayed Mohamed <delwaqty.app@gmail.com>`, `Elsayed <elsayed@delwaqty.app>`, `Elsayed <dev@delwaqty.invalid>` and `delwaqtyapp <delwaqty.app@gmail.com>` were in large part made by agents through the repository token, because a commit made through the API takes the token account's name and address. **A commit under one of those addresses is not evidence that the person wrote it, reviewed it, or approved it.** The same holds for `Instinct Agent <agent@instinct.com>`, `Instinct <agent@instinct.local>`, `cashier-team`, `fixer`, `delwaqty-bot`, `builder` and the rest: they identify a tool, not a person, and none of them is an approval.

What does identify a lane: the `Merged by` line on a merge commit, the lane named in the commit body, and the identity in the table above. What identifies an approval: a verdict comment naming a head sha, from the lane that owns that question, or Gate 2 from the owner's agent.

## How to check any of this

```bash
git log --all --since='7 days ago' --format='%an <%ae>' | sort | uniq -c | sort -rn
git log -1 --format='%an <%ae>%n%B' <merge-commit>      # the Merged by line
git ls-remote origin refs/heads/master                  # the live head, not a clone
```

Read heads from `git ls-remote` or the API, never from a local clone that may be stale.
