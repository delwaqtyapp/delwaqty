-- Rollback for 1396: the brand-terms leg comes back out, and the
-- pinned pre-image body returns verbatim.
--
-- 1396 spliced one leg into _medicine_name_match (the till's 165
-- BrandTerms, whole word or word+strength digits). This rollback
-- reverses the splice by the same anchor in the other direction,
-- pinned on both ends: it runs only on the brand body 1396 installed
-- (stripped 4667 / 242ccc26f7ff1b8361e5c0526a3cd654) and refuses - with the measured
-- digest - on anything else, including the pre-image itself, because
-- a rollback that "restores" a body already restored is a second
-- splice wearing the wrong name. After the reversal it proves the
-- restored body is the pinned pre-image (stripped 843 /
-- c0440e2b2672a46905de9d1c140a50fa - 1355's body) exactly, not a
-- retyped approximation of it.
--
-- WHAT THIS GIVES BACK, stated rather than buried. After this
-- rollback a brand-name-only product created off the cashier path
-- with is_medicine false and a grocery category again passes the
-- server name check: the products guard does not refuse it, the
-- customer policies do not hide it, and a customer can order it -
-- the hole 1396 closed, reopened by definition, while the till
-- keeps refusing the same name. The strong terms, the category leg
-- and the flag still stand; what returns is the brand-name gap
-- between the till and the server. Rows 1396's backfill flagged
-- stay flagged: the rollback does not unflag, because a flag set
-- while the brand definition was live is a fact about the row, the
-- till calls the same rows medicine, and unflagging would re-expose
-- them to the flag-only readers. A flagged row stays medicine by
-- its flag alone, so its shop cannot rename its way out (the
-- guard refuses the write while the flag stands); the exits are
-- deleting the row, gaining licence approval, or an admin
-- clearing the flag. That is the honest cost of rolling back a
-- definition, and it is why this file does not pretend the
-- backfill never happened.
--
-- Idempotent only in refusal: a second run finds the pre-image
-- digest and refuses by name. No top-level BEGIN/COMMIT. Run as the
-- migration owner (postgres).

SET LOCAL lock_timeout = '10s';

DO $rollback1396$
DECLARE
  v_oid oid := to_regprocedure('public._medicine_name_match(text)');
  v_src text;
  v_def text;
  v_new text;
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
    RAISE EXCEPTION '1396 rollback: _medicine_name_match(text) is missing - nothing has been changed';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n'));
  v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1396 rollback pre-image: stripped length %, md5 %', v_len, v_md5;

  IF v_len = 843 AND v_md5 = 'c0440e2b2672a46905de9d1c140a50fa' THEN
    RAISE EXCEPTION '1396 rollback: the body is already the pre-image (843 / c0440e2b) - the brand leg is not installed, so there is nothing to roll back';
  END IF;
  IF v_len <> 4667 OR v_md5 <> '242ccc26f7ff1b8361e5c0526a3cd654' THEN
    RAISE EXCEPTION '1396 rollback: _medicine_name_match is not the brand body this rollback reverses (live stripped length %, md5 %; the brand body is 4667 / 242ccc26f7ff1b8361e5c0526a3cd654) - re-pin after reading the difference. Nothing has been changed', v_len, v_md5;
  END IF;

  v_def := pg_get_functiondef(v_oid);
  v_hits := (length(v_def) - length(replace(v_def, v_anchor_new, ''))) / length(v_anchor_new);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1396 rollback: the brand-leg anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(v_def, v_anchor_new, v_anchor_old);
  IF v_new = v_def THEN
    RAISE EXCEPTION '1396 rollback: the reversal changed nothing';
  END IF;
  EXECUTE v_new;

  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n'));
  v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1396 rollback post-image: stripped length %, md5 %', v_len, v_md5;
  IF v_len <> 843 OR v_md5 <> 'c0440e2b2672a46905de9d1c140a50fa' THEN
    RAISE EXCEPTION '1396 rollback: the restored body is stripped length %, md5 %, not the pinned pre-image 843 / c0440e2b2672a46905de9d1c140a50fa', v_len, v_md5;
  END IF;
  IF position('''panadol''' in v_src) > 0 THEN
    RAISE EXCEPTION '1396 rollback: the restored body still carries a brand term';
  END IF;
  IF public._medicine_name_match('Panadol Extra') THEN
    RAISE EXCEPTION '1396 rollback: the restored body still refuses a brand name - the reversal did not land';
  END IF;
  IF NOT public._medicine_name_match('دواء كحة') THEN
    RAISE EXCEPTION '1396 rollback: the restored body lost the strong terms';
  END IF;
  IF (SELECT p.prosecdef FROM pg_proc p WHERE p.oid = v_oid) THEN
    RAISE EXCEPTION '1396 rollback: _medicine_name_match became SECURITY DEFINER';
  END IF;
  IF NOT has_function_privilege('anon', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '1396 rollback: anon lost EXECUTE - this file changes no grant';
  END IF;
  RAISE NOTICE '1396 rollback: the pinned pre-image body is restored verbatim; the brand-name door is open again (the strong terms, category leg and flag still stand; rows 1396 flagged stay flagged)';
END
$rollback1396$;

NOTIFY pgrst, 'reload schema';
