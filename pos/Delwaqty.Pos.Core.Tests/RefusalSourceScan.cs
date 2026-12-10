using System;
using System.Collections.Generic;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The rule that reads the runner's source, kept as a pure function over text so it can be
    /// shown to fire.
    ///
    /// Why it is a function and not three assertions. The guard it replaces asserted that the
    /// runner contains no <c>Reject(row, "</c>, no <c>new CatalogImportFormatException("</c> and
    /// no <c>row.Warnings.Add("</c>. Each of those catches a sentence written inline, and all
    /// three miss a sentence built in a private helper and returned - which is the shape that
    /// defeated the check before them. An English sentence built that way passes every one of
    /// them: there is no Arabic literal for the language rule to find, and no inline literal for
    /// these to match. The rule is therefore the argument, not the absence of one.
    ///
    /// Textual on purpose. A call a reader can see is a table sentence is the rule, and anything
    /// else - a helper, a local variable, a literal, a concatenation - is a sentence the table
    /// cannot enumerate.
    /// </summary>
    public static class RefusalSourceScan
    {
        /// <summary>The calls whose sentence must come from the table, as they are written in the source.</summary>
        public static readonly string[] GuardedCalls =
        {
            "Reject(row,",
            "new CatalogImportFormatException(",
            "row.Warnings.Add(",
        };

        /// <summary>
        /// Every guarded call whose argument is not textually a table member, as one line of
        /// explanation each. Empty means every sentence the runner hands to a refusal came from
        /// <see cref="Delwaqty.Pos.Core.Import.ImportRefusals"/>.
        /// </summary>
        public static List<string> CallsNotFromTheTable(string source)
        {
            var misses = new List<string>();
            if (source == null) return misses;

            foreach (var call in GuardedCalls)
            {
                var at = source.IndexOf(call, StringComparison.Ordinal);
                while (at >= 0)
                {
                    var argument = source.Substring(at + call.Length).TrimStart();
                    var written = FirstLine(argument);
                    if (!argument.StartsWith("ImportRefusals.", StringComparison.Ordinal))
                        misses.Add(call + " is not handed a table sentence: " + written);
                    else if (written.IndexOf('+') >= 0)
                        // A table sentence with something glued onto it is a sentence the table
                        // does not hold, and it is one character away from the shape above.
                        misses.Add(call + " builds its sentence around a table one: " + written);
                    at = source.IndexOf(call, at + call.Length, StringComparison.Ordinal);
                }
            }
            return misses;
        }

        private static string FirstLine(string text)
        {
            var stop = text.IndexOf('\n');
            if (stop >= 0) text = text.Substring(0, stop);
            return text.Trim();
        }
    }

    public class RefusalSourceScanTests
    {
        [Fact]
        public void An_English_Sentence_Built_In_A_Helper_Is_Flagged()
        {
            // The exact shape that passes every check the runner carried before this one.
            var source =
                "private static string Why(int line)\n" +
                "{\n" +
                "    return \"row \" + line + \" repeats a product already on the list\";\n" +
                "}\n" +
                "Reject(row, Why(alsoOn));\n";

            var misses = RefusalSourceScan.CallsNotFromTheTable(source);

            Assert.Single(misses);
            Assert.Contains("Why(alsoOn)", misses[0]);
        }

        [Fact]
        public void An_Arabic_Sentence_Built_In_A_Helper_Is_Flagged()
        {
            var source =
                "private static string Why(int line) { return \"الصنف متكرر في السطر \" + line; }\n" +
                "Reject(row, Why(line));\n";

            Assert.Single(RefusalSourceScan.CallsNotFromTheTable(source));
        }

        [Fact]
        public void A_Sentence_From_The_Table_Is_Clean()
        {
            var source =
                "Reject(row, ImportRefusals.Say(ImportRefusals.PriceNotNumber, row.PriceCell));\n" +
                "if (x) Reject(row, ImportRefusals.PriceNegative);\n" +
                "throw new CatalogImportFormatException(ImportRefusals.Say(ImportRefusals.FileMissingColumn, joined));\n" +
                "row.Warnings.Add(ImportRefusals.Say(ImportRefusals.PictureNoFolderGiven, row.ImageCell));\n";

            Assert.Empty(RefusalSourceScan.CallsNotFromTheTable(source));
        }

        [Fact]
        public void The_Declarations_Of_Those_Calls_Are_Not_Mistaken_For_Uses()
        {
            // Reject is declared as Reject(ImportRow row, string reason), which is not the
            // guarded shape. A rule that flagged the declaration would be switched off by the
            // next author instead of obeyed.
            var source =
                "private static void Reject(ImportRow row, string reason)\n" +
                "{\n" +
                "    if (!row.Reasons.Contains(reason)) row.Reasons.Add(reason);\n" +
                "}\n";

            Assert.Empty(RefusalSourceScan.CallsNotFromTheTable(source));
        }

        [Fact]
        public void A_Table_Sentence_With_Something_Glued_On_Is_Flagged()
        {
            var source = "Reject(row, ImportRefusals.Say(ImportRefusals.SkuTaken, sku) + \" (\" + line + \")\");\n";

            Assert.Single(RefusalSourceScan.CallsNotFromTheTable(source));
        }
    }
}
