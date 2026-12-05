# Owner Decisions Ledger — 2026-12-04

**Owner:** Abqarino (عبقرينو). **Guard:** the Owner-Decisions Guard (حارس قرارات المالك), appointed by the owner 16:16 EET, charter `~/workspace/delwaqty-org/OWNER_DECISIONS_GUARD.md`.
**Built:** 2026-12-04 ~16:30 EET. **Updated:** 2026-12-05 ~10:29 EET (D-117..D-118 added — top-3 ideas execution + scripted DB-apply order; Q-08 opened (restructure shape, unpicked); D-114..D-116 added — Q-07 answered, deadline <3h, 4 speed-ups; X-DT-22..27 cross-referenced; Q-07 ANSWERED; D-108..D-113 added — 01:31 Q-05 scope + morning org rules 08:35–09:04; O-4 corrected in X-DT-20; DT-20 addendum draft verified against X-DT-20; DT-19/20/21 cross-referenced in a new non-owner section below + v11 guard ruling recorded on D-107; D-89..D-107 added 08:45 EET — settlement decisions 21:01–01:35, all UNVERIFIED, sources DESIGN.md v12 + MEMORY.md/daily logs; D-86..D-88 added 2026-12-04 ~20:35 EET — settlement flow, commission split, empty-wallet grace, from the voice call 20:31–20:34 EET; Q-04/Q-05 ANSWERED — D-83, D-84; D-72..D-82 + Q-04/Q-05 added in the daily sweep ~18:30 EET; D-36 vs D-66 tension resolved — D-36 stands, pending execution).

## How to use this ledger (mandatory)

1. **Check BY ITEM NUMBER** before telling the owner anything about what he decided or approved. Similar wording is NOT the same item.
2. If the item is **not in this ledger**, the answer is **"not recorded"** — never guess, never answer from a summary.
3. **One wording for all channels:** the message to the owner in the main chat is the same wording the WhatsApp worker relays. No re-writing from memory.
4. If two records disagree, **STOP**. Nobody answers the owner until the guard resolves it from the original message.
5. **Status meanings:** `VERIFIED` = the guard read the owner's original message (chat.read_messages, turn/message id on file) or a verbatim citation of it. `UNVERIFIED` = recorded in `~/MEMORY.md` / `~/memory/2026-12-04.md` with quoted words, original message not located in this pass — treat as recorded, not proven; verify before relying on it for a new answer to the owner.

## The confusion this ledger exists to prevent — READ FIRST

- **ADM-005 (money approvals) ≠ B13 / ADM-002 (managing other admins).** They sound alike. They are different items.
  - **ADM-005 — DECIDED 08:35 EET (D-31):** the owner approved all 7 money fixes ("موافق على الكل . نفذ"), item 7 being: delegate money approvals to finance admins holding the granted codes.
  - **B13 / ADM-002 — ANSWERED 16:51 EET (D-62, D-63):** a delegate admin may appoint admins ONLY below his own level, ONLY if he holds the appointment permission, and NEVER with permissions equal to his own; cannot promote himself, same-level, or above. Finance-admin permission is granted via settings (admin appointment), NOT by code.
  - **15:58 EET (D-60) refines D-31:** the owner grants the money-approval permission himself — he stays the controller. **16:51 EET (D-63) refines D-60:** the finance-admin permission is granted via settings, NOT by code; an admin holding the grant permission may grant the finance-admin permission to another admin. ✅ **Tension RESOLVED 16:56 EET (D-71):** the granting authority is the owner's PER-PERMISSION grant — a delegate may grant the finance-admin permission ONLY if the owner explicitly gave him that specific permission; if the owner removed it, he cannot. D-60 stands as the default (the owner is the source of every appointment permission); D-63's delegate granting applies only within the permissions the owner granted. Cite D-71 for the granting rule.
- **The incident (LESSON-005):** 15:54 EET the owner asked what slipped re the 3 guard-less merges. In the main chat he was wrongly told #687 had decided his open B13 question; on WhatsApp he was correctly told the contents were owner-approved and only the Guard PASS was missing. He caught it 15:59 EET: "على الواتس انت قلت حاجات تانيه 😅". Cause: answered from a similar-sounding summary, no item-number check. The main agent corrected itself in the main chat the same hour.

## Decisions (chronological)

### D-01 — 00:19 EET — main chat (voice) — UNVERIFIED
**Words (as recorded):** owner wants the 25-person simulation village to run on an internal simulator on Muse's side (Flutter SDK + headless app), away from his phone.
**Meaning:** simulation runs on Muse's side, not the owner's phone.

### D-02 — 00:21 EET — main chat (voice) — UNVERIFIED
**Words (as recorded):** owner ordered testing on PROD (delwaqtyapp, ref bttnlkmwhorjamzemwda), NOT staging, to find the real problems.
**Meaning:** target changed from internal simulator to prod. Prod data is still demo (owner clarification 2026-12-02). Guardrails: test accounts only, no destructive writes, no load/stress, anon key only, service_role never wanted.

### D-03 — 00:33 EET — main chat (voice) — UNVERIFIED
**Words (as recorded):** commission/settlement are recorded AFTER the captain collects the cash, not at delivery (cash orders).
**Meaning:** settlement trigger = cash collection. Implemented as migration 708, PR #538 (merged).

### D-04 — ~00:54 EET — main chat (voice) — UNVERIFIED
**Words (as recorded):** "تمام نظف" (after asking what "تقليم" means).
**Meaning:** #493 prune cleanup approved — may proceed through the normal gates (green CI + GOs by blob before merge; publish still on his word).

### D-05 — ~00:55 EET — main chat (voice) — UNVERIFIED
**Words (as recorded):** "انت المدير بتاع الليلة دي" — test the WHOLE platform completely, find all problems, assign tasks and distribute work across the team; grow the team much bigger for speed.
**Meaning:** Muse is the manager for the night. Dedicated teams: (1) QA/reviewers, (2) team-development, (3) HR recruiting, (4) cashier, (5) design, (6) ideas.

### D-06 — ~00:58 EET — main chat (voice) — UNVERIFIED
**Words (as recorded):** "نفرم المنصة فرم" — work on EVERY finding/note from the tests, no note left unfinished, highest quality.
**Meaning:** exhaustive testing standard: test chat between every role pair + voice messages; hunt the smallest problems (hidden UI, missing images, bad shapes, wrong fonts, wrong language).

### D-07 — ~00:59 EET — main chat (voice) — UNVERIFIED
**Words (as recorded):** dedicated testing team for the grinding; dedicated team testing the cashier, orders, adding products and everything — simulate a real person; hunt deficiencies, not just bugs — any missing/forgotten feature anywhere is logged as a task with an owning team.
**Meaning:** real-person testing + feature-gap hunting as standing work.

### D-08 — ~01:03 EET — main chat (voice) — UNVERIFIED
**Words (as recorded):** NEVER report to the owner with programming terms like "migration" — explain simply and fully; code reviewers review A to Z, every line; nothing is left until the whole program is fully tested.
**Meaning:** plain-words Arabic reporting, no jargon; full review standard.

### D-09 — 01:18 EET — main chat (voice) — UNVERIFIED
**Words (as recorded):** captain puts an initial balance in his wallet to work (deducted during work; platform takes 7%); merchant same; cashier pays the owner directly (Vodafone Cash / InstaPay to the owner's number, receipt screenshot on WhatsApp, owner activates the subscription). CUSTOMER wallet stays INACTIVE — customers pay cash only.
**Meaning:** wallet model: wallets for merchants/captains (preload, 7% commission); customer wallet OFF, cash-only checkout.

### D-10 — 01:21 EET — main chat (voice) — UNVERIFIED
**Words (as recorded):** no guest access in the customer app at all — registration is mandatory, directly.
**Meaning:** guest login removed by design (a guest could order and cancel after the captain is dispatched).

### D-11 — 01:26 EET — main chat (voice) — UNVERIFIED
**Words (as recorded):** the project pull is another program's job (app on his phone); Muse is not to think about project-pull/phone updates at all.
**Meaning:** phone-backup topic CLOSED. Muse stays on its own work.

### D-12 — 01:38 EET — main chat (voice) — UNVERIFIED
**Words (as recorded):** give Muse permission for anything it needs so it stops asking — he already fully agrees.
**Meaning:** blanket permission re-affirmed. Standing limits remain facts, not permission questions: publishing needs his word; money needs his approval; new service connections need his one-time sign-in; GitHub write approval cards can only be tapped by him.

### D-13 — 02:33 EET — main chat — UNVERIFIED — REQUEST DECLINED
**Words (as recorded):** owner asked Muse to save his own admin account password in memory until he says forget it, and to appoint an agent to test with it.
**Outcome:** DECLINED by Muse (credential rule: passwords are never stored in memory or files, even on the owner's instruction). The password was used once transiently 03:04 EET for the approvals + promoting the sim-customer test account to admin; the owner's account/password are not to be used again. Owner will rotate the password when development completes.

### D-14 — 07:50 EET — WhatsApp — VERIFIED
**Words (exact):** "1- رقم الانستا وفودافون كاش هوا ده 01065872071 2- رقم الكاشير الى يحولو ايصال التاكيد عليه بعد الدفع على انستا باى او فودافون كاش 01555570885 3- لو النسخه جاهزة بعد الاختبارات والتحسين وحل المشاكل باقصى درجه ممكنه نزل التحديث للمستخدمين"
**Meaning:** receiving number for InstaPay + Vodafone Cash is 01065872071; cashier payment-confirmation number is 01555570885 (corrects the misheard spoken 01455570885). (Turn id `9141b011-b366-8da7-a828-536cc28cb410`.)

### D-15 — 07:50 EET — WhatsApp — VERIFIED
**Words (exact):** same message as D-14, item 3: "لو النسخه جاهزة بعد الاختبارات والتحسين وحل المشاكل باقصى درجه ممكنه نزل التحديث للمستخدمين"
**Meaning:** CONDITIONAL publish word: release the update to users when the version is ready after tests, improvements, and fixing problems to the maximum degree possible. NOT an immediate publish — the version is not ready yet. (Turn id `9141b011-b366-8da7-a828-536cc28cb410`.)

### D-16 — 07:53 EET — WhatsApp — VERIFIED
**Words (exact, truncated in the record at the tail; assistant's restatement confirms the full sense):** "1- العميل مش بيرد الكاش بعد الاستلام وتسليم الكاش الا فى حاله لو هيرجع الاوردر وطلب استرجاع للاوردر وهوا الاوردر بحاله جيده ويكون الاوردر مش اكل او شرب وقتها الاسترداد بيتم بشكل طبيعى يعنى اى حاجه بيتم استردادها ويتحمل العميل تكلفه التوصيل للطلب وتكلفه تو[صيل الإرجاع]"
**Meaning:** no cash refund after the customer receives the order and pays cash, EXCEPT a return — the order must be in good condition and NOT food or drink; then the refund proceeds normally (goods price refunded) and the customer bears BOTH delivery costs (original + return). Implementation pending (cash return/refund flow must be built; current code refunds to wallet and the customer wallet is OFF). (Turn id `4f88e3b9-1fe8-8d40-bab8-d6d556ebc94d`.)

### D-17 — 08:00 EET — WhatsApp — VERIFIED
**Words (exact, truncated in the record at the tail; assistant's restatement confirms the full sense):** "2- ايوة التاجر والكابتن بيكلمو بعض للاتفاق على سعر التوصيل قبل اظهار الفاتورة للعميل ويتم ذلك فى وقت التجهيز للطلب وظهور للعميل بانه جارى حساب التوصيل وتجهيز المنتج وحين الانتهاء من التواصل يتم ظهور الفاتوره للعميل بقيمه المنتج الاجمالى مع سعر التوصيل ويظ[هر ...]"
**Meaning:** merchant↔captain chat: YES — build it. Merchant and captain agree on the delivery price BEFORE the bill is shown to the customer. Flow: during preparation the customer sees "calculating delivery + preparing the product"; when the agreement is done the bill appears (goods total + delivery price) and the customer sees "delivery pricing finished" while "preparing the product" stays; when ready the status changes; when the captain picks up, the customer sees "delivering" and the route is shown. A captain may carry MORE THAN ONE order from the same merchant. Delivery price FIXED at 15 EGP platform-wide; the owner can change it via a setting (Google auto-pricing or manual). Implementation pending. (Turn id `a9609547-f662-86d7-ad37-e70186ad2d7b`.)

### D-18 — 08:01 EET — WhatsApp — VERIFIED
**Words (exact):** "تمام اجلها ونظف الكود"
**Meaning:** promo codes POSTPONED until after launch, and clean the code — remove/disable the promo-code paths so they can't be used at launch. (Turn id `a3f6b4ba-5c77-82bc-b5d3-18fac541e4d3`. The preceding question, item 3, was: "شايف ان اكواد الخصم دى هيبقى ليها شغل فى التطبيق فى اول تشغيلنا ولا ناجلها لبعدين ؟")

### D-19 — 08:01 EET — WhatsApp — VERIFIED
**Words (exact):** "٤ المحلات التجريبيه يبقى عندى فى لوحه الادارة امكانيه ازالتها كليا عشان لما ابدء تشغيل فعلى هخش انظفهم بنفسى من حساب الاونر"
**Meaning:** the admin panel must have the ability to remove demo shops COMPLETELY; the owner will clean them himself from the owner account when real operation starts. Not hidden now, not deleted now — the removal tool must exist. Implementation pending (PR #571, batched B7b). (Turn id `cd84924d-347f-8c55-848d-590f45902482`.)

### D-20 — 08:04 EET — WhatsApp — VERIFIED
**Words (exact, item 7 of the owner's numbered message):** "٧ استنى مش هننشر دلوقتى على جوجل بلاى هناجلها شهرين كده وممكن اقل من كده كمان"
**Meaning:** do NOT publish on Google Play now — postpone about two months, maybe less. No $25 payment now. (Turn id `10397b59-bcee-8a52-a32a-39c2eaa6a9df`.)

### D-21 — 08:04 EET — WhatsApp — VERIFIED
**Words (exact, item 8 of the same message as D-20):** "٨ انشر دعوتك على فيس بوك فى الجروبات الخاصة ب ال ai عشان نجيب توكينز كتير جديده"
**Meaning:** post the Muse invite on Facebook in the AI groups to bring in many new tokens. (Turn id `10397b59-bcee-8a52-a32a-39c2eaa6a9df`.)

### D-22 — 08:07 EET — WhatsApp — VERIFIED
**Words (exact):** "انشر مجهول"
**Meaning:** post ANONYMOUSLY — the owner's identity stays hidden. (Turn id `c3ef2da9-2ddb-8bd5-8a3b-2e5b4bcebd1c`.)

### D-23 — 08:08 EET — WhatsApp — VERIFIED
**Words (exact):** "جامد نفذ ياحبيب قلبى 😘"
**Meaning:** unified design APPROVED and execute it — GlassCard radius 24, brand purple #5B3DF0 → #8B5CF6, Arabic-first, glass-frosted on purple. (Turn id `1d0a9e26-bd95-42dd-85e0-e4a6c8e08dfb`. The invite post was published anonymously 08:08 EET in the "Muse AI" Facebook group, code S3MB3D.)

### D-24 — 08:11 EET — WhatsApp — VERIFIED
**Words (exact):** "اكتب الكود فى المنشور وفى الجروبات الانجليزى اعمل التصميم بالانجليزى للصوره S3MB3D"
**Meaning:** write the code in the post; in the English groups make the image design in English. Invite code: **S3MB3D**. (Turn id `0f8cbd1a-5cb9-4a03-85fe-5d3a4b3ce6d3`.)

### D-25 — 08:13 EET — WhatsApp — VERIFIED
**Words (exact):** "زى الفل شطور كمل نشر فى كذا جروب وانضم لجروبات الذكاء الصناعر عشان ننشر الكود بتاعنا 😃"
**Meaning:** continue publishing in several groups and join AI groups to spread the code. (Turn id `b9ddf54c-1d3c-4b5b-a3a0-45c2ba1dfd24`.)

### D-26 — 08:16 EET — WhatsApp — VERIFIED
**Words (exact, owner describing flexible selling units, then approving):** "البيع بكل فئات الميزان من اصغر فئه الى الكيلو ونقدر نختار مزيج من الاصغر والكيلو واكتر من فئه فى نفس الوقت بالاضافه للبيع بالنقود مثل العطارة بخمسه و بعشرة وب خمستاشر واكتر بالربطه و بالوحده الواحده ... شاطر اعتمد ده بقا 😅"
**Meaning:** flexible selling units APPROVED — sell by every scale unit from the smallest to the kilo, and mix several units at once; sell by money amounts too (e.g. 5, 10, 15 EGP, like a spice shop), by the bundle, and by the single piece. (Turn ids `cf6e0d7b-c1bc-83a1-a9e5-3ce2dc0d7eb` and `9c9c8ae8-d0a5-4ec0-9a1a-bc8ecf9b6e7c`.)

### D-27 — 08:17 EET — WhatsApp — VERIFIED
**Words (exact):** "اول ٥٠ دعوة ب توصيل اسبوعى مجانى على الاوردرات وطبعا لازم الى هوا دعاهم كلهم يعملو لو طلب واحد بعد انضمامهم خلال اول شهر بعد كده تتوقف الميزه دى من غير ما يعرف ونادرا ما حد هيحقق الشروط دى 😅"
**Meaning:** referral benefit: the first 50 inviters earn FREE weekly delivery on orders, IF every person they invited makes at least one order within the first month after joining; after that the benefit stops silently (without telling them). Very few will meet the conditions. (Turn id `dd54de3b-2e70-4e60-94b0-b4e33bc6a4a6`.)

### D-28 — 08:19 EET — WhatsApp — VERIFIED
**Words (exact):** "لازم قبل ما تعمل ده تدرس السوق كله فى البيع بيكون فئاته اى وننفذها عندنا"
**Meaning:** market study FIRST, before building selling units — study all the market's selling units and implement them here. (Turn id `8ca6bf0d-9c0b-4b48-98eb-b2e7b09e9ce1`.)

### D-29 — 08:23 EET — WhatsApp — VERIFIED
**Words (exact):** "زى الفل نفذ"
**Meaning:** selling-units build confirmed — execute it. (Turn id `c3eefc35-b0b0-4e5e-85bb-0da6a58d9f40`.) **Open sub-questions** (owner sign-off still open; study defaults in use, NOT owner answers): fish by the piece?; الوقية (1250g rung) as a unit?; half egg carton (15)?; whole chicken — final-weight settlement at delivery?; bundle with weight?

### D-30 — 08:24 EET — WhatsApp — VERIFIED
**Words (exact):** "الملخص ده طبيعى هتعمله وهتنظف الايميل اول باول. ثانيا ربط chatgpt ده لو احتاجته قولى وده مهم عشان تاخد وتدى معاه فى الكلام بس تصميماتك احلى منه فين بقى قرار الفلوس كمان"
**Meaning:** (1) daily Gmail summary: yes, do it as routine, and clean the email as you go. (2) ChatGPT connection: only if needed — ask him first (important so he can talk back and forth with it; his designs are nicer than ChatGPT's). (3) "فين بقى قرار الفلوس كمان" — where is the money decision too (prompting the 08:35 money approval). (Turn id `a1b8fb2d-9d1b-4e7a-91a3-5d51e4b1aa79`.)

### D-31 — 08:35 EET — WhatsApp — VERIFIED
**Words (exact):** "موافق على الكل. نفذ"
**Meaning:** ALL 7 money items APPROVED — execute them. The 7 items (as listed to the owner in the assistant's reply): (1) suspended merchant blocked from creating orders (migration 690); (2) mobile POS transactions recorded as paid (691); (3) cash-received + change recording (692); (4) receiving transfer number mandatory on every money operation (693); (5) commission-less invoices fixed + backfill (698); (6) overpayment/discount guards + Arabic messages (700); **(7) ADM-005: delegate money approvals to finance admins holding the granted codes (migration 687)**. (Turn id `c6e7b6c7-3c40-41f6-8d25-6d0efc95b5b4`, msg `7dc4e648`.)
⚠️ **Do NOT confuse with B13/ADM-002 (Q-01, still open).** D-31 approves the money delegation (ADM-005). It does NOT decide whether a delegate admin may manage other admins.

### D-32 — 08:44 EET — WhatsApp — VERIFIED
**Words (exact):** "ابدء بالكل وايه حاجه ناقصه ضيفها ولو اتزنقت فى قرار كبير جدا بلغنى ولو قرار صغير وانت شايف الافضل نعمل اى اعمله على طول بخبرتك من السوق وخبرتك كمبرمج احترافى. وتابع معايا كل التحديثات الى بتتم اول باول من كبر الفريق وكل ما تحتاجه من فرق وكمل على نفس الوتيره بالسرعه والجوده الى بداءت بيها"
**Meaning:** start with EVERYTHING; add anything missing; VERY BIG decision → tell him; small decision → decide it at once with market + professional experience; follow up on EVERY update; grow teams as needed; keep the same speed and quality. (Turn id `b2f2c2ae-4ddb-45e5-95d2-33b3fb5fe1b4`.)

### D-33 — 08:46 EET — WhatsApp — VERIFIED
**Words (exact):** "لا انا عايز كل حاجه تتم انهارده مفيش تاجيل عشان كده بقولك كبير الفريق واضغط بكل طاقتك"
**Meaning:** everything done TODAY — no postponement; grow the team and push with full energy. (Turn id `d4b4d4c8-0d28-43e5-b6f9-8e5a6c3a2d1b`.)

### D-34 — 08:48 EET — WhatsApp — VERIFIED
**Words (exact):** "تابعنى لحظه بلحظه مش كل ساعتين وتقرير عن الى بتعمله وعن الفريق وحجمه ومين شغال ومين واقف ولازم يبقى فيه حد للتنظيم فريق تنظيمى لجعل الاعمال تتم بسرعه وجوده عاليه وبدون تضارب"
**Meaning:** follow up MOMENT BY MOMENT, not every two hours; report what is being done, team size, who is working and who is stopped; there must be an organizational team (PMO) to make work fast, high quality, and conflict-free. (Turn id `e6f6f6a0-1f3a-45e7-a8b9-0e7a8b9c0d3e`.)

### D-35 — 08:54 EET — WhatsApp — VERIFIED
**Words (exact):** "تمام رفضت الطلب"
**Meaning:** the ban request (id 25e05a3d) was REJECTED by the owner himself, in the app. (Turn id `f7f7f7b1-2e4b-56f8-b9c0-1f8a9c9d0e4f`.)

### D-36 — 08:59 EET — WhatsApp — VERIFIED
**Words (exact):** "أخفي المحل"
**Meaning:** HIDE the demo "owner" shop (suspend/hide — not delete; deletion is the owner's own job, D-19). (Turn id `f0c2ce06-8ba5-4e9d-a5b3-1f9ddafab8e2`.)
✅ **Guard resolution 18:30 EET (daily sweep):** the Follow-up Guard claimed D-36 is SUPERSEDED by D-66. NOT superseded — D-66 adds the owner-dashboard removal setting (the tool); D-36 still stands as the immediate action. **Status: PENDING EXECUTION** — the hide is the owner's own action from his phone, not yet done. Do NOT tell the owner the phone suspension is cancelled.

### D-37 — 09:30 EET — WhatsApp — VERIFIED
**Words (exact):** "تمام نفذ"
**Meaning:** selling-units route = website-only (choice ب per the relay record: website-only route). Website-only continues; clones are NOT used for work. (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id. The option mapping (choice ب = website-only) rests on the relay record and MEMORY.md; the words themselves are verified.)

### D-38 — 09:35 EET — WhatsApp — VERIFIED
**Words (exact):** "طيب ماتسوف موضوع النسخ ده وتابعهم فيها ممكن تكون افضل واقوى واحسن"
**Meaning:** do NOT postpone the clone topic — follow up on it; clones might be better/stronger. Website-only continues in parallel; the clone route is pursued as a separate investigation. (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-39 — 12:13 EET — WhatsApp — VERIFIED
**Words (exact):** "منتظر منى اى قرار واقف عليا فيه بس اختار الانسب دايما"
**Meaning:** standing rule — always choose the most suitable option; he is only waited on for decisions that are genuinely stuck on him. (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-40 — 12:15 EET — WhatsApp — VERIFIED
**Words (exact):** "ما هيا اتضافت فعلا وخد عندك قاعده جديده متسالنيش الا لما تتاكد ان السؤال الى هتساله فعلا وانت شفته من لحظه ولا من فترة كبيرة ومحتاجك تتاكد وبعدها تسال"
**Meaning:** VERIFY-BEFORE-ASKING rule: the receiving accounts were already added — do not ask him unless you have verified the question yourself, whether you just saw it or a long time ago, and still need to confirm. (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-41 — 12:19 EET — WhatsApp — VERIFIED
**Words (exact):** "قلتلك ليه يوم او اتنين الوقت ده كبير جدا قلتلك نشتغل كله بالتوازى ونخلص كل حاجه ليه العطله كل اللى بتقوله ده يخلص فى وقت قليل على فكرة"
**Meaning:** pushback on a 1–2 day estimate — too long; work EVERYTHING in parallel and finish it all; what was quoted takes little time. (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-42 — 12:21 EET — WhatsApp — VERIFIED
**Words (exact):** "طيب الى واخد عطله معاك ده اولويتك تزودله فريق عشان السرعه والانتاجيه تكون اعلى"
**Meaning:** priority rule: whatever is delayed gets a team added to it, so speed and productivity go up. (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-43 — 12:22 EET — WhatsApp — VERIFIED
**Words (exact):** "جامد اعتمد"
**Meaning:** receiving-wallets redesign mockup APPROVED. (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-44 — 12:23 EET — WhatsApp — VERIFIED
**Words (exact):** "سرع كل العمليات متوقفش لحظه والفريق الى يتخنق ادعمه بفريق اخر فورا لمساعدته"
**Meaning:** speed rule: speed up ALL operations, never stop for a moment; a team that chokes gets an immediate supporting team. (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-45 — 12:26 EET — WhatsApp — VERIFIED
**Words (exact):** "شغل معاك فريق ريبورتينج سريع بحاله الفريق معاك عشان الاتش ار وانت تاخد قرارات فوريه بنجدتهم وكمان فريق الافكار لازم يطلع افكار وفريق الاستشاريين انشئهم لو مش موجودين وكمل انت معايا عشان نخلص"
**Meaning:** start a fast REPORTING team on team status (so HR + the owner take instant rescue decisions), an IDEAS team (must produce ideas), and a CONSULTANTS team (create them if they don't exist). (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-46 — 12:33 EET — WhatsApp — VERIFIED
**Words (exact):** "سؤال معلق ومهم يا عبقرينو: أطبق إصلاح الأمان 675 (وبعده 674) على قاعدة البيانات الحقيقية؟... من استكنت وقلتله انت الى هتنفذ ده"
**Meaning:** the owner challenged the pending question (apply security fix 675, then 674, to the real database — and "you said you would apply it yourself"). Standing correction: **Muse has NO DB apply access and is never the applier**; the apply is done by whoever holds the DB password. Apply order is **674 THEN 675** (not 675 then 674 as the question phrased it). 674+675 were applied and verified 13:03 EET; 676 NOT applied. (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-47 — 12:38 EET — WhatsApp — VERIFIED
**Words (exact):** "هديهالك قولى عايز اى عشان تكمل"
**Meaning:** the owner offered the DB password ("I'll give it to you — tell me what you need to continue"). The password was submitted via secure form 12:40 EET and later found WRONG — sign-in works via GitHub delwaqty.app@gmail.com; never use the saved password. (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-48 — 12:41 EET — WhatsApp — VERIFIED
**Words (exact):** "اتاكد انك دخلت وان الباسورد صح"
**Meaning:** verify the DB sign-in and that the password is correct. (Outcome: the saved password was WRONG.) (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-49 — 12:54 EET — main chat — UNVERIFIED
**Words (as recorded):** "لا من غير فلوس"
**Meaning:** paid CI runners DECLINED — free route only. (Recorded in MEMORY.md; original message not located in this pass.)

### D-50 — 13:53 EET — WhatsApp — VERIFIED
**Words (exact):** "اومنى روت خلاص اتلغى شغله معايا من بدرى"
**Meaning:** OmniRoute's work with him was cancelled long ago — the key is dead, NO rotation needed; line removal only. Verified: no live code uses it. Scrub PR #603 merged 15:16 EET (gate breach — no Guard PASS; LESSON-002). (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-51 — 14:10 EET — main chat — UNVERIFIED
**Words (as recorded):** "let it continue"
**Meaning:** the 3D company Space (16 teams, 36 employees) continues — owner questioned its value 14:09, chose to let it continue 14:10. (Recorded in MEMORY.md; original not located in this pass.)

### D-52 — 14:47 EET — main chat (voice) — UNVERIFIED
**Words (as recorded):** build a team that reviews the reviews (GOs) BEFORE merges and BEFORE uploads, so GOs are never lost to numbering conflicts again; a dedicated team for this; HR prepares a team for recurring problems to TEACH the teams so mistakes don't repeat. Standing rule from now on: the FIRST time any problem happens, an owner is appointed immediately so it never repeats.
**Meaning:** Review-Guard team + Lessons-Learned team ordered (mandatory pre-upload + pre-merge gate; HR-staffed; first-occurrence owner appointment). Coordinator building both the same day. (Recorded in MEMORY.md; original not located in this pass.)

### D-53 — 15:21 EET — main chat — VERIFIED — INSTRUCTION
**Words (exact):** "معندكش انت فكرة برة الصندوق للمشكله دى"
**Meaning:** owner asked for outside-the-box ideas for the CI problem (slow CI / merge queue). (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-54 — 15:23 EET — main chat — VERIFIED
**Words (exact):** "الافضل والاامن والمجانيه فى نفس الوقت؟"
**Meaning:** the owner chose the option that is best, safest, AND free at the same time → smart CI skipping + local pre-check (Gate 1 mandatory local pre-check; pgTAP CI-only). (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-55 — 15:25 EET — main chat — VERIFIED
**Words (exact):** "بس ابعد عن الاخطر"
**Meaning:** merge queue REJECTED — do NOT enable it, do NOT change branch protection without his word. (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-56 — 15:30 EET — main chat — VERIFIED
**Words (exact):** "أيوه، استخرج النسخة الجديدة وشغّل الاختبار اللايف"
**Meaning:** live-testing extraction APPROVED — extract the new version and run the live test. (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-57 — 15:35 EET — main chat (voice, transcribed) — VERIFIED
**Words (exact, as transcribed):** "متعديش حاجه الا لما تخلى كله يتعلم ويتعمل ليها قاعده والفريق يتعلم من اخطاءه الخطء ييجى مره واحده لاكن ميتكررش والافضل يكون عندنا حلول استباقيه من الوقوع فى الخطء من الاساس"
**Meaning:** standing rule: nothing passes without everyone learning from it + a rule made for it; a mistake happens once and never repeats; proactive prevention (stop the mistake before it happens) is the standard. Heads `~/workspace/delwaqty-org/LESSONS.md`. (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-58 — 15:48 EET — main chat — VERIFIED — QUESTION
**Words (exact):** "المفروض على شغلنا ده كله يبقى معانا كام حارس وفيه نقص فى الفريق ولا لا"
**Meaning:** owner asked how many guards the work needs and whether the team is short. Answer given: one guard existed and had completed (shortage confirmed). Outcome: 2 guards on duty from 15:50 EET (Guard-A gate requests, Guard-B proactive polls). (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-59 — 15:53 EET — main chat — VERIFIED — QUESTION
**Words (exact):** "لسه عندنا نقس ايه فى الفريق؟" (spelled نقس)
**Meaning:** owner asked what team gaps remain. Answer given: 3 gaps (selling unstaffed → new coordinator; money no running coordinator; gaps heaviest load). (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-60 — 15:58 EET — main chat — VERIFIED
**Words (exact):** "الافضل الاونر وهوا الى يطلع من عنده ل حد الصلاحيه دى عشان يبقى هوا المسيطر والمتحكم"
**Meaning:** the money-approval permission is granted by the owner himself, from his side, so he stays the controller. This REFINES D-31 (ADM-005): delegation to finance admins stands (his 08:35 approval), but only the owner hands out the money code. **It does NOT answer Q-01 (admin management).**
**Verification follow-up:** 16:14 EET verified — only the owner can grant money codes; a finance admin can USE a granted code but cannot pass it on. Owner told on WhatsApp 16:19 EET. (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-61 — 16:16 EET — main chat — VERIFIED
**Words (exact):** "من الغلطه دى اعمل حد جديد يصلح الموضع ده ف كده هيكون اى الى يتعين ؟"
**Meaning:** appoint a new guard to fix this situation — the Owner-Decisions Guard (حارس قرارات المالك). This ledger and its charter are the guard's first work. (Turn id not recorded in the ledger — words and timestamp verified in this pass; re-check the original before citing a turn id.)

### D-62 — 16:51 EET — main chat — VERIFIED — ANSWERS Q-01 (admin hierarchy)
**Words (exact, from the owner's 16:51 message — turn `4b838a9e-a95c-43d7-8a63-bae409e6b95b`, seq 24357, occurred 16:51:19 EET):** "ادارة المشرفين ال admin اللي معاه صلاحية يقدر يضيف تحت منه admin تاني بس ما يديهوش نفس الصلاحيات اللي هو اللي معاه بس يكون معاه صلاحية ان هو يضيف admin في حالة لو هو تعين ك admin بدون صلاحية ان هو يضيف admin تاني تحت منه ففي الحالة ديت ما يقدرش يضيف admin تاني تحت منه وزائد ان هو مثلا لو هو admin متوسط ما يقدرش ان هو يعين اعلى منه او ان هو يرقي نفسه او ان هو يرقي حد في نفس المنصب بتاعه لازم يكون اقل منه ويقدرش ان ان هو اللي اقل منه ياخد نفس الصلاحيات تعيين ال admin زي ما هو واخد نفس الصلاحية تمام دي بالنسبة لل admin"
**Meaning:** ADMIN HIERARCHY RULE — an admin may appoint another admin ONLY under him, ONLY if he holds the appointment permission, and NEVER with the same permissions he holds. An admin appointed WITHOUT the appointment permission cannot appoint anyone. A mid-level admin cannot appoint above him, cannot promote himself, cannot promote anyone at his same level — the appointee must be BELOW him. The appointee below him cannot receive the same appointment permissions the appointer holds. **This ANSWERS Q-01 (B13/ADM-002).**

### D-63 — 16:51 EET — main chat — VERIFIED — ANSWERS Q-01 (finance-admin mechanism) — REFINES D-60
**Words (exact, same message):** "بالنسبة بقى للفلوس هو ال admin المالي بياخد ده بيبقى admin بيتم اعطاؤه صلاحية ال admin المالي ما بياخدهاش بكود بياخدها من داخل ال الاعدادات من جوة من تعيين ال admin سواء admin يكون معاه صلاحية ان هو يعطي admin تاني صلاحية admin مالي او ان هو يكون admin واخد صلاحية مباشرة admin مالي بس ما يعينش حد تحت منه يعني في حاجة اسمها admin supervisor ويعين تحت منه admin مالي و admin منطقة او admin مركز او admin قرية وممكن يكون admin مالي معاه صلاحية ال admin المالي فقط بدون تعيين اي حد تمام فده لازم تفرق ما بين ال الحاجات دي وبعضها"
**Meaning:** the finance-admin permission is granted via SETTINGS (from inside the settings, from admin appointment), NOT by code. Two cases: (a) an admin who holds the permission to grant the finance-admin permission to another admin; (b) an admin who directly holds the finance-admin permission but appoints nobody under him. There is an **admin supervisor** who appoints under him: finance admin, region admin, center admin, village admin. A finance admin may hold ONLY the finance-admin permission, with no appointment of anyone. The roles must be kept distinct from each other.
✅ **REFINES D-60 — TENSION RESOLVED 16:56 EET (D-71):** D-60 (15:58 EET, verified 16:14) said the money-approval permission is granted by the owner himself and only the owner hands out the money code. D-63 (later, more detailed owner statement) says the finance-admin permission comes via settings, NOT by code, and describes an admin holding the grant permission who may grant the finance-admin permission to another admin. D-71 (16:56 EET) resolves it: the owner grants appointment permissions PER PERMISSION, per admin — a delegate may grant the finance-admin permission ONLY if the owner explicitly gave him that specific permission; if removed, he cannot. The mechanism is settings, not code. Cite D-71 for the granting rule.

### D-64 — 16:51 EET — main chat — VERIFIED — ANSWERS Q-02 (offers)
**Words (exact, same message):** "نيجي تاني حاجة العروض اي عرض لازم حد يوافق عليه قبل طبعا ده اكيد تمام والعروض ديت تكون يوافق عليها ال admin ويظهر للتاجر ان هو بانتظار موافقة ال admin لعرض لعرض ال banner الاعلاني ده على المنطقة اللي ال admin بيديرها تمام"
**Meaning:** EVERY offer needs approval before it shows — yes, definitely. The ADMIN approves the offer; the merchant sees that it is awaiting admin approval; the advertising banner then shows in the REGION the admin manages. **This ANSWERS Q-02.**

### D-65 — 16:51 EET — main chat — VERIFIED — ANSWERS Q-03 (discount banners)
**Words (exact, same message):** "bannerات الخصم في الرئيسية banner خصم مش حقيقي بانرات الخصم مش حقيقية نخليها خصومات شغالة بجد اه ماشي تمام حطها تبقى خصومات شغالة بجد والخصم الحقيقي يرجع كعرض حقيقي بعدين اه ماشي مفيش مشكلة بس الخصومات دي بتبقى تابعة للمحلات هم اللي بيعملوا خصومات والحاجات دي لما يكون مسلا في خصومات حقيقية وكده وبتتطبق الخصومات دي داخل اللوحة بتاعت التاجر ان هو يكون في عنده نسبة خصم نقدر ان هو يطبقها وفي الاعدادات بتاعت لوحة التاجر يقدر ان هو يعمل نسبة خصم دي لازم تضيفها له برضو"
**Meaning:** discount banners on the home screen are NOT real — make them REAL working discounts. Discounts belong to the SHOPS — the shops make the discounts; when there are real discounts they are applied inside the MERCHANT's dashboard: the merchant has a discount % he can apply, set in his dashboard settings. Add that to the merchant dashboard. **This ANSWERS Q-03.**

### D-66 — 16:51 EET — main chat — VERIFIED
**Words (exact, same message):** "المحل التجريبي لسه ظاهر ده ما فيش مشكلة لو هو في عندي اعدادات في لوحة ال owner ان انا اقدر اشيل المحلات التجريبية فدي مفيش فيها ادنى مشكلة"
**Meaning:** the demo shop is still visible — no problem IF there is a setting in the OWNER dashboard where the owner can remove the demo shops. No problem at all with that. Complements D-19 (admin panel must have the ability to remove demo shops completely) — now ALSO an owner-dashboard setting. (D-36 "أخفي المحل" — hide the demo "owner" shop — still stands as the immediate action; D-66 is the tool for the owner to do it himself.)

### D-67 — 16:51 EET — main chat — VERIFIED
**Words (exact, same message):** "في كمان نقطة مهمة جدا اللي عايز اوضحها لك ان هو يكون الشريط بتاع الخدمات اللي داخل المنصة بتاعت ال owner اقدر ان انا اغير الصور بتاعته وتغيير الصور بتاعته ده يكون من خلال اللوحة بتاعت ال admin"
**Meaning:** the SERVICES BAR inside the owner's platform — the owner can CHANGE its images, and changing them is done through the ADMIN dashboard.

### D-68 — 16:51 EET — main chat — VERIFIED
**Words (exact, same message):** "زائد البانرات اقدر ان انا يكون الشكل بتاعها يكون احترافي ويكون احسن من الشكل الحالي"
**Meaning:** the BANNERS redesigned professionally — their look must be professional and better than the current look.

### D-69 — 16:51 EET — main chat — VERIFIED
**Words (exact, same message):** "وعايز كمان تهيئة كاملة للوحة ال dashboard بتاعت ال admin كلها بالكامل كتطبيق ال admin وتعمل لي تصميم من اول وجديد ويكون احترافي احسن من الوضع الحالي لان الوضع الحالي مش احترافي ومش احسن حاجة فابني شكل احترافي جدا ويكون افضل بكتير جدا من الشكل الحالي اللي انت شايفه دلوقتي"
**Meaning:** FULL admin dashboard redesign from scratch — the entire admin dashboard as an admin app, designed from the beginning, professional, better than the current state, because the current state is not professional and not the best. Build a very professional shape, far better than the current one. Design needs the owner's screenshot approval before building (charter rule; the main agent already told the owner the design team will prepare the new design first for his review).

### D-70 — 16:53 EET — main chat — VERIFIED — INSTRUCTION
**Words (exact, turn `b3259695-19ac-46ef-8d32-a46145e74206`, seq 24373, occurred 16:53:08 EET):** "في فك قائمة جانبية حاجة اسمها في تطبيق ال owner في في القائمة الجانبية العلوية اليمين في حاجة اسمها لما بتفتحها كده بتلاقي في حاجة اسمها عرض الخدمات او الخدمات او كل الخدمات فلما بتكبس عليها بتفتح لك صفحة كده مهملة قديمة شكلها مش لطيف مش احسن حاجة فحاول ان الصفحة ديت ان انت تكون ملم بيها ولو هي ملهاش لازمة مقارنة بالخدمات اللي ظاهرة عندنا في ال في التطبيق فممكن تشيلها لو هي مش مش يعني انت شايف ان هي هتكون كويسة وتقدر تعملها بشكل احسن من الوضع الحالي خلاص اعملها بشكل احسن وتكون افضل بكتير من اللي احنا شايفينها دلوقتي"
**Meaning:** in the OWNER app's side menu (top right) there is an item ("عرض الخدمات" / "الخدمات" / "كل الخدمات") that opens an old, neglected page — not a nice look. The team should get familiar with that page: if it has no use compared to the services already shown in the app, REMOVE it; if it could be good, REBUILD it better than the current state. (Recorded by the guard while verifying the 16:51 message — a new owner instruction, not in the original task brief.)

### D-71 — 16:56 EET — main chat — VERIFIED — RESOLVES the D-60 vs D-63 tension (granting authority)
**Words (exact, turn `cfb9eb7a-242a-4d76-9ceb-330bc80ac7b8`, seq 24433, occurred 16:56:53 EET):** "ال ادمن اللي انا اديله صلاحية ان هو يعين من تحت منه ادمن تانيين بصلاحيات تانية معينة بما فيهم ال ادمن المالي يقدر ان هو يعين لو انا جيت عينت ادمن بدون صلاحيات معينة وشلت من عليه تعيينات صلاحيات معينة فانا بحدد عليه من ضمن الصلاحيات دي ان هو ما يعينش ادمن مالي تحت منه فخلاص بالفعل هو مش هيقدر يعين ادمن تحت ادمن مالي تحت منه يعني انا مثلا مثال بسيط انا دلوقتي جيت ادمن منطقة مثلا وليكن مثلا محافظة مثلا من محافظات السبعة وعشرين اللي موجودة وجيت وانا بديله الtitle بتاعه قمت شايل منه صلاحيات معينة في التعيين ان هو ما يعينش مثلا ادمن مركز او ما يعينش ادمن قرية من من من عنده مباشرة وادمن المركز هو اللي يقدر يعين ادمن القرية لكن هو ما يعرفش يعين ادمن قرية وجيت شلت من عليه صلاحية ان هو ما يعينش تحت منه ادمن زميل ليه لا يعين تحت منه ادمن مساعد وبصلاحيات اقل من اللي معاه بمعنى اصح اللي هي الاعلى ثم الاقل ثم الاقل ثم الاقل ثم الاقل فهي ماشية نظام هرمي مش مش ماشية نظام توازي فعشان تبقى كل حاجة مظبوطة بمعنى اصح انا لما بدي لحد هيكل معين هو بيديله ماشي عليه وتبقى الrules مطبقة عليه لو انا جيت اديت له الهيكل كله بالكامل هيشتغل على الهيكل كله بالكامل لو اديت له نص الهيكل هيشتغل نص الهيكل على حسب ما انا اديله الهيكل"
**Meaning:** PER-PERMISSION APPOINTMENT GRANTS — the owner grants each appointment permission individually, per admin. A delegate may appoint a finance admin (or any role) ONLY if the owner explicitly gave HIM that specific appointment permission; if the owner removed it, he cannot appoint that role. Appointment is STRICTLY HIERARCHICAL, not parallel: the region admin appoints the center admin, the center admin appoints the village admin — the region admin cannot appoint a village admin directly. No appointing a PEER (same level); the appointee is an ASSISTANT admin with FEWER permissions than the appointer. Highest → lower → lower → lower → lower. Each admin operates ONLY within the "structure" (whole or partial) the owner gave him: give him the whole structure and he works the whole structure; give him half and he works half. The rules apply to him as given.
✅ **RESOLVES the D-60 vs D-63 tension:** the granting authority is the owner's PER-PERMISSION grant. D-60 (owner grants the money permission himself) stands as the DEFAULT — the owner is the source of every appointment permission. D-63's delegate granting is allowed ONLY where the owner explicitly granted that specific permission (e.g. a supervisor given the "grant finance-admin" permission). No delegate may grant a permission the owner did not give him. The main agent already told the owner this resolution in the main chat (seq 24441–24442, 16:57 EET): "المشرف العام يقدر يدي صلاحية الأدمن المالي بس لو انت اديته الصلاحية دي بالذات" — faithful to the original. (The seq 24442 message also said the entry was recorded in the ledger; this entry D-71 makes that true.)

### D-72 — 17:08 EET — main chat — VERIFIED
**Words (exact, turn `f0dd98b7-8814-4e49-9249-0d89a3792780`, seq 24545, occurred 17:08:25 EET):** "زى الفل اعتمد"
**Meaning:** admin dashboard redesign mockups APPROVED — implementation proceeds. (8 screens: overview, offers approval, admin appointment, services-bar images, banners, merchant discount %, demo-shop removal, All Services page. Design only at this point — no code built yet.)

### D-73 — 17:17 EET — main chat — VERIFIED
**Words (exact, turn `4769c60e-b6b7-417a-81d0-2a921187d9ef`, seq 24659, occurred 17:17:33 EET):** "من هنا نبنى قاعده جديده نتعلم من الخطء وحد يتعين للمشاكل الى من النوع ده فى الفريق نسميه ايه ويشتغل على اى"
**Meaning:** build a NEW RULE from the mistake + appoint someone for this kind of problem in the team. Outcome: the Information Guard (حارس المعلومة) — verifies live state before anything reaches the owner; nothing reaches the owner from a file without a live check first. (Trigger: the stale-info mistake — the owner was told receipt reprint "needs a decision" from an old file when 698+700 were already merged.)

### D-74 — 17:19 EET — main chat — VERIFIED
**Words (exact, turn `04acec23-9238-46b4-afe8-8e63915ff4a9`, seq 24695, occurred 17:19:32 EET):** "وتاتى حاجه مهمه حارس يتابع كل الى متاخر ومركون من الشغل وينبه الفريق بان فيه حاجه متاخره او مهمله ومركون او قرار اتنسى ولسه متنفذش"
**Meaning:** appoint a Follow-up Guard (حارس المتابعة) — tracks everything late, parked, neglected, or a decision forgotten and unexecuted; alerts the team before things fall through; keeps a late/parked register.

### D-75 — 17:20 EET — main chat — VERIFIED
**Words (exact, turn `320f5f6d-63ea-475d-9737-128aa91d215b`, seq 24714, occurred 17:20:33 EET):** "كده التيم هنا المهمه دى مش شغال صح ولازم تحقيق معاهم عشان نفسهم السبب ونعين مساعدين ليهم او مراقبين او جوده عليهم"
**Meaning:** the merge team is not working right on this task — investigate with them to find the cause, and appoint assistants/observers/quality over them. Outcome: merge investigation (root cause: all gated PRs append their ADR at the END of DECISION_LOG.md) + Merge Quality team watching the queue live.

### D-76 — 17:24 EET — main chat — VERIFIED
**Words (exact, turn `969cd4fc-c411-432d-b7da-244f8a2d9b58`, seq 24768, occurred 17:24:27 EET):** "عايزك تبنى فريق اتخاذ القرارات الكبيره والصغيره وهما الى يدو القرار ويلاحظو كل حاجه كبيرة وصغيره ويتكلمو وميسكتوش وكل حاجه تتكتب قدامى هنا بين كل الفريق وبعضه"
**Meaning:** build a Decision Team (فريق اتخاذ القرارات) — makes big and small decisions, observes everything big and small, speaks up and never stays silent, and all deliberations/decisions are written in front of the owner in the main chat.

### D-77 — 17:38 EET — main chat — VERIFIED
**Words (exact, turn `5b7bd625-a663-4479-89b7-fa56c54b0f0a`, seq 25323, occurred 17:38:18 EET):** "تمام والافضل والاقوى والاحسن يتنفذ انا مش طول الوقت هكون فاتح ف لازم فريق قرارات قور مبنى على المنطق والدراسه والتحليل والتنبؤ والاكتشاف والحكمه"
**Meaning:** the best/strongest/finest must be executed; the owner won't always be online — the Decision Team must be STRONG, built on logic, study, analysis, prediction, discovery, and wisdom (المنطق والدراسة والتحليل والتنبؤ والاكتشاف والحكمة), and decide on its own. Money/publishing still need his word (standing rule, D-12/D-32).

### D-78 — 17:46 EET — main chat — VERIFIED
**Words (exact, turn `75b68615-419e-48d6-beec-0fac8d4a1f96`, seq 25445, occurred 17:46:37 EET):** "تمام زى الفل اشطر شطور عايز مدير تشغيل قوى ومعاه فريق مساعدين يدير الكل ويساعدك فى التشغيل والمتابعه"
**Meaning:** appoint a strong Operations Manager (مدير تشغيل) with a team of assistants — manages all the teams and helps the main agent with operations and follow-up.

### D-79 — 17:55 EET — main chat — VERIFIED
**Words (exact, turn `3d29a393-3aba-4d6d-a3c2-c14f6b6e5b6c`, seq 25628, occurred 17:55:48 EET):** "خلى فريق القرار ياخد عليها قرار متنتظرش وفريق التشغيل يتابع"
**Meaning:** the Decision Team takes a decision on the fourth gate breach (#562 merged on a voided PASS) NOW — don't wait — and the Operations team follows up. (Decision Team 2nd term decided DT-14 18:20 EET: merge stands, no revert; rule + process change.)

### D-80 — 18:01 EET — main chat — VERIFIED
**Words (exact, turn `df1842ac-f9b7-4019-afdc-7a0ad64f4ab1`, seq 25710, occurred 18:01:00 EET):** "حد من فريق التشغيل يدور دايما على فجوات الفرق الى ناقصه ويكلم الاتش ار يكملها وفريق التطوير للفرق يشتغل باقصى طاقه لتحسين الجميع"
**Meaning:** someone from the Operations team must ALWAYS look for gaps in the missing teams and talk to HR to complete them; the Teams Development team (فريق تطوير الفرق) works at maximum capacity to improve everyone. Outcome: a permanent Gaps Hunter inside the Ops Manager's assistants (reports gaps to HR) + a Teams Development team (improvements implemented, not just reported).

### D-81 — 18:03 EET — main chat — VERIFIED
**Words (exact, turn `9609295e-ce2c-476f-a5fd-ccc201379930`, seq 25767, occurred 18:03:35 EET):** "لا انت مش ال hr عين فريق hr حقيقى عشان يشوفو شغلهم بجد"
**Meaning:** the main agent is NOT HR — appoint a REAL HR team (فريق الموارد البشرية) so they do their job seriously. HR owns the org roster (HR_ROSTER.md), fills gaps reported by the Gaps Hunter, staffing follow-up, and onboarding.

### D-82 — 18:07 EET — main chat — VERIFIED
**Words (exact, turn `99c0dd64-d660-4d8b-8e29-21ca5684a213`, seq 25842, occurred 18:07:00 EET):** "انت دورك مدير الكل وتحتك مساعدين وكل مساعد تحت فرق كامله انت بتبنى شركه برمجيات كبيره جدا ai هنا لتطوير اقوى منصه فى الدنيا كلها 🥰"
**Meaning:** org structure + vision — Muse is the manager of ALL (مدير الكل); under him are assistants, and under each assistant are whole teams. We are building a huge AI software company to develop the strongest platform in the world.

### D-83 — 18:29 EET — main chat — VERIFIED — ANSWERS Q-04 (waived 15 EGP)
**Words (exact):** "تمام المنصه تتحملها انت صح"
**Meaning:** the PLATFORM absorbs the waived 15 EGP delivery fee — when a customer uses the free-delivery referral benefit (D-27: first 50 inviters earn free weekly delivery), the platform pays the 15 EGP to the captain from its own pocket (marketing cost); the captain is NOT asked to work for free. **This ANSWERS Q-04.** The DT-17 condition on B7b (#596) is now satisfied — the settlement treatment is confirmed by the owner. (Words and timestamp as relayed by the main agent from the owner's main-chat message 18:29:45 EET; turn id not recorded in the ledger — re-check the original before citing a turn id.)

### D-84 — 18:30 EET — main chat — VERIFIED — ANSWERS Q-05 (demo-shop removal: BOTH)
**Words (exact):** "اعمل الاختيارين"
**Meaning:** implement BOTH options for demo-shop removal in the owner dashboard — HIDE (reversible, with restore) AND DELETE (permanent, type-the-shop-name to confirm). **This ANSWERS Q-05** and resolves the SPEC §3.5/§8.3 open point (which defaulted to hide pending the owner's design-review decision) — the owner chose both, not one. The hide option must be added to the mockup + built implementation (currently delete only); UI GO may pass once both options exist. Related: D-19 (removal tool must exist), D-36 (hide the demo "owner" shop — still stands as the immediate action), D-66 (owner-dashboard removal setting). (Words and timestamp as relayed by the main agent from the owner's main-chat message 18:30:15 EET; turn id not recorded in the ledger — re-check the original before citing a turn id.)

### D-85 — 19:23 EET — main chat — VERIFIED — ANSWERS Q-06 (pre-check closure cap: accept CI as evidence)
**Words (exact):** "اقبل الاختبار الكبير كدليل"
**Meaning:** the owner ACCEPTS the green CI result as evidence instead of the local pre-check for module-registered pages whose dependency closure exceeds the local pre-check's 150-file cap (the money-fix page needs ~235 files; the check stops and never finishes). The CI check already ran the analysis and tests on the exact same code and is green (13/13 on #530 head 63da9874). This is a charter change to the Review Guard (Gate 1 check 5 carve-out): for such pages, Gate 1 accepts green CI on the exact head bytes as evidence for the closure-dependent checks (analyze + affected tests); the non-closure checks (format, ARBs valid JSON, ci.yml valid YAML) still run locally; pgTAP stays CI-only. Scope: ONLY pages whose closure genuinely exceeds the cap (module-registered pages); it does NOT waive the pre-check for ordinary pages, and it does NOT waive green CI, 3 GOs, or Gate 2. The heavier-check method demonstrated on #595 (whole 401-file closure fetched threaded, scoped analyze 0 errors, tests 21/21) remains the alternative for pages where CI-as-evidence is not sufficient. **This ANSWERS Q-06.** (Words and timestamp as relayed by the main agent from the owner's main-chat message 19:23 EET; turn id not recorded in the ledger — re-check the original before citing a turn id.)

### D-86 — 20:31–20:33 EET — main chat (voice call) — UNVERIFIED — REFINES D-03 (settlement: captain remits cash to the MERCHANT; merchant-set deadline; QR proof)
**Words (as recorded):** the captain takes the order(s) from the shop, delivers them, and collects the cash from the customers. He must return the money to the MERCHANT (not the platform). The merchant sets a deadline for him to come back and remit — e.g. "the orders will take you two hours, I'll give you two and a half or three hours; after the three hours, come back to me and remit the money." He is obligated to deliver the money, and there is a deadline by which he must remit it. He did not go to the merchant and did not deliver the money. The merchant knows whether he received the money because the delivery scans a QR code at the merchant to complete the payment of all the cash he has — that clears his responsibility and proves he paid the money to the merchant. Once he scans the merchant's QR code from the merchant's phone, the merchant can no longer claim the money from him.
**Meaning:** settlement = captain → merchant cash remittance (NOT captain → platform). The merchant sets the remittance deadline per batch. Proof = the captain scans the merchant's QR code on the merchant's phone; the scan clears the captain's obligation and tells the platform the merchant received the cash. This CORRECTS the earlier understanding (captain pays the platform via InstaPay/Vodafone Cash or an admin code) — the platform never receives the cash; it only observes the QR proof and then deducts its commission (D-87). Refines D-03 (settlement recorded after cash collection) — the collection is from the customer, the remittance is to the merchant, and the QR scan is the proof.

### D-87 — 20:34 EET — main chat (voice call) — UNVERIFIED — REFINES D-09 (commission split: 7% captain + 3% merchant, from pre-charged wallets)
**Words (as recorded):** the money is split from the merchant's wallet and the delivery's wallet, which he pre-charged earlier (e.g. 50 or 100 EGP, or even 10 EGP). For every 100 EGP that comes in, the platform takes 7 EGP from the delivery and 3 EGP from the shop. E.g. if the shop makes 1000 or 2000 EGP in a day, on 1000 it is 30 EGP. The platform takes this money from the wallet he pre-charged — NOT from the cash circulating between them.
**Meaning:** platform commission = 7% from the captain + 3% from the merchant = 10% total per 100 EGP of order value. Deducted from each side's pre-charged wallet (preload), never from the cash the captain hands to the merchant. Refines D-09 (which said "7% commission" — now clarified as 7% captain + 3% merchant). The circulating cash (captain → merchant) is untouched by the platform; only the pre-charged wallets are debited.

### D-88 — 20:34 EET — main chat (voice call) — UNVERIFIED (empty-wallet grace: 12 hours, then offline)
**Words (as recorded):** if his wallet is finished and there is no money in it, we give him a 12-hour grace period to recharge it, and we remind him with a notification: "your wallet is empty, you have 12 hours to recharge, otherwise your account will be offline and you won't be able to receive orders."
**Meaning:** a merchant/captain whose pre-charged wallet is empty gets a 12-hour grace period to recharge, with a notification reminder. If not recharged within 12 hours, the account goes offline and cannot receive orders until recharged.

## Settlement decisions — 2026-12-04 21:01 → 2026-12-05 01:35 EET (ledgered 2026-12-05 ~08:45 EET)

**Guard note — read first:** the settlement design's questions **Q-1..Q-6** (in `~/workspace/delwaqty-settlement-fix/DESIGN.md` §5) are **NOT** the ledger's **Q-01..Q-06** (answered 16:51–19:23 EET, D-62..D-65, D-83..D-85). Same letters, different questions — always cite the **D-number**. All entries D-89..D-107 are **UNVERIFIED**: the guard did NOT read the owner's original chat turns in this pass (no chat read was available to the ledgering agent); each entry rests on the settlement design file v12 (`DESIGN.md`, which cites each item to its owner explanation/correction/decision by timestamp) corroborated by `~/MEMORY.md` and the daily logs `~/memory/2026-12-04.md` / `~/memory/2026-12-05.md`. Treat as recorded, not proven; verify against the original before relying on any of them for a new answer to the owner. Where the design file and a daily log disagree on a timestamp by a minute, both are noted in the entry.

### D-89 — 21:01 EET — main chat — UNVERIFIED — captain insurance model + wallet split
**Words (as recorded in DESIGN.md v12 §1 Rules 5–7 and MEMORY.md):** the captain pre-loads insurance money (فلوس تأمين) into his wallet BEFORE working; the wallet splits into TWO parts — the insurance money + a second part (unnamed at this point; answered 21:10, D-90). Insurance determines order capacity: he can only take orders whose total goods value fits his insurance balance (owner's example: 500 EGP insurance = orders up to 500 EGP total, e.g. 5×100 EGP, or a 220 EGP order leaving 280). When he remits the cash to the merchant and scans the merchant's QR, his wallet recharges AUTOMATICALLY (the capacity used by those orders is freed). If he does NOT remit and keeps the cash, the merchant is guaranteed because the platform holds the captain's insurance money. The captain may withdraw the insurance at the end of the day or the end of the month and top it up throughout the day. The merchant batches orders (5, 6, 10 at once) to ONE captain for multiple destinations (multi-drop) — this is WHY the delivery price is fixed at 15 EGP; orders go to a captain who can receive that many at once (per his insurance capacity). The system should encourage captains to put MORE insurance money in so they receive more orders.
**Meaning:** insurance deposit = guarantee for the merchant + capacity limit for the captain; auto-recharge on QR remittance; multi-drop batching is the mechanism behind the fixed 15 EGP fee. Design source: settlement DESIGN.md v3 (§1 Rules 5–7, §4l–4r), migration 749 / ADR-170. NOTE: the top-up/withdrawal channel in this 21:01 explanation (via the merchant's shop QR) was CORRECTED 00:09 EET (D-96) — top-up is transfer + proof screenshot, withdrawal is the settlement request (D-104). The 21:01 model otherwise stands.

### D-90 — 21:10 EET — main chat — UNVERIFIED — ANSWERS settlement-design Q-3 (wallet's second part)
**Words (as recorded):** reply to "المحفظة متقسمة بندين، التأمين واحد — البند التاني إيه؟" — the wallet's second part IS the operating-percentage slot — خانة الخصومات/الأرباح, "النسبة التشغيلية", i.e. the 7% the platform deducts.
**Meaning:** wallet = insurance money (فلوس تأمين) + operating-percentage slot (النسبة التشغيلية, 7%). Refines D-89 (names the second part). Design source: DESIGN.md v12 §5 Choice 3.

### D-91 — 21:33 EET — main chat — UNVERIFIED — count-first prompt
**Words (as recorded):** the merchant's remittance-QR screen must show him a clear prompt to COUNT his money first, before showing the QR — the QR is his confirmation that he received the full amount.
**Meaning:** before the QR renders, the screen shows a prominent count-your-cash prompt with the expected amount shown. (Note: Muse had suggested this ~21:12 when the owner asked for his opinion on the insurance model; the owner ADOPTED it as his instruction 21:33 — the instruction itself is the owner's decision; the suggestion was Muse's.) Design source: DESIGN.md §4h. Related: D-100 (00:26 QR refinement builds on this prompt).

### D-92 — 21:36 EET — main chat — UNVERIFIED — trip-start QR + packaging liability + merchant insurance + owner toggle
**Words (as recorded in DESIGN.md v12 §1 Rules 8–10 and MEMORY.md):** (1) Trip-start QR — the captain scans a trip-start QR from the merchant or the shop's cashier at pickup; this starts the trip and sets the order to 'delivering' (جاري التوصيل) for the customer. (2) Packaging check — at scan time the app shows 'make sure all products are closed tightly'; the captain may REFUSE an order or reduce the count (e.g. take 6 of 7) if not packaged well, or ask for repackaging before scanning; the merchant may agree (take 6, leave 1) or reject/replace the order. (3) Liability transfer — once the captain scans the trip-start QR, responsibility for the orders is HIS. (4) Customer refusal — if the customer refuses to receive (won't show the receipt QR) because the order is open, the fault is the CAPTAIN's (he accepted it without checking); the cost is deducted from his insurance money. (5) If the merchant takes the order back with no problem, NO deduction from the captain. (6) Merchant insurance — the MERCHANT also has an insurance account (e.g. 500 EGP, like the captain's) so the platform can recover money owed to the customer (refunds) from the merchant's insurance and settle. (7) Owner toggle — the insurance feature (merchant + captain) is enabled/disabled by the OWNER from his account; if closed, the insurance wallets do not appear in their accounts.
**Meaning:** pickup proof + packaging check + liability transfer at the scan; merchant insurance guarantees the customer; owner controls the insurance feature on/off. Design source: DESIGN.md v4 (§1 Rules 8–10, §4s–4v). NOTE: the merchant-insurance AMOUNT in this 21:36 explanation (e.g. 500 EGP) was CLARIFIED 21:49 EET (D-93) — flexible, minimum 200 EGP.

### D-93 — 21:49 EET — main chat — UNVERIFIED — insurance amounts + minimums
**Words (as recorded):** merchant insurance is FLEXIBLE, based on the price of ONE meal (his most-ordered product — the platform is smart and suggests it from his most-ordered product's price; he may put higher or lower). MINIMUM 200 EGP for the merchant; MINIMUM 500 EGP for the captain (delivery, because of order operations). Merchant may withdraw his insurance after closing his shift or at the end of the week; after a withdrawal he gets a 12-hour grace to recharge it again.
**Meaning:** flexible amounts with hard minimums (200 merchant / 500 captain); merchant withdrawal at shift/week-end + 12h recharge grace. Refines D-92 (merchant-insurance amount) and D-89 (captain minimum). Design source: DESIGN.md v5 (§1 Rules 5 + 10, §4l, §4u–4v). NOTE: the withdrawal MECHANISM here (withdraw after shift/week-end) was DECIDED 00:36 EET (D-104) — the settlement request; the 12h recharge grace after withdrawal is the resolved grace (§4f2, default 12h, D-102/D-103).

### D-94 — 22:14 EET — main chat — UNVERIFIED — ANSWERS settlement-design Q-6 (low/empty merchant insurance: nudge only)
**Words (as recorded):** a low/empty merchant insurance does NOT block him — nudge only: notify him for the resolved grace window (default 12 hours), he works normally without a problem.
**Meaning:** merchant insurance is a guarantee pool, not a capacity limit (unlike the captain's capacity check, which is a hard gate). Design source: DESIGN.md v12 §5 Choice 6. ⚠️ Do NOT confuse with D-104: the suspension-after-grace there applies to a DELIBERATE withdrawal settlement (he took his deposit out); Q-6 nudge-only applies when the balance merely DRIFTS low without a withdrawal (e.g. after a refund payout).

### D-95 — 22:21 EET, clarified 23:31 EET — main chat — UNVERIFIED — ANSWERS settlement-design Q-1 (fixed 3h remittance window + one +30min extension/day, system-controlled) — REFINES D-86
**Words (as recorded):** remittance window FIXED 3 hours, platform-wide; the merchant no longer sets the deadline. The captain may request ONE automatic +30-minute extension PER DAY (approved by the system automatically, max 30 min, once in the whole day — not per trip). The extension is SYSTEM-controlled, NOT merchant-controlled — the owner's reasoning: a merchant controlling extensions could keep a captain working for him all day and reduce delivery capacity across the whole platform. The merchant is notified of the new deadline; after 3h + 30min the obligation is overdue.
**Clarification 23:31 EET (as recorded):** merchant collections section (قسم التحصيل) — shows the numbers of every order that went out; when the captain arrives to remit he tells the merchant the order number he went out with. Order numbering: each delivery has a unique number (different from every other delivery); each shop's order numbers are unique vs other shops, scoped to the city/village level only.
**Meaning:** D-86's "merchant sets the deadline" is REPLACED — fixed 3h + one system-approved +30min/day. Design source: DESIGN.md v12 §4a, §4w, §5 Choice 1.

### D-96 — 00:09 EET 2026-12-05 — main chat — UNVERIFIED — operation corrections (top-up, dispatch warning, 10 EGP penalty, 6-digit code)
**Words (as recorded in DESIGN.md v12 §1 Rule 11 and MEMORY.md):** (1) Top-up CORRECTED: the captain/merchant does NOT give cash to a shop to top up. He transfers the money to the platform's InstaPay/Vodafone Cash number (receiving number 01065872071, D-14) and sends a proof screenshot (he may first contact support to say 'I'm sending money now'); from the screenshot the platform identifies WHO made the transfer and WHICH account exactly; the OWNER adds the deposit to that wallet from his account in the admin panel. This REPLACES the v5 cash-at-shop top-up model. (2) Dispatch warning: when a captain's insurance does NOT cover the order value, the system warns BOTH sides — the captain sees the shortfall and accepts the risk; the merchant sees the captain's insurance does not cover the amount and decides whether to accept him. If ALL captains in the area are under-covered, the merchant sees a notice and if he still runs one, he bears the risk. Purpose: transparency (merchant cannot later blame the platform) and protection (in case the captain is a thief). (3) Trip-start no-scan penalty: if the captain does NOT scan the trip-start QR, the customer does NOT see 'delivering', AND a 10 EGP penalty is deducted from the merchant's wallet AND 10 EGP from the captain's wallet. (4) Customer delivery code: the customer gives the captain a 6-digit code (random, unique, one-time use, NEVER repeats) OR shows a QR code.
**Meaning:** top-up is transfer + screenshot + owner credits it; under-insurance is warned to both sides before acceptance; a missing trip-start scan costs 10 EGP each side; delivery is confirmed by a 6-digit one-time code or QR. Design source: DESIGN.md v6 (§4n, §4p, §4q, §4s, §4t). NOTE: the dispatch-warning risk in (2) was RESOLVED 01:21 EET (D-106) — the merchant bears the EXCESS too, not just the risk; the 00:09 entry is the warning itself. The remittance "cap" phrasing recorded alongside this correction was itself CORRECTED 00:13 EET (D-97) — do not cite the cap.

### D-97 — 00:13 EET 2026-12-05 — main chat — UNVERIFIED — remittance correction (merchant gets ALL cash in full; insurance restored in full)
**Words (as recorded):** the merchant receives ALL the remitted cash IN FULL — it is all the merchant's money (owner's example: the full 800 EGP is the merchant's, not split). The captain's TRUE insurance (the 500 or 600 EGP he actually deposited) is a SEPARATE deposit, restored to him IN FULL when he safely delivers the cash (his capacity is freed); the extra 300 EGP has nothing to do with the captain. The merchant's insurance (200 EGP) is FIXED — nothing is deducted from it except in disputes (it does not change whether orders go out or come in). The captain's insurance is VARIABLE (500/600/700 EGP depending on the order he is delivering; if the order value is higher than his insurance, he only gets back the value he deposited). Same-day re-deposit: if he deposits a larger value in the same day, the system uses the NEW (larger) deposited value; if his 500 EGP are 'finished' (used up in an external order) and he deposits again, the system MUST track both (the previous deposit in an external order + the new deposit) and return both on QR remittance — to avoid a 'drop' (loss).
**Meaning:** SUPERSEDES the 00:09 "remittance cap" phrasing (the merchant does not get a capped share — he gets everything; the captain's deposit is separate and returns in full). Design source: DESIGN.md v6 §4n.

### D-98 — 00:15 EET, expanded 00:17 EET 2026-12-05 — main chat — UNVERIFIED — ANSWERS settlement-design Q-5 (5% delivery commission REMOVED; three-level rate control)
**Words (as recorded):** the 5% delivery commission is REMOVED — the merchant also paid 5% of the accepted delivery quote (migration 533) in addition to the 3% of subtotal; he now pays 3% only at the platform level (or whatever percentage the owner sets). Expansion 00:17 EET: the commission-rate control is THREE-LEVEL and owner-configurable with HIGH control — the platform must control percentages on EVERYTHING: (1) platform-wide for a whole category — any % (1/2/3/10%) on any merchant/captain/shop/service, all countries; (2) per-governorate override — a specific % for one governorate only (this control does NOT exist yet, must be built); (3) per-individual override — a specific % for one merchant/captain/shop/service alone, higher or lower. Most specific level wins.
**Meaning:** merchant pays 3% only (default) — the 5% leg is removed from `_direct_commission_post`; rates are owner-set at three levels. Design source: DESIGN.md v6/v7 (§4f, §5 Choice 5). NOTE: the daily log records the Q-5 decision at ~00:14 EET; DESIGN.md records 00:15 EET — same decision, one-minute timestamp difference between records.

### D-99 — 00:22 EET 2026-12-05 — main chat — UNVERIFIED — money split + tips + stop remittance
**Words (as recorded in DESIGN.md v12 §1 Rule 12 and MEMORY.md):** (1) Product price vs delivery fee — the merchant gets the PRODUCT PRICE in full, apart from the delivery fee (owner's example: order 220 EGP + delivery 15 EGP = 235 EGP total; merchant gets 220, captain keeps the 15 delivery fee). When the captain remits he gives the merchant the product price and KEEPS the delivery fee — it is his earnings. The remittance amount is the product subtotal only. (2) Tips — the captain gets tips in full, NO platform commission at all: tips are separated completely in the wallet's tips section (بند الإكراميات); no profit/operating % on them, whether the tip is from the customer or from the shop. (3) STOP REMITTANCE (وقف التوريد, NEW): if the captain remits LESS than expected (money lost or remitted less), the merchant triggers 'stop remittance' and enters the amount that actually came; the shortfall is settled either by the captain paying the merchant now (cash from his pocket), OR it is deducted from the captain's wallet (his insurance) and goes DIRECTLY to the merchant's wallet — the platform does NOT pay from its own pocket at all (it only moves the money from the captain's wallet to the merchant's wallet). If the captain gave the merchant his money in full in cash, NO money comes to the merchant's wallet (he already got it in full).
**Meaning:** remittance = goods subtotal only; delivery fee (15 EGP) is the captain's, kept on remittance; tips are commission-free in a separate ledger; a short remittance is settled cash-now or from the captain's insurance to the merchant's wallet. Design source: DESIGN.md v8 (§1 Rule 12, §4e, §4n, §4o). NOTE: the two-path formalisation (scan-for-actual vs pay-from-pocket) was REFINED 00:26 EET (D-100); the wallet-to-wallet wording was CORRECTED 00:29 EET (D-101) — any "platform deducts/pays" phrasing from 00:22 is superseded by D-101.

### D-100 — 00:26 EET 2026-12-05 — main chat — UNVERIFIED — remittance QR refinement (QR for ACTUAL amount; two paths)
**Words (as recorded):** before the QR scan, the merchant's screen shows 'count your money before you show the QR code' (the count-first prompt, D-91 — kept); if the money is not correct, the merchant writes EXACTLY what arrived to him, and the QR code is generated for the ACTUAL amount the captain gave him (not the expected amount shown on the captain's screen). Two paths after the merchant enters the actual amount: (a) the captain AGREES to scan the QR for the actual amount → the shortfall is settled from his wallet (his insurance) and comes to the merchant's wallet (the stop-remittance path, D-99); (b) the captain pays the shortfall from his own pocket in cash → the merchant marks 'received in full' — NOTHING is deducted from the captain's insurance wallet and NO money comes to the merchant's wallet from the platform (he already received the full amount in cash).
**Meaning:** the QR token carries the actual amount the merchant entered; the captain either settles the shortfall from his insurance or pays it in cash. Design source: DESIGN.md v9 (§1 Rule 12, §4c, §4h, §4n). Refines D-99 (stop remittance) and D-91 (count-first prompt).

### D-101 — 00:29 EET 2026-12-05 — main chat — UNVERIFIED — wallet-to-wallet correction (platform never pays from its own funds)
**Words (as recorded):** the stop-remittance / guarantee settlement is a wallet-to-wallet transfer — the shortfall is deducted from the CAPTAIN's insurance wallet and goes DIRECTLY to the merchant's wallet; the platform NEVER pays from its own funds (it only moves the money). If the captain gave the merchant his money in full in cash, NO money comes to the merchant's wallet at all (he already received it in full).
**Meaning:** CORRECTS any "platform deducts and adds / platform pays the merchant" phrasing in the 00:22 stop-remittance entry (D-99) and in the v8 design wording. The platform is a mover of money between wallets, never a payer. Design source: DESIGN.md v9 (§1 Rule 12, §4n/§4o). NOTE: this is NOT the same as D-83 (the platform absorbing the waived 15 EGP referral delivery fee — that is a separate, owner-approved marketing cost; D-101 covers settlement/guarantee money only).

### D-102 — 00:32 EET 2026-12-05 — main chat — UNVERIFIED — ANSWERS settlement-design Q-2 (12h wallet top-up grace)
**Words (as recorded):** "تبقى ١٢" — the wallet top-up grace is 12 hours, confirming the Decision Team's recommendation (23:39 EET).
**Meaning:** 12h grace for both sides (captain mirrors the merchant's existing 12h in migration 533). CONFIRMS D-88 (the 12h grace from the 20:34 voice call) as the platform-wide DEFAULT — D-88 stands, D-102 is its confirmation as the decided platform default. Design source: DESIGN.md v12 §5 Choice 2. NOTE: the 12h here is the DEFAULT, not a fixed constant — the flexibility was added 00:33 EET (D-103).

### D-103 — 00:33 EET 2026-12-05 — main chat — UNVERIFIED — grace flexibility (three-level, owner-controlled)
**Words (as recorded):** the 12 hours is the platform-wide DEFAULT, not a fixed constant. The owner controls the grace from the admin panel — he can decrease or increase it (12h, 24h, 2 days, whatever he wants) — per category, per region (village / center / city / governorate), or per individual merchant/captain/shop/service (e.g. one merchant 12h, another 8h, another 1h). The control is THREE-LEVEL (platform → region → individual), most specific wins — the SAME structure as the commission rates (D-98). It applies to ANY category/entity in the platform that has buying/selling and works on the merchant program. A grace change applies only to clocks started AFTER the change (a running clock keeps its original deadline).
**Meaning:** grace is owner-configurable at three levels; the resolved grace (§4f2) is what every grace clock reads (wallet top-up grace, insurance-withdrawal recharge grace, low-insurance nudge window). Refines D-102 (12h default) and D-88. Design source: DESIGN.md v10 (§4f2, §5 Choice 2).

### D-104 — 00:36 EET 2026-12-05 — main chat — UNVERIFIED — ANSWERS settlement-design Q-4, withdrawal side (settlement request)
**Words (as recorded):** insurance is withdrawn through a SETTLEMENT REQUEST (طلب تسوية). The captain/merchant picks the time he wants to withdraw (today, tomorrow, or a specific time); the platform (owner/admin) reviews it and EITHER approves it fully (the settlement happens at the requested time) OR postpones it — and gives him a REASON for the postponement (the reason is required). If approved, he is notified that he gets the resolved grace (default 12 hours) to recharge after the withdrawal settlement, and after that the account is SUSPENDED (offline, no new orders) — NOT a full closure (he comes back by recharging). The withdrawal is only from the FREE (available) insurance (the reserved portion cannot be withdrawn). No merchant confirmation — the owner/admin decides. The shop QR withdrawal mechanism is DROPPED (the settlement request replaces it).
**Meaning:** withdrawal = settlement request, owner/admin decides approve-or-postpone-with-reason; grace then suspension (not closure). Design source: DESIGN.md v10 (§4p, §5 Choice 4). ⚠️ Reconciliation with D-94 (Q-6 nudge-only): suspension-after-grace applies to a DELIBERATE withdrawal settlement; nudge-only applies when the balance merely drifts low without a withdrawal. NOTE: the request FORM details were REFINED 00:39 EET (D-105).

### D-105 — 00:39 EET 2026-12-05 — main chat — UNVERIFIED — settlement-request refinement (account number, immediate, timeframe, two confirms, 30-min edit window)
**Words (as recorded):** the request INCLUDES the account number he wants to receive the settlement money (insurance) on; he picks the time (today, tomorrow, a specific time, or IMMEDIATELY — في الحال); the owner/admin reviews and replies with a TRANSFER TIMEFRAME ("within an hour", "within half an hour" — how long until we can transfer to you); the transfer then starts to the number he submitted. TWO confirmation messages before he sends the number (a first confirm + a second "are you sure about the number you entered, because it will go to the management?"); a HALF-HOUR edit window to fix the number; after the half hour with no edit, the settlement and payment start right away.
**Meaning:** refines D-104 — the form (account number + time incl. immediate), the platform's promised transfer window on approval, two confirms before sending, 30-minute edit window, then the request locks and settlement/payment proceed. Design source: DESIGN.md v11 (§4p, §5 Choice 4).

### D-106 — 01:21 EET 2026-12-05 — main chat — UNVERIFIED — §4q-vs-§4n RESOLVED (merchant bears the excess)
**Words (as recorded):** if a merchant knowingly accepts an under-insured captain and the captain later remits short with a shortfall larger than his insurance, the MERCHANT bears the excess — NOT the platform — because the platform sent him BOTH a warning notification (إشعار تحذير) AND a floating notification (إشعار عائم). The platform bears NOTHING: the merchant's credit on a stop remittance / guarantee payout is CAPPED at the captain's available insurance; the excess is the merchant's loss (he accepted the risk after both notifications); the platform does NOT credit the excess, does NOT absorb it, and does NOT recover it later (there is nothing to recover — the merchant bore it). The dispute path (admin notified, case goes to dispute) remains, but the merchant is NOT credited the excess.
**Meaning:** RESOLVES the owner question pending since ~01:19 EET (who bears the excess — merchant or platform). The v11 built package followed §4n (platform absorbs the excess) and CONTRADICTS this decision — it must be fixed to cap the merchant's credit at the captain's available insurance. Design source: DESIGN.md v12 (§1, §4n, §4o, §4q, §5). Refines D-96 (dispatch warning) and D-99/D-101 (stop-remittance cap).

### D-107 — 01:35 EET 2026-12-05 — main chat — UNVERIFIED — settlement design v12 APPROVED ("نفذ")
**Words (as recorded):** "نفذ" — the owner approved the whole revised settlement design v12.
**Meaning:** overall design approval for the settlement fix (migration 749, ADR-170): all six settlement-design questions are decided/answered (Q-1 fixed 3h + one +30min/day — D-95; Q-2 12h + three-level flexibility — D-102/D-103; Q-3 operating-% slot — D-90; Q-4 top-up 00:09 + withdrawal settlement request — D-96/D-104/D-105; Q-5 5% removed + three-level rates — D-98; Q-6 nudge only — D-94), and building may proceed. Design source: DESIGN.md v12 status line (§5 approval step). NOTE: an interim v11 approval at ~00:47 EET ("نفذ") is recorded in the daily log (`~/memory/2026-12-05.md`) but is superseded by this v12 approval; it is NOT given its own ledger number here — the coordinator/guard to confirm whether it needs one.
✅ **GUARD RULING 2026-12-05 ~08:55 EET (OD-Guard lead, fresh term; shadow concurs — OWNER_DECISIONS_SHADOW.md O-3): NO separate ledger number for the v11 interim approval.** The v11 approval (~00:47 EET, "نفذ") is covered by this D-107 note. Reasons: it was superseded the same night by the v12 revision (D-106, 01:21) and the v12 approval (this entry, 01:35); its Gate 1 was HELD 01:22; its package must NOT be uploaded. Giving it a D-number would imply a live owner approval where none stands. If the parent/coordinator rules otherwise, the number (if any) is added as a new entry naming this ruling — the old entries are never edited. **Status: recorded as guard recommendation; parent/coordinator to confirm.**

## Morning decisions — 2026-12-05 01:31 → 09:04 EET (ledgered 2026-12-05 ~09:40 EET)

**Guard note — read first:** all entries D-108..D-113 are **UNVERIFIED**: the guard did NOT read the owner's original chat turns in this pass (no chat read was available to the ledgering agent); each entry rests on the daily log `~/memory/2026-12-05.md`, which quotes the owner's words. Treat as recorded, not proven; verify against the original before relying on any of them for a new answer to the owner. **Time order:** D-108 (01:31 EET) predates D-107 (01:35 EET) by 4 minutes — it is numbered after D-107 because it was picked up in this later sweep (the shadow flagged it as a separate entry in Note #1 §3 item 11). Numbering stays sequential; cite by D-number AND time.

### D-108 — 01:31 EET 2026-12-05 — main chat — UNVERIFIED — Q-05 scope resolution (BOTH hide AND delete in the SAME migration; admin chooses either) — REFINES D-84
**Words (as recorded):** «ضيف انه يبقى فيه الميزتين واختار اى منهم» — #571 must include BOTH hide AND delete in the same migration, and the admin chooses either one.
**Meaning:** NOT delete-only now, and NOT a separate hide follow-up — one migration (726) carries both options; the admin picks hide or delete per shop. Refines D-84 (18:30 EET 2026-12-04, "اعمل الاختيارين" — both options) by fixing the delivery shape: both in the same migration. Unblocked #571 (hide-option package built ~01:35 EET; #571 merged 02:34 EET). Source: daily log `~/memory/2026-12-05.md` lines 152 + 618.

### D-109 — ~08:35 EET 2026-12-05 — main chat — UNVERIFIED — never-leave-a-team-unattended rule (standing)
**Words (as recorded):** everything must be done NOW; for every problem find its cause and appoint a team for it that does not sleep; it is forbidden to repeat the mistake of leaving a team unattended; every team must re-form itself; a strong manager must run the team.
**Meaning:** standing org rule — no team/track is ever left without an active owner; every problem gets its cause found + a non-sleeping team appointed. (The owner expressed it as a failure by the main agent and invoked Instinct as a comparison; the assistant acknowledged the failure without defending it.) Source: daily log line 772. Related: D-110 (zero-tolerance flagging), D-111 (doubling), D-112 (liveness thresholds) — the same morning's org-rebuild rules.

### D-110 — ~08:37 EET 2026-12-05 — main chat — UNVERIFIED — zero-tolerance flagging (rejects the 2-hour window)
**Words (as recorded):** the owner rejected the 2-hour window ("ساعتين اى"). Rule: ZERO tolerance — a team/track with no active owner is flagged to the main agent IMMEDIATELY, the moment a term ends or an owner goes quiet.
**Meaning:** REFINES any 2-hour watch threshold — the flag is immediate, not after 2 hours. Source: daily log line 800. (LESSON-027 in `~/workspace/delwaqty-org/LESSONS.md` records this as the org-rebuild unattended-team rule, 08:37–08:38 EET.)

### D-111 — ~08:38 EET 2026-12-05 — main chat — UNVERIFIED — DOUBLE the team (every track: lead + shadow)
**Words (as recorded):** DOUBLE the team immediately — every track gets TWO owners (a lead + a backup/shadow) working in parallel; everyone takes work now.
**Meaning:** every track has two owners in parallel. (This order created the Owner-Decisions Guard shadow term.) Source: daily log line 801.

### D-112 — ~08:46 EET 2026-12-05 — main chat — UNVERIFIED — liveness thresholds (FLAG >2 min / CLOSE+replace >5 min; rejects 15 min)
**Words (as recorded):** the owner rejected the 15-minute flag window ("ربع ساعه اى هما دقيقتين"). Final thresholds: FLAG to the main agent at >2 MINUTES idle with no final response; CLOSE + spawn a replacement at >5 MINUTES idle with verified true silence (a long tool call still shows recent activity; true silence is the signal).
**Meaning:** the Liveness Watchdog's thresholds (log at `~/workspace/delwaqty-org/LIVENESS_LOG.md`). Source: daily log line 810.

### D-113 — ~09:04 EET 2026-12-05 — main chat — UNVERIFIED — owner approves the Decision-Team route for the speed-up proposal
**Words (as recorded):** "تمام خد القرار من فريق القرار ونفذ" — take the decision from the Decision Team and execute it.
**Meaning:** the owner authorized the Decision Team (5th term) to decide the DECISION_LOG.md conflict / batch-merging question fast and to execute, under his 3-hour deadline (~11:52 EET). Outcome: DT-22 (separate-file-per-ADR execution of DT-11; serial rapid-sequence batch merging with DT-21 narrow re-confirmation). This is the owner's approval of the ROUTE (Decision Team decides + executes), NOT of DT-22's contents — DT-22 itself is a team ruling; cross-referenced below as X-DT-22. Source: daily log line 881 (the same exchange is recorded at line 990 as the owner saying "نفذه" on the one-file-per-decision item).

## Morning decisions continued — 2026-12-05 ~09:28 → 09:43 EET (ledgered 2026-12-05 ~09:53 EET)

**Guard note — read first:** all entries D-114..D-116 are **UNVERIFIED**: the guard did NOT read the owner's original chat turns in this pass (no chat read was available to the ledgering agent); each entry rests on the daily log `~/memory/2026-12-05.md`, which quotes the owner's words. Treat as recorded, not proven; verify against the original before relying on any of them for a new answer to the owner.

### D-114 — ~09:28–09:37 EET 2026-12-05 — main chat — UNVERIFIED — ANSWERS Q-07 (DB work continues — "تمام نفذ")
**Words (as recorded):** after Muse recommended continuing, the owner replied "تمام نفذ" — the DB work continues.
**Meaning:** ANSWERS Q-07 — the DB-apply work continues (it does NOT stop). The 7 merged migrations were then applied 09:08–09:37 EET (681, 687, 690, 706, 708, 726, 744; prod max 744). The owner was told the applies are done, 704's divergence is confirmed (prod's applied 704 does not match the repo file; repair as a separate step after the runnable version), and 687 delegation is live (he had approved the 7 money items, D-31). Exact minute not in the record (between the 09:27 flush, when the owner had not picked an option, and the 09:38 flush recording the decision). Source: daily log lines 1114–1121.

### D-115 — ~09:28–09:37 EET 2026-12-05 — main chat — UNVERIFIED — runnable version must take LESS than 3 hours
**Words (as recorded):** the runnable version must take LESS than 3 hours ("ينفى تكون اقل من ٣ ساعات").
**Meaning:** the owner TIGHTENED the deadline — the communicated target moved to 11:15 EET (2¼ hours of the deadline window). This is an owner-set target/estimate, not a verified completion. Refines the 3-hour deadline behind D-113's route approval. Source: daily log line 1142 (same 09:28–09:37 flush as D-114; listed after DT-27).

### D-116 — ~09:38–09:43 EET 2026-12-05 — main chat — UNVERIFIED — four more free speed-ups approved ("ابنيهم كلهم" + "ابنيه")
**Words (as recorded):** after asking for more free tools / a better way of working, the owner said "ابنيهم كلهم" (build them all) for three speed-ups, and "ابنيه" (build it) for a fourth.
**Meaning:** owner approved building: (1) broaden CI-skip — skip APK builds when a PR changes no Dart/Android files; (2) GitHub Actions caching (Flutter SDK / pub / Gradle) so CI does not re-download everything each run; (3) local Postgres pilot made MANDATORY for every SQL PR, not just 749; (4) one-command local check — a single script running all local pre-push checks at once (consolidated scan suite + local pilot + format/analyze) instead of ~5 commands. (Context: the owner had asked angrily ~09:29 why the local pilot wasn't done long ago — "طيب ومستنى اى ماتعمل ده من بدرى 😡" — a rebuke, not a separate decision; the pilot-gate docs were completed ~09:42, PILOT_GATE.md + a DRAFT Review Guard amendment folding the pilot proof into Gate 1 check 5 as 5c — the draft is NOT applied and does NOT supersede D-85's "pgTAP stays CI-only" wording until wired into Review Guard v4.) Source: daily log lines 1148–1152.

## Morning decisions continued (2) — 2026-12-05 ~09:50 → 10:10 EET (ledgered 2026-12-05 ~10:29 EET)

**Guard note — read first:** all entries D-117..D-118 are **UNVERIFIED**: the guard did NOT read the owner's original chat turns in this pass (no chat read was available to the ledgering agent); each entry rests on the daily log `~/memory/2026-12-05.md`, which quotes the owner's words. Treat as recorded, not proven; verify against the original before relying on any of them for a new answer to the owner.

### D-117 — ~09:50–09:57 EET 2026-12-05 — main chat — UNVERIFIED — owner ordered execution of the top-3 daily ideas ("نفذ")
**Words (as recorded):** "نفذ" — replying to the batch-3 ideas report.
**Meaning:** execute the top 3 ideas (Phase 2, after the core merges; the runnable version — 749 + money chain — remains the deadline priority): (1) Weekly Market «سوق الأسبوع» — a fixed weekly offers day with merchant opt-in and a dedicated customer section; (2) Scheduled Orders — "order now, delivered at your scheduled time" (delivery time slot on orders, dispatch at the scheduled time, reminders); (3) Top-Rated — «الأعلى تقييماً في منطقتك» discovery section ranked from actually delivered orders only. Three coordinators spawned in parallel; all bound by platform rules (EGP-only, cash + settlement, Arabic RTL first, existing layouts unchanged, new UI only in empty space). Source: daily log line 1202 (ideas batch 3 reported 09:48 EET, line 1166).

### D-118 — ~10:10 EET 2026-12-05 — main chat — UNVERIFIED — owner ordered the scripted DB-apply built + the DB password verified
**Words (as recorded):** "طيب شوف عشان نعمل الاسكريبت ونتاكد" — build the script and verify it.
**Meaning:** the owner ordered (1) a scripted DB-apply tool built (`~/workspace/delwaqty-db-apply/scripted_apply.py` — psql-based; password only via stdin prompt or PGPASSWORD env, never written to any file/log; connection test first, then per-migration fetch-exactly-from-live-master + single-transaction apply + ledger insert + verify; `--dry-run` and `--test-connection` modes; README) and (2) an empirical test of whether the vault-stored DB password can be used by a script (max 3 credential-name attempts; report only worked / did not work, never a value). Builder spawned, still running at 10:18 EET, NO result yet; no migration is to be applied by this builder. (Context: the owner had asked "الباسورد معاك شغال صح ولا محتاج تعديل !؟" — the assistant told him the password has arrived and is saved securely, but its working status is UNVERIFIED; verification happens only via this scripted connection test. The password submission itself is an owner action, not a decision, and its value is never recorded.) Source: daily log lines 1202 + 1250.

## Decision Team rulings cross-referenced — NOT owner decisions (no D-number)

**Guard rule, read first:** the entries below are Decision Team rulings (4th term, 2026-12-05 ~08:40 EET, source `~/workspace/delwaqty-org/TEAM_DECISIONS.md`). They are recorded here ONLY so that nobody mistakes a team ruling for an owner decision, and so the ledger stays the single place to check an item by number. **They are NOT owner decisions. Do NOT cite them as "the owner decided".** Do NOT renumber them as D-108+. The owner-decision count stays 107. If the owner later rules on any of these points himself, that gets a real D-number entry naming the ruling it refines or supersedes.

### X-DT-19 — #611 systemic ruling: break the one-defect-at-a-time cycle — TEAM RULING 2026-12-05 ~08:40 EET (Decision Team, 4th term, six pillars, full poll)
**Source:** TEAM_DECISIONS.md DT-19. Referral: owner 08:32 EET 2026-12-05 ("why hasn't the Decision Team decided / supported the teams"). Live facts: #611 head `356c944d`, base `45c8c582` == master; 19 consecutive pgTAP failures, 19 different defect classes; test file one `lives_ok` DO block.
**Ruling (adopt (a)+(b)+(c), enforced by (d), sequenced):** (b) NOW in round 20 — split the 749 test file into per-section `lives_ok` blocks in the same file, bundled with the LESSON-026 fix; (c) NOW before the next upload — consolidate the 14 scan scripts into ONE canonical suite with ONE entry point, 0 FAILs required, output as a named artifact attached to the Gate 1 request (becomes Gate 1 check 5); (a) IN PARALLEL as a pilot, NOT on #611's critical path — minimal local Postgres on the build VM, mandatory only after a fidelity proof (reproduces a known CI failure AND passes a known-green package), proof by end of 2026-12-06 EET or kill it; (d) build coordinator must attach the (c) gate output before Gate 1 — no artifact, no PASS.
**Owner content:** NONE — a process ruling. No owner word is claimed or implied.

### X-DT-20 — Grant/revoke asymmetry: finance-code permission revocation stays owner-only — TEAM RULING 2026-12-05 ~08:40 EET (Decision Team, 4th term, six pillars, full poll, 4–2)
**Source:** TEAM_DECISIONS.md DT-20. Vote: (ii) — Logic, Wisdom, Discovery, Analysis (4); (i) — Study, Prediction (2).
**Ruling:** option (ii) — finance-code permission revocation stays owner-only DELIBERATELY. No migration. Recorded as a superseding addendum (ADR-165 is already merged on master via #609, so it cannot be edited in place — a short addendum entry in `docs/DECISION_LOG.md`, not a rewrite of the merged file) AND in this ledger by item number, naming `revoke_admin_permission` and the five codes explicitly: FINANCIAL_VIEW, FINANCIAL_SETTLEMENT_APPROVE, FINANCIAL_TOPUP_APPROVE, FINANCIAL_WALLET_MANAGE, FINANCIAL_COLLECT. Behaviour is identical either way today: delegates are already refused finance-code permission revocation by the legacy RPC.
**Owner-derivation (why this is consistent with, not a new, owner decision):** the ruling follows owner decisions D-60 (only the owner grants money codes) and D-71 (per-permission grants by the owner; a delegate grants only what the owner explicitly gave him). No new owner word is claimed.
**Conditions (part of the ruling):** (1) the addendum + this entry must name `revoke_admin_permission` and the five codes explicitly; (2) the genuine gap is recorded, not hidden — **no delegate kill-switch**: if a finance admin goes rogue, the delegate who appointed him cannot strip him; only the owner can. That is a follow-up question for the owner (a *scoped*-revoke proposal — delegate revokes only codes he himself granted, audited, owner notified — deserves a hearing later, is NOT option (i) as written, and is NOT owed now); (3) a pgTAP test asserting delegate refusal of finance-code revocation rides on the next finance-adjacent package (non-blocking, not a standalone migration).
**Coordination status (guard check 2026-12-05 ~08:55 EET, CORRECTED ~09:40 EET — O-4):** the ADR-165 addendum is OWNED by the hierarchy track (hierarchy-enforcement lead) per the DT-20 route. **Checked 08:55 EET: no addendum existed yet** — no file in `~/workspace/delwaqty-hierarchy-enforcement/` or `~/workspace/delwaqty-org/` mentioned a DT-20/ADR-165 addendum (grep 08:55 EET). ✅ **CORRECTION (shadow Note #3, O-4):** the lead's sentence that "the hierarchy track's STATUS.md (updated 06:49 EET) does not record DT-20" was WRONG — STATUS.md already contained a `## DT-20` section (lines 61–69, mtime 06:49:21 UTC = 08:49:21 EET, i.e. written before the lead's ~08:51 grep) recording ownership of the addendum + ledger entry and listing the same five codes. The material conclusion (no addendum yet at 08:55) stood. **Update ~09:40 EET:** the addendum now EXISTS as a draft — `~/workspace/delwaqty-hierarchy-enforcement/ADR-165-addendum-DT-20.md` (drafted ~08:56 EET), status "FILES DRAFTED, awaiting routing" per STATUS.md (mtime 09:07:43 EET; its header's "~09:55 EET" check-in claim is future-dated vs the mtime — trust the mtime). Guard verified the draft against this entry: same RPC (`revoke_admin_permission`), same five codes in the same order, same "owner-only deliberately, no migration" wording, same no-delegate-kill-switch gap recorded as an owner follow-up question, pgTAP assertion riding the next finance-adjacent package — AGREES by item number. It rides the H2/H3 package through normal gates; NOT merged yet. The hierarchy track's `DT-20-ledger-entry.md` draft proposes a D-number placement; the guard does NOT adopt it — DT-20 stays X-DT-20 (a team ruling, not an owner decision), per the ledger's rule. The ledger half of DT-20 is done by this entry; the addendum half is DRAFTED and awaits routing/merging by the hierarchy lead. Guard will re-check the addendum when it merges.
**Owner content:** NONE new — a team ruling documenting an owner-derived rule. Do NOT cite as "the owner decided delegates cannot revoke". Cite D-60/D-71 for the owner's own words on granting.

### X-DT-21 — LESSON-007 v2 (iv) clarification: touch-based voiding vs stale-base precondition — TEAM RULING 2026-12-05 ~08:40 EET (Decision Team, 4th term, six pillars, full poll, unanimous)
**Source:** TEAM_DECISIONS.md DT-21.
**Ruling (reconciled rule, one paragraph):** a Guard PASS or trio GO is issued only on a base equal to current master (DT-13(iv) is an issuance precondition, checked live immediately before Gate 1, trio, and merge); once issued, a master move that touches a file in the PR voids it in substance and full re-gating is owed (DT-13(ii)); a master move that touches no PR file does not void the review but suspends the merge — the PASS is dead as a merge authorisation until re-anchor (DT-14 sha tripwire: PASS base sha ≠ current master sha means do not merge until re-anchored and re-confirmed), and after a pure base-move re-anchor whose only changes are the base move plus conflict resolution of known hunks, named in advance, DT-12(6) narrow re-confirmation suffices; any change to the PR's own files beyond that resolution, or any new head commit changing reviewed content, voids the PASS/GOs outright and requires full fresh Gate 1 + trio + Gate 2.
**Conditions:** (1) DT-13(ii) is amended in writing to include the DT-12(6) exception (Review Guard charter v3 → v4 or amendment note; LESSONS.md LESSON-007 v2); (2) known hunks named BEFORE the re-anchor; (3) the touch test widens if a "non-touching" move can change the PR's evaluated content (shared CI config, test harness, baseline migration).
**Applied to live cases:** #611's Gate 1 PASS 01:53 is void under BOTH readings (#609 merge touched `ci.yml` + `DECISION_LOG.md`, both #611 files) — this reconciliation changes nothing for #611; full fresh Gate 1 + trio after re-anchor is owed regardless.
**Owner content:** NONE — a clarification of team gate rules (DT-13/DT-12). No owner word is claimed or implied.

### X-DT-22 — Execute DT-11 (one file per ADR) + serial rapid-sequence batch merging — TEAM RULING 2026-12-05 ~09:05 EET (Decision Team, 5th term, six pillars)
**Source:** TEAM_DECISIONS.md DT-22. Ordered by the owner 09:04 EET (D-113: "take the Decision Team's decision and execute it") — the owner ordered the ROUTE; the contents below are the TEAM's, not the owner's words.
**Ruling:** (i) CONFIRM DT-11 stands — separate-file-per-ADR is adopted, not re-decided; DT-22 is its execution decision. (ii) New ADRs go in `docs/adr/` as `ADR-<NNN>.md` (bare number, no suffix/leading zeros); `docs/DECISION_LOG.md` FROZEN as the ADRs 1–168 archive (DT-11 said 1–146; corrected to 1–168), its only change the structural-fix package's 367-char freeze banner; index GENERATED at read time, never committed; the structural-fix PR's ADR number stamped at Gate 1 from live next-free (then 173). (iii) Transition: structural-fix PR merges FIRST; open PRs move their ADR to a file at their NEXT re-anchor (not a separate PR); PRs merging before it keep the old convention. (iv) Batch merging = SERIAL rapid-sequence with DT-21 narrow re-confirmation (NOT parallel; DT-12(1) stands); merge order fixed in advance; narrow re-confirmation only for base move + named known hunks (DECISION_LOG.md EOF-append removal / freeze banner, the ci.yml pgTAP test-list line, the ADR-file move), machine-verified; anything beyond voids PASS/GOs and the PR drops out of the sequence. (v) Executor: the main agent via the structural-fix implementation coordinator; Gate 1 within the hour (~10:15 EET); structural-fix PR merges inside the 3-hour deadline; runs in parallel with #611 + money chain.
**Owner content:** the owner ordered the team to decide + execute (D-113). No owner word on the contents is claimed.

### X-DT-23 — The Finish Plan (consolidate DT-19/21/22 + 7 new measures) — TEAM RULING 2026-12-05 ~09:16 EET (Decision Team, 6th term, six pillars)
**Source:** TEAM_DECISIONS.md DT-23. Question from the owner: a solution/decision to increase productivity and speed, raise quality, and finish everything professionally and quickly.
**Ruling:** Phase 1 (3-hour deadline; runnable version = 749 + money chain + DB applied): #611 → money chain 691→692→693 → #612 (parallel) → DB applies. Phase 2 (full queue after the deadline): #542 → #523 → #607 → #602 → #593 → #596 → #594 → #567 → 705, ~45 min per PR. New measures: (1) Gate 1 + trio IN PARALLEL (independent; saves ~10–15 min per PR); (2) standing Batch Merge Coordinator (lead + shadow) to run the queue; (3) CI-skip rebuild NOW, open first after the money chain; (4) critical-fix builds start NOW in parallel (H2, 10% discount, ready-order close); (5) standing owners, not task coordinators; (6) DB-apply track in parallel, verify 704 first; (7) local Postgres pilot stays OFF the critical path. Honesty note (part of the ruling): the FULL queue cannot finish inside 3 hours — the deadline delivers the runnable version; the owner was already told this (08:53 EET).
**Owner content:** the owner asked the question; the plan is the team's. Owner-only items restated (not decided here): reject top-up 595677db; Gmail re-sign-in + archive approval.

### X-DT-24 — Team shortage + restructuring (standing owners, not task coordinators) — TEAM RULING 2026-12-05 ~09:17 EET (Decision Team, 6th term, six pillars)
**Source:** TEAM_DECISIONS.md DT-24. Question from the owner 09:15 EET: assess shortage + whether the whole team needs restructuring (grounded in org-watch check #3: 16/20 tracks ownerless).
**Ruling:** (a) YES, a severe shortage — of STANDING owners, not agents (16/20 tracks ownerless, 80%; 67 spawns → 7 running = 90% attrition; the shortage is structural: task-based appointments complete). (b) YES, restructure — the APPOINTMENT MODEL and GOVERNANCE, not the tracks or the work. (c) Concrete: standing lead + shadow for every track; Org Rebuild coordinator becomes the STANDING Staffing Lead owning HR_ROSTER.md as the single unified roster (recording the main agent's direct children too — closes the watch blind spot); priority order (critical-path tracks first, then guards, then support, then standing Decision Team / Batch Merge / Merge coordinators); liveness enforced (Watchdog 2-min/5-min + org-watch); do not disrupt the critical path's in-flight coordinators; deadline: standing leads + shadows for the 16 ownerless tracks within the hour (~10:15 EET), full restructure inside the 3-hour deadline.
**Owner content:** the owner asked the question (grounded in his own zero-tolerance/doubling rules, D-110/D-111 = LESSON-027); the restructure is the team's. No new owner word claimed.

### X-DT-25 — ADR-171 collision (#534 vs #567): #534 keeps 171 as first-claim — TEAM RULING 2026-12-05 ~09:25 EET (Decision Team, 7th term, six pillars)
**Source:** TEAM_DECISIONS.md DT-25. (Parent question 09:24 EET: #534 Gate 1 FAIL on ADR-171.)
**Ruling (unanimous):** #534 KEEPS ADR-171 as first-claim — #534 wrote 171 into its branch 2026-12-04 ~22:22 EET, ~10.5h before PMO-05 assigned it to #567 (~09:05 EET); PMO-05's own escape clause is satisfied; registry rule (TAKEN when WRITTEN) favours #534. #567 takes next-free (174) at its re-anchor. PMO-05's assignment of 171 to #567 is SUPERSEDED by its own escape clause (not repudiated). Gate 1 for #534 is re-called against the corrected registry; no new head for #534.
**Update ~09:46 EET (PMO-07):** DT-25 STANDS — #534 keeps 171. #567's target is now ADR-178, not 174 — DT-27 gave 174 to CI-skip (below). #567 wrote ADR-171 into its head 09:32:41 EET (7 min AFTER DT-25 ruled, acting on PMO-05, never having received DT-25 — a routing gap, not a team fault); its 09:32:41 commit is superseded, not punished. Registry: 171 → #534, 178 → #567, next free ADR 179.
**Owner content:** NONE — a number arbitration. No owner word claimed.

### X-DT-26 — 'Paid-POS owner decision' before #530 merges: ALREADY DECIDED (D-09 + D-31), does NOT block — TEAM RULING 2026-12-05 ~09:25 EET (Decision Team, 7th term, six pillars)
**Source:** TEAM_DECISIONS.md DT-26. (Parent question 09:24 EET: money-chain expedite coordinator flagged a 'paid-POS owner decision' needing confirmation before #530 (691) merges.)
**Ruling (unanimous):** the decision ALREADY EXISTS, twice over — D-09 (01:18 EET 2026-12-04, wallet model: cashier POS is paid, cashier pays the owner directly, owner activates the subscription) states the business rule; D-31 (08:35 EET, VERIFIED) explicitly approves implementation item (2), migration 691 "mobile POS transactions recorded as paid". **The merge proceeds; no new owner question is needed.** The flag was a verification gap, not a missing decision — check the ledger by item number before flagging.
**Owner content:** NONE new — this ruling CITES owner decisions D-09 + D-31. Do NOT cite DT-26 as an owner decision; cite D-09/D-31.

### X-DT-27 — Migration 750 + ADR-174 collisions (parallel builds): ready-close keeps 750, CI-skip keeps 174 — TEAM RULING 2026-12-05 ~09:33 EET (Decision Team, 8th term, six pillars)
**Source:** TEAM_DECISIONS.md DT-27. (Parent question 09:32 EET: arbitrate two collisions from parallel builds.)
**Ruling (unanimous, DT-17 rule (C) first-claim by WRITE time):** migration 750 → ready-order close fix (wrote 09:25:05 EET, beating the 10% discount fix 09:26:12 by ~67s); 10% discount fix renumbers migration 750 → 751 at PR time. ADR-174 → CI-skip package (committed 09:25:15 EET, beating ready-close 09:27:27 and discount 09:27:40); ready-close renumbers ADR-174 → 175; 10% discount renumbers ADR-174 → 176 — each renames its ADR file at PR time. #580 does NOT get 750 (no 750 claim; it claims 749 + ADR-170) — when PMO-06 rules on #580's renumber its target is 752. Process lesson: builders must RESERVE numbers in the registry BEFORE writing files (none of the three did); Gate 1 re-verifies all five numbers live at each PR's upload.
**Update ~09:46 EET (PMO-06, substance decided):** #611 KEEPS migration 749 and ADR-170; #580 renumbers 749 → 752 and ADR-170 → ADR-177. Grounds: DT-17 rule (C) first-to-merge (#611 merges first); the registry held both numbers for settlement since Dec 4 evening and Gate 1 passed on them; #580 never reserved either number in the registry (branch-only write, ~14h blind spot) — a claim not in the registry does not coordinate. #580 wrote both numbers first in its branch in good faith (18:56 Dec 4 vs 01:57–02:01 Dec 5) — recorded, not denied; the ruling OVERRIDES the prior write on the four grounds. **Amended ~09:48 EET (PMO-06 amendment):** #580's targets move 752 → 753 and ADR-177 → ADR-179 — the 704-repair coordinator had claimed 752/177 at ~09:40 EET, 6 minutes before PMO-06 landed. Next free after the amendment: migration 754, ADR 180. (PMO-06's substance — #611 keeps 749/170, #580 renumbers — stands unchanged.)
**Owner content:** NONE — number arbitrations. No owner word claimed.

**Guard note on the 16:51 turn:** the main agent's restatement of the owner's answers (seq 24369–24370, 16:52 EET) was checked against the original message — faithful on all points (hierarchy, settings-not-code, supervisor appoints finance/region/center/village, finance appoints nobody, offers need admin approval, merchant sees awaiting-approval, banners become real discounts with merchant-set %, demo-shop removal setting). No divergence found. The restatement did not separately mention D-67/D-68 (services-bar images, banner redesign) — recorded here in full.

## Open questions to the owner (asked ~12:30 EET — ALL ANSWERED 16:51 EET)

### Q-01 — B13 admin policy — ANSWERED 16:51 EET (D-62, D-63)
**Asked (as recorded):** may a delegate admin manage other admins and approve money, or owner-only? (The question as put to the owner: "هل المسؤول المفوَّض يدير مسؤولين آخرين ويوافق على الفلوس؟")
**Status:** ANSWERED 16:51 EET. Admin hierarchy (D-62): appoint only below own level, only with the appointment permission, never with equal permissions; no self/same-level/above promotion. Finance-admin mechanism (D-63): granted via settings, not by code; admin supervisor appoints finance/region/center/village admins; a finance admin holding only the finance permission appoints nobody. ✅ D-63 refines D-60; the granting rule is RESOLVED in D-71 (16:56 EET) — per-permission grants by the owner; a delegate grants finance-admin only if explicitly given that permission.
**Answer verified against the original:** main chat turn `4b838a9e-a95c-43d7-8a63-bae409e6b95b`, seq 24357, 16:51:19 EET.

### Q-02 — Offers approval before publishing — ANSWERED 16:51 EET (D-64)
**Asked (as recorded):** must offers be approved before going live, or publish immediately?
**Status:** ANSWERED 16:51 EET. Every offer needs admin approval before showing; the merchant sees "awaiting admin approval"; the banner shows in the region the admin manages.
**Answer verified against the original:** main chat turn `4b838a9e-a95c-43d7-8a63-bae409e6b95b`, seq 24357, 16:51:19 EET.

### Q-03 — Fake discount banners — ANSWERED 16:51 EET (D-65)
**Asked (as recorded):** fake discount banners on home — make them real or remove them?
**Status:** ANSWERED 16:51 EET. Make them real working discounts; discounts belong to the shops; the merchant sets a discount % in his dashboard settings.
**Answer verified against the original:** main chat turn `4b838a9e-a95c-43d7-8a63-bae409e6b95b`, seq 24357, 16:51:19 EET.

## Open questions (new — recorded in the daily sweep 2026-12-04 ~18:30 EET)

### Q-04 — B7b referral: waived 15 EGP delivery fee — settlement treatment — ANSWERED 18:29 EET (D-83)
**Asked:** the customer who invites people earns free weekly delivery; delivery costs 15 EGP and the captain must be paid it. Who pays the 15 EGP when the customer gets free delivery — does the platform absorb it (pay it from its own pocket as a marketing cost), or does the captain work for free?
**Status:** ANSWERED 18:29:45 EET. Owner's words (exact): "تمام المنصه تتحملها انت صح" — the PLATFORM absorbs the waived 15 EGP (pays the captain from its pocket, marketing cost). The DT-17 condition on B7b (#596) is satisfied. The owner asked "بمعنى ؟" (what do you mean?) 18:23 EET (main chat turn `5eb731fc-ddab-4c20-95ca-85c2e3ec6ced`, seq 26189); the main agent explained in plain words 18:28 EET (seq 26257). Related: D-27 (referral benefit), D-17 (delivery price fixed 15 EGP).
**Answer verified against the original:** main chat, 18:29:45 EET (turn id not recorded in the ledger — words and timestamp as relayed by the main agent).

### Q-05 — Demo-shop removal: HIDE vs DELETE — ANSWERED 18:30 EET (D-84)
**Asked:** when removing a demo shop from the admin dashboard — HIDE (reversible, restorable) or DELETE (permanent, type-the-shop-name to confirm)?
**Status:** ANSWERED 18:30:15 EET. Owner's words (exact): "اعمل الاختيارين" — implement BOTH: hide (reversible, with restore) AND delete (permanent, type-the-shop-name to confirm). SPEC defaults to reversible hide (§3.5: "default to reversible hide unless the owner approves delete in the design review"; §8 open point 3: hide vs delete to be fixed in the design review with the owner) — resolved by the owner's choice of both; the hide option must be added to the mockup + built implementation (currently delete only). UI GO may now pass once both options exist. Asked in the main chat 18:28 EET (seq 26261, with options widget). Related: D-19 (removal tool must exist), D-36 (hide the demo "owner" shop), D-66 (owner-dashboard removal setting).
**Answer verified against the original:** main chat, 18:30:15 EET (turn id not recorded in the ledger — words and timestamp as relayed by the main agent).

### Q-06 — Pre-check closure cap: accept CI as evidence? — ANSWERED 19:23 EET (D-85)
**Asked:** the local safety check stops at 150 files; the money-fix page needs ~235 files, so the check never finishes. The big CI check already ran the same code and is green 13/13. Accept the green CI result as evidence instead of the local check, or build a heavier check that walks ~400 files?
**Status:** ANSWERED 19:23 EET. Owner's words (exact): "اقبل الاختبار الكبير كدليل" — accept the green CI result as evidence. The heavier check was already demonstrated on #595 (401-file closure, scoped analyze 0 errors, tests 21/21) and remains the alternative. Asked in the main chat 19:13 EET (with options widget); the owner answered 19:23 EET.
**Answer verified against the original:** main chat, 19:23 EET (turn id not recorded in the ledger — words and timestamp as relayed by the main agent).

## Open questions (new — 2026-12-05 morning)

### Q-07 — DB work: STOP or CONTINUE? — ANSWERED ~09:28–09:37 EET (D-114)
**Asked:** after the owner forwarded Instinct's WhatsApp messages (09:03 + 09:18 EET) and asked "عندك علم ب ده؟", the owner was presented a two-option choice: "أوقف تعديل قاعدة البيانات" (stop all prod DB changes until he personally reviews/approves, especially money — Instinct's recommendation, on the grounds that the applied 704 appears not to match the repo file and 687 admin-money is not yet applied) vs "خليها تكمل" (let the DB work continue — Muse's recommendation: the current task verifies 704 FIRST before applying anything and applies files exactly as-is with no substitution; stopping would break the 3-hour deadline). The owner asked "دى نوقفها ليه اى السبب ؟" (why stop it, what's the reason?) and "الافضل ايه ؟" (which is best?) and heard Muse's recommendation to continue — but gave NO decision by flush time (09:27 EET).
**Status:** ANSWERED ~09:28–09:37 EET (D-114). The owner replied "تمام نفذ" — the DB work continues. (Previously OPEN: asked ~09:20 EET, no answer by 09:27 EET.) The 7 migrations were then applied 09:08–09:37 EET; the owner was told the applies are done, 704's divergence is confirmed, and 687 delegation is live. Source: daily log `~/memory/2026-12-05.md` lines 987–991 + 1100 + 1114–1121.

### Q-08 — Restructure shape: HR 8 portfolios vs Decision Team 20 tracks? — OPEN (presented ~09:17–09:18 EET, unpicked at 10:19 EET)
**Asked:** the owner was presented a two-option choice in the main chat — "نفذ اقتراح الموارد البشرية (8 محافظ)" (HR: consolidate 20 tracks → 8 portfolios — Delivery; Quality gates; Guards; Product tracks; Operations; Live testing untouched; Org Watch independent; Decision Team per-referral with standing deputy; one steward + one shadow each, 16 stewards; close the Org Rebuild coordinator once the 8 stewards are live) vs "نفذ اقتراح فريق القرار (20 مسار)" (DT-24: keep the 20 tracks, restructure the appointment model — standing lead + shadow per track; Org Rebuild becomes the standing Staffing Lead owning the single unified roster). HR's assessment (~09:17 EET, file `~/workspace/delwaqty-hr/ASSESSMENT-2026-12-05-restructure.md`) says restructure, not headcount; DT-24 (~09:17 EET) conflicts with it on shape.
**Status:** OPEN. The owner had NOT chosen by flush time (the conversation was interrupted by the Instinct messages); still unpicked at the 10:19 EET memory-guardian check. Do NOT treat either shape as owner-approved. (Note: DT-24's substance is cross-referenced as X-DT-24; the SHAPE choice is the owner's, still pending.) Source: daily log lines 976–980, 1080, 1237.

## Open items for the coordinator (guard questions — NOT owner questions)

- **D-107 keep-or-strike — PENDING parent/coordinator ruling.** D-107 (01:35 EET v12 approval) was added beyond the shadow's task window (which ended 01:21 EET); the shadow recommended including it as the batch's closing entry (Note #1, S-16). The guard does NOT decide — the parent/coordinator rules keep or strike.
- **v11 interim approval number — guard recommends NO separate number; parent/coordinator to confirm.** Recorded in D-107 (guard ruling ~08:55 EET; shadow concurs, Note #3 O-3). If the parent rules otherwise, the number (if any) is added as a new entry naming the ruling — old entries are never edited.

## Counts (2026-12-05, ledger updated ~10:29 EET)

- Decision entries D-01..D-118: **118**
  - VERIFIED against the original message: **69** (D-62..D-85 added 16:51–19:23 EET, all VERIFIED against the original main-chat turns; D-83/D-84/D-85 turn ids not carried into the ledger)
  - UNVERIFIED (recorded in MEMORY.md / daily log, original not located in this pass): **49** (D-01..D-13, D-49, D-51, D-52, D-86, D-87, D-88, D-89..D-107 — the settlement block D-89..D-107 rests on DESIGN.md v12 + MEMORY.md/daily logs — and D-108..D-118 — the morning block rests on the daily log only; the ledgering agent had no chat read available, so the shadow guard should verify D-89..D-118 against the original turns)
- Cross-referenced Decision Team rulings X-DT-19..27 (X-DT-19/20/21 added 08:55 EET; X-DT-22..27 added ~09:53 EET): **9 — NOT owner decisions, NOT counted above.** The owner-decision count stays 118.
- Open questions: Q-01..Q-07 **answered** — Q-01..Q-03 answered 16:51 EET (D-62/D-63, D-64, D-65); Q-04 answered 18:29 EET (D-83); Q-05 answered 18:30 EET (D-84); Q-06 answered 19:23 EET (D-85); Q-07 answered ~09:28–09:37 EET (D-114). **Q-08 OPEN** — restructure shape (HR 8 portfolios vs DT-24 20 tracks), presented ~09:17–09:18 EET, unpicked at 10:19 EET.
- Verification method: `chat.read_messages` on the main chat `2c503994-d8cc-4261-89fe-964bcf83f163` and the WhatsApp side chat `e9ce0dd8-b826-4f26-8f2a-02820320b4ec`. Times in EET (UTC+2) from `occurred_at_ms`.
- Note: turn ids are recorded only where the original read returned them (D-14..D-36 and D-31's msg id). For the other VERIFIED entries the words and timestamps were verified in this pass, but the turn id was not carried into the ledger — re-check the original before citing a turn id.

## Maintenance

- New owner decision → the guard adds an entry the same day, verified against the original message, before any of it is relayed to the owner in another channel.
- An UNVERIFIED entry becomes VERIFIED only when the guard reads the original message and records its turn id.
- When a decision changes, do NOT edit the old entry — add a new entry that names the entry it refines or supersedes (see D-60 refining D-31).
- The daily sweep compares what was told to the owner in each channel against this ledger and reports any disagreement before the owner's day ends.
