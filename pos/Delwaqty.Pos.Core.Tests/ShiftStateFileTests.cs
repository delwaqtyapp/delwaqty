using System;
using System.Globalization;
using System.Threading;
using Delwaqty.Pos.Core.Sales;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The till's shift file, written on one machine and read on another.
    ///
    /// This is the test that could not exist while the pair lived in MainWindow, and it is the only
    /// test that could have caught the defect: the file was written with `_currentFloat + "|"`
    /// (current culture) and read with a current-culture parse, so both halves were wrong in the
    /// same direction on the same machine and round-tripped perfectly. It breaks when the file
    /// moves - a restored backup, an adopted till, a second till on the same login with a different
    /// Windows locale - and then 12.50 reads back as 1250.
    /// </summary>
    public class ShiftStateFileTests
    {
        private const string CommaDecimal = "de-DE";
        private const string DotDecimal = "en-US";

        private static T In<T>(string culture, Func<T> body)
        {
            var previous = Thread.CurrentThread.CurrentCulture;
            try
            {
                Thread.CurrentThread.CurrentCulture = new CultureInfo(culture);
                return body();
            }
            finally
            {
                Thread.CurrentThread.CurrentCulture = previous;
            }
        }

        private static ShiftState Read(string text, string culture)
        {
            return In(culture, () =>
            {
                ShiftState state;
                Assert.True(ShiftStateFile.TryParse(text, out state), "the file did not read on " + culture);
                return state;
            });
        }

        [Fact]
        public void A_File_Written_On_A_Comma_Decimal_Machine_Reads_On_A_Dot_Decimal_One()
        {
            var text = In(CommaDecimal, () => ShiftStateFile.Serialize("op-1", 12.50m, "srv-1"));
            var state = Read(text, DotDecimal);
            Assert.Equal(12.50m, state.OpeningFloat);
            Assert.Equal("op-1", state.ShiftId);
            Assert.Equal("srv-1", state.ServerShiftId);
        }

        [Fact]
        public void A_File_Written_On_A_Dot_Decimal_Machine_Reads_On_A_Comma_Decimal_One()
        {
            var text = In(DotDecimal, () => ShiftStateFile.Serialize("op-1", 12.50m, null));
            var state = Read(text, CommaDecimal);
            Assert.Equal(12.50m, state.OpeningFloat);
            Assert.Null(state.ServerShiftId);
        }

        [Fact]
        public void The_Amount_Is_Written_With_A_Dot_Whatever_The_Machine()
        {
            var onComma = In(CommaDecimal, () => ShiftStateFile.Serialize("op-1", 12.50m, null));
            var onDot = In(DotDecimal, () => ShiftStateFile.Serialize("op-1", 12.50m, null));
            Assert.Equal(onDot, onComma);
        }

        [Fact]
        public void A_File_An_Older_Build_Wrote_In_Its_Own_Culture_Still_Reads()
        {
            // What the previous writer produced on a comma-decimal machine: 12,5 and a legacy
            // fourth field holding a pending close cash.
            var state = Read("op-1|12,5|srv-1|100,25", DotDecimal);
            Assert.Equal(12.5m, state.OpeningFloat);
            Assert.Equal("srv-1", state.ServerShiftId);
            Assert.Equal(100.25m, state.LegacyPendingClose);
        }

        [Fact]
        public void A_Whole_Float_And_No_Server_Id_Read_Back()
        {
            var state = Read(ShiftStateFile.Serialize("op-2", 25m, null), DotDecimal);
            Assert.Equal(25m, state.OpeningFloat);
            Assert.Null(state.ServerShiftId);
            Assert.Null(state.LegacyPendingClose);
        }

        [Fact]
        public void A_Zero_Float_Is_A_Real_Value()
        {
            var state = Read(ShiftStateFile.Serialize("op-3", 0m, null), CommaDecimal);
            Assert.Equal(0m, state.OpeningFloat);
        }

        [Fact]
        public void An_Unreadable_Amount_Reads_As_Zero_Rather_Than_Losing_The_Shift()
        {
            // A self-opened shift carries a zero float, so zero is a real value; refusing the
            // whole file over a corrupt amount would lose the open shift and every sale naming it.
            var state = Read("op-4|abc|srv-4", DotDecimal);
            Assert.Equal(0m, state.OpeningFloat);
            Assert.Equal("op-4", state.ShiftId);
        }

        [Fact]
        public void An_Unreadable_Float_Is_Flagged_And_A_Readable_One_Is_Not()
        {
            // The zero above is not a fact about the shift, and the till must be able to tell
            // the two apart: it shows no expected cash and refuses the close on the flag, and
            // a shift that really opened with nothing must not be flagged.
            var broken = Read("op-5|12.50.1|srv-5", DotDecimal);
            Assert.True(broken.OpeningFloatUnreadable);
            Assert.Equal("op-5", broken.ShiftId);
            Assert.Equal("srv-5", broken.ServerShiftId);

            var zero = Read(ShiftStateFile.Serialize("op-6", 0m, null), DotDecimal);
            Assert.False(zero.OpeningFloatUnreadable);

            var real = Read(ShiftStateFile.Serialize("op-7", 12.50m, null), CommaDecimal);
            Assert.False(real.OpeningFloatUnreadable);
        }

        [Fact]
        public void Nothing_Useful_Is_Not_A_Shift()
        {
            ShiftState state;
            Assert.False(ShiftStateFile.TryParse(null, out state));
            Assert.False(ShiftStateFile.TryParse("", out state));
            Assert.False(ShiftStateFile.TryParse("only-one-field", out state));
        }

        [Fact]
        public void A_File_With_An_Unreadable_Float_Can_Be_Written_Back_With_Its_Identity_Intact()
        {
            // Identity has to keep moving while the figure stays exactly as it was found: a server
            // id that stops being persisted is a reconciliation pointed at the wrong sales, and a
            // figure rewritten as zero is evidence destroyed.
            var broken = Read("op-8|12.50.1|", DotDecimal);
            Assert.True(broken.OpeningFloatUnreadable);

            var rewritten = ShiftStateFile.SerializeRaw(broken.ShiftId, broken.RawOpeningFloat, "srv-8");
            var back = Read(rewritten, CommaDecimal);
            Assert.Equal("op-8", back.ShiftId);
            Assert.Equal("srv-8", back.ServerShiftId);
            Assert.Equal("12.50.1", back.RawOpeningFloat);
            Assert.True(back.OpeningFloatUnreadable);
            Assert.Equal(0m, back.OpeningFloat);
        }

        [Fact]
        public void An_Unreadable_Legacy_Close_Is_Kept_Through_A_Save()
        {
            // The fourth field is a close cash someone typed on an older build. It was parsed
            // with the strict parser and dropped on failure, and the next save wrote three
            // fields - so the figure disappeared with nothing said.
            var state = Read("op-9|25.00|srv-9|abc", DotDecimal);
            Assert.True(state.LegacyPendingCloseUnreadable);
            Assert.False(state.LegacyPendingClose.HasValue);

            var saved = ShiftStateFile.SerializeRaw(state.ShiftId, state.RawOpeningFloat,
                state.ServerShiftId, state.RawLegacyPendingClose);
            Assert.Equal("op-9|25.00|srv-9|abc", saved);

            var back = Read(saved, CommaDecimal);
            Assert.True(back.LegacyPendingCloseUnreadable);
            Assert.Equal("abc", back.RawLegacyPendingClose);
        }

        [Fact]
        public void An_Empty_Legacy_Field_Is_Nothing_To_Carry()
        {
            var state = Read("op-10|25.00|srv-10|", DotDecimal);
            Assert.False(state.LegacyPendingCloseUnreadable);
            Assert.Null(state.LegacyPendingClose);
        }

        [Fact]
        public void A_New_Shift_Cannot_Inherit_The_Previous_Shifts_Legacy_Close()
        {
            // The fourth field is a close cash someone typed on an older build. It was kept in a
            // field on the window, cleared by nothing, and written back by the next save - so the
            // file for a brand new shift carried the previous shift's figure, and the next close
            // queued it against the wrong shift. The new-shift line is a separate entry point
            // precisely so that this cannot be asked for.
            var line = ShiftStateFile.SerializeNewShift("op-11", "25.00", "srv-11");
            Assert.Equal("op-11|25.00|srv-11", line);
            Assert.Equal(3, line.Split('|').Length);

            var back = Read(line, DotDecimal);
            Assert.Equal("op-11", back.ShiftId);
            Assert.Equal(25.00m, back.OpeningFloat);
            Assert.Null(back.RawLegacyPendingClose);
            Assert.False(back.LegacyPendingClose.HasValue);
            Assert.False(back.LegacyPendingCloseUnreadable);
        }

        [Fact]
        public void A_Save_Within_The_Same_Shift_Still_Keeps_An_Unreadable_Close()
        {
            // The other half: the field is preserved while the shift it belongs to is open, so a
            // figure a person typed is not thrown away by an unrelated save.
            var state = Read("op-12|25.00|srv-12|abc", DotDecimal);
            var saved = ShiftStateFile.SerializeRaw(state.ShiftId, state.RawOpeningFloat,
                state.ServerShiftId, state.RawLegacyPendingClose);
            Assert.Equal("op-12|25.00|srv-12|abc", saved);
        }
    }
}
