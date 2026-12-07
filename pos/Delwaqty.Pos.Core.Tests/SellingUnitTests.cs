using System;
using System.IO;
using System.Linq;
using Delwaqty.Pos.Core.Catalog;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The till has to know what a product's price is the price OF, because
    /// products.price is the price of one base unit (704). The local catalog did not
    /// carry it, so the till guessed from the quantity typed - and got both cases wrong:
    /// 2 kg of a kilo product was recorded as a piece sale, and 0.5 of a piece product as
    /// a weight sale.
    /// </summary>
    public class SellingUnitTests
    {
        [Fact]
        public void Weight_Is_The_Only_Kind_Rung_In_Kilos()
        {
            Assert.True(SellingUnit.IsByWeight("weight"));
            foreach (var kind in SellingUnit.Kinds.Where(k => k != "weight"))
                Assert.False(SellingUnit.IsByWeight(kind));
        }

        [Fact]
        public void An_Unknown_Or_Missing_Kind_Is_A_Piece()
        {
            // Asking a cashier for a weight he cannot give is worse than ringing one
            // piece, so an unknown value falls back to the safe answer.
            Assert.False(SellingUnit.IsByWeight(null));
            Assert.False(SellingUnit.IsByWeight(""));
            Assert.False(SellingUnit.IsByWeight("kilogram"));
        }

        [Fact]
        public void The_Local_Catalog_Keeps_The_Base_Unit()
        {
            var dir = Path.Combine(Path.GetTempPath(), "unit-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            var path = Path.Combine(dir, "products.db");
            try
            {
                using (var cache = new RetailCatalogCache(path))
                {
                    cache.Upsert(new RetailProduct
                    {
                        Id = "p-kg", Name = "طماطم", NameAr = "طماطم", Price = 12.50m,
                        BaseUnitKind = "weight",
                    });
                    cache.Upsert(new RetailProduct
                    {
                        Id = "p-pc", Name = "علبة", NameAr = "علبة", Price = 5m,
                        BaseUnitKind = "piece",
                    });
                }

                using (var cache = new RetailCatalogCache(path))
                {
                    var kg = cache.Search("طماطم", 10).Select(h => h.Product).First(p => p.Id == "p-kg");
                    var pc = cache.Search("علبة", 10).Select(h => h.Product).First(p => p.Id == "p-pc");
                    Assert.True(SellingUnit.IsByWeight(kg.BaseUnitKind));
                    Assert.False(SellingUnit.IsByWeight(pc.BaseUnitKind));
                }
            }
            finally
            {
                try { Directory.Delete(dir, true); } catch { }
            }
        }

        [Fact]
        public void A_Product_Written_Without_A_Kind_Reads_Back_As_A_Piece()
        {
            var dir = Path.Combine(Path.GetTempPath(), "unit-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            var path = Path.Combine(dir, "products.db");
            try
            {
                using (var cache = new RetailCatalogCache(path))
                {
                    cache.Upsert(new RetailProduct { Id = "p-old", Name = "قديم", Price = 3m });
                }
                using (var cache = new RetailCatalogCache(path))
                {
                    var p = cache.Search("قديم", 10).Select(h => h.Product).First(x => x.Id == "p-old");
                    Assert.Equal("piece", p.BaseUnitKind);
                }
            }
            finally
            {
                try { Directory.Delete(dir, true); } catch { }
            }
        }

        [Fact]
        public void The_Pull_Carries_The_Base_Unit_When_The_Server_Sends_It()
        {
            // The pull's jsonb (865) does not build base_unit_kind yet. This pins the
            // client half so the day the server adds the field, a kilo product rings in
            // kilos without another change here - and so the absence is visible rather
            // than assumed.
            var dir = Path.Combine(Path.GetTempPath(), "unit-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            var path = Path.Combine(dir, "products.db");
            try
            {
                var pull = "{\"ok\":true,\"products\":[" +
                    "{\"id\":\"p-kg\",\"name\":\"Tomato\",\"name_ar\":\"طماطم\",\"price\":12.5,\"base_unit_kind\":\"weight\"}," +
                    "{\"id\":\"p-pc\",\"name\":\"Box\",\"name_ar\":\"علبة\",\"price\":5}" +
                    "]}";
                using (var cache = new RetailCatalogCache(path))
                {
                    var summary = Delwaqty.Pos.Core.Sync.PullApplier.Apply(pull, cache);
                    Assert.True(summary.Ok);
                    var kg = cache.Search("طماطم", 10).Select(h => h.Product).First(p => p.Id == "p-kg");
                    var pc = cache.Search("علبة", 10).Select(h => h.Product).First(p => p.Id == "p-pc");
                    Assert.True(SellingUnit.IsByWeight(kg.BaseUnitKind));
                    Assert.False(SellingUnit.IsByWeight(pc.BaseUnitKind));
                }
            }
            finally
            {
                try { Directory.Delete(dir, true); } catch { }
            }
        }
    }
}
