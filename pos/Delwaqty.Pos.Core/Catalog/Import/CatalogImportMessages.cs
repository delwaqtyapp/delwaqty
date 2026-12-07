using System.Globalization;

namespace Delwaqty.Pos.Core.Catalog.Import
{
    /// <summary>
    /// Every word the importer says to a merchant, in Arabic, for the same reason
    /// ReturnMessages holds the return refusals: the person reading a rejected row is
    /// standing in his shop with one spreadsheet, and a reason he cannot read is a row
    /// he cannot fix. A reason names the value that is wrong wherever there is one,
    /// because "the row is wrong" is not something a merchant can act on.
    /// </summary>
    public static class CatalogImportMessages
    {
        public const string FileEmpty = "الملف فاضي.";

        public const string FileNotUtf8 =
            "الملف مش محفوظ بترميز UTF-8، والنصوص العربية هتطلع مبهدلة. افتحه في Excel واحفظه CSV UTF-8 ثم استورده تاني.";

        public const string FileUtf16 =
            "الملف محفوظ Unicode (UTF-16) من Excel. احفظه CSV UTF-8 ثم استورده تاني.";

        public const string NoHeader = "الملف مالوش سطر عناوين، فمش عارفين كل عمود فيه إيه.";

        public const string NoCatalogue = "مفيش كتالوج محلي مفتوح على الجهاز، فمش ممكن نحفظ الأصناف.";

        public const string SemicolonSeparated =
            "الملف مفصول بفاصلة منقوطة (;) مش بفاصلة عادية. احفظه CSV بفواصل عادية واستورده تاني.";

        public const string TabSeparated =
            "الملف مفصول بـ Tab مش بفاصلة عادية. احفظه CSV بفواصل عادية واستورده تاني.";

        public static string MissingColumn(string column)
        {
            return "الملف مالوش عمود " + column + ". الأعمدة المطلوبة: name_ar و price، وزيهم زي ما هما في ملف القالب.";
        }

        public static string DuplicateColumn(string column)
        {
            return "العمود " + column + " مكرر مرتين في سطر العناوين، فمش عارفين ناخد أنهي واحد.";
        }

        public static string UnterminatedQuote(int line)
        {
            return "في السطر " + line.ToString(CultureInfo.InvariantCulture)
                + " علامة تنصيص مفتوحة ومش مقفولة، فباقي الملف اتقرا غلط. اقفلها واحفظ الملف تاني.";
        }

        /// <summary>The reason a merchant reads beside a rejected row.</summary>
        public static string Reason(CatalogImportReason reason, string detail)
        {
            switch (reason)
            {
                case CatalogImportReason.MissingNameAr:
                    return "الصنف مالوش اسم عربي في عمود name_ar، والكاشير بيدور بالاسم ده.";
                case CatalogImportReason.PriceRequired:
                    return "الصنف جديد ومالوش سعر. اكتب السعر في عمود price، وإلا هيتباع بصفر.";
                case CatalogImportReason.PriceNotANumber:
                    return "السعر مش رقم: \"" + detail + "\". اكتبه أرقام بنقطة عشرية زي 12.50، من غير فاصلة آلاف ومن غير رمز عملة.";
                case CatalogImportReason.PriceNegative:
                    return "السعر بالسالب: " + detail + ".";
                case CatalogImportReason.UnknownUnit:
                    return "الوحدة \"" + detail + "\" مش معروفة. المسموح: piece أو kg أو g أو litre أو pack، أو سيبها فاضية للقطعة.";
                case CatalogImportReason.StockNotANumber:
                    return "الكمية مش رقم: \"" + detail + "\".";
                case CatalogImportReason.StockNegative:
                    return "الكمية بالسالب: " + detail + ".";
                case CatalogImportReason.StockFractionalForCount:
                    return "الكمية فيها كسر (" + detail + ") والوحدة بالعدد. الكسر مسموح في kg و g بس.";
                case CatalogImportReason.CompareAtPriceNotANumber:
                    return "السعر قبل الخصم مش رقم: \"" + detail + "\".";
                case CatalogImportReason.CompareAtPriceNegative:
                    return "السعر قبل الخصم بالسالب: " + detail + ".";
                case CatalogImportReason.AvailableNotAFlag:
                    return "عمود available لازم يكون 1 (متاح) أو 0 (موقوف). القيمة اللي في السطر: \"" + detail + "\".";
                case CatalogImportReason.PrescriptionNotAFlag:
                    return "عمود prescription لازم يكون 1 (بوصفة) أو 0. القيمة اللي في السطر: \"" + detail + "\".";
                case CatalogImportReason.DuplicateBarcodeInFile:
                    return "الباركود ده موجود كمان في السطر " + detail + ". سيب سطر واحد لكل باركود، والباقي امسحه من الملف.";
                case CatalogImportReason.BarcodeOtherShop:
                    return "الباركود ده مسجل لمتجر تاني، فمش هيتعدل من هنا. غيّر الباركود أو سيب الخانة فاضية.";
                case CatalogImportReason.ImageNotFound:
                    return "الصورة \"" + detail + "\" مش موجودة في مجلد الصور اللي جنب الملف.";
                case CatalogImportReason.TooManyFields:
                    return "السطر فيه خانات أكتر من العناوين (" + detail + "). لو فيه فاصلة جوه خانة، حط الخانة بين علامتي تنصيص.";
                default:
                    return "السطر مرفوض.";
            }
        }
    }
}
