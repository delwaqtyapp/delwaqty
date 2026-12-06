# Migration number ledger

> **Snapshot, 2026-12-06 13:38 EET.** This page is for reading before a lane picks
> a number. The authority is the check, not the page:
> `tool/check_migration_numbers.py --open-prs` reads the live pull requests and
> fails when two of them claim one number. When the two disagree, the check wins.

## Why this exists

A migration number is assigned **at merge**, not in the pull request: the highest
number on master plus one, skipping every number reserved or claimed below it.
The trouble is that a number free on master is invisible in every other branch,
so every lane numbering against the tree it can see collides with whichever lane
numbered first. That is not carelessness, and it happened four times in one day
before this page existed.

A number is claimed by the first branch to open a pull request. The check names the
owner of a contested number - the earliest `created_at` among open, non-draft pull
requests that are not on the never-merge list - and lists the branches that must
renumber. An abandoned or superseded pull request does not hold a number forever,
and a number never changes hands without the output saying which rule produced the
owner.

The check has two halves because one half cannot see the other's failure:

- the tree half catches two files in one tree claiming a number;
- the open-PR half catches two open pull requests claiming one number, which the
  tree half cannot see and which a "above master's highest" rule cannot catch
  either - every one of the seven live collisions below is above master's highest.

## Where things stand

| Number | State | What |
|---|---|---|
| 877 | applied in production (high-water) | the last migration production has run |
| 945 | highest on master | the sale-race fix, merged 2026-12-06 |
| 946 | reserved | the lock-order reservation |
| 947 | #914 | trigger-guard and cash-audit ACL revokes |
| 948 | #900 | the seven settlement gates |
| 949-951 | the money chain's block | unclaimed at this snapshot |
| 952 | reserved | the keeper's `captain_confirm_delivery_code` |
| 953 | reserved | the cashier's `pos_create_sale` (verified against the live PR list by the cashier lane) |
| 954 | #913 | `finalize_driver_earnings` allowlist |
| 955 | #915 | fence off `finalize_driver_earnings` |
| 956 | #909 | day totals include direct payments |
| 957 | #920 | `update_my_provider_profile` refuses a cross-region move |
| 958 | #916 | the revenue-view commission status (opened 10:45:06Z, so it owns the number) |
| 959 | reserved | the `audit-gates-837-838` renumber of its 941 |
| 960 | #922, with #923 stacked on it | a recorded stack, not a collision; the signature check makes apply order safe |
| 961 | #917 | the payout-request region gate |
| 962 | #918 | the settlement authority comments |
| 963 | #921 | the admin-profile region earnings fix (branch name still says 961) |
| 964 | #923 | checkout total required |
| 965 | #927 | the region-scope lane's fulfillment-type grant |
| 966 | #931 (merged, not applied) | the deliveries-view UPDATE revoke, renumbered from 958 because #916 opened first |
| 967 | reserved | the `audit-gates-837-838` renumber of its 942 |
| 968 | #938 | the merchant-region file (blocked in review) |
| 969 | #937 | the delivery-policy atomic save, one combined fulfillment-and-policy RPC (merchant lane, 2026-12-06) |
| 970 | #828 | the refusal-debt and reversal file |
| 971 | **next free at this snapshot** | confirm against the live PR list before using it |

## What was colliding when this page was written

Found by `--open-prs` on its first live runs - mine against 573 claim rows, and
the cashier lane's against 277 open pull requests, same tool, independent hands,
agreeing:

- 754: #626 and #627
- 767
- 882
- 901: #754 and #760
- 914: #835 and #872
- 924: #575 and #862
- 925: #752 and #864
- 926: #743 and #865
- 927: #581, #869, #872 and #890 - four claimants
- 960: #922 and #923
- 961: #917 and #921

Neither claimant of a real collision keeps the number: the merge assigns it, the
first to merge takes it, and the later PR renumbers as its own commit with this
ledger updated in that commit.

**960 is not a real collision, by design.** #923 is the contract migration
stacked on #960 and its base is master, so until #922 merges its diff carries
960's commits. The migration itself refuses if the thirteen-argument signature
is missing, so the apply order cannot go wrong. Once #922 merges, #923's diff is
964 alone and this line disappears. Do not renumber either of them.

**927 is the urgent one:** four claimants means three are wrong whichever merges
first. One of them is the region-scope fix, which carries 965 - check which PR
holds 965 before renumbering anything in that set.

## Keeping this page honest

It is a snapshot with a date on it, and it will be wrong the moment someone
reserves a number. Re-read it as a hint and ask the check for the answer:

```
python3 tool/check_migration_numbers.py --open-prs delwaqtyapp/delwaqty
```

That command needs a token with `pull-requests: read`. It fails, rather than
passing, when it cannot read the pull requests - a check that cannot tell
"nothing to check" from "the check did not run" has to fail.
