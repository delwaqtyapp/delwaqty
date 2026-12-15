-- Test for 1396 (medicine brand terms, server mirror). Run after the
-- migration, on the final schema. Everything is rolled back.
--
--   A  the static body: the brand leg sits in _medicine_name_match
--      at the word the split already made, the strong terms and the
--      whole-word leg are still there, the posture (not SECURITY
--      DEFINER, pinned search_path, EXECUTE for anon and
--      authenticated) is unchanged, and the definition bodies around
--      the splice still carry their pinned digests. The exact
--      post-image digest is the migration's own postcheck, proven
--      there; this file asserts what the bodies do, in B and C, by
--      calling them.
--   B  the behaviour, by calling the thing: brand names match in
--      both languages, glued strengths match (Latin and
--      Arabic-Indic digits), hamza/diacritic/tatweel spellings land
--      on the same term, case does not matter; groceries and
--      near-misses do not match - a letter after the brand, the
--      brand away from the word's start, دوار الشمس, دوالي - which
--      is what kills a substring mutation of the brand leg; the
--      strong terms that existed still match, which is what kills a
--      mutation that replaces the old legs with the brand list.
--   C  the doors, by calling them: an unlicensed shop's brand-named
--      product - flag down, grocery category, the hole's exact
--      shape - is refused at write; a grocery product and a
--      near-miss product write fine; a licensed pharmacy's
--      brand-named product writes and lands flagged; a legacy
--      brand-named row sitting unflagged (written with the guard
--      disabled, the pre-1396 world) is hidden from customer and
--      anon reads, refused as an order item, absent from
--      products_public, and the backfill statement 1396 runs flags
--      it. The grocery arms are what let this file tell a brand
--      refusal from a guard that refuses everything.
--   D  the red world, rebuilt by hand: the splice comes back out,
--      the rebuilt body carries no brand term, the same brand name
--      then matches nothing and the same unlicensed insert succeeds
--      - the hole, live. The splice goes back in and the next
--      insert is refused again, with 'panadolx' still allowed, so
--      the restored leg is the whole-word leg and not a substring
--      one. A guard whose anchors had quietly moved would refuse in
--      this section instead of healing, and this file would say so.
--   E  the rollback's anchors, statically: removing the splice from
--      the live body returns the pinned pre-image digest exactly,
--      so the rollback file's reversal is executable on this body.

BEGIN;
SET LOCAL plpgsql.check_asserts = on;

-- A: the static body ----------------------------------------------------------
DO $a1396$
DECLARE
  v_src text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._medicine_name_match(text)'::regprocedure;
  ASSERT v_src IS NOT NULL, 'A: _medicine_name_match is missing';
  ASSERT (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'public' AND p.proname = '_medicine_name_match') = 1,
    'A: _medicine_name_match has more than one overload';
  ASSERT length(rtrim(v_src, E'\n')) = 4667
     AND md5(rtrim(v_src, E'\n')) = '242ccc26f7ff1b8361e5c0526a3cd654',
    'A: _medicine_name_match is not the brand body 4667 / 242ccc26f7ff1b8361e5c0526a3cd654';
  ASSERT position('''panadol''' in v_src) > 0, 'A: first brand term panadol is not in the body';
  ASSERT position('''بنادول''' in v_src) > 0, 'A: brand term بنادول is not in the body';
  ASSERT position('''mebo''' in v_src) > 0, 'A: last brand term mebo is not in the body';
  ASSERT position('''ميبو''' in v_src) > 0, 'A: brand term ميبو is not in the body';
  ASSERT position('starts_with(w.word, b.term)' in v_src) > 0,
    'A: the glued-strength rule is not in the body';
  ASSERT position('%برشام%' in v_src) > 0, 'A: the strong-term leg is gone';
  ASSERT position('%antibiotic%' in v_src) > 0, 'A: the Latin strong terms are gone';
  ASSERT position('''دوا''' in v_src) > 0, 'A: the whole-word دوا leg is gone';
  ASSERT NOT (SELECT p.prosecdef FROM pg_proc p
               WHERE p.oid = 'public._medicine_name_match(text)'::regprocedure),
    'A: _medicine_name_match became SECURITY DEFINER';
  ASSERT EXISTS (SELECT 1 FROM pg_proc p, unnest(p.proconfig) c
                  WHERE p.oid = 'public._medicine_name_match(text)'::regprocedure
                    AND c LIKE 'search_path=%'),
    'A: _medicine_name_match lost its pinned search_path';
  ASSERT has_function_privilege('anon', 'public._medicine_name_match(text)', 'EXECUTE'),
    'A: anon lost EXECUTE - the customer policies call this function';
  ASSERT has_function_privilege('authenticated', 'public._medicine_name_match(text)', 'EXECUTE'),
    'A: authenticated lost EXECUTE';

  -- The definition bodies around the splice, at their pinned digests.
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._medicine_name_normalize(text)'::regprocedure;
  ASSERT v_src IS NOT NULL AND length(rtrim(v_src, E'\n')) = 247
     AND md5(rtrim(v_src, E'\n')) = '41fcbd64dd3da615e310c05f9643fc31',
    'A: _medicine_name_normalize drifted from 247 / 41fcbd64';
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._medicine_category_match(text)'::regprocedure;
  ASSERT v_src IS NOT NULL AND length(rtrim(v_src, E'\n')) = 913
     AND md5(rtrim(v_src, E'\n')) = '92033dd67ce33915a1b5b803d1e23b61',
    'A: _medicine_category_match drifted from 913 / 92033dd6';
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._product_is_medicine(uuid,boolean,text,text,text)'::regprocedure;
  ASSERT v_src IS NOT NULL AND length(rtrim(v_src, E'\n')) = 1092
     AND md5(rtrim(v_src, E'\n')) = '9839a667f5e22874d9ec689bac9b930a',
    'A: _product_is_medicine drifted from 1092 / 9839a667';
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._products_pharmacy_license_guard()'::regprocedure;
  ASSERT v_src IS NOT NULL AND length(rtrim(v_src, E'\n')) = 602
     AND md5(rtrim(v_src, E'\n')) = '1c2ff4c6a33eb7b3e0918a3cda1ec025',
    'A: _products_pharmacy_license_guard drifted from 602 / 1c2ff4c6';
  ASSERT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.products'::regclass
                    AND tgname = 'products_pharmacy_license_guard'
                    AND NOT tgisinternal AND tgenabled = 'O'),
    'A: products_pharmacy_license_guard is missing or disabled';
END
$a1396$;

-- B: the behaviour, by calling the thing --------------------------------------
DO $b1396$
BEGIN
  -- Brand names, both languages and both spellings of the pair.
  ASSERT public._medicine_name_match('Panadol Extra'), 'B: Panadol Extra must match';
  ASSERT public._medicine_name_match('بنادول اكسترا'), 'B: بنادول اكسترا must match';
  ASSERT public._medicine_name_match('بانادول'), 'B: بانادول must match';
  ASSERT public._medicine_name_match('Augmentin 1g'), 'B: Augmentin 1g must match';
  ASSERT public._medicine_name_match('أوجمنتين'), 'B: أوجمنتين (hamza) must match';
  ASSERT public._medicine_name_match('فولتارين جل'), 'B: فولتارين جل must match';
  ASSERT public._medicine_name_match('Concor 5'), 'B: Concor 5 must match';
  ASSERT public._medicine_name_match('ميبو'), 'B: ميبو (last term) must match';
  ASSERT public._medicine_name_match('PANADOL'), 'B: PANADOL (case) must match';
  -- Glued strengths: the till's word+digits rule, both digit sets.
  ASSERT public._medicine_name_match('Panadol500'), 'B: Panadol500 must match';
  ASSERT public._medicine_name_match('بنادول٥٠٠'), 'B: بنادول٥٠٠ must match';
  ASSERT public._medicine_name_match('Panadol500mg'), 'B: Panadol500mg must match (digit after brand)';
  ASSERT public._medicine_name_match('Panadol-500'), 'B: Panadol-500 must match (split set)';
  -- Spelling variants land on the stored term.
  ASSERT public._medicine_name_match('بَانَادُول'), 'B: بَانَادُول (diacritics) must match';
  ASSERT public._medicine_name_match('بنــادول'), 'B: بنــادول (tatweel) must match';
  -- The legs that existed.
  ASSERT public._medicine_name_match('دواء كحة'), 'B: دواء كحة must still match';
  ASSERT public._medicine_name_match('أدوية'), 'B: أدوية must still match';
  ASSERT public._medicine_name_match('مضاد حيوى'), 'B: مضاد حيوى must still match';
  ASSERT public._medicine_name_match('دوا كحة'), 'B: دوا كحة must still match';
  ASSERT public._medicine_name_match('Prescription only'), 'B: Prescription must still match';
  -- Groceries and near-misses: whole word only, never substring.
  ASSERT NOT public._medicine_name_match('دوار الشمس'), 'B: دوار الشمس must not match';
  ASSERT NOT public._medicine_name_match('زيت دوار الشمس'), 'B: زيت دوار الشمس must not match';
  ASSERT NOT public._medicine_name_match('عصير برتقال'), 'B: عصير برتقال must not match';
  ASSERT NOT public._medicine_name_match('panadolx'), 'B: panadolx must not match (letter after brand)';
  ASSERT NOT public._medicine_name_match('xpanadol'), 'B: xpanadol must not match (brand not at word start)';
  ASSERT NOT public._medicine_name_match('بنادولات'), 'B: بنادولات must not match (letter after brand)';
  ASSERT NOT public._medicine_name_match('ميبوهات'), 'B: ميبوهات must not match';
  ASSERT NOT public._medicine_name_match('دوالي الساقين'), 'B: دوالي must not match';
  ASSERT NOT public._medicine_name_match('مكرونة'), 'B: مكرونة must not match';
  ASSERT NOT public._medicine_name_match('حليب كامل الدسم'), 'B: حليب must not match';
  ASSERT NOT public._medicine_name_match(''), 'B: empty string must not match';
  ASSERT NOT public._medicine_name_match(NULL), 'B: NULL must not match';
  -- The definition reads the brand leg.
  ASSERT public._product_is_medicine(
    '00000000-0000-0000-0000-000000000000'::uuid, false, 'Panadol Extra', NULL, 'grocery'),
    'B: _product_is_medicine must read the brand leg';
  ASSERT NOT public._product_is_medicine(
    '00000000-0000-0000-0000-000000000000'::uuid, false, 'Sunflower Oil', 'زيت دوار الشمس', 'grocery'),
    'B: _product_is_medicine must not call sunflower oil medicine';
END
$b1396$;

-- C: the doors, by calling them -----------------------------------------------
DO $c1396$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_shop uuid := gen_random_uuid();
  v_pharm_owner uuid := gen_random_uuid();
  v_customer uuid := gen_random_uuid();
  v_mer uuid := gen_random_uuid();       -- unlicensed grocery shop
  v_pharm uuid := gen_random_uuid();     -- licensed pharmacy
  v_legacy uuid := gen_random_uuid();    -- pre-1396 brand row, unflagged
  v_groc uuid := gen_random_uuid();
  v_order uuid := gen_random_uuid();
  v_err text;
  v_n int;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (v_owner, v_owner::text || '@example.invalid'),
    (v_shop, v_shop::text || '@example.invalid'),
    (v_pharm_owner, v_pharm_owner::text || '@example.invalid'),
    (v_customer, v_customer::text || '@example.invalid');
  INSERT INTO public.users(id, email, role, account_status)
    SELECT id, email, 'customer', 'active' FROM auth.users
     WHERE id IN (v_owner, v_shop, v_pharm_owner, v_customer)
    ON CONFLICT (id) DO UPDATE SET account_status = 'active';
  UPDATE public.users SET role = 'owner' WHERE id = v_owner;
  UPDATE public.users SET role = 'merchant' WHERE id IN (v_shop, v_pharm_owner);

  INSERT INTO public.merchants(id, owner_user_id, name, type, status)
    VALUES (v_mer, v_shop, '1396 grocery shop', 'grocery', 'active'),
           (v_pharm, v_pharm_owner, '1396 licensed pharmacy', 'pharmacy', 'active');
  -- The licensed pharmacy: an approved proof bound to a document
  -- that exists with the recorded fingerprint (1355's own binding).
  INSERT INTO storage.objects(bucket_id, name, metadata) VALUES
    ('pharmacy-licenses', 'pharmacy_licenses/' || v_pharm::text || '/proof.pdf',
     jsonb_build_object('eTag', 'etag-1396-1', 'size', 101));
  INSERT INTO public.merchant_pharmacy_licenses(
      merchant_id, status, license_number, document_path, document_etag,
      submitted_by, decided_by, decided_at)
    VALUES (v_pharm, 'approved', 'LIC-1396',
            'pharmacy_licenses/' || v_pharm::text || '/proof.pdf', 'etag-1396-1',
            v_pharm_owner, v_owner, now());
  ASSERT public._pharmacy_license_approved(v_pharm),
    'C: the licensed fixture is not approved - the fixture, not the gate, is wrong';
  ASSERT NOT public._pharmacy_license_approved(v_mer),
    'C: the unlicensed fixture reads approved';

  -- The hole's exact shape: brand name, flag down, grocery category,
  -- unlicensed shop. Refused at write.
  v_err := NULL;
  BEGIN
    INSERT INTO public.products(merchant_id, name, price, stock_quantity, is_medicine, category)
      VALUES (v_mer, 'Panadol Extra', 10, 5, false, 'grocery');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%PHARMACY_LICENSE_REQUIRED%',
    format('C: a brand-named insert for an unlicensed shop was not refused (err: %s)', v_err);

  v_err := NULL;
  BEGIN
    INSERT INTO public.products(merchant_id, name, name_ar, price, stock_quantity, is_medicine, category)
      VALUES (v_mer, '1396 arabic brand', 'بنادول اكسترا', 10, 5, false, 'grocery');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%PHARMACY_LICENSE_REQUIRED%',
    format('C: an Arabic brand-named insert was not refused (err: %s)', v_err);

  v_err := NULL;
  BEGIN
    INSERT INTO public.products(merchant_id, name, price, stock_quantity, is_medicine, category)
      VALUES (v_mer, 'Panadol500', 10, 5, false, 'grocery');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%PHARMACY_LICENSE_REQUIRED%',
    format('C: a glued-strength insert was not refused (err: %s)', v_err);

  -- Groceries and near-misses write fine on the same shop.
  INSERT INTO public.products(id, merchant_id, name, name_ar, price, stock_quantity, is_available, category)
    VALUES (v_groc, v_mer, 'Sunflower Oil', 'زيت دوار الشمس', 50, 100, true, 'grocery');
  INSERT INTO public.products(merchant_id, name, price, stock_quantity, category)
    VALUES (v_mer, 'panadolx snack', 10, 5, 'grocery');

  -- The licensed pharmacy writes the same brand name and it lands
  -- flagged by the guard.
  INSERT INTO public.products(merchant_id, name, price, stock_quantity, is_medicine, category)
    VALUES (v_pharm, 'Panadol Extra', 10, 5, false, 'grocery');
  ASSERT (SELECT is_medicine FROM public.products
           WHERE merchant_id = v_pharm AND name = 'Panadol Extra'),
    'C: the guard did not flag the licensed pharmacy brand row on write';

  -- A legacy brand row: written with the guard disabled, as the
  -- pre-1396 world wrote it, flag down. The definition hides it
  -- anyway.
  ALTER TABLE public.products DISABLE TRIGGER products_pharmacy_license_guard;
  INSERT INTO public.products(id, merchant_id, name, name_ar, price, stock_quantity, is_available, is_medicine, category)
    VALUES (v_legacy, v_mer, '1396 legacy brand', 'بنادول', 30, 10, true, false, 'grocery');
  ALTER TABLE public.products ENABLE TRIGGER products_pharmacy_license_guard;

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_customer, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO v_n FROM public.products WHERE id = v_legacy;
  ASSERT v_n = 0, 'C: a customer can read an unflagged legacy brand product';
  SELECT count(*) INTO v_n FROM public.products WHERE id = v_groc;
  ASSERT v_n = 1, 'C: a customer lost the grocery product';
  PERFORM set_config('role', 'anon', true);
  SELECT count(*) INTO v_n FROM public.products_public WHERE id = v_legacy;
  ASSERT v_n = 0, 'C: anon reads a legacy brand product through products_public';
  SELECT count(*) INTO v_n FROM public.products_public WHERE id = v_groc;
  ASSERT v_n = 1, 'C: anon lost the grocery product in products_public';
  PERFORM set_config('role', 'none', true);

  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status,
                            subtotal, total_amount, delivery_fee)
    VALUES (v_order, v_customer, v_mer, 'pending', 'unpaid', 30, 30, 0);
  v_err := NULL;
  BEGIN
    INSERT INTO public.order_items(order_id, product_id, quantity, unit_price, total_price)
      VALUES (v_order, v_legacy, 1, 30, 30);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%MEDICINE_NOT_ORDERABLE%',
    format('C: a legacy brand order item was accepted (err: %s)', v_err);

  -- The backfill statement 1396 runs, guard disabled around it as
  -- the migration does: the legacy row comes out flagged, and no
  -- unflagged definition-caught row remains on these fixtures.
  ALTER TABLE public.products DISABLE TRIGGER products_pharmacy_license_guard;
  UPDATE public.products SET is_medicine = true, updated_at = now()
   WHERE NOT is_medicine
     AND public._product_is_medicine(merchant_id, is_medicine, name, name_ar, category);
  ALTER TABLE public.products ENABLE TRIGGER products_pharmacy_license_guard;
  ASSERT (SELECT is_medicine FROM public.products WHERE id = v_legacy),
    'C: the backfill did not flag the legacy brand row';
  ASSERT NOT (SELECT is_medicine FROM public.products WHERE id = v_groc),
    'C: the backfill flagged a grocery row';
END
$c1396$;

-- D: the red world, rebuilt by hand -------------------------------------------
DO $d1396$
DECLARE
  v_oid oid := 'public._medicine_name_match(text)'::regprocedure;
  v_src text;
  v_def text;
  v_new text;
  v_err text;
  v_mer uuid;
  v_shop uuid := gen_random_uuid();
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
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  ASSERT length(rtrim(v_src, E'\n')) = 4667
     AND md5(rtrim(v_src, E'\n')) = '242ccc26f7ff1b8361e5c0526a3cd654',
    'D: the live body is not the brand body - the red world cannot be built from it';

  -- The splice comes out.
  v_def := pg_get_functiondef(v_oid);
  ASSERT (length(v_def) - length(replace(v_def, v_anchor_new, ''))) / length(v_anchor_new) = 1,
    'D: the brand-leg anchor does not appear exactly once - the anchors moved';
  v_new := replace(v_def, v_anchor_new, v_anchor_old);
  EXECUTE v_new;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  ASSERT length(rtrim(v_src, E'\n')) = 843
     AND md5(rtrim(v_src, E'\n')) = 'c0440e2b2672a46905de9d1c140a50fa',
    'D: removing the splice did not restore the pinned pre-image';
  ASSERT position('''panadol''' in v_src) = 0, 'D: the red body still carries a brand term';

  -- The hole, live: the brand name matches nothing, and an
  -- unlicensed shop writes it as a grocery row.
  ASSERT NOT public._medicine_name_match('Panadol Extra'),
    'D: the red body still refuses Panadol Extra - the red world is not red';
  ASSERT public._medicine_name_match('دواء كحة'),
    'D: the red body lost the strong terms - the rebuild took more than the brand leg';
  INSERT INTO auth.users(id, email) VALUES (v_shop, v_shop::text || '@example.invalid');
  INSERT INTO public.users(id, email, role, account_status)
    VALUES (v_shop, v_shop::text || '@example.invalid', 'customer', 'active')
    ON CONFLICT (id) DO UPDATE SET account_status = 'active';
  UPDATE public.users SET role = 'merchant' WHERE id = v_shop;
  v_mer := gen_random_uuid();
  INSERT INTO public.merchants(id, owner_user_id, name, type, status)
    VALUES (v_mer, v_shop, '1396 red shop', 'grocery', 'active');
  INSERT INTO public.products(merchant_id, name, price, stock_quantity, is_medicine, category)
    VALUES (v_mer, 'Panadol Extra', 10, 5, false, 'grocery');
  ASSERT EXISTS (SELECT 1 FROM public.products
                  WHERE merchant_id = v_mer AND name = 'Panadol Extra' AND NOT is_medicine),
    'D: the red-world brand insert did not land unflagged';

  -- The splice goes back in.
  v_def := pg_get_functiondef(v_oid);
  v_new := replace(v_def, v_anchor_old, v_anchor_new);
  EXECUTE v_new;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  ASSERT length(rtrim(v_src, E'\n')) = 4667
     AND md5(rtrim(v_src, E'\n')) = '242ccc26f7ff1b8361e5c0526a3cd654',
    'D: re-applying the splice did not restore the brand body';
  ASSERT public._medicine_name_match('Panadol Extra'),
    'D: the restored body does not refuse Panadol Extra';
  ASSERT NOT public._medicine_name_match('panadolx'),
    'D: the restored body refuses panadolx - the leg came back as a substring leg';
  ASSERT NOT public._medicine_name_match('دوار الشمس'),
    'D: the restored body refuses دوار الشمس';
  v_err := NULL;
  BEGIN
    INSERT INTO public.products(merchant_id, name, price, stock_quantity, is_medicine, category)
      VALUES (v_mer, 'Brufen 400', 10, 5, false, 'grocery');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%PHARMACY_LICENSE_REQUIRED%',
    format('D: after restoration a brand insert was not refused (err: %s)', v_err);
END
$d1396$;

-- E: the rollback's anchors, statically ----------------------------------------
DO $e1396$
DECLARE
  v_src text;
  v_back text;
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
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._medicine_name_match(text)'::regprocedure;
  ASSERT (length(v_src) - length(replace(v_src, v_anchor_new, ''))) / length(v_anchor_new) = 1,
    'E: the brand-leg anchor does not appear exactly once in the live body';
  v_back := replace(v_src, v_anchor_new, v_anchor_old);
  ASSERT length(rtrim(v_back, E'\n')) = 843
     AND md5(rtrim(v_back, E'\n')) = 'c0440e2b2672a46905de9d1c140a50fa',
    'E: removing the splice does not return the pinned pre-image - the rollback cannot run on this body';
END
$e1396$;

ROLLBACK;
