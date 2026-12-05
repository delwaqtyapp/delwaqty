using System;
using Delwaqty.Pos.Core.Printing;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class RollPaperTests
    {
        [Fact]
        public void Eighty_Millimetres_Is_About_302_Dip()
        {
            Assert.Equal(302.36, RollPaper.MillimetresToDip(80), 2);
        }

        [Fact]
        public void Picks_The_Roll_Out_Of_The_Drivers_List()
        {
            var widths = new[]
            {
                RollPaper.MillimetresToDip(58),
                RollPaper.MillimetresToDip(80),
                RollPaper.MillimetresToDip(210),
            };
            var picked = RollPaper.PickWidth(widths, RollPaper.MillimetresToDip(80),
                                             RollPaper.MillimetresToDip(RollPaper.ToleranceMm));
            Assert.True(picked.HasValue);
            Assert.Equal(RollPaper.MillimetresToDip(80), picked.Value, 3);
        }

        [Fact]
        public void Takes_The_Printable_Area_When_It_Is_Narrower_Than_The_Paper()
        {
            // A 76mm printable area on an 80mm roll is the usual thermal report.
            var picked = RollPaper.PickWidth(new[] { RollPaper.MillimetresToDip(76) },
                                             RollPaper.MillimetresToDip(80),
                                             RollPaper.MillimetresToDip(RollPaper.ToleranceMm));
            Assert.True(picked.HasValue);
            Assert.Equal(RollPaper.MillimetresToDip(76), picked.Value, 3);
        }

        [Fact]
        public void Refuses_Sheet_Paper_Instead_Of_Guessing()
        {
            var widths = new[] { RollPaper.MillimetresToDip(210), RollPaper.MillimetresToDip(216) };
            Assert.Null(RollPaper.PickWidth(widths, RollPaper.MillimetresToDip(80),
                                            RollPaper.MillimetresToDip(RollPaper.ToleranceMm)));
            Assert.Null(RollPaper.PickWidth(new double[0], RollPaper.MillimetresToDip(80),
                                            RollPaper.MillimetresToDip(RollPaper.ToleranceMm)));
            Assert.Null(RollPaper.PickWidth(null, RollPaper.MillimetresToDip(80),
                                            RollPaper.MillimetresToDip(RollPaper.ToleranceMm)));
        }

        [Fact]
        public void Shrinks_The_Text_Until_42_Columns_Fit()
        {
            // 42 columns of Courier New at 100pt measure about 2520 DIP (0.6em a
            // character). A 72mm printable area leaves 254 DIP after the margins, so
            // 13pt does not fit and the size follows the paper.
            var size = RollPaper.FitFontSize(254, 2520, 100, 13);
            Assert.Equal(100.0 * 254 / 2520, size, 3);
            Assert.True(size < 13);

            // An 80mm roll leaves about 284 DIP, which is still under 13pt.
            Assert.True(RollPaper.FitFontSize(284, 2520, 100, 13) < 13);

            // On a wide page it stays at the ceiling.
            Assert.Equal(13, RollPaper.FitFontSize(1000, 330, 100, 13), 3);
        }

        [Fact]
        public void Never_Goes_Below_Readable()
        {
            Assert.Equal(4, RollPaper.FitFontSize(10, 330, 100, 13), 3);
            Assert.Equal(13, RollPaper.FitFontSize(0, 330, 100, 13), 3);
        }
    }
}
