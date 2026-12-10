using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using Delwaqty.Pos.Core.Import;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The guard for a defect that reproduces itself: twenty-two import refusals shipped in English
    /// on an Arabic screen because each one was written where it was used, so nothing could
    /// enumerate them and nothing noticed the next one arriving in the wrong language.
    ///
    /// These tests read the table, not a screenshot: a refusal the fixture cannot reach still has
    /// to be in the shop's language, and a refusal added to the class but not to the list is
    /// exactly the one that would slip through, so the list is checked against the class itself.
    /// </summary>
    public class ImportRefusalsTests
    {
        /// <summary>
        /// The Latin that is allowed inside an Arabic sentence: the file's own column names, the
        /// units the template uses, the picture extensions, and the two schemes/words that appear
        /// in a message. Everything else must be Arabic, because the shop reads these.
        /// </summary>
        private static readonly string[] AllowedLatin =
        {
            "price", "compare_at_price", "stock", "name_ar", "sku", "barcode", "item_id",
            "image_url", "available", "image", "piece", "kg", "g", "litre", "pack",
            "jpg", "jpeg", "png", "webp", "http",
        };

        private static bool HasArabic(string text)
        {
            foreach (var c in text ?? "")
                if (c >= '\u0600' && c <= '\u06FF') return true;
            return false;
        }

        private static string WithoutAllowedLatin(string text)
        {
            var stripped = text ?? "";
            // Longest first: stripping the unit "g" before "jpg" would leave "jp" behind and the
            // test would fail on a sentence that is perfectly correct.
            foreach (var token in AllowedLatin.OrderByDescending(t => t.Length))
                stripped = stripped.Replace(token, "");
            return stripped;
        }

        [Fact]
        public void Every_Refusal_The_Import_Can_Say_Is_In_The_Shops_Language()
        {
            var notArabic = new List<string>();
            foreach (var template in ImportRefusals.All)
            {
                if (!HasArabic(template)) notArabic.Add("no Arabic at all: " + template);
                else if (WithoutAllowedLatin(template).Any(c => (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')))
                    notArabic.Add("Latin left in the sentence: " + template);
            }
            Assert.True(notArabic.Count == 0, string.Join("\n", notArabic));
        }

        [Fact]
        public void The_List_Is_Every_Refusal_The_Class_Defines()
        {
            // A new refusal added as a constant and left out of All is the one the language test
            // above cannot see. Reflection, not a hand-kept copy.
            var declared = typeof(ImportRefusals)
                .GetFields(BindingFlags.Public | BindingFlags.Static)
                .Where(f => f.IsLiteral && f.FieldType == typeof(string))
                .Select(f => (string)f.GetRawConstantValue())
                .ToList();
            var listed = ImportRefusals.All.ToList();

            Assert.Equal(declared.Count, listed.Count);
            foreach (var d in declared)
                Assert.True(listed.Contains(d), "a refusal is defined but not in All: " + d);
        }

        [Fact]
        public void No_Refusal_Is_Written_Where_It_Is_Used()
        {
            // The structural half: the runner must go through the table. A literal handed straight
            // to Reject or thrown as a format error is how the English ones got in, so the source is
            // read and any direct string literal is a failure - including an Arabic one, because the
            // next author copying that line writes the twenty-third in English.
            var source = ReadRunnerSource();
            Assert.False(string.IsNullOrEmpty(source), "could not read CatalogImportRunner.cs - the guard would be blind");

            // The three DoesNotContain checks that stood here caught a sentence written inline and
            // missed one built in a private helper and returned. An English sentence written that
            // way has no Arabic literal for the rule below to find and no inline literal for them
            // to match, so it passed all of them. The rule is the argument now: it must be a table
            // member. RefusalSourceScanTests holds the cases that make that rule fire.
            var notFromTheTable = RefusalSourceScan.CallsNotFromTheTable(source);
            Assert.True(notFromTheTable.Count == 0, string.Join("\n", notFromTheTable));

            // Those three shapes miss the one that got in: a private helper that builds the sentence
            // and returns it. So the rule is the whole file - the only Arabic the runner may hold is
            // the connector between two holes the table left open. Anything longer is a sentence
            // written where it is used, which is how a refusal ends up outside the table.
            var connectors = new[] { " أو ", "السطر ", " والسطر " };
            var arabic = System.Text.RegularExpressions.Regex
                .Matches(source, "\"[^\"\r\n]*\"")
                .Cast<System.Text.RegularExpressions.Match>()
                .Select(m => m.Value.Trim('"'))
                .Where(lit => System.Text.RegularExpressions.Regex.IsMatch(lit, "[\u0600-\u06FF]"))
                .Where(lit => !connectors.Contains(lit))
                .ToList();
            Assert.True(arabic.Count == 0,
                "a sentence is written in the runner instead of the table: " + string.Join(" | ", arabic));
        }

        private static string ReadRunnerSource()
        {
            var dir = new DirectoryInfo(AppContext.BaseDirectory);
            while (dir != null)
            {
                var candidate = Path.Combine(dir.FullName, "pos", "Delwaqty.Pos.Core", "Import", "CatalogImportRunner.cs");
                if (File.Exists(candidate)) return File.ReadAllText(candidate);
                dir = dir.Parent;
            }
            return null;
        }
    }
}
