using Delwaqty.Pos.Core.Printing;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The states that print nothing and say nothing. Each one is a customer at
    /// the counter and a cashier who was told the receipt printed, so each one
    /// has to come back as something the cashier can read and act on.
    /// </summary>
    public class PrinterHealthTests
    {
        [Fact]
        public void A_Healthy_Queue_Has_Nothing_To_Report()
        {
            Assert.Null(PrinterHealth.Problem(false, false, false, false));
        }

        [Fact]
        public void An_Offline_Printer_Is_Named()
        {
            var problem = PrinterHealth.Problem(true, false, false, false);
            Assert.NotNull(problem);
            Assert.Contains("Offline", problem);
        }

        [Fact]
        public void A_Paused_Queue_Is_Named()
        {
            var problem = PrinterHealth.Problem(false, true, false, false);
            Assert.NotNull(problem);
            Assert.Contains("Paused", problem);
        }

        [Fact]
        public void A_Queue_Out_Of_Paper_Is_Named()
        {
            var problem = PrinterHealth.Problem(false, false, false, true);
            Assert.NotNull(problem);
            Assert.Contains("الورق", problem);
        }

        [Fact]
        public void A_Queue_In_Error_Is_Named()
        {
            var problem = PrinterHealth.Problem(false, false, true, false);
            Assert.NotNull(problem);
            Assert.Contains("خطأ", problem);
        }

        [Fact]
        public void The_First_Real_Reason_Wins_So_The_Cashier_Is_Not_Sent_In_Circles()
        {
            // Offline outranks everything: a printer that is not there cannot also
            // be out of paper in any useful sense, and telling the cashier to load
            // paper on a printer that is not connected wastes their time.
            Assert.Contains("Offline", PrinterHealth.Problem(true, true, true, true));
            Assert.Contains("Paused", PrinterHealth.Problem(false, true, true, true));
            Assert.Contains("الورق", PrinterHealth.Problem(false, false, true, true));
        }
    }
}
