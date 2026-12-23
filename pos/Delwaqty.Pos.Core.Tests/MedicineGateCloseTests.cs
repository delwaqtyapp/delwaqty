using Delwaqty.Pos.Core.Sales;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The medicine gate must hold at Close, not only at AddLine.
    /// SaleLine is a live, mutable cart row: DeclaredMedicine and Name
    /// both have public setters, and SaleBuilder.Lines hands out the
    /// same references AddLine checked. Whatever path mutates a line
    /// after AddLine (a future grid column, a rename, a sync-applied
    /// edit), Close is the last line of defence before the op and the
    /// receipt are built — the same reason Close re-clamps the discount.
    /// A refused Close must leave the sale untouched (no auto-added
    /// cash payment), so the cashier can remove the line and retry.
    /// </summary>
    public class MedicineGateCloseTests
    {
        [Fact]
        public void Declared_Medicine_After_AddLine_Is_Refused_At_Close()
        {
            var sale = new SaleBuilder();
            var line = new SaleLine { Name = "صنف", Qty = 1, UnitPrice = 10m };
            sale.AddLine(line);
            Assert.Single(sale.Lines);

            // The declaration lands after the AddLine check already passed.
            line.DeclaredMedicine = true;

            Assert.Throws<MedicineSaleRefusedException>(() => sale.Close());
            // Refusal happens before any payment mutation: no cash
            // auto-balance was added for a sale that must not exist.
            Assert.Empty(sale.Payments);
        }

        [Fact]
        public void Medicine_Name_After_AddLine_Is_Refused_At_Close()
        {
            var sale = new SaleBuilder();
            var line = new SaleLine { Name = "صنف", Qty = 1, UnitPrice = 10m };
            sale.AddLine(line);

            // Same hole through the other mutable signal: the name.
            line.Name = "دواء كحة";

            Assert.Throws<MedicineSaleRefusedException>(() => sale.Close());
            Assert.Empty(sale.Payments);
        }

        [Fact]
        public void Plain_Grocery_Line_Still_Closes()
        {
            var sale = new SaleBuilder();
            sale.AddLine(new SaleLine { Name = "عصير برتقال", Qty = 1, UnitPrice = 10m });
            sale.Close();
            Assert.Single(sale.Payments);
            Assert.Equal("cash", sale.Payments[0].Method);
            Assert.Equal(10m, sale.Payments[0].Amount);
        }

        [Fact]
        public void Declared_At_AddLine_Is_Still_Refused()
        {
            var sale = new SaleBuilder();
            Assert.Throws<MedicineSaleRefusedException>(() => sale.AddLine(
                new SaleLine
                {
                    Name = "صنف",
                    Qty = 1,
                    UnitPrice = 10m,
                    DeclaredMedicine = true,
                }));
            Assert.Empty(sale.Lines);
        }

        [Fact]
        public void Undeclared_Before_Close_Closes_On_Current_Value()
        {
            // Close judges the line as it stands at close time: a
            // declaration withdrawn before Close is not a medicine sale.
            var sale = new SaleBuilder();
            var line = new SaleLine { Name = "صنف", Qty = 1, UnitPrice = 10m };
            sale.AddLine(line);
            line.DeclaredMedicine = true;
            line.DeclaredMedicine = false;
            sale.Close();
            Assert.Single(sale.Payments);
        }
    }
}
