using System;
using System.Collections.Generic;

namespace Delwaqty.Pos.Core.Import
{
    /// <summary>
    /// Every sentence the import says to a shopkeeper when it refuses a row.
    ///
    /// One table, because these were written at the call site one at a time and twenty-two of them
    /// shipped in English on an Arabic screen - the shop met his own mistake in a language he may
    /// not read. A refusal built by concatenation where it is used cannot be enumerated, so nothing
    /// could notice the next one arriving in the wrong language. Here they can be enumerated, and
    /// <see cref="All"/> is what the test reads.
    ///
    /// The file's own column names stay as they are (price, name_ar, sku, image_url, item_id,
    /// available) and so does the unit list, because those are the template's headers: a shop
    /// told to fix "السعر" in a file whose column is called "price" is being sent to a column that
    /// does not exist. Arabic around them, the header itself untouched.
    /// </summary>
    public static class ImportRefusals
    {
        // ---- a figure or a flag the row cannot carry
        public const string PriceNotNumber = "السعر \"{0}\" مش رقم";
        public const string PriceNegative = "السعر بالسالب";
        public const string CompareAtNotNumber = "سعر المقارنة \"{0}\" مش رقم";
        public const string CompareAtNegative = "سعر المقارنة بالسالب";
        public const string StockNotNumber = "المخزون \"{0}\" مش رقم";
        public const string StockNegative = "المخزون بالسالب";
        public const string StockFractionalNeedsWeight = "المخزون {0} فيه كسور والوحدة {1}؛ الكسور محتاجة kg أو g أو litre";
        public const string AvailableNotOneOrZero = "available لازم تكون 1 أو 0";
        public const string UnknownUnit = "الوحدة \"{0}\" مش معروفة؛ استخدم piece أو kg أو g أو litre أو pack";

        // ---- a row that does not name one product
        public const string BarcodeTwiceInFile = "الباركود {0} متكرر أكتر من مرة في نفس الملف";
        public const string ItemIdNotInShop = "item_id {0} مش صنف في المتجر ده";
        public const string ItemIdAndBarcodeDisagree = "item_id والباركود بيشاوروا على صنفين مختلفين";
        public const string SkuUsedByMany = "الـ sku {0} مستخدم في أكتر من صنف في المتجر";
        public const string SkuTaken = "الـ sku {0} مستخدم لصنف تاني";
        public const string NameMatchesMany = "الاسم مطابق لأكتر من صنف في المتجر؛ ضيف باركود أو sku";
        public const string SameProductTwice = "الصنف ده متكرر مرتين، حدد الباركود أو غيّر الاسم (السطر {0})";

        // ---- a new row that is missing what a product needs
        public const string NewNeedsName = "الصنف الجديد محتاج name_ar";
        public const string NewNeedsPrice = "الصنف الجديد محتاج سعر";

        // ---- the picture
        public const string ImageLinkNotHttp = "image_url \"{0}\" مش لينك http";
        public const string ImageWrongFormat = "الصورة \"{0}\" مش من نوع .jpg أو .jpeg أو .png أو .webp";
        public const string ImageNotInFolder = "الصورة \"{0}\" مش موجودة في فولدر الصور";
        public const string PictureNoFolderGiven = "مفيش فولدر صور اتحدد، فالصورة \"{0}\" مش هتتحفظ والصنف هيتحفظ من غير صورة";

        // ---- the file itself
        public const string FileEmpty = "الملف فاضي";
        public const string FileMissingColumn = "الملف مفيهوش عمود {0}";

        /// <summary>
        /// Every refusal, for the test that reads them. A refusal added to this class and not to
        /// this list is the one that would ship in the wrong language, so the list is asserted
        /// against the class rather than trusted.
        /// </summary>
        public static readonly string[] All =
        {
            PriceNotNumber, PriceNegative, CompareAtNotNumber, CompareAtNegative,
            StockNotNumber, StockNegative, StockFractionalNeedsWeight, AvailableNotOneOrZero, UnknownUnit,
            BarcodeTwiceInFile, ItemIdNotInShop, ItemIdAndBarcodeDisagree, SkuUsedByMany, SkuTaken,
            NameMatchesMany, SameProductTwice,
            NewNeedsName, NewNeedsPrice,
            ImageLinkNotHttp, ImageWrongFormat, ImageNotInFolder, PictureNoFolderGiven,
            FileEmpty, FileMissingColumn,
        };

        /// <summary>Format a template with the values the row carried.</summary>
        public static string Say(string template, params object[] values)
        {
            return values == null || values.Length == 0 ? template : string.Format(template, values);
        }

        /// <summary>
        /// The same-product sentence with every line the product already appears on. It lives here
        /// and not in the runner because it builds a sentence, and a sentence built in the runner is
        /// the shape this table exists to stop: an English one written the same way would have been
        /// invisible to every check the runner carried, which is how twenty-two of them shipped in
        /// the wrong language.
        /// </summary>
        public static string SameProductOnLines(IEnumerable<int> lines)
        {
            var written = new List<string>();
            foreach (var line in lines) written.Add(line.ToString());
            return Say(SameProductTwice, string.Join(" والسطر ", written));
        }
    }
}
