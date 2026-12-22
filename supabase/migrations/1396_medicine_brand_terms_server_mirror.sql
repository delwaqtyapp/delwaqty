-- 1396: the server name check learns the till's brand terms - the R1
-- server mirror of the cashier's BrandTerms layer. Number issued by
-- the acting DB keeper 2026-12-15 (#1933 comment 7733162555), above
-- the 1395 high-water.
--
-- THE HOLE. The pharmacy gate's medicine definition on the server is
-- flag-or-name-or-category (_product_is_medicine, 1366 R3 as carried
-- by 1382), and the name leg is _medicine_name_match (1355): the
-- strong terms (دواء/ادويه/روشته/صيدليه/مضاد حيوي/برشام and the
-- Latin four) as substrings, plus whole-word دوا/الدوا. The till
-- carries a second name layer the server never learned:
-- MedicineGate.BrandTerms (pos/Delwaqty.Pos.Core/Sales/
-- MedicineGate.cs) - 165 common Egyptian medicine brand and
-- active-ingredient names, Arabic and Latin, matched as a whole word
-- or word+strength digits ("Panadol500"), never as a substring. So a
-- brand-name-only product created off the cashier path - an admin
-- write, a future import, any door that is not the till - with
-- is_medicine left false and a grocery category walks past every
-- server leg: the products guard does not refuse it, the restrictive
-- customer policies do not hide it, and the order guards do not stop
-- it. "Panadol Extra" as a grocery row is orderable by a customer
-- today, while medicine sale from the customer apps stays suspended
-- until the company is registered and only a licensed pharmacy may
-- sell medicine at all. Measured 2026-12-15 (resume-1244, read-only
-- on production): _medicine_name_match('Panadol Extra') = false,
-- ('بنادول اكسترا') = false, ('Panadol500') = false,
-- ('بنادول٥٠٠') = false, ('ميبو') = false, while the strong terms
-- answer true and groceries false - the red world, live. Production
-- currently holds zero unflagged brand-named product rows under the
-- full 165-term list, so this closes a category, not a queue; the
-- backfill below still runs, because the category is the point and
-- a row written between measurement and apply must not slip the
-- flag-only readers.
--
-- THE FIX. One splice into _medicine_name_match: the word EXISTS that
-- already splits the normalized name on the till's exact split set
-- gains a second leg - the word equals a BrandTerm, or starts with
-- one and the next character is a digit (the till's glued-strength
-- rule). Nothing else in the body moves: the strong-term substrings,
-- the whole-word دوا leg, the split set and the normalization are
-- the pinned 1355 body, proven by the removal check. Because every
-- server door reads the name through this one function -
-- _product_is_medicine (the products guard, both restrictive
-- customer policies, the order_items guard, the storefront and
-- pricing readers), _medicine_lines_blocked and the pos_create_sale /
-- cashier_sync_push label checks (verified on production: the only
-- bodies calling _medicine_name_match, and the only body carrying
-- the strong-term list, is this one) - the one splice teaches every
-- door at once, and no door can drift from the others. A brand-named
-- product from an unlicensed shop is then refused at write with
-- PHARMACY_LICENSE_REQUIRED, hidden from anon and customer reads,
-- and refused at order time, exactly as a strong-term product is
-- today; a licensed pharmacy's brand-named product flags and sells
-- as medicine, hidden from customers, exactly as today.
--
-- PARITY, AND THE ONE DOCUMENTED DIVERGENCE. The 165 terms are the
-- till's list verbatim, in the till's order, stored normalized the
-- way the till stores them. The normalization is already one
-- function on both sides: _medicine_name_normalize folds أإآٱ to ا,
-- ة to ه, ى to ي, strips the harakat range, the superscript alef
-- and tatweel, and lowers Latin - the same folds MedicineGate.
-- Normalize makes - so a spelling variant (أوجمنتين, بَانَادُول,
-- بنــادول) lands on the same term on both sides. The glued rule
-- mirrors char.IsDigit with the digit sets an Egyptian till types:
-- Latin 0-9, Arabic-Indic ٠-٩ (U+0660-U+0669) and Eastern
-- Arabic-Indic ۰-۹ (U+06F0-U+06F9). C# IsDigit also covers other
-- Unicode decimal sets (Devanagari and kin); the server does not,
-- and a brand glued to such a digit would be refused at the till
-- and pass the name leg here - recorded here rather than silently
-- widened, because widening the class is a till-parity decision for
-- whoever next touches the list, and the flag and category legs
-- still stand behind it. Whole-word-only is the grocery guard:
-- 'panadolx' and 'بنادولات' (a letter after the brand) and
-- 'xpanadol' (the brand not at the word's start) stay allowed,
-- 'دوار الشمس' stays allowed, and 'زيت ريفو' is refused on both
-- sides because ريفو is a whole word in the till's list - parity,
-- not a new server opinion. The list can never be complete (the
-- till says so in its own comment); this lowers the risk to the
-- till's level, and the licence decision and the declaration remain
-- the real gate.
--
-- PIN, DUAL-SOURCED. Stripped length and md5 of prosrc with trailing
-- newlines stripped. Production measured 2026-12-15 (resume-1244):
-- _medicine_name_match(text) 843 / c0440e2b2672a46905de9d1c140a50fa,
-- not SECURITY DEFINER, search_path public, pg_temp, EXECUTE for
-- anon and authenticated and not PUBLIC (the customer policies call
-- it, 1355 section 3); _medicine_name_normalize(text) 247 /
-- 41fcbd64dd3da615e310c05f9643fc31, same posture. The master chain
-- at cc34fa0c reproduces both bodies byte-identically (1355 installs
-- them; 1366 and 1382 build on the match without redefining it, and
-- no later chain body carries the strong-term list - verified by
-- extracting the chain bodies and matching both digests, and by
-- reading production's caller set), so each pin names one body in
-- both worlds. The installed body is pinned the same way: stripped
-- 4667 / 242ccc26f7ff1b8361e5c0526a3cd654, and the migration proves inside itself that
-- removing the splice from the installed body returns the pre-image
-- digest exactly. The definition bodies this file relies on are
-- pinned untouched in the postcheck: _medicine_name_normalize 247 /
-- 41fcbd64dd3da615e310c05f9643fc31, _medicine_category_match 913 /
-- 92033dd67ce33915a1b5b803d1e23b61, _product_is_medicine 1092 /
-- 9839a667f5e22874d9ec689bac9b930a, _products_pharmacy_license_guard
-- 602 / 1c2ff4c6a33eb7b3e0918a3cda1ec025, _order_items_medicine_guard
-- 351 / a652937340eea3065054a8dc7d139d38, _medicine_lines_blocked
-- 2273 / dcdca7679fb56f4bc701bf16c66aecd4,
-- _medicine_assert_lines_allowed 404 /
-- 21c84ba9575651582cee68a293cd9366, _pos_sales_medicine_guard 1575 /
-- be65f8f42f43e7f97962a224e5cd3860 - a brand guard certified while
-- the definition around it drifted would be a guard on a definition
-- nobody named.
--
-- THE STATES. The pinned pre-image: the splice lands, the backfill
-- flags any brand-named row the new leg catches, and the post-image
-- is verified. The post-image already present (a re-run): certified,
-- the backfill re-runs as a no-op over an already-flagged table,
-- nothing else written. Anything else - a drifted body, a missing
-- function, a changed EXECUTE posture, an anchor that moved: refused
-- loudly with the measured length and md5. A drifted gate body is
-- read by a person, never spliced by a carrier that cannot name
-- what drifted.
--
-- WHAT IT DOES NOT DO: it changes no signature, grant, SECURITY
-- DEFINER flag, search_path, policy, trigger or table privilege; it
-- does not touch _medicine_name_normalize, the category leg, the
-- licence tables or any money body; it deletes nothing. The backfill
-- sets is_medicine on rows the new definition catches and bumps
-- updated_at so the next pull reports each as a removal to tills
-- holding it (1355's own backfill shape); a flagged row of an
-- unlicensed shop stays the merchant's row - hidden from customers
-- and refused at order. The flag keeps the definition true, so
-- the shop cannot rename its way out (the guard refuses the
-- write); the exits are deleting the row, gaining licence
-- approval, or an admin clearing the flag - the same exits a
-- 1355/1366-backfilled row has. The brand array is evaluated per
-- word per row inside an IMMUTABLE function with no table reads;
-- that is the same cost class as the split the function already
-- runs, on catalogue-scale tables.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint). Rollback:
-- supabase/rollback/1396_medicine_brand_terms_server_mirror_rollback.sql
-- restores the pinned pre-image body and states that it reopens the
-- brand-name door (rows the backfill flagged stay flagged - the
-- rollback does not unflag, because a flag set by a definition that
-- was live is a fact about the row, and unflagging would re-expose
-- rows the till also calls medicine). Depends on 1355 (the match and
-- normalize bodies this file splices, the guard trigger and the
-- customer policies), 1366 (the definition bodies re-asserted in
-- the postcheck) and 1382 (the carrier that pins those bodies as
-- the chain's end state).

SET LOCAL lock_timeout = '10s';

-- ─── 1. the splice: pin the pre-image, teach the brand terms, prove the rest ──
DO $guard1396$
DECLARE
  v_oid oid := to_regprocedure('public._medicine_name_match(text)');
  v_src text;
  v_def text;
  v_new text;
  v_back text;
  v_len int;
  v_md5 text;
  v_hits int;
  v_anchor_old text := $a$                  WHERE w.word IN ('دوا', 'الدوا'))$a$;
  v_anchor_new text := $a$                  WHERE w.word IN ('دوا', 'الدوا')
                     OR EXISTS (SELECT 1
                                  FROM unnest(ARRAY[
                                    -- 1396: the till's BrandTerms
                                    -- (MedicineGate.cs), whole word or
                                    -- word+strength digits only, never
                                    -- substring, so a grocery name that
                                    -- merely contains the letters is
                                    -- not refused. Stored normalized,
                                    -- in the till's order.
                                    'panadol', 'بنادول', 'بانادول', 'abimol', 'ابيمول', 'paramol',
                                    'بارامول', 'cetamol', 'سيتامول', 'novaldol', 'نوفالدول', 'brufen',
                                    'بروفين', 'cataflam', 'كتافلام', 'catafast', 'كتافاست', 'voltaren',
                                    'فولتارين', 'ketofan', 'كيتوفان', 'paracetamol', 'باراسيتامول', 'ibuprofen',
                                    'ايبوبروفين', 'diclofenac', 'ديكلوفيناك', 'aspirin', 'اسبرين', 'rivo',
                                    'ريفو', 'comtrex', 'كومتركس', 'congestal', 'كونجستال', 'coldrex',
                                    'كولدريكس', 'flurest', 'فلورست', 'bisolvon', 'بيسولفون', 'ventolin',
                                    'فنتولين', 'فينتولين', 'telfast', 'تلفاست', 'claritine', 'كلاريتين',
                                    'zyrtec', 'زيرتك', 'fenistil', 'فينيستيل', 'augmentin', 'اوجمنتين',
                                    'hibiotic', 'هايبيوتك', 'هايبيوتيك', 'curam', 'كيورام', 'flumox',
                                    'فلوموكس', 'unasyn', 'يوناسين', 'suprax', 'سوبراكس', 'cefotax',
                                    'سيفوتاكس', 'zithromax', 'زيثروماكس', 'klacid', 'كلاسيد', 'tavanic',
                                    'تافانيك', 'ciprobay', 'سيبروباي', 'flagyl', 'فلاجيل', 'antinal',
                                    'انتينال', 'septrin', 'سبترين', 'amoxicillin', 'اموكسيسيلين', 'azithromycin',
                                    'ازيثروميسين', 'buscopan', 'بوسكوبان', 'zantac', 'زانتاك', 'nexium',
                                    'نكسيوم', 'omeprazole', 'اوميبرازول', 'controloc', 'كونترولوك', 'gaviscon',
                                    'جافيسكون', 'motilium', 'موتيليوم', 'primperan', 'بريمبران', 'imodium',
                                    'ايموديوم', 'streptoquin', 'ستربتوكين', 'nanazoxid', 'نانازوكسيد', 'concor',
                                    'كونكور', 'bisoprolol', 'بيسوبرولول', 'atenolol', 'اتينولول', 'norvasc',
                                    'نورفاسك', 'capoten', 'كابوتين', 'losartan', 'لوسارتان', 'valsartan',
                                    'فالسارتان', 'lasix', 'لازيكس', 'aldactone', 'الداكتون', 'glucophage',
                                    'جلوكوفاج', 'janumet', 'جانوميت', 'amaryl', 'اماريل', 'diamicron',
                                    'دياميكرون', 'lipitor', 'ليبيتور', 'crestor', 'كريستور', 'atorvastatin',
                                    'اتورفاستاتين', 'plavix', 'بلافيكس', 'marevan', 'ماريفان', 'clexane',
                                    'كليكسان', 'daflon', 'دافلون', 'alphintern', 'الفنترن', 'reparil',
                                    'ريباريل', 'betadine', 'بيتادين', 'fucidin', 'فيوسيدين', 'kenacomb',
                                    'كيناكومب', 'dermovate', 'ديرموفيت', 'elocon', 'الوكون', 'pandermal',
                                    'باندرمال', 'mebo', 'ميبو'
                                  ]) AS b(term)
                                 WHERE w.word = b.term
                                    OR (starts_with(w.word, b.term)
                                        AND substring(w.word FROM length(b.term) + 1 FOR 1)
                                            ~ '[0-9٠-٩۰-۹]')))$a$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1396: _medicine_name_match(text) is missing - nothing has been changed';
  END IF;
  IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
       WHERE n.nspname = 'public' AND p.proname = '_medicine_name_match') <> 1 THEN
    RAISE EXCEPTION '1396: _medicine_name_match has more than one overload - re-pin before splicing any of them';
  END IF;

  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n'));
  v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1396 name-match pre-image: stripped length %, md5 %', v_len, v_md5;

  IF v_len = 4667 AND v_md5 = '242ccc26f7ff1b8361e5c0526a3cd654' THEN
    RAISE NOTICE '1396: the brand-terms leg is already installed (4667 / 242ccc26). Certified; the splice writes nothing.';
  ELSE
    IF v_len <> 843 OR v_md5 <> 'c0440e2b2672a46905de9d1c140a50fa' THEN
      RAISE EXCEPTION '1396: _medicine_name_match is not the body this carrier splices (live stripped length %, md5 %; the pinned pre-image is 843 / c0440e2b2672a46905de9d1c140a50fa - 1355''s body) - re-pin after reading the difference. Nothing has been changed', v_len, v_md5;
    END IF;

    -- The posture the splice preserves, refused on drift rather than
    -- silently carried into the new body.
    IF (SELECT p.prosecdef FROM pg_proc p WHERE p.oid = v_oid) THEN
      RAISE EXCEPTION '1396: _medicine_name_match is SECURITY DEFINER - not the pinned posture; re-pin';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_proc p, unnest(p.proconfig) c
                    WHERE p.oid = v_oid AND c LIKE 'search_path=%') THEN
      RAISE EXCEPTION '1396: _medicine_name_match lost its pinned search_path - re-pin';
    END IF;
    IF NOT has_function_privilege('anon', v_oid, 'EXECUTE') THEN
      RAISE EXCEPTION '1396: anon lost EXECUTE on _medicine_name_match - the customer policies call it; not the pinned posture; re-pin';
    END IF;
    IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
      RAISE EXCEPTION '1396: authenticated lost EXECUTE on _medicine_name_match - not the pinned posture; re-pin';
    END IF;
    IF EXISTS (SELECT 1 FROM pg_proc p, aclexplode(p.proacl) a
                WHERE p.oid = v_oid AND a.grantee = 0 AND a.privilege_type = 'EXECUTE') THEN
      RAISE EXCEPTION '1396: PUBLIC holds EXECUTE on _medicine_name_match - not the pinned posture; re-pin';
    END IF;

    v_def := pg_get_functiondef(v_oid);
    v_hits := (length(v_def) - length(replace(v_def, v_anchor_old, ''))) / length(v_anchor_old);
    IF v_hits <> 1 THEN
      RAISE EXCEPTION '1396: the word-EXISTS anchor appears % times (expected 1) - body drifted', v_hits;
    END IF;
    v_new := replace(v_def, v_anchor_old, v_anchor_new);
    IF v_new = v_def THEN
      RAISE EXCEPTION '1396: the splice changed nothing';
    END IF;
    EXECUTE v_new;

    SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
    v_len := length(rtrim(v_src, E'\n'));
    v_md5 := md5(rtrim(v_src, E'\n'));
    RAISE NOTICE '1396 name-match post-image: stripped length %, md5 %', v_len, v_md5;
    IF v_len <> 4667 OR v_md5 <> '242ccc26f7ff1b8361e5c0526a3cd654' THEN
      RAISE EXCEPTION '1396: the installed body is stripped length %, md5 %, not 4667 / 242ccc26f7ff1b8361e5c0526a3cd654 - the splice did not land as measured', v_len, v_md5;
    END IF;

    -- The removal proof: taking the splice back out of the installed
    -- body must return the pinned pre-image digest exactly. Anything
    -- else means the strong terms, the split set or the whole-word
    -- leg moved with the splice.
    v_back := replace(v_src, v_anchor_new, v_anchor_old);
    IF length(rtrim(v_back, E'\n')) <> 843
       OR md5(rtrim(v_back, E'\n')) <> 'c0440e2b2672a46905de9d1c140a50fa' THEN
      RAISE EXCEPTION '1396: removing the splice does not restore the pre-image (stripped length %, md5 %) - the splice moved more than the brand leg',
        length(rtrim(v_back, E'\n')), md5(rtrim(v_back, E'\n'));
    END IF;
    RAISE NOTICE '1396: brand leg installed; removing the splice restores the pinned pre-image exactly';
  END IF;
END
$guard1396$;

-- ─── 2. the backfill: rows the new leg catches get their flag ────────────────
-- The customer policies hide by the definition itself, so a
-- brand-named row is invisible the moment the splice lands; the
-- flag is for the flag-only readers (the pull, the till), which must
-- never meet an unflagged medicine row. 1355's shape: the guard
-- trigger is disabled around the UPDATE - it would refuse the flag
-- write for an unapproved shop - and re-enabled after, and
-- updated_at is bumped so the next incremental pull reports each
-- flagged row as a removal to tills that already hold it.
DO $backfill1396$
DECLARE
  v_n int;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_trigger
              WHERE tgrelid = 'public.products'::regclass
                AND tgname = 'products_pharmacy_license_guard'
                AND NOT tgisinternal) THEN
    ALTER TABLE public.products DISABLE TRIGGER products_pharmacy_license_guard;
  END IF;
  UPDATE public.products
     SET is_medicine = true, updated_at = now()
   WHERE NOT is_medicine
     AND public._product_is_medicine(merchant_id, is_medicine, name, name_ar, category);
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RAISE NOTICE '1396 backfill: % product row(s) flagged by the brand-inclusive definition', v_n;
  IF EXISTS (SELECT 1 FROM pg_trigger
              WHERE tgrelid = 'public.products'::regclass
                AND tgname = 'products_pharmacy_license_guard'
                AND NOT tgisinternal) THEN
    ALTER TABLE public.products ENABLE TRIGGER products_pharmacy_license_guard;
  END IF;
END
$backfill1396$;

-- ─── 3. postcheck: the installed end state, read in both directions ──────────
-- One direction is the brand leg: a brand-name-only product is
-- medicine on the server now. The other is everything the leg must
-- not have moved: the strong terms, the groceries, the definition
-- bodies around the splice, the guard trigger and the customer
-- policies the claim stands on. A postcheck reading only the first
-- direction would pass a body that refuses every grocery.
DO $post1396$
DECLARE
  v_src text;
  v_n int;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._medicine_name_match(text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1396 postcheck: _medicine_name_match is gone after the splice';
  END IF;
  IF length(rtrim(v_src, E'\n')) <> 4667
     OR md5(rtrim(v_src, E'\n')) <> '242ccc26f7ff1b8361e5c0526a3cd654' THEN
    RAISE EXCEPTION '1396 postcheck: name match is stripped length %, md5 %, not the brand body 4667 / 242ccc26f7ff1b8361e5c0526a3cd654',
      length(rtrim(v_src, E'\n')), md5(rtrim(v_src, E'\n'));
  END IF;
  -- The brand leg is in the body, at the word the split already made.
  IF position('''panadol''' in v_src) = 0
     OR position('''بنادول''' in v_src) = 0
     OR position('''mebo''' in v_src) = 0
     OR position('''ميبو''' in v_src) = 0 THEN
    RAISE EXCEPTION '1396 postcheck: a boundary brand term is not in the body';
  END IF;
  IF position('starts_with(w.word, b.term)' in v_src) = 0 THEN
    RAISE EXCEPTION '1396 postcheck: the glued-strength rule is not in the body';
  END IF;
  -- The legs that existed, still there.
  IF position('%برشام%' in v_src) = 0
     OR position('%antibiotic%' in v_src) = 0
     OR position('''دوا''' in v_src) = 0 THEN
    RAISE EXCEPTION '1396 postcheck: a pre-existing name leg is gone from the body';
  END IF;
  -- Posture preserved.
  IF (SELECT p.prosecdef FROM pg_proc p
       WHERE p.oid = 'public._medicine_name_match(text)'::regprocedure) THEN
    RAISE EXCEPTION '1396 postcheck: _medicine_name_match became SECURITY DEFINER';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc p, unnest(p.proconfig) c
                  WHERE p.oid = 'public._medicine_name_match(text)'::regprocedure
                    AND c LIKE 'search_path=%') THEN
    RAISE EXCEPTION '1396 postcheck: _medicine_name_match lost its pinned search_path';
  END IF;
  IF NOT has_function_privilege('anon', 'public._medicine_name_match(text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1396 postcheck: anon lost EXECUTE - this file changes no grant';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public._medicine_name_match(text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1396 postcheck: authenticated lost EXECUTE - this file changes no grant';
  END IF;

  -- The definition bodies around the splice, untouched. Each pin
  -- names the body production and the master chain agree on; a
  -- drift here means the brand leg was certified inside a definition
  -- nobody named.
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._medicine_name_normalize(text)'::regprocedure;
  IF v_src IS NULL OR length(rtrim(v_src, E'\n')) <> 247
     OR md5(rtrim(v_src, E'\n')) <> '41fcbd64dd3da615e310c05f9643fc31' THEN
    RAISE EXCEPTION '1396 postcheck: _medicine_name_normalize drifted from 247 / 41fcbd64dd3da615e310c05f9643fc31';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._medicine_category_match(text)'::regprocedure;
  IF v_src IS NULL OR length(rtrim(v_src, E'\n')) <> 913
     OR md5(rtrim(v_src, E'\n')) <> '92033dd67ce33915a1b5b803d1e23b61' THEN
    RAISE EXCEPTION '1396 postcheck: _medicine_category_match drifted from 913 / 92033dd67ce33915a1b5b803d1e23b61';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._product_is_medicine(uuid,boolean,text,text,text)'::regprocedure;
  IF v_src IS NULL OR length(rtrim(v_src, E'\n')) <> 1092
     OR md5(rtrim(v_src, E'\n')) <> '9839a667f5e22874d9ec689bac9b930a' THEN
    RAISE EXCEPTION '1396 postcheck: _product_is_medicine drifted from 1092 / 9839a667f5e22874d9ec689bac9b930a';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._products_pharmacy_license_guard()'::regprocedure;
  IF v_src IS NULL OR length(rtrim(v_src, E'\n')) <> 602
     OR md5(rtrim(v_src, E'\n')) <> '1c2ff4c6a33eb7b3e0918a3cda1ec025' THEN
    RAISE EXCEPTION '1396 postcheck: _products_pharmacy_license_guard drifted from 602 / 1c2ff4c6a33eb7b3e0918a3cda1ec025';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._order_items_medicine_guard()'::regprocedure;
  IF v_src IS NULL OR length(rtrim(v_src, E'\n')) <> 351
     OR md5(rtrim(v_src, E'\n')) <> 'a652937340eea3065054a8dc7d139d38' THEN
    RAISE EXCEPTION '1396 postcheck: _order_items_medicine_guard drifted from 351 / a652937340eea3065054a8dc7d139d38';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._medicine_lines_blocked(uuid,jsonb)'::regprocedure;
  IF v_src IS NULL OR length(rtrim(v_src, E'\n')) <> 2273
     OR md5(rtrim(v_src, E'\n')) <> 'dcdca7679fb56f4bc701bf16c66aecd4' THEN
    RAISE EXCEPTION '1396 postcheck: _medicine_lines_blocked drifted from 2273 / dcdca7679fb56f4bc701bf16c66aecd4';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._medicine_assert_lines_allowed(uuid,jsonb)'::regprocedure;
  IF v_src IS NULL OR length(rtrim(v_src, E'\n')) <> 404
     OR md5(rtrim(v_src, E'\n')) <> '21c84ba9575651582cee68a293cd9366' THEN
    RAISE EXCEPTION '1396 postcheck: _medicine_assert_lines_allowed drifted from 404 / 21c84ba9575651582cee68a293cd9366';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._pos_sales_medicine_guard()'::regprocedure;
  IF v_src IS NULL OR length(rtrim(v_src, E'\n')) <> 1575
     OR md5(rtrim(v_src, E'\n')) <> 'be65f8f42f43e7f97962a224e5cd3860' THEN
    RAISE EXCEPTION '1396 postcheck: _pos_sales_medicine_guard drifted from 1575 / be65f8f42f43e7f97962a224e5cd3860';
  END IF;

  -- The truth table, each case named, so a disagreement with the
  -- till gate says which name drifted instead of failing as one
  -- opaque boolean. Brand names first: the hole this file closes.
  IF NOT public._medicine_name_match('Panadol Extra') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses Panadol Extra (brand, Latin)';
  END IF;
  IF NOT public._medicine_name_match('بنادول اكسترا') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses بنادول اكسترا (brand, Arabic)';
  END IF;
  IF NOT public._medicine_name_match('بانادول') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses بانادول (brand spelling variant)';
  END IF;
  IF NOT public._medicine_name_match('Panadol500') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses Panadol500 (glued strength)';
  END IF;
  IF NOT public._medicine_name_match('بنادول٥٠٠') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses بنادول٥٠٠ (glued Arabic-Indic strength)';
  END IF;
  IF NOT public._medicine_name_match('Panadol500mg') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses Panadol500mg (digit after brand, till parity)';
  END IF;
  IF NOT public._medicine_name_match('Panadol-500') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses Panadol-500 (split-set separator)';
  END IF;
  IF NOT public._medicine_name_match('أوجمنتين') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses أوجمنتين (hamza spelling)';
  END IF;
  IF NOT public._medicine_name_match('بَانَادُول') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses بَانَادُول (diacritics)';
  END IF;
  IF NOT public._medicine_name_match('بنــادول') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses بنــادول (tatweel)';
  END IF;
  IF NOT public._medicine_name_match('فولتارين جل') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses فولتارين جل';
  END IF;
  IF NOT public._medicine_name_match('Concor 5') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses Concor 5';
  END IF;
  IF NOT public._medicine_name_match('ميبو') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses ميبو (last brand term)';
  END IF;
  IF NOT public._medicine_name_match('PANADOL') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses PANADOL (case)';
  END IF;
  -- The strong terms that existed, still answering.
  IF NOT public._medicine_name_match('دواء كحة') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses دواء كحة (strong term)';
  END IF;
  IF NOT public._medicine_name_match('أدوية') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses أدوية (strong term, hamza/teh)';
  END IF;
  IF NOT public._medicine_name_match('دوا كحة') THEN
    RAISE EXCEPTION '1396 postcheck: name match misses دوا كحة (whole-word leg)';
  END IF;
  -- Groceries and near-misses: whole-word only, never substring.
  IF public._medicine_name_match('دوار الشمس') THEN
    RAISE EXCEPTION '1396 postcheck: name match refuses دوار الشمس (sunflower seeds)';
  END IF;
  IF public._medicine_name_match('زيت دوار الشمس') THEN
    RAISE EXCEPTION '1396 postcheck: name match refuses زيت دوار الشمس (sunflower oil)';
  END IF;
  IF public._medicine_name_match('عصير برتقال') THEN
    RAISE EXCEPTION '1396 postcheck: name match refuses عصير برتقال (groceries)';
  END IF;
  IF public._medicine_name_match('panadolx') THEN
    RAISE EXCEPTION '1396 postcheck: name match refuses panadolx (letter after brand - substring creep)';
  END IF;
  IF public._medicine_name_match('xpanadol') THEN
    RAISE EXCEPTION '1396 postcheck: name match refuses xpanadol (brand not at word start)';
  END IF;
  IF public._medicine_name_match('بنادولات') THEN
    RAISE EXCEPTION '1396 postcheck: name match refuses بنادولات (letter after brand, Arabic)';
  END IF;
  IF public._medicine_name_match('دوالي الساقين') THEN
    RAISE EXCEPTION '1396 postcheck: name match refuses دوالي الساقين (near-miss of دوا)';
  END IF;
  IF public._medicine_name_match('مكرونة') THEN
    RAISE EXCEPTION '1396 postcheck: name match refuses مكرونة (groceries)';
  END IF;
  IF public._medicine_name_match('') THEN
    RAISE EXCEPTION '1396 postcheck: name match accepts the empty string';
  END IF;
  IF public._medicine_name_match(NULL) THEN
    RAISE EXCEPTION '1396 postcheck: name match accepts NULL';
  END IF;

  -- The definition reads the brand leg: a brand name with the flag
  -- down and a grocery category is medicine; a grocery name is not.
  IF NOT public._product_is_medicine(
       '00000000-0000-0000-0000-000000000000'::uuid, false, 'Panadol Extra', NULL, 'grocery') THEN
    RAISE EXCEPTION '1396 postcheck: _product_is_medicine does not read the brand leg';
  END IF;
  IF public._product_is_medicine(
       '00000000-0000-0000-0000-000000000000'::uuid, false, 'Sunflower Oil', 'زيت دوار الشمس', 'grocery') THEN
    RAISE EXCEPTION '1396 postcheck: _product_is_medicine calls sunflower oil medicine';
  END IF;
  IF public._medicine_category_match('grocery')
     OR NOT public._medicine_category_match('أدوية') THEN
    RAISE EXCEPTION '1396 postcheck: the category leg moved';
  END IF;

  -- The backfill's end state: no unflagged row the definition
  -- catches, so the flag-only readers never meet one.
  SELECT count(*) INTO v_n FROM public.products
   WHERE NOT is_medicine
     AND public._product_is_medicine(merchant_id, is_medicine, name, name_ar, category);
  IF v_n <> 0 THEN
    RAISE EXCEPTION '1396 postcheck: % unflagged product row(s) the definition catches - the backfill did not land', v_n;
  END IF;

  -- The doors the claim stands on: the guard trigger enabled, the
  -- two restrictive customer policies reading the definition.
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.products'::regclass
                    AND tgname = 'products_pharmacy_license_guard'
                    AND NOT tgisinternal AND tgenabled = 'O') THEN
    RAISE EXCEPTION '1396 postcheck: products_pharmacy_license_guard is missing or disabled';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.order_items'::regclass
                    AND tgname = 'order_items_medicine_guard' AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1396 postcheck: order_items_medicine_guard is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policy
                  WHERE polrelid = 'public.products'::regclass
                    AND polname = 'products_no_medicine_to_anon'
                    AND NOT polpermissive) THEN
    RAISE EXCEPTION '1396 postcheck: the restrictive anon policy is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policy
                  WHERE polrelid = 'public.products'::regclass
                    AND polname = 'products_no_medicine_to_customers'
                    AND NOT polpermissive) THEN
    RAISE EXCEPTION '1396 postcheck: the restrictive customer policy is missing';
  END IF;
  RAISE NOTICE '1396: a brand-name-only product is medicine on the server - refused at write for an unlicensed shop, hidden from customer reads, refused at order; groceries and near-misses pass, and the definition around the splice stands untouched';
END
$post1396$;

NOTIFY pgrst, 'reload schema';
