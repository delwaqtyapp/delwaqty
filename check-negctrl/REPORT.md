# تحقيق في الفحص اللي طلع "15 PASS / 0 FAIL" — check-mockups.py

التاريخ: 2026-12-09 ~19:55 EET. الفحص: `~/workspace/delwaqty-design-team/check-mockups.py` (1448 سطر).
التقرير: `~/workspace/delwaqty-design-team/unrendered-screens/check-report.md`.
الرندرات: `~/workspace/delwaqty-design-team/unrendered-screens/renders-2026-12-09/` (15 PNG) + الـHTML في `~/workspace/delwaqty-design-team/unrendered-screens/`.

---

## (أ) الفحص بيأكد إيه بالظبط، وفين؟

الدخول: `main()` سطور 1196-1278، `check_screen()` سطر 714، `evaluate()` سطر 923 (الفحوصات A–J).

### D. إن Cairo متحل فعلاً — probe سطور 389-413، evaluate سطور 959-969
- سطر 389: تعليق "Font: what ACTUALLY resolved, from the render."
- سطر 391: `f.bodyFamily = getComputedStyle(document.body).fontFamily;`
- سطور 392-393: `f.cairoCheck = document.fonts ? document.fonts.check('16px "Cairo"') : false;`
- سطور ~394-411: اختبار العرض — span بـ`font-family:"Cairo",sans-serif` مقابل span بـ`sans-serif`، والنص `'Cairo 123 Test'` لاتيني عن قصد (التعليق: حروف العربي في الـsans بتاع النظام بتقع على Cairo لما يتحمل، فالاختبار العربي هيساوي دايماً؛ اللاتيني بس اللي بيفرّق).
- سطر 412: `f.widthDiffers = s1.offsetWidth !== s2.offsetWidth;`
- evaluate سطور 959-969 — تلات شروط فرعية، أي واحد فيهم بيفشّل D:
  - سطر 962: لو `cairoCheck` false → `D: Cairo NOT loaded (document.fonts.check false)`
  - سطور 964-966: لو `"Cairo"` مش في `bodyFamily` → `D: body font-family does not contain Cairo`
  - سطور 967-969: لو `widthDiffers` false → `D: Cairo width == sans-serif width — the family that resolved is NOT Cairo (fallback rendering)`

### F. إن مفيش overflow — probe سطور 454-490، evaluate سطور 1007-1022
- سطر 454: "Overflow at 320dp."
- سطور 463-465: `hasHScroll` (docScrollW > innerWidth+1)، `outsidePhone` []، `phoneClipped` false، `clippedBy` [].
- سطر 471: `ov.phoneClipped = phone.scrollWidth > phone.clientWidth + 1;`
- سطور ~472-481: `clippedBy` — أي عنصر جوّه `.phone` الـscrollWidth بتاعه أكبر من الـclientWidth بتاعه.
- سطور ~482-490: `outsidePhone` — أي عنصر ظاهر الـrect بتاعه طالع برّه الفريم (`r.right > pr.x + pr.width + 1`).
- evaluate سطور 1007-1022 — تلات شروط:
  - سطور 1010-1012: `hasHScroll` → `F: horizontal scroll at 320dp`
  - سطور 1013-1015: `outsidePhone` → `F: N element(s) laid out outside the phone frame`
  - سطور 1016-1022: `phoneClipped` → `F: content clipped by the phone's overflow (...)` وبيسمّي أول 3 من `clippedBy`.

### رقم أوردر / ID داخلي: مش متأكد — صفر سطر
- مفيش أي شرط في `evaluate()` (A–J) بيدوّر في النص المعروض على رقم أوردر أو ID داخلي. الـprobe بيجمع `textContent` (سطر ~362: `txt: (el.textContent||'').trim().slice(0,40)`) بس مفيش حاجة بتقارنه بنمط رقم أوردر أو ID.
- الذكر الوحيد لأرقام الأوردرات هو **تعليقات** بتوصف محتوى الموك أب، مش فحوصات: سطر 109 ("Live incoming order (#1025, ...)")، سطر 112 ("Live second order (#1024) ...")، سطر 129 ("Live cancellation data (order #1024, ...)").
- ادعاء "مفيش رقم أوردر ولا ID داخلي في أي فريم" مش طالع من `check-mockups.py`؛ لازم يكون جا من grep/بحث نصي منفصل، مش من الفحص ده.

### باقي الشروط اللي الفحص بيقيسها
- **A. ألوان computed:** `check_computed_colors()` سطور 743-773؛ evaluate سطور 926-931. كل لون computed ظاهر لازم يبقى توكن (أو توكن بـalpha) أو من `FORBIDDEN` (سطور 217-218). أي لون مش توكن → FAIL.
- **B. مخزون البكسل:** `check_pixels()` سطور 774-845؛ evaluate سطور 932-946. بكسلات الإيموجي متغطية ومستثناة. FAIL بس لو لون مش توكن بيغطي >= `PIXEL_FAIL_COUNT` = 500 بكسل (سطر 226). التجمعات الأصغر info بس.
- **C. render drift:** `check_drift()` سطور 846-922؛ evaluate سطور 948-957. FAIL لو اللون على الشاشة ≠ اللون في الملف.
- **E. الحالات الأربعة:** probe `stateFind()` سطور 415-441 (تصنيف panel/block/mention)؛ evaluate سطور 971-1006. بس للشاشات اللي في `FETCHING_SCREENS` (التعريف سطر 108؛ ست الشاشات اللي محدش رندرها سطور 157-171). FAIL لو أي حالة من loading/empty/error/offline مش مرسومة كـpanel أو block. ولو الشاشة مش في الليستة بس الـprobe لقى أكشنات transactional → FAIL (الليستة غلط، مش الشاشة). ولو الشاشة مش بتجيب من الشبكة → القاعدة معفاة.
- **G. قاعدة المهلة:** probe سطور ~540-583؛ evaluate سطور 1024-1058. اتساق العد التنازلي مع البار؛ بس لو فيه countdowns.
- **H. الـ60 دقيقة للـ«مشغول» التلقائي:** probe سطور ~584-601؛ evaluate سطور 1059-1080. بس لملفين بالاسم بالظبط: `07-busy-auto-on.html` و`12-auto-accept-settings.html`.
- **I. اكتمال الأرتيفاكت:** evaluate سطور 1081-1106. ارتفاع الصورة لازم يبقى >= `pageH × DSF − 2`، وإلا FAIL (صورة مقصوصة).
- **J. أهداف اللمس:** probe سطور ~484-520 (تجميع الـtargets)؛ evaluate سطور 1107-1133. كل عنصر بيدوس عليه العميل لازم يقيس >= 48×48 CSS بكسل في البعدين، وإلا FAIL لكل هدف.

### ملاحظة على الـfont: الفحص مش بيحقن Cairo في الموك أب
`substitute_local_font()` سطور 264-269 — بيبدّل الـ`<link>` بتاع Google Fonts بـ`@font-face` محلي (`LOCAL_FONT_CSS` سطور 252-260) **في النسخة المؤقتة بس**. ولو الـHTML مفيهوش لينك Google Fonts أصلاً، بيرجّع الـHTML زي ما هو (سطور 267-268) — مفيش Cairo بتتحقن. يعني الفحص مش بيفرض Cairo على الموك أب؛ هو بس بيخدّم نفس الخط محلياً لما الموك أب يطلبه أصلاً.

---

## (ب) التلات تجارب البايظة عن قصد — مخرج الفحص نفسه

الأساس: نسخة من `03-home-failed.html` (اسم **في** `FETCHING_SCREENS`، فالقاعدة E بتطبق عادي).
البيئة: `TMPDIR` في الـworkspace (لأن `/tmp` كان 94% مليان — 34M فاضي)، و`--port 9225` (لأن 9222 محجوزة بـChrome بتاع بيلد الريفيرال، PID 13228).

**غلطة منهجية في أول محاولة (واتصححت):** أول مرة سمّيت الملفات `01-fallback-font.html` إلخ — أسماء **مش** في `FETCHING_SCREENS` — فالتلاتة فشلوا على E ("screen not in FETCHING_SCREENS but probe found 4 transactional action(s) — the list is wrong, fix the list"). ده كان غلط في إعداد التجربة مش في الفحص. أعدت التجربة بملفات اسمها `03-home-failed.html` في تلات مجلدات منفصلة (`negctrl-a/b/c/`). النتائج النضيفة تحت من إعادة التشغيل دي، والمخرجات الكاملة محفوظة في `negctrl-{a,b,c}-run-output.txt`.

### (أ) خط fallback — اتمسك (FAIL)
- **العيب:** شلت سطري Google Fonts (`<link rel="preconnect">` + `<link ... css2?family=Cairo...>`) وغيّرت `font-family: 'Cairo', sans-serif` لـ`sans-serif` في الـbody. اتأكدت: كلمة `Cairo` مش موجودة في الملف خالص، ولا `fonts.googleapis`.
- **مخرج الفحص حرفياً (exit=1):**
  ```
  starting headless chrome (CDP, 320dp viewport) ...
  rendering 03-home-failed.html ...
  work dir kept at /home/hatch/workspace/delwaqty-check-negctrl/tmp/mockup-check-e1ojflrm

  == RESULT: 0 PASS (render) / 1 FAIL (render) / 1 total ==
  03-home-failed.html              FAIL  D: body font-family does not contain Cairo: 'sans-serif'
  ```
- سطر الخط في التقرير: `الخط: Cairo check=True، body='sans-serif'، عرض Cairo=97 مقابل sans=103 (مختلف=True)`
- **النتيجة: اتمسك — بس بشرط واحد بس.** D فشل على `bodyFamily` بس. الشرطين اللي المفروض يثبتوا من الرندر عدّوا على موك أب مفيهوش Cairo خالص: `cairoCheck=True` و`widthDiffers=True` (97 مقابل 103). السبب: **Cairo متنصّب كخط نظام على الماكينة دي** — `fc-list` بيطلع 7 ملفات في `~/.local/share/fonts/` (Cairo-300/600/700/800/900.ttf). فـ`document.fonts.check('16px "Cairo"')` بيرجع true من خط النظام، واختبار العرض بيرندر الـspan الأول في Cairo النظام مقابل الـsans بتاع النظام. يعني على الماكينة دي، الشرطين دول ميقدروش يفرّقوا بين "الموك أب بيحمّل Cairo" و"الموك أب مبيحمّلش حاجة". **اللي مسك العيب فعلاً هو فحص اسم الـfont-family في الـCSS** — مش إثبات من الرندر. (والنص العربي نفسه غالباً كان هيترندر في Cairo النظام عن طريق fontconfig fallback — اختبار العرض لاتيني بس بالتصميم.)

### (ب) فريم فيه overflow — اتمسك (FAIL)
- **العيب:** ضفت `<div style="width:400px;min-height:48px;background:#5B3DF0;color:#FFFFFF;font-size:16px;">عنصر عريض 400px بيطلع برّه 320dp</div>` كابن مباشر لـ`.phone`. الألوان توكنز (`#5B3DF0` brandPurple، `#FFFFFF` white-glass-base) عشان ميتفشلش على A/B بالغلط.
- **مخرج الفحص حرفياً (exit=1):**
  ```
  starting headless chrome (CDP, 320dp viewport) ...
  rendering 03-home-failed.html ...
  work dir kept at /home/hatch/workspace/delwaqty-check-negctrl/tmp/mockup-check-wfnhp342

  == RESULT: 0 PASS (render) / 1 FAIL (render) / 1 total ==
  03-home-failed.html              FAIL  F: content clipped by the phone's overflow (div.catstrip '🍔مطاعم\n    🛒بقالة\n    🥦خض' sw=271 cw=264; div.cat '🍔مطاعم' sw=52 cw=45; div.cat '🛒بقالة' sw=52 cw=45)
  ```
- سطر الـoverflow في التقرير: `overflow 320dp: hScroll=False، برّه الفريم=0، الفريم مقصوص=True`
- **النتيجة: اتمسك.** الـ400px خلّت `phone.scrollWidth=400 > clientWidth=320` فـ`phoneClipped=True` → F فشل.
- **بس رسالة الفشل بتسمّي العناصر الغلط:** الرسالة بتطبع أول 3 من `clippedBy` — والـdiv بتاعي مش فيها أصلاً (الـscrollWidth بتاعه 400 = الـclientWidth بتاعه 400؛ اللي كبر هو scrollWidth بتاع الـphone نفسه). العناصر المسمّاة (catstrip sw=271 cw=264، والـcats) دي موجودة أصلاً في الملف الأصلي وبتظهر كـinfo في الشاشات اللي بتعدّي. فالفحص بيمسك الـoverflow على مستوى الـphone، بس رسالته بتنسبه لعناصر مقصوصة قديمة. وملاحظة تانية: **عناصر مقصوصة فردية (زي الـcatstrip) لوحدها مش بتفشّل** — بس الـphone-level clipping هو اللي بيفشّل.

### (ج) رقم أوردر / ID داخلي مطبوع — ما اتمسكش (PASS)
- **العيب:** ضفت `<div style="background:#F5F3FF;color:#1A1035;font-size:16px;">أوردر #1025 — ID: 526 — busy_until: 2026-12-09T10:00:00Z</div>` كابن مباشر لـ`.phone`. الألوان توكنز (`#F5F3FF` brandLavenderSoft، `#1A1035` textPrimary).
- **مخرج الفحص حرفياً (exit=0):**
  ```
  starting headless chrome (CDP, 320dp viewport) ...
  rendering 03-home-failed.html ...
  work dir kept at /home/hatch/workspace/delwaqty-check-negctrl/tmp/mockup-check-7xyxht95

  == RESULT: 1 PASS (render) / 0 FAIL (render) / 1 total ==
  03-home-failed.html              PASS  
  ```
- **النتيجة: ما اتمسكش.** رندر فيه "أوردر #1025" و"ID: 526" و"busy_until: ..." ظاهرين عدّى كل فحوصات A–J من غير أي فشل. **الفحص مفيهوش شرط لرقم الأوردر أو الـID الداخلي أصلاً.** فبالنسبة للعيب ده، الفحص بيقول "الملف اتفتح واترندر نضيف" مش "الشاشة سليمة". والـ"15 PASS" بالتالي **مش** بتغطي ادعاء "مفيش رقم أوردر ولا ID داخلي" — الادعاء ده معتمد على grep/بحث نصي منفصل، مش على `check-mockups.py`.

### الخلاصة على (ب): 2 من 3 اتمسكوا، 1 ما اتمسكش
- (أ) fallback: اتمسك — بس عن طريق فحص اسم الـfont-family، مش عن طريق إثبات الرندر (الشرطين اللي من الرندر عدّوا عشان Cairo متنصّب على الماكينة).
- (ب) overflow: اتمسك — بس رسالة الفشل بتسمّي عناصر قديمة مش الـdiv اللي عمل الـoverflow.
- (ج) رقم أوردر/ID: **ما اتمسكش — الفحص مفيهوش الشرط ده أصلاً.**
- الفحص نفسه حقيقي وبيبقى أحمر (الـself-tests المدمجة بتثبت كده: `self_test` الـopacity بيفشل، و`self_test_touch` الـ48×44 بيفشل — سطور 1134-1195)، بس تغطيته فيها ثقب: تسرّب الـID الداخلي/رقم الأوردر.

---

## (ج) العدّ: 15 PASS دي بتعدّ إيه بالظبط؟

**الإجابة: 15 PASS = 15 ملف، حكم واحد لكل ملف. وكل ملف فيه الحالات الأربعة كلها.**

الدليل:
1. **كل ملف HTML فيه الحالات الأربعة.** عدّ `class="err"` / `class="load"` / `class="empty"` / `class="offline"` في كل ملف من الـ15 — النتيجة `err=1 load=1 empty=1 offline=1` في كل ملف من الـ15 (15/15).
   - `03-home-failed.html` سطور 105-112: `<div class="err">` أولاً، وبعدها statelabel "حالة التحميل" + `<div class="load">`، وstatelabel "حالة الفاضي" + `<div class="empty">`، وstatelabel "حالة الأوفلاين" + `<div class="offline">`.
   - `01-home-loaded.html` سطور 121-128: نفس الأربع بانلات (بعد محتوى المحمّلة سطور 82-120).
   - `02-home-empty.html` سطور 105-112: `<div class="empty">` أولاً، وبعدها .err و.load و.offline.
   - اسم الملف بيقول **أي حالة أولى/أساسية** في الملف، مش أي حالات الملف فيه.
2. **الفحص بينادي `check_screen()` مرة لكل ملف وبيعدّ حكم واحد لكل ملف.** `main()` سطور 1225-1228: `for fn in files: results.append(check_screen(fn, ...))`. سطور 1257-1258: `npass = sum(1 for r in results if r["verdict"] == "PASS")` والطباعة `== RESULT: %d PASS (render) / %d FAIL (render) / %d total ==`. و`write_report()` بيعمل صف واحد لكل ملف (check-report.md: 15 صف).
3. **كل حكم بيتطلب الحالات الأربعة مرسومة جوّه الملف.** قاعدة E (evaluate سطور 971-1006): لكل ملف في `FETCHING_SCREENS`، كل حالة من loading/empty/error/offline لازم يبقى ليها panel أو block، وإلا FAIL. وتقرير الفحص بيأكد: كل ملف فيه "الحالات الأربعة: error: panel=1/... loading: panel=1/... empty: panel=1/... offline: panel=1/..." — بانل واحد لكل حالة في كل ملف.
4. فالـ15 PASS بتعدّ **15 ملف** (5 شاشات × 3 حالات أساسية)، وكل ملف حكمه بيغطي 4 بانلات حالة (60 بانل حالة في المجموعة تحت 15 حكم). وملاحظة المستخدم صح: الملف اللي فتحه فيه الحالة الفاشلة وبعدها كابشن «حالة التحميل» و«حالة الفاضي» وتحتهما الحالتين — لأن كل ملف فيه الحالات الأربعة.

**يعني "15 PASS" معناها:** 15 ملف اترندروا وعدّوا فحوصات A–J، وجوّه كل ملف الحالات الأربعة مرسومة كبانلات. **ومعناها مش:** 15 حالة فردية اتفحصت (هي 15 ملف × 4 حالات = 60 بانل تحت 15 حكم)، **ومش** بتغطي "مفيش رقم أوردر ولا ID داخلي" (الشرط ده مش في السكربت).

---

## الملفات المنتجة في `~/workspace/delwaqty-check-negctrl/`
- `REPORT.md` — التقرير ده.
- `01-fallback-font.html`, `02-overflow-320.html`, `03-order-id-leak.html` — أول محاولة (أسماء مش في FETCHING_SCREENS → فشلت كلها على E، غلطة منهجية).
- `negctrl-a/03-home-failed.html`, `negctrl-b/03-home-failed.html`, `negctrl-c/03-home-failed.html` — إعادة التشغيل النضيفة.
- `negctrl-a-report.md`, `negctrl-b-report.md`, `negctrl-c-report.md` — تقارير الفحص لكل تجربة.
- `negctrl-a-run-output.txt`, `negctrl-b-run-output.txt`, `negctrl-c-run-output.txt` — مخرج الفحص حرفياً لكل تجربة.
- `negctrl-run-output.txt` — مخرج أول محاولة.
