# Founder decisions - the register the code cites

Every line in `supabase/`, `lib/`, `test/` or `tool/` that says the founder decided,
approved, directed or corrected something names an entry here, by id, on that line.
`tool/check_founder_claims.py` enforces it and goes red on a claim with no entry.

## What this file is, and what it is not

It records **what he said**. It is not an ADR: an ADR records what we concluded, and
the confusion between those two is the defect this register exists for. When a decision
carries both, the entry keeps his sentence in `his words` and our reasoning in `what
the code does`, in separate columns, because a conclusion wearing his authority is
exactly what happened on 2026-12-19 when a header cited a "founder decision" that no
message carries.

`docs/DECISION_LOG.md` is a frozen archive - its own header says do not append or edit
it, and it has had no entry since 2026-12-05, which is part of why lanes started
writing decisions into code headers instead. New architectural decisions still go to
`docs/adr/`. This file is the narrower thing the code needs: a citable record of his
words.

## What a row means

- `message id` is the message that carries the decision, in the channel named beside
  it. `UNSOURCED` means no message has been found; the row then says what would end
  that state, and the claim is debt, not authority.
- **`SOURCED, CORRECTED`** means the decision is his, dated, and carried by a message
  here - but the sentence the code quotes is not that message. A decision that is his
  with the wrong words is a different failure from a decision that is not his, and a
  register that cannot tell those apart is not much of a register.
- **The checker proves an id exists in this file. Nothing in a file can prove a message
  id is real**, so the id is the reviewer's to check, and the register says so rather
  than implying a check that is not there.
- A row is never deleted. A decision he re-takes gets a new row that supersedes it, and
  the old row keeps its date.

## The backfill, and what it found

Every row below was backfilled from code on 2026-12-22, and at that point **not one of
them had a message id**. That is the finding, not an omission: ten decisions in the tree
attribute themselves to him, three of them quoting a verbatim sentence with a timestamp,
and none of the three sentences is in the message record we can see.

Two rows have ids now, both found on 2026-12-23 in the app chat: **DL-20261212-01** and
**DL-20261222-01**. The record was there all along and was being searched in the wrong
place - these messages are in the conversation transcript, not in the phone store, and a
query for the founder's own turns in a date window finds them.

**This correction does not shrink the debt, and the number belongs here rather than in a
report:** `tool/check_founder_claims_baseline.txt` still carries **70 founder claims and 29
production claims**, unchanged by this commit. The checker sources a claim by the id on the
**code line**, so an id in this file is not an id on the line, and the 70 stay baselined until
someone writes one there. A register that reads as fixed while the code is unchanged is the
same shape as the header it was built to catch.

What the two ids change, and what they do not: the pharmacy decision **is his**, and the
sentence the code quotes for it is **not what he said**. The other verbatim quotes still
do not resolve, so their rows still say `UNSOURCED` and the sentence stays quoted in `his
words`, which is the honest state: cited, and unverified. The record covers the phone,
WhatsApp and the app chat; it does not cover calls, or anything said to another person.

<!-- REGISTER:BEGIN -->
| id | date | channel | message id | his words | what the code does | cited at |
| --- | --- | --- | --- | --- | --- | --- |
| DL-20261209-01 | 2026-12-09 | not found | UNSOURCED | - | A captain's driving licence and vehicle registration are optional behind a platform switch that ships OFF, so an admin can approve a captain holding only a national ID, and the nightly expiry sweep stops holding offers while it is off. The header says "in the register"; the register has no entry after 2026-12-05. | 1317:4, 1317:56, 1317:121, 1317:761 |
| DL-20261211-01 | 2026-12-11 | not found | UNSOURCED | - | Appearance only: glass blur 18, the feathered hero, the black founder bottom bar, the removed «جميع الخدمات» page, the premium merchant card. Cited as approvals of named images and mockups, not of messages. | home_glass.dart:6,16,29,220,232; app_shell.dart:415; founder_bottom_nav.dart:11; genie_art.dart:4; home_module.dart:38; home_domain.dart:52; home_page.dart:307,617; home_top_area.dart:63,66,240,479,526; premium_merchant_card.dart:10,141; document_management_page.dart:307,383; driver_onboarding_page.dart:714; test/checkout_no_tip_widget_test.dart:14 (appearance rows are grouped here) |
| DL-20261212-01 | 2026-12-12 | app chat | 01MA7R09NNWXGPB9THRN4X5K63 | **Corrected on 2026-12-23.** The sentence this row used to carry - «أيوه — صيدلية مرخصة بس وبإثبات ترخيص», attributed to him at 11:27 EET on 12 December - **is not in the message record, and it is not what he said.** What he said, on 19 December at 20:11:10 EET: «شايف ان ده مخالف اننا نخلى الصيدليه تاجر بكل امتيازات التطبيق داخل التطبيق وده هيأثر علينا فى جوجل بلاى ولا الافضل يفضل زى مانا اقترحت ؟» - a question about the Play risk of a full pharmacy merchant, and a reminder that the narrower shape was **his own proposal**. | A licensed pharmacy only, and with licence proof: the gate, its six server closures (1366 R1-R6) and the remaining deltas. The decision is his and dated; **the sentence in the code is not**, and the difference is the point of this correction. | 1355:11, 1355:785; 1366:3; 1382:4; rollback/1355:47; tests/1355:3, 1366:3, 1382:3; merchant_pharmacy_license_page.dart:252 |
| DL-20261212-02 | 2026-12-12 | not found | UNSOURCED | «الكاشير بيغير حاله الاوردر من تم استلام الطلب الى جارى التجهيز...» - quoted as 21:46 EET. Not in the message record. | The cashier moves an order from received to preparing, and the captain's QR scan starts the delivery. | 1375:3; tests/1375:2; tool/lanes.txt:209; 1384:14 (the same timestamp, cited as approving the CEO proposal); 1398:9 |
| DL-20261212-03 | 2026-12-12 | not found | UNSOURCED | Tip sentence quoted in 1372:11 as verbatim, Elsayed, 16:38 EET. Not in the message record. | Tips are off-platform: no tip is recorded anywhere, the API refuses a non-zero tip, and the wallet has no tip earning. | 1372:11,104,114,151,168; rollback/1372:10; tests/1372:4; tests/749:3108,4990; tests/sql_test_gaps_cash_window:189; wallet_transaction.dart:7; supabase_wallet_data_source.dart:54; wallet_page.dart:148; wallet_transactions_page.dart:205; daily_target_card.dart:14; test/features/driver/daily_target_card_test.dart:31; test/features/wallet/domain/entities_test.dart:11; test/features/customer/clean_tester_customer_defects_test.dart:61; test/no_tip_recording_guard_test.dart:5; tool/lanes.txt:196 |
| DL-20261213-01 | 2026-12-13 | not found | UNSOURCED | «اى محل مفيش فيه برنامج كاشير يبدء مسح ال qr من برنامج التاجر...» - quoted. Not in the message record; he sent no messages at all on 13 December. | At a shop with no cashier program, the pickup QR is scanned from the merchant app under the merchant's own account. | 1379:3; tests/1379:2 |
| DL-20261213-02 | 2026-12-13 | not found | UNSOURCED | - | Launch is cash on delivery only: InstaPay, Vodafone Cash, the wallet and cards ship switched off. | 1377:3 |
| DL-20261219-01 | 2026-12-19 | not found | UNSOURCED | - | The customer Services directory shows a pharmacy as an address, a map pin and a phone to call, with no prices and no ordering. Written by a lane of this team (39246ddb56), not by him. | 1407:3, 1407:72 **Superseded in reading, not in fact:** the directory is a lane's narrowing, and the flow he asked for is DL-20261222-01. |
| DL-20261222-01 | 2026-12-22 | app chat | 01MAFKS6HAS9Y641T18BS5NHK7 | «انا الى قلت وقلت ان ارسال الروشته يكون داخل الشات بين العميل وشات الصيدليه فى التطبيق» - 21:31:18 EET, said as a requirement he believes he has already given. | A prescription is sent inside a chat between the customer and that pharmacy, in the app; the pharmacy prices it and the invoice carries delivery. **Not built.** No prescription upload, no quote, no merchant-side request list and no delivery route for it exists in `lib/`; the pharmacy is a directory (DL-20261219-01). This row is the decision; the code does not carry it yet. | none - the feature is unbuilt, tracked as todo-01MAFKSCCSHFF15QFP156V5KDB |
<!-- REGISTER:END -->

## What would end each UNSOURCED row

- **DL-20261209-01, DL-20261213-02** - a message is found, or he re-takes the decision
  and the new row carries the id.
- **DL-20261211-01** - the same, per image: the entries name images and mockups, so an
  approval can be sourced by the message that carried the image.
- **DL-20261212-02, DL-20261212-03, DL-20261213-01** - a verbatim quote
  is the strongest citation the tree has and these four do not resolve. They end when
  the sentence is found in a channel we can see, or when he is asked and confirms or
  denies it, and the row then says which.
- **DL-20261212-01** is no longer in this list: it is `SOURCED, CORRECTED`. The quoted
  sentence still does not resolve and the code still quotes it; what changed is that
  the decision behind it is now carried by a message we can read, and the row says so.
- **DL-20261219-01** - the same, and the database comment now says "scope decision"
  rather than claiming his authority (#2102), so what remains is the file's header,
  which R17 keeps.

## Adding a row

1. Find the message. If there is none, say `UNSOURCED` and write the sentence that
   would end it.
2. Put **his sentence** in `his words`, exactly as he wrote it, and **our reasoning** in
   `what the code does`. Never merge them.
3. Name the id on the code line: `-- Founder decision DL-YYYYMMDD-NN: ...`.
4. `python3 tool/check_founder_claims.py` must pass, and the baseline must shrink by
   whatever line the new id just sourced.

## Claims about production

A header that says "not applied" with no query behind it is the same failure as a
header that says "founder decision" with no message behind it: a document asserting a
state nobody measured. On 2026-12-22 `1382:48` and `:57` said 1366's six server
closures were unapplied; they are applied. That line sent a reader looking, and it
would send the next one looking too.

So a production claim names a measurement row, by id, on the line. A row carries the
query that decided it, the date it ran and the result, and it says what it did not
cover - because the measurement below verified that six objects are present and shaped
like 1366, and did not verify that no later file undid them, and that difference is the
whole point of writing it down.

<!-- MEASUREMENTS:BEGIN -->
| id | date | what was claimed | the query that decided it | result | what it did not cover |
| --- | --- | --- | --- | --- | --- |
| PM-20261222-01 | 2026-12-22 | "1366's six server closures are unapplied in production" - `1382:48`, `1382:57` | **Q1 and Q2 below**, run read-only in the project's SQL editor as the project role, with no role or GUC change, on 2026-12-22. Two statements, not seven: R1-R6 are arms of one `UNION ALL` in Q1, and the registry rows plus the corroborating text came from Q2. | All six present and shaped like 1366: R1 the view predicate with the owner arm, R2 the two restrictive policies by name, R3 `_product_is_medicine` carrying the category arm, R4 `pos_sales_medicine_guard` plus PHARMACY_LICENSE in `staff_create_walk_in_sale`, R5 `cashier_sync_push` carrying both, R6 `PHARMACY_LICENSE_APPROVE` in all three vocabularies. The registry carries its row: 1366 `1366_pharmacy_license_gaps`. | These are definition reads: they prove the objects are present and shaped like 1366, not that a later file did not replace them. Measured, and not rounded up to "verified". |
<!-- MEASUREMENTS:END -->

`1382` is an applied file, so R17 keeps its bytes and the false sentence stays in it.
The correction is this row and the paragraph in `1416`'s header; a reader who opens
`1382` still sees the claim, and one number later sees the measurement.

### The two statements behind PM-20261222-01, verbatim

Q1 - the six closures. Read-only, project SQL editor, project role, no role or GUC
change, 2026-12-22.

```sql
with fn as (select p.proname, p.prosrc from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public')
select 'R1 storefront excludes pharmacy' item, case when to_regclass('public.merchant_storefront') is null then 'NO VIEW' when pg_get_viewdef('public.merchant_storefront'::regclass,true) ilike '%pharmacy%' then 'APPLIED' else 'NOT APPLIED' end verdict
union all select 'R2 restrictive merchants policy', case when exists(select 1 from pg_policies where schemaname='public' and tablename='merchants' and permissive='RESTRICTIVE' and coalesce(qual,'') ilike '%pharmacy%') then 'APPLIED' else 'NOT APPLIED' end
union all select 'R3 _product_is_medicine category arm', case when not exists(select 1 from fn where proname='_product_is_medicine') then 'NOT APPLIED' when exists(select 1 from fn where proname='_product_is_medicine' and prosrc ilike '%_medicine_category_match%') then 'APPLIED' else 'PARTIAL' end
union all select 'R4 pos_sales medicine trigger', case when exists(select 1 from pg_trigger t join pg_class c on c.oid=t.tgrelid where c.relname='pos_sales' and not t.tgisinternal and pg_get_triggerdef(t.oid) ilike '%medicine%') then 'APPLIED' else 'NOT APPLIED' end
union all select 'R4b staff_create_walk_in_sale license check', case when exists(select 1 from fn where proname='staff_create_walk_in_sale' and prosrc ilike '%PHARMACY_LICENSE%') then 'APPLIED' else 'NOT APPLIED' end
union all select 'R5 cashier_sync_push replay exempt', case when not exists(select 1 from fn where proname='cashier_sync_push') then 'NO FUNCTION' when exists(select 1 from fn where proname='cashier_sync_push' and prosrc ilike '%pos_sales%' and prosrc ilike '%PHARMACY_LICENSE%') then 'APPLIED' else 'NOT APPLIED' end
union all select 'R6 PHARMACY_LICENSE_APPROVE in vocabularies', case (select count(*) from fn where proname in ('get_admin_permissions','get_permission_matrix','_valid_permission') and prosrc ilike '%PHARMACY_LICENSE_APPROVE%') when 3 then 'APPLIED' when 0 then 'NOT APPLIED' else 'PARTIAL' end
order by 1;
```

Q2 - the registry rows, and the text that corroborates Q1's verdicts.

```sql
select 'registry 1366' item, coalesce((select string_agg(version::text||' '||name, '; ') from supabase_migrations.schema_migrations where version::text like '1366%'),'<no row>') verdict
union all select 'registry 1355/1356', coalesce((select string_agg(version::text||' '||name, '; ') from supabase_migrations.schema_migrations where version::text like '1355%' or version::text like '1356%'),'<no row>')
union all select 'registry 1382', coalesce((select string_agg(version::text||' '||name, '; ') from supabase_migrations.schema_migrations where version::text like '1382%'),'<no row>')
union all select 'storefront pharmacy arm', coalesce((select substring(pg_get_viewdef('public.merchant_storefront'::regclass,true) from greatest(position('pharmacy' in pg_get_viewdef('public.merchant_storefront'::regclass,true))-90,1) for 210)),'<no match>')
union all select 'restrictive merchants policies', coalesce((select string_agg(policyname||' ['||cmd||']', '; ') from pg_policies where schemaname='public' and tablename='merchants' and permissive='RESTRICTIVE'),'<none>')
union all select 'pos_sales medicine trigger', coalesce((select string_agg(t.tgname,', ') from pg_trigger t join pg_class c on c.oid=t.tgrelid where c.relname='pos_sales' and not t.tgisinternal and pg_get_triggerdef(t.oid) ilike '%medicine%'),'<none>');
```

Three things a reader needs before re-running either of them:

- **Re-running one arm means filtering on `item`.** R1 to R6 are one `UNION ALL`, so
  "the query behind R2" is an arm of Q1, not a statement of its own.
- **Q2's first version errored with 42703** - it selected `applied_at` from
  `supabase_migrations.schema_migrations`, and that column does not exist on this
  database. The text above is the version that produced the output. A reader who
  re-runs the first shape gets an error rather than an answer, and will conclude the
  measurement was wrong.
- **The `permissive='RESTRICTIVE'` filter in Q1 is the test, not a narrowing.** Without
  it the read returns every `merchants` policy and proves nothing, and it would come
  back green-looking and mean nothing.
