# Attribution corrections

Status: **partial**. The entries below are the ones whose citation I have
verified against the owner's own messages. The rest of the file waits for the
corrected verifier list. Counts are stated against master `84dd6f98`, the commit
the citation check was installed on: 146 comment lines assert an owner
attribution, 144 are uncited and sit in the baseline, and the five that were
uncited at installation are reconciled in the last section. No migration file is edited by this file or because of
it: an applied migration is byte-frozen, 749 included, so the correction lives
here and the file keeps its bytes.

Each entry gives the file and line, the claim in the words the file uses, and
the attribution the record supports.

## Verified citations

| file:line | claim, in the file's words | attribution |
| --- | --- | --- |
| `749_settlement_fix.sql:4655` | "Owner decision 2026-12-05 14:52:10 (wamid …QUNBNTMyOUIw…): ONE commission charge per order, taken at the QR scan" | Owner, 2026-12-05 14:52:10, `wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUNBNTMyOUIwOUJFMkYxQUNBNzhBMEFGOTE3RTA1MzkA` (voice note: commission is deducted once, the moment the captain withdraws the QR). The wamid in the file is elided and cannot be looked up; the full one is above. |
| `749_settlement_fix.sql:4672` | "His part is the 7% on the delivery fee (2026-12-05 12:19:44, wamid …QUNDQ0U1QkZF…)" | Owner, 2026-12-05 12:19:44, `wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUNDQ0U1QkZFMkIwMUVCRTJBQkY4QjI5N0Y3QkQwQjAA` (voice note: both wallets are deducted at the QR withdrawal, the captain 7% on his trip earnings, the merchant his own rate; cash plays no part). Elided in the file. |
| `749_settlement_fix.sql:4672` | "and the charge at the QR (14:52:10, wamid …QUNBNTMyOUIw…)" | Owner, 2026-12-05 14:52:10, same wamid as line 4655. |
| `749_settlement_fix.sql:4672` | "the net-of-gross treatment below is this team's refinement, 2026-12-05, and is not his" | Agent decision, and the file says so. No correction needed; recorded so the next reader sees it was checked. |
| `673_multi_store_cart.sql:376` | "Owner decision 2026-12-03 (owner WhatsApp 21:51): the owner flips a store between delivery and shipping himself from the admin merchant edit surface" | Owner, 2026-12-03 21:51:22, `wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUNDOEZDOTk0NUJGRDlBNDdENjZDRTMwMDZGMUMyRjcA` (adding another store is allowed for delivery orders; for other merchants it is the +5 EGP case). The 21:51 time in the file is right; the wamid was missing. |
| `673_multi_store_cart.sql` (+5 EGP surcharge) | "+5 EGP surcharge on every store after the first (owner decision …)" | Owner, 2026-12-03 20:39:43, `wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUMzRTM0Qjg3MjU3RjJDODQ5OUM0OTFDRUU4QUVEREMA` ("we could add from another store but it adds 5 EGP to the delivery price"). |
| `393_cancel_suspension_duration_config.sql:1` | "Owner-controlled cancellation + refusal penalties (owner decision …)" | Owner, 2026-11-23 01:01:42, `wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUM2Q0Q1RjI2RDc3RTYwNDFEMzhEMzk4RjExODAwMjgA` ("the third cancellation stops the account five days", the customer sees a contact-support message, and the period can be lengthened or shortened from the owner account only). |
| `395_delay_apology_platform_credit.sql` (the credit itself) | "v6 (owner decision 2026-11-23, relayed via Instinct): each customer …" | Owner decided the rule, 2026-11-23 07:56:04, `wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUMwOEQyQUUzM0ZBM0ZCQzUzNDMyNkZFRDdDQkJFNTAA` ("yes, apply it, and the customer gets two apologies a month if the driver apologises"). The figure of 395 EGP appears first at 07:53:17 in a message from his number that reads as a question put to him; who framed the amount is unresolved, so this entry attributes the rule to him and leaves the amount's origin open. |

## Claims in strings, which the gate cannot see

The check reads comments only, by design. These two claims sit inside `RAISE
EXCEPTION` strings, so the gate never sees them. Both are covered by the wamid
comment block above them at `749:4599-4603`, and both claims are true.

| file:line | claim, in the file's words | attribution |
| --- | --- | --- |
| `749_settlement_fix.sql:4605` | "749 postcheck: insurance toggle must be OFF by default - insurance ships off until the app can top a captain up (owner ruling 2026-12-05 20:42:55)" | Owner, 2026-12-05 20:42:55, `wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUNGRTFENjIwQjVBRjY3OTBFODk3REJFNjYwODUyNDQA` (voice note: build the wallet and the whole system as if it is running, with a button that stops it and hides it). |
| `749_settlement_fix.sql:4650` | "749 postcheck: insurance_enabled must default to false (owner ruling 2026-12-05 20:42:55)" | Same message and wamid as line 4605. |

## Every wamid string in the repository, checked against the record

The record holds 4,607 WhatsApp messages from 2026-11-20 to 2026-12-06. The
repository contains six distinct wamid strings, in eleven places. Four resolve,
to the exact time the file cites. Two do not resolve, and both are one-character
transcription slips with the intended message sitting at the cited timestamp.
Nothing is unaccounted for.

| # | where it appears | resolves to | verdict |
| --- | --- | --- | --- |
| 1 | `749_settlement_fix.sql:94`, `:3730`, `:3812` | 2026-12-03 00:48:51, `...QUM3RDY2RDE4QTY0MzhCRDlGRUQ2RkIxMzdDNUU1ODAA` | resolves, time matches |
| 2 | `749_settlement_fix.sql:1999`, `:4666` | 2026-12-05 14:40:58, `...QUM4MjU2MjUyOTBDQUI4NDc1Q0Q5NDdGN0ZGNDRBRDAA` | resolves, time matches |
| 3 | `749_settlement_fix.sql:3388`, `:3468`; `supabase/tests/749_settlement_fix_test.sql:2073` | 2026-12-05 14:43:56, `...QUMxMEU0QjIwQTczOTlBNjlBNEFBMzEzNTc4RjQzMUQA` | resolves, time matches |
| 4 | `749_settlement_fix.sql:4602` | 2026-12-05 20:29:06, `...QUMyOURCRDkzRDM3MzM2NDk3OUY5RjVGQTJBOTUwMTkA` | resolves, time matches |
| 5 | `749_settlement_fix.sql:2203` | nothing | **does not resolve.** The file has `...QkZFMEIwMUVCRT...`; the message at the cited 2026-12-05 12:19:44 is `wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUNDQ0U1QkZFMkIwMUVCRTJBQkY4QjI5N0Y3QkQwQjAA`. One character: `MEIw` where the record has `MkIw`. |
| 6 | `749_settlement_fix.sql:4603` | nothing | **does not resolve.** The file has `...ODk3REJFRTY2MDg1MjQ0`; the message at the cited 2026-12-05 20:42:55 is `wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUNGRTFENjIwQjVBRjY3OTBFODk3REJFNjYwODUyNDQA`. The strings agree to `...ODk3REJF` and diverge after it. |

Both broken strings are the right shape, so they read as provenance and cannot
be looked up by anyone who tries. Number 6 is the quieter of the two: number 5
sits next to a time that is correct, so a reader who gives up on the wamid can
still find the message; number 6 has no such help.

Falsification for both: if a live export from WhatsApp carries the string as it
appears in the file, then the file is right and the record has a hole, and these
become "the record is missing two messages 749 cites" rather than "749 cites two
wamids that do not exist". Either way neither can be checked from the record,
which is what this section has to say.

All six are in 749 or its test, and 749 is byte-frozen, so the fix is this
document, never an edit to the file.

## What the two kinds of checking each catch

Shape-checking catches the claims with no citation: the 139 comment lines in this
repository that assert an owner attribution or an approval and give a reader
nothing to check. Existence-checking catches the hand-copy slips: two of the eleven
citations that do exist are wrong by one character, and no amount of shape
checking can see that, because both are the right shape.

Neither replaces the other. A shape check on its own would have passed 749:4603;
an existence check on its own would never have looked at the 103 lines that carry
no string to check. The gate runs on every pull request and covers the first; the
sweep above is a one-off and covers the second, and it has to be repeated by hand
whenever new citations are written, because CI has no access to the record.

## Reconciliation against master 84dd6f98

Five lines were uncited when the check was installed. Three are real decisions
with citations verified against his messages, one is a false positive, and one
has no citation yet located.

| file:line | claim, in the file's words | attribution |
| --- | --- | --- |
| `896_delivery_code_settlement.sql:3` | "Owner decision 2026-12-06 00:34: keep the QR working, and add the six-digit code" | Owner, 2026-12-06 00:34:22, `wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUM1NkRGODExOEI2N0RBMEJFQ0VFOUNFRTU4MTEzNjYA` (voice note: keep the QR working and add a six-digit code, numbers only, no letters, for a phone with no camera). |
| `907_insurance_reassign_ledger_and_release.sql:486` | "The owner decided on 2026-12-06 06:10 (option B)" | Owner chose option B, 2026-12-06 06:10:27, `wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUM3Njc2NDYwQjE3OEEzQzQxNUIwNzQyOEZGMzQ0ODAA` - his entire reply is the letter "ب". The question he was answering, and the two options, were put by the agent at 06:06:03 (`wamid.HBgMMjAxMDY1ODcyMDcxFQIAERgSQjEzNzU2MEU2RTA0QTBEOTI0AA==`), which also stated "my opinion: B". The receipt at 06:10:31 (`wamid.HBgMMjAxMDY1ODcyMDcxFQIAERgSMjFBRDM2MEU3NzM1MTY2NUM3AA==`) is the agent restating the consequence: the commission goes to the captain who actually collected the cash. So the choice is his, the framing and the recommendation are the agent's, and the file's "(option B)" is accurate on both counts. |
| `907_insurance_reassign_ledger_and_release.sql:511` | "The obligation follows the cash (owner decision, 06:10)" | Same message and wamid as 486. |
| `892_service_reviews_public_grants.sql:31` | "policy - into the approved baseline, and cashier_policy_pin_drift() would stop" | Not a claim about him. "The approved baseline" is the policy baseline the function compares against. False positive of the approval pattern; nothing is owed here. |
| `910_704_repair_align_prod.sql:41` | "Prod data is DEMO data (owner clarification 2026-12-02)" | Citation not yet located. I searched every message of 2026-12-01 to 2026-12-03 in his own words for demo, test and real-data terms. Nothing from him says the production data is demo data. The only line on 2026-12-02 about demo shops is the agent's, at 13:01:18. |
