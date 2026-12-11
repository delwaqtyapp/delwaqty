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
    /// Whether a pharmacy may use this cashier before company registration is
    /// an open owner/licence decision; this gate does not invent that
    /// decision. The safe interim rule is refusal: a declared medicine, or a
    /// name that plainly says medicine/prescription/pharmacy, cannot be
    /// created or sold as a generic item until that decision lands.
    /// </summary>
    public static class MedicineGate
    {
        public const string RefusalText =
            "بيع الأدوية من الكاشير موقوف لحد ما يتقرر ترخيص الصيدلية. الصنف ده مش هيتباع كمنتج عام.";

        // Strong terms only: words that name the thing itself, not dosage
        // forms a grocery can also carry (شراب/أقراص alone would refuse juice
        // and sweets). The declaration checkbox is the primary signal; the
        // name check catches the quick-line path that has no checkbox.
        private static readonly string[] Terms =
        {
            "دواء", "أدوية", "روشتة", "صيدلية", "مضاد حيوي",
            "medicine", "prescription", "pharmacy", "antibiotic",
        };

        public static bool NameDeclaresMedicine(string name)
        {
            if (string.IsNullOrWhiteSpace(name)) return false;
            var text = name.Trim().ToLowerInvariant();
            foreach (var term in Terms)
            {
                if (text.IndexOf(term, StringComparison.Ordinal) >= 0) return true;
            }
            return false;
        }

        public static void RefuseIfMedicine(bool declaredMedicine, params string[] names)
        {
            if (declaredMedicine) throw new MedicineSaleRefusedException();
            if (names != null)
            {
                foreach (var name in names)
                {
                    if (NameDeclaresMedicine(name)) throw new MedicineSaleRefusedException();
                }
            }
        }
    }
}
