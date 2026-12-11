using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>A medicine must not be created or sold as a generic item
    /// while the pharmacy licence decision is open.</summary>
    public class MedicineGateTests
    {
        [Theory]
        [InlineData("دواء كحة")]
        [InlineData("روشتة شهرية")]
        [InlineData("مضاد حيوي 500")]
        [InlineData("Prescription refill")]
        [InlineData("PHARMACY item")]
        public void Medicine_Names_Are_Refused(string name)
        {
            Assert.True(MedicineGate.NameDeclaresMedicine(name));
            var sale = new SaleBuilder();
            Assert.Throws<MedicineSaleRefusedException>(() => sale.AddLine(
                new SaleLine { Name = name, Qty = 1, UnitPrice = 10m }));
            Assert.Empty(sale.Lines);
        }

        [Theory]
        [InlineData("عصير برتقال")]
        [InlineData("شراب توت")]
        [InlineData("Rice 5kg")]
        public void Grocery_Names_Still_Sell(string name)
        {
            Assert.False(MedicineGate.NameDeclaresMedicine(name));
            var sale = new SaleBuilder();
            sale.AddLine(new SaleLine { Name = name, Qty = 1, UnitPrice = 10m });
            Assert.Single(sale.Lines);
        }

        [Fact]
        public void Declared_Medicine_Line_Is_Refused_Even_With_A_Plain_Name()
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
        public async System.Threading.Tasks.Task Declared_Medicine_Product_Is_Not_Created()
        {
            var creator = new ProductCreator(new SyncClient("https://x", "k"), "m-1");
            await Assert.ThrowsAsync<MedicineSaleRefusedException>(
                () => creator.CreateAsync(null, "Item", "صنف", 10m, 0, null,
                    declaredMedicine: true));
            await Assert.ThrowsAsync<MedicineSaleRefusedException>(
                () => creator.CreateAsync(null, "دواء", "", 10m, 0, null));
        }
    }
}
