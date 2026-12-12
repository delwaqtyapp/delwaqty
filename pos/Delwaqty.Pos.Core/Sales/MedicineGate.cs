using System;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>Refusal raised when a medicine would be created or sold as a
    /// generic item. The message is the sentence the cashier sees.</summary>
    public sealed class MedicineSaleRefusedException : InvalidOperationException
    {
        public MedicineSaleRefusedException() : base(MedicineGate.RefusalText) { }
    }

    /// <summary>
    /// The medicine gate. Pharmacy catalogue columns are already refused at
    /// import, but a medicine typed in by hand as a generic product — or rung
    /// as a quick line — sold with no gate at all.
    ///
    /// The owner decision landed 2026-12-12: a licensed pharmacy, and only a
    /// licensed pharmacy with recorded license proof, may use this cashier
    /// for medicine. The server is the authority (migration 1355); this gate
    /// is its till mirror. Without a currently approved license proof the
    /// rule stays refusal: a declared medicine, or a name that plainly says
    /// medicine/prescription/pharmacy, cannot be created or sold as a
    /// generic item. With one, the same item rings as medicine and the sale
    /// carries its declaration to the server, which re-checks the proof.
    /// </summary>
    public static class MedicineGate
    {
        public const string RefusalText =
            "بيع الأدوية من الكاشير محتاج إثبات ترخيص صيدلية معتمد على الخادم. الصنف ده مش هيتباع لحد ما الإثبات يتعتمد.";

        // Strong terms only: words that name the thing itself, not dosage
        // forms a grocery can also carry (شراب/أقراص alone would refuse juice
        // and sweets). The declaration checkbox is the primary signal; the
        // name check catches the quick-line path that has no checkbox.
        // Terms are stored already normalized (see Normalize), so the common
        // typed spellings — ادوية / روشته / صيدليه / مضاد حيوى — land on the
        // same term as أدوية / روشتة / صيدلية / مضاد حيوي. برشام is the
        // colloquial word for pills; no grocery item carries it.
        private static readonly string[] Terms =
        {
            "دواء", "ادويه", "روشته", "صيدليه", "مضاد حيوي", "برشام",
            "medicine", "prescription", "pharmacy", "antibiotic",
        };

        // Colloquial دوا ("دوا كحة") is matched as a whole word only: as a
        // substring it would also refuse دوار الشمس (sunflower seeds).
        private static readonly string[] WholeWordTerms = { "دوا", "الدوا" };

        // Second layer: common Egyptian medicine brand / active-ingredient
        // names, Arabic and Latin, stored normalized. A brand name alone
        // ("Panadol Extra", "بنادول اكسترا") declares a medicine as plainly
        // as the word دواء, and without this layer it walked past the gate
        // at sale, creation, publish and import. Matched as a whole word
        // (or word+strength digits, "Panadol500") only, never as a
        // substring, so a grocery name that merely contains the letters
        // is not refused. The list can never be complete - it lowers the
        // risk, it does not close it; the licence decision and the
        // declaration remain the real gate.
        private static readonly string[] BrandTerms =
        {
            // pain / fever
            "panadol", "بنادول", "بانادول", "abimol", "ابيمول", "paramol", "بارامول",
            "cetamol", "سيتامول", "novaldol", "نوفالدول", "brufen", "بروفين",
            "cataflam", "كتافلام", "catafast", "كتافاست", "voltaren", "فولتارين",
            "ketofan", "كيتوفان", "paracetamol", "باراسيتامول", "ibuprofen", "ايبوبروفين",
            "diclofenac", "ديكلوفيناك", "aspirin", "اسبرين", "rivo", "ريفو",
            // cold / chest / allergy
            "comtrex", "كومتركس", "congestal", "كونجستال", "coldrex", "كولدريكس",
            "flurest", "فلورست", "bisolvon", "بيسولفون", "ventolin", "فنتولين", "فينتولين",
            "telfast", "تلفاست", "claritine", "كلاريتين", "zyrtec", "زيرتك", "fenistil", "فينيستيل",
            // antibiotics / gut infection
            "augmentin", "اوجمنتين", "hibiotic", "هايبيوتك", "هايبيوتيك", "curam", "كيورام",
            "flumox", "فلوموكس", "unasyn", "يوناسين", "suprax", "سوبراكس", "cefotax", "سيفوتاكس",
            "zithromax", "زيثروماكس", "klacid", "كلاسيد", "tavanic", "تافانيك",
            "ciprobay", "سيبروباي", "flagyl", "فلاجيل", "antinal", "انتينال",
            "septrin", "سبترين", "amoxicillin", "اموكسيسيلين", "azithromycin", "ازيثروميسين",
            // stomach / gut
            "buscopan", "بوسكوبان", "zantac", "زانتاك", "nexium", "نكسيوم",
            "omeprazole", "اوميبرازول", "controloc", "كونترولوك", "gaviscon", "جافيسكون",
            "motilium", "موتيليوم", "primperan", "بريمبران", "imodium", "ايموديوم",
            "streptoquin", "ستربتوكين", "nanazoxid", "نانازوكسيد",
            // chronic: heart / pressure / sugar / blood
            "concor", "كونكور", "bisoprolol", "بيسوبرولول", "atenolol", "اتينولول",
            "norvasc", "نورفاسك", "capoten", "كابوتين", "losartan", "لوسارتان",
            "valsartan", "فالسارتان", "lasix", "لازيكس", "aldactone", "الداكتون",
            "glucophage", "جلوكوفاج", "janumet", "جانوميت", "amaryl", "اماريل",
            "diamicron", "دياميكرون", "lipitor", "ليبيتور", "crestor", "كريستور",
            "atorvastatin", "اتورفاستاتين", "plavix", "بلافيكس", "marevan", "ماريفان",
            "clexane", "كليكسان", "daflon", "دافلون", "alphintern", "الفنترن", "reparil", "ريباريل",
            // topical
            "betadine", "بيتادين", "fucidin", "فيوسيدين", "kenacomb", "كيناكومب",
            "dermovate", "ديرموفيت", "elocon", "الوكون", "pandermal", "باندرمال", "mebo", "ميبو",
        };

        /// <summary>
        /// Fold the Arabic spellings a cashier actually types onto one form:
        /// أإآٱ → ا, ة → ه, ى → ي, and drop diacritics and tatweel, so a
        /// spelling variant cannot walk past the term list. Latin is lowered.
        /// </summary>
        public static string Normalize(string text)
        {
            if (string.IsNullOrEmpty(text)) return "";
            var chars = new System.Text.StringBuilder(text.Length);
            foreach (var ch in text.Trim().ToLowerInvariant())
            {
                if (ch >= 'ً' && ch <= 'ٟ') continue; // harakat / diacritics
                if (ch == 'ٰ' || ch == 'ـ') continue; // superscript alef, tatweel
                switch (ch)
                {
                    case 'أ': case 'إ': case 'آ': case 'ٱ': chars.Append('ا'); break;
                    case 'ة': chars.Append('ه'); break;
                    case 'ى': chars.Append('ي'); break;
                    default: chars.Append(ch); break;
                }
            }
            return chars.ToString();
        }

        public static bool NameDeclaresMedicine(string name)
        {
            if (string.IsNullOrWhiteSpace(name)) return false;
            var text = Normalize(name);
            foreach (var term in Terms)
            {
                if (text.IndexOf(term, StringComparison.Ordinal) >= 0) return true;
            }
            foreach (var word in text.Split(
                new[] { ' ', '\t', '\r', '\n', '-', '_', '/', '(', ')', '.', ',' },
                StringSplitOptions.RemoveEmptyEntries))
            {
                foreach (var term in WholeWordTerms)
                {
                    if (word == term) return true;
                }
                foreach (var term in BrandTerms)
                {
                    if (word == term) return true;
                    // "Panadol500" / "بنادول٥٠٠": brand glued to its strength.
                    if (word.Length > term.Length
                        && word.StartsWith(term, StringComparison.Ordinal)
                        && char.IsDigit(word[term.Length])) return true;
                }
            }
            return false;
        }

        /// <summary>
        /// Whether these signals count as medicine at all — the one
        /// definition AddLine, Close, the open-cart check and the import
        /// door all read, so the surfaces cannot drift: declared by the
        /// cashier, or any name that plainly says medicine.
        /// </summary>
        public static bool IsMedicine(bool declaredMedicine, params string[] names)
        {
            if (declaredMedicine) return true;
            if (names != null)
            {
                foreach (var name in names)
                {
                    if (NameDeclaresMedicine(name)) return true;
                }
            }
            return false;
        }

        public static void RefuseIfMedicine(bool declaredMedicine, params string[] names)
        {
            RefuseIfMedicine(declaredMedicine, false, names);
        }

        /// <summary>
        /// The licensed form: a shop whose pharmacy license proof is currently
        /// approved (PharmacyLicenseState.IsLicensed) may create and sell the
        /// item as medicine. Anything else — no proof, a proof still waiting,
        /// a revoked or expired one, or a verification too old to trust
        /// offline — refuses exactly as before. The server re-checks the
        /// proof on every sale, so this mirror can only refuse early; it can
        /// never authorise what the server would refuse.
        /// </summary>
        public static void RefuseIfMedicine(bool declaredMedicine, bool pharmacyLicensed,
            params string[] names)
        {
            if (pharmacyLicensed) return;
            if (IsMedicine(declaredMedicine, names)) throw new MedicineSaleRefusedException();
        }
    }
}
