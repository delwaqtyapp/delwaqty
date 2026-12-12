using System;
using Delwaqty.Pos.Core.Catalog;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>Refusal raised when a medicine would be created or sold without
    /// an approved pharmacy licence. The message is the sentence the cashier
    /// sees; the code is the server's refusal vocabulary.</summary>
    public sealed class MedicineSaleRefusedException : InvalidOperationException
    {
        public string Code { get; private set; }

        public MedicineSaleRefusedException() : base(MedicineGate.RefusalText)
        {
            Code = PharmacyLicenseContext.CodeRequired;
        }

        public MedicineSaleRefusedException(string code, string message) : base(message)
        {
            Code = code;
        }
    }

    /// <summary>
    /// The medicine gate, licence-aware since the founder's 2026-12-12
    /// decision («أيوه — صيدلية مرخصة بس وبإثبات ترخيص»): a medicine may be
    /// created and sold from this cashier only while the shop's sealed
    /// licence stamp says pharmacy + approved + unexpired + verified inside
    /// the offline window (PharmacyLicenseContext). Every other state —
    /// including no stamp at all — keeps the refusal #1868 shipped, now
    /// with a sentence per state. The server re-checks every write
    /// (PR-1); this gate is the till's mirror, so a medicine never rings
    /// as a generic item on a shop that may not sell it.
    ///
    /// Publishing medicine to the customer apps is refused in EVERY state,
    /// approved included: customer medicine sales stay stopped until the
    /// company is registered (ProductCreator's publish path).
    /// </summary>
    public static class MedicineGate
    {
        public const string RefusalText =
            "بيع الأدوية من الكاشير للصيدليات المرخصة بس، وبإثبات ترخيص معتمد. " +
            "الصنف ده مش هيتباع كمنتج عام — قدّم إثبات الترخيص من حساب المتجر واستنى الاعتماد.";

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
            }
            return false;
        }

        /// <summary>Category text that names medicine, in either language the file may use.</summary>
        public static bool IsMedicineCategory(string category)
        {
            if (string.IsNullOrWhiteSpace(category)) return false;
            // Same normalization as the name gate, so «ادويه»/«صيدليه» as a
            // category cannot walk past where «أدوية»/«صيدلية» is refused.
            var c = Normalize(category);
            string[] words = { "صيدل", "ادويه", "دواء", "روشته",
                               "pharmacy", "medicine", "medicines", "drug", "drugs" };
            foreach (var w in words) if (c.Contains(w)) return true;
            return false;
        }

        /// <summary>One definition of "medicine" for a line or a creation:
        /// declared, or a name that says so.</summary>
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

        /// <summary>The same definition for a catalogue product: the explicit
        /// flag, a medicine name, or a medicine category.</summary>
        public static bool IsMedicineProduct(RetailProduct product)
        {
            if (product == null) return false;
            return product.IsMedicine ||
                   NameDeclaresMedicine(product.Name) ||
                   NameDeclaresMedicine(product.NameAr) ||
                   IsMedicineCategory(product.Category);
        }

        /// <summary>
        /// Refuse a medicine the shop's licence stamp does not allow. A null
        /// context is no stamp: fail-closed, the #1868 refusal.
        /// </summary>
        public static void RefuseIfMedicine(PharmacyLicenseContext license,
            bool declaredMedicine, params string[] names)
        {
            if (!IsMedicine(declaredMedicine, names)) return;
            var refusal = license != null ? license.Refusal : null;
            if (refusal == null && license != null) return; // approved stamp: sells
            if (refusal == null) refusal = PharmacyLicenseContext.NoStampRefusal();
            throw new MedicineSaleRefusedException(refusal.Code, refusal.Message);
        }

        public static void RefuseIfMedicine(bool declaredMedicine, params string[] names)
        {
            RefuseIfMedicine(null, declaredMedicine, names);
        }
    }
}
