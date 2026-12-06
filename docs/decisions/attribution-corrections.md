# Attribution corrections

Status: **partial**. The entries below are the ones whose citation I have
verified against the owner's own messages. The rest of the file waits for the
corrected verifier list. Counts are stated against master `84dd6f98`, the commit
the citation check was installed on: 146 comment claims assert an owner
attribution, 144 are uncited and sit in the baseline, and the five that were
uncited at installation are reconciled in the last section. No migration file is
edited by this file or because of it: an applied migration is byte-frozen, 749
included, so the correction lives here and the file keeps its bytes.

Each entry gives the file and line, the claim in the words the file uses, and
the attribution the record supports.

**An entry is a locator and a classification, nothing more.** Source location,
record id, message time, and how the claim came out. What a message meant, who
framed what, and how the conversation went are not published here: a record id
tells a reader where a private message lives, and a sentence of interpretation
hands them its meaning without opening it. Interpretation stays in the record,
which is access-controlled. This document is not.

## Why this file carries no message ids

`delwaqtyapp/delwaqty` is a public repository, and a branch is as public as
master. A WhatsApp message id is a resolvable pointer into the owner's private
conversation, its payload carries his phone number, and a paraphrase of what he
said in a voice note is his words in a public place. None of that belongs here.

So the attribution column cites the **record**, not the message: the message
time in Cairo local time, and the observation record id that holds it. Anyone
with access to the record can resolve that id and read the message; a public
reader learns only that the claim was checked, and against what, and how it came
out. The classification is the value this file carries; the quoted message was
the disclosure.

## Verified citations

| file:line | claim, in the file's words | attribution |
| --- | --- | --- |
| `749_settlement_fix.sql:4655` | "Owner decision 2026-12-05 14:52:10 …: ONE commission charge per order, taken at the QR scan" | Owner, 2026-12-05 14:52:10 EET, record `4fdd032b-94a9-5bf7-94df-d24606745dbe`. Resolves; time matches. The id in the file is elided. |
| `749_settlement_fix.sql:4672` | "His part is the 7% on the delivery fee (2026-12-05 12:19:44, …)" | Owner, 2026-12-05 12:19:44 EET, record `7fbc6a0e-4f9b-5f34-9677-21a546ba478f`. Resolves; time matches. The id in the file is elided. |
| `749_settlement_fix.sql:4672` | "and the charge at the QR (14:52:10, …)" | Owner, 2026-12-05 14:52:10 EET, same record as line 4655. |
| `749_settlement_fix.sql:4672` | "the net-of-gross treatment below is this team's refinement, 2026-12-05, and is not his" | Agent decision, and the file says so. No correction needed; recorded so the next reader sees it was checked. |
| `673_multi_store_cart.sql:376` | "Owner decision 2026-12-03 (owner WhatsApp 21:51): the owner flips a store between delivery and shipping himself from the admin merchant edit surface" | Owner, 2026-12-03 21:51:22 EET, record `c1c4e748-7138-5d09-bc1c-6030f2f252d7`. Resolves; the 21:51 in the file is right and the id was missing. |
| `673_multi_store_cart.sql` (+5 EGP surcharge) | "+5 EGP surcharge on every store after the first (owner decision …)" | Owner, 2026-12-03 20:39:43 EET, record `1d1b43b5-2b73-55ce-be86-752676392e07`. Resolves; time matches. |
| `393_cancel_suspension_duration_config.sql:1` | "Owner-controlled cancellation + refusal penalties (owner decision …)" | Owner, 2026-11-23 01:01:42 EET, record `49736235-c6e1-5d48-b32e-8795866b168a`. Resolves; time matches. |
| `395_delay_apology_platform_credit.sql` (the credit itself) | "v6 (owner decision 2026-11-23, relayed via Instinct): each customer …" | Owner decided the rule, 2026-11-23 07:56:04 EET, record `08d2898e-bac0-5b4e-b648-df2cdaf3c2cd`. The figure of 395 EGP is also cited at 2026-11-23 07:53:17 EET, record `15de95f3-bdd8-5ff6-a710-3c1c7c65c5ac`. Classification: the rule is his; the origin of the amount is unresolved. |

## Claims in strings, which the gate cannot see

The check reads comments only, by design. These two claims sit inside `RAISE
EXCEPTION` strings, so the gate never sees them. Both are covered by the
comment block above them at `749:4599-4603`, and both claims are true.

| file:line | claim, in the file's words | attribution |
| --- | --- | --- |
| `749_settlement_fix.sql:4605` | "749 postcheck: insurance toggle must be OFF by default - insurance ships off until the app can top a captain up (owner ruling 2026-12-05 20:42:55)" | Owner, 2026-12-05 20:42:55 EET, record `c2e9fbed-c635-5cb0-96dd-bdd76396488c`. Resolves; time matches. |
| `749_settlement_fix.sql:4650` | "749 postcheck: insurance_enabled must default to false (owner ruling 2026-12-05 20:42:55)" | Same record as line 4605. |

## Every citation in the repository, checked against the record

The record holds 4,607 WhatsApp messages from 2026-11-20 to 2026-12-06. The
repository contains six distinct message ids, in eleven places. Four resolve, to
the exact time the file cites. Two do not resolve, and both are one-character
transcription slips with the intended message sitting at the cited timestamp.
Nothing is unaccounted for. The ids themselves are not printed here; the record
reference is the pointer.

| # | where it appears | resolves to | verdict |
| --- | --- | --- | --- |
| 1 | `749_settlement_fix.sql:94`, `:3730`, `:3812` | 2026-12-03 00:48:51 EET, record `b8367cad-db46-5698-b20e-3c4d43eca478` | resolves, time matches |
| 2 | `749_settlement_fix.sql:1999`, `:4666` | 2026-12-05 14:40:58 EET, record `cd2e006e-7c1a-594c-8585-c5ca5eb4c8e9` | resolves, time matches |
| 3 | `749_settlement_fix.sql:3388`, `:3468`; `supabase/tests/749_settlement_fix_test.sql:2073` | 2026-12-05 14:43:56 EET, record `c27020e1-c4c6-5dde-9943-ca35547eac43` | resolves, time matches |
| 4 | `749_settlement_fix.sql:4602` | 2026-12-05 20:29:06 EET, record `3ebf887b-0f3d-5128-b566-c9fc4c655885` | resolves, time matches |
| 5 | `749_settlement_fix.sql:2203` | nothing at the id in the file; the message at the cited 2026-12-05 12:19:44 is record `7fbc6a0e-4f9b-5f34-9677-21a546ba478f` | **does not resolve.** One character differs, in the run `MEIw` where the record has `MkIw`. |
| 6 | `749_settlement_fix.sql:4603` | nothing at the id in the file; the message at the cited 2026-12-05 20:42:55 is record `c2e9fbed-c635-5cb0-96dd-bdd76396488c` | **does not resolve.** The two strings agree to a point and then diverge. |

Both broken ids are the right shape, so they read as provenance and cannot be
looked up by anyone who tries. Number 6 is the quieter of the two: number 5 sits
next to a time that is correct, so a reader who gives up on the id can still find
the message; number 6 has no such help.

Falsification for both: if a live export from WhatsApp carries the string as it
appears in the file, then the file is right and the record has a hole, and these
become "the record is missing two messages 749 cites" rather than "749 cites two
ids that do not exist". Either way neither can be checked from the record, which
is what this section has to say.

All six are in 749 or its test, and 749 is byte-frozen, so the fix is this
document, never an edit to the file.

## What the two kinds of checking each catch

Shape-checking catches the claims with no citation: the 144 comment lines in this
repository that assert an owner attribution or an approval and give a reader
nothing to check. Existence-checking catches the hand-copy slips: two of the
eleven citations that do exist are wrong by one character, and no amount of
shape checking can see it, because both are the right shape.

Neither replaces the other. A shape check on its own would have passed 749:4603;
an existence check on its own would never have looked at the 142 lines that carry
no string to check. The gate runs on every pull request and covers the first; the
sweep above is a one-off and covers the second, and it has to be repeated by hand
whenever new citations are written, because CI has no access to the record.

## Reconciliation against master 84dd6f98

Five lines were uncited when the check was installed. Three are real decisions
with citations verified against his messages, one is a false positive, and one
has no citation yet located.

| file:line | claim, in the file's words | attribution |
| --- | --- | --- |
| `896_delivery_code_settlement.sql:3` | "Owner decision 2026-12-06 00:34: keep the QR working, and add the six-digit code" | Owner, 2026-12-06 00:34:22 EET, record `6fb032e1-fdb9-544b-9502-67e411184998`. Resolves; time matches. |
| `907_insurance_reassign_ledger_and_release.sql:486` | "The owner decided on 2026-12-06 06:10 (option B)" | Owner chose option B, 2026-12-06 06:10:27 EET, record `aa1d172a-3f46-553d-9dab-674f8d640f85`. Question put at 2026-12-06 06:06:03 EET, record `a609870b-086b-5e6e-92e3-6ac106140d0f`. Receipt at 2026-12-06 06:10:31 EET, record `29e3bc7a-5cf3-51bc-9331-87ee2b25d618`. Classification: the choice is his; the framing is the agent's. |
| `907_insurance_reassign_ledger_and_release.sql:511` | "The obligation follows the cash (owner decision, 06:10)" | Same record as line 486. |
| `892_service_reviews_public_grants.sql:31` | "policy - into the approved baseline, and cashier_policy_pin_drift() would stop" | Not a claim about him. "The approved baseline" is the policy baseline the function compares against. False positive of the approval pattern; nothing is owed here. |
| `910_704_repair_align_prod.sql:41` | "Prod data is DEMO data (owner clarification 2026-12-02)" | Citation not located. The messages of 2026-12-01 to 2026-12-03 were searched; none supports it. Classification: unverified. |

## Known disclosure in frozen files

Eleven lines in two byte-frozen files already publish message ids beside their
timestamps, and have since 749 merged: `supabase/migrations/749_settlement_fix.sql`
lines 94, 1999, 2203, 3388, 3468, 3730, 3812, 4602 and 4603, and
`supabase/tests/749_settlement_fix_test.sql` lines 2073 and 4752.

This repository is public, so those lines are public. They are recorded here as
known and not fixable by us: an applied migration is byte-frozen, and this
repository does not rewrite history, because a rewrite costs more than it buys
and breaks every clone anyone holds. The rule that follows is that nothing new
joins them, which is what the rest of this file does, and that a credential
guard stops the next one at review time.

Written down because a finding someone already knows about is worth more than one
that gets rediscovered.
