using System;
using System.Collections.Generic;
using System.IO;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Microsoft.Data.Sqlite;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// "نقل بيانات المتجر المحلي": a standalone buyer who becomes a merchant
    /// brings the local till's sales history, queued offline sales and items
    /// into the shop instead of leaving them stranded in the local-only scope.
    /// </summary>
    public sealed class LocalDataAdoptionTests : IDisposable
    {
        private const string Flavor = "cashier";
        private const string UserId = "user-1";
        private const string ShopId = "shop-9";

        private readonly string _root = Path.Combine(Path.GetTempPath(), "adopt-" + Guid.NewGuid().ToString("N"));

        private string LocalScope
        {
            get { return MerchantScope.ScopeDir(_root, LocalDataAdoption.LocalMerchantId(UserId), Flavor); }
        }

        private string ShopScope
        {
            get { return MerchantScope.ScopeDir(_root, ShopId, Flavor); }
        }

        private AdoptionPlan Inspect()
        {
            return LocalDataAdoption.Inspect(_root, LocalDataAdoption.LocalMerchantId(UserId), ShopId, Flavor);
        }

        /// <summary>Make a scope look like a till that sold: journal rows + queued ops + items.</summary>
        private static void Seed(string scopeDir, int sales, int pending, int products)
        {
            Directory.CreateDirectory(scopeDir);
            var posPath = Path.Combine(scopeDir, "pos.db");
            using (var db = new PosLocalDb(posPath))
            {
                for (var i = 0; i < pending; i++)
                    db.Outbox.Enqueue(new OutboxOp("sale", "{\"total\":10}"));
            }
            using (var conn = new SqliteConnection("Data Source=" + posPath + ";Pooling=False"))
            {
                conn.Open();
                for (var i = 0; i < sales; i++)
                {
                    using (var cmd = conn.CreateCommand())
                    {
                        cmd.CommandText =
                            "INSERT INTO local_sales (op_id, shift_id, total, created_at) VALUES ($id, 'shift-1', 25, $at);";
                        cmd.Parameters.AddWithValue("$id", "sale-" + i);
                        cmd.Parameters.AddWithValue("$at", DateTimeOffset.UtcNow.ToString("o"));
                        cmd.ExecuteNonQuery();
                    }
                }
            }
            if (products > 0)
            {
                using (var cache = new RetailCatalogCache(Path.Combine(scopeDir, "products.db")))
                {
                    for (var i = 0; i < products; i++)
                        cache.Upsert(new RetailProduct
                        {
                            Id = "local-item-" + i,
                            Name = "Item " + i,
                            NameAr = "صنف " + i,
                            Price = 15m,
                            Stock = 4,
                        });
                }
            }
        }

        [Fact]
        public void A_buyer_who_never_sold_offline_has_nothing_to_adopt()
        {
            Assert.Null(Inspect());
            Directory.CreateDirectory(LocalScope); // a scope that exists but is empty
            Assert.Null(Inspect());
        }

        [Fact]
        public void The_plan_counts_the_sales_items_and_queued_operations()
        {
            Seed(LocalScope, sales: 3, pending: 2, products: 4);
            var plan = Inspect();
            Assert.NotNull(plan);
            Assert.True(plan.CanAdopt);
            Assert.Equal(3, plan.SalesRows);
            Assert.Equal(2, plan.PendingOps);
            Assert.Equal(4, plan.Products);
            Assert.Null(plan.Blocker);
        }

        [Fact]
        public void A_shop_that_already_has_data_blocks_the_move()
        {
            Seed(LocalScope, sales: 1, pending: 0, products: 0);
            Seed(ShopScope, sales: 5, pending: 0, products: 0);
            var plan = Inspect();
            Assert.NotNull(plan);
            Assert.Equal("SHOP_HAS_DATA", plan.Blocker);
            Assert.False(plan.CanAdopt);
            Assert.Throws<InvalidOperationException>(() => LocalDataAdoption.Adopt(plan));
        }

        [Fact]
        public void An_empty_shop_scope_does_not_block_and_its_empty_db_is_replaced()
        {
            Seed(LocalScope, sales: 2, pending: 1, products: 0);
            Seed(ShopScope, sales: 0, pending: 0, products: 0); // opened, nothing in it
            var plan = Inspect();
            Assert.True(plan.CanAdopt);

            var result = LocalDataAdoption.Adopt(plan);

            Assert.Contains("pos.db", result.MovedFiles);
            using (var db = new PosLocalDb(Path.Combine(ShopScope, "pos.db"), importLegacy: false))
            {
                Assert.Equal(1, db.Outbox.PendingCount());
                Assert.Equal(2, db.Sales.Recent(10).Count);
            }
        }

        [Fact]
        public void The_move_leaves_the_account_files_behind_and_empties_the_local_scope()
        {
            Seed(LocalScope, sales: 1, pending: 1, products: 1);
            File.WriteAllText(Path.Combine(LocalScope, "license.seal"), "{\"sealed\":true}");
            File.WriteAllText(Path.Combine(LocalScope, "session.cred"), "sealed");

            var result = LocalDataAdoption.Adopt(Inspect());

            Assert.True(File.Exists(Path.Combine(ShopScope, "pos.db")));
            Assert.True(File.Exists(Path.Combine(ShopScope, "products.db")));
            Assert.False(File.Exists(Path.Combine(LocalScope, "pos.db")));
            // The account's own files are not shop data and stay where they are.
            Assert.True(File.Exists(Path.Combine(LocalScope, "license.seal")));
            Assert.True(File.Exists(Path.Combine(LocalScope, "session.cred")));
            Assert.Equal(1, result.SalesRows);
        }

        [Fact]
        public void Queued_operations_that_embed_the_local_id_are_rekeyed_to_the_shop()
        {
            Directory.CreateDirectory(LocalScope);
            var posPath = Path.Combine(LocalScope, "pos.db");
            using (var db = new PosLocalDb(posPath))
            {
                db.Outbox.Enqueue(new OutboxOp("sale",
                    "{\"merchant_id\":\"" + LocalDataAdoption.LocalMerchantId(UserId) + "\",\"total\":40}"));
                db.Outbox.Enqueue(new OutboxOp("sale", "{\"total\":12}"));
            }

            var result = LocalDataAdoption.Adopt(Inspect());

            Assert.Equal(1, result.RewrittenOps);
            using (var db = new PosLocalDb(Path.Combine(ShopScope, "pos.db"), importLegacy: false))
            {
                var pending = db.Outbox.Pending(10);
                Assert.Equal(2, pending.Count);
                Assert.Contains("\"" + ShopId + "\"", pending[0].PayloadJson);
                Assert.DoesNotContain(LocalDataAdoption.LocalMerchantId(UserId), pending[0].PayloadJson);
                Assert.Equal("{\"total\":12}", pending[1].PayloadJson);
            }
        }

        [Fact]
        public void An_unreadable_local_scope_blocks_instead_of_losing_a_day()
        {
            Directory.CreateDirectory(LocalScope);
            File.WriteAllText(Path.Combine(LocalScope, "pos.db"), "not a database");
            var plan = Inspect();
            Assert.NotNull(plan);
            Assert.Equal("UNREADABLE_LOCAL", plan.Blocker);
            Assert.False(plan.CanAdopt);
        }

        [Fact]
        public async Task Local_items_are_republished_and_rekeyed_to_their_server_ids()
        {
            Seed(LocalScope, sales: 0, pending: 0, products: 2);
            var plan = Inspect();
            LocalDataAdoption.Adopt(plan);
            var products = LocalDataAdoption.ReadProducts(ShopScope);
            Assert.Equal(2, products.Count);

            using (var cache = new RetailCatalogCache(Path.Combine(ShopScope, "products.db")))
            {
                var failed = false;
                var published = await LocalDataAdoption.PublishProductsAsync(cache, products, p =>
                {
                    if (failed) throw new InvalidOperationException("offline");
                    failed = true;
                    return Task.FromResult("server-" + p.Name);
                });

                Assert.Equal(1, published);
                // The published item now lives under its server id; the one that
                // could not reach the server keeps its local id and is sellable.
                Assert.Null(cache.ById("local-item-0"));
                Assert.NotNull(cache.ById("server-Item 0"));
                Assert.NotNull(cache.ById("local-item-1"));
                Assert.Equal(2, cache.Count());
            }
        }

        [Fact]
        public void A_shop_scope_holding_only_id_map_rows_is_not_empty()
        {
            Seed(LocalScope, sales: 1, pending: 0, products: 0);
            Directory.CreateDirectory(ShopScope);
            var posPath = Path.Combine(ShopScope, "pos.db");
            using (var db = new PosLocalDb(posPath)) { }
            using (var conn = new SqliteConnection("Data Source=" + posPath + ";Pooling=False"))
            {
                conn.Open();
                using (var cmd = conn.CreateCommand())
                {
                    // No sale, no item - but this scope belongs to somebody.
                    cmd.CommandText = "INSERT INTO id_map (kind, local_id, server_id) VALUES ('shift','s-1','S-1');";
                    cmd.ExecuteNonQuery();
                }
            }

            var plan = Inspect();
            Assert.Equal("SHOP_HAS_DATA", plan.Blocker);
            Assert.False(plan.CanAdopt);
        }

        [Fact]
        public void Saying_no_is_remembered_and_the_offer_does_not_come_back()
        {
            Seed(LocalScope, sales: 1, pending: 0, products: 0);
            var plan = Inspect();
            Assert.True(plan.CanAdopt);

            LocalDataAdoption.MarkDeclined(plan);

            Assert.Null(Inspect());
        }

        [Fact]
        public void Legacy_sales_already_imported_are_not_counted_twice()
        {
            Seed(LocalScope, sales: 2, pending: 0, products: 0); // sale-0, sale-1 in pos.db
            var legacy = Path.Combine(LocalScope, "sales.db");
            using (var log = new LocalSalesLog(legacy)) { } // schema only
            using (var conn = new SqliteConnection("Data Source=" + legacy + ";Pooling=False"))
            {
                conn.Open();
                foreach (var id in new[] { "sale-0", "sale-1", "sale-2" })
                {
                    using (var cmd = conn.CreateCommand())
                    {
                        cmd.CommandText =
                            "INSERT INTO local_sales (op_id, shift_id, total, created_at) VALUES ($id, 'shift-1', 10, $at);";
                        cmd.Parameters.AddWithValue("$id", id);
                        cmd.Parameters.AddWithValue("$at", DateTimeOffset.UtcNow.ToString("o"));
                        cmd.ExecuteNonQuery();
                    }
                }
            }

            var plan = Inspect();
            Assert.Equal(3, plan.SalesRows); // 2 + only the one the merged db does not hold
        }

        [Fact]
        public async Task An_item_that_could_not_be_published_is_picked_up_on_the_next_sweep()
        {
            Seed(LocalScope, sales: 0, pending: 0, products: 2);
            LocalDataAdoption.Adopt(Inspect());
            using (var cache = new RetailCatalogCache(Path.Combine(ShopScope, "products.db")))
            {
                var offline = true;
                await LocalDataAdoption.PublishUnpublishedAsync(cache, p =>
                {
                    if (offline) throw new InvalidOperationException("offline");
                    return Task.FromResult("server-" + p.Name);
                });
                Assert.Equal(2, LocalDataAdoption.UnpublishedProducts(cache).Count); // nothing lost

                offline = false;
                var published = await LocalDataAdoption.PublishUnpublishedAsync(cache, p => Task.FromResult("server-" + p.Name));
                Assert.Equal(2, published);
                Assert.Empty(LocalDataAdoption.UnpublishedProducts(cache));
                Assert.Equal(2, cache.Count());
            }
        }

        [Fact]
        public async Task A_Failed_Publish_Is_Reported_By_Name_Not_Silent()
        {
            Seed(LocalScope, sales: 0, pending: 0, products: 2);
            LocalDataAdoption.Adopt(Inspect());
            using (var cache = new RetailCatalogCache(Path.Combine(ShopScope, "products.db")))
            {
                var report = await LocalDataAdoption.PublishUnpublishedWithReportAsync(cache, p =>
                {
                    if (p.Name.EndsWith("1")) throw new InvalidOperationException("connection reset by peer");
                    return Task.FromResult("server-" + p.Name);
                });
                Assert.Equal(1, report.Published);
                Assert.Single(report.Failures);
                // Retryable, in Arabic, and the technical English stays off the till.
                Assert.False(report.Failures[0].NeedsItemFix);
                Assert.Contains("هيتحاول نشره تانى", report.Failures[0].Reason);
                Assert.DoesNotContain("connection reset", report.MerchantMessage());
                // The failed item stayed local and sellable.
                Assert.Single(LocalDataAdoption.UnpublishedProducts(cache));
            }
        }

        [Fact]
        public async Task Publish_Message_Separates_Needs_Edit_From_Will_Retry_And_Counts_The_Rest()
        {
            Seed(LocalScope, sales: 0, pending: 0, products: 1);
            LocalDataAdoption.Adopt(Inspect());
            using (var cache = new RetailCatalogCache(Path.Combine(ShopScope, "products.db")))
            {
                var products = new List<RetailProduct>();
                for (var i = 0; i < 7; i++)
                    products.Add(new RetailProduct { Id = "local-fix-" + i, NameAr = "محتاج تعديل " + i });
                for (var i = 0; i < 6; i++)
                    products.Add(new RetailProduct { Id = "local-retry-" + i, NameAr = "هيتحاول " + i });
                var report = await LocalDataAdoption.PublishProductsWithReportAsync(cache, products, p =>
                {
                    if (p.Id.StartsWith("local-fix"))
                        throw new PublishRefusalException("مخزون الصنف فيه كسر — عدّل المخزون لعدد صحيح.");
                    throw new InvalidOperationException("timeout after 30s");
                });
                Assert.Equal(0, report.Published);
                Assert.Equal(7, report.NeedsItemFixCount);
                Assert.Equal(6, report.RetryableCount);
                var message = report.MerchantMessage();
                // Permanent refusals are never promised a retry; retryable ones are.
                Assert.Contains("مش هيتنشر لوحده مهما اتحاول تانى", message);
                Assert.Contains("اللى هيتحاول نشره تانى مع التشغيل الجاى", message);
                // Five shown per group, the rest counted out loud, none silently cut.
                Assert.Contains("والباقي 2 صنف محتاج تعديل زيهم", message);
                Assert.Contains("والباقي 1 صنف هيتحاول نشره تانى زيهم", message);
                Assert.DoesNotContain("timeout", message);
            }
        }

        [Fact]
        public void Publish_Wait_Scales_With_The_Waiting_Items()
        {
            // The old fixed 30-second cap for the whole sequential sweep is
            // what a large import on a slow connection passes in normal
            // operation; the budget must grow with the number waiting, at
            // least one bounded POST (HttpClient's 100s) per item.
            Assert.True(LocalDataAdoption.PublishWaitSeconds(1) > 30);
            Assert.True(LocalDataAdoption.PublishWaitSeconds(300) >= 300 * 100);
            Assert.True(LocalDataAdoption.PublishWaitSeconds(300) >
                        LocalDataAdoption.PublishWaitSeconds(10));
        }

        [Fact]
        public void A_Slow_Publish_Is_Waited_Out_And_Never_Created_Twice()
        {
            Seed(LocalScope, sales: 0, pending: 0, products: 3);
            LocalDataAdoption.Adopt(Inspect());
            using (var cache = new RetailCatalogCache(Path.Combine(ShopScope, "products.db")))
            {
                var creates = 0;
                Func<RetailProduct, Task<string>> slowCreate = async p =>
                {
                    // Slow connection: each POST takes real time, so the
                    // sweep as a whole outlasts any small fixed cap. It
                    // must be waited out with the cache still open, not
                    // abandoned to keep creating behind a closed cache.
                    await Task.Delay(300).ConfigureAwait(false);
                    System.Threading.Interlocked.Increment(ref creates);
                    return "server-" + p.Name;
                };

                var report = LocalDataAdoption.PublishUnpublishedBlocking(cache, slowCreate);

                Assert.Equal(3, report.Published);
                Assert.Empty(report.Failures);
                Assert.Equal(3, creates);
                // Every created item was re-keyed in the same sweep: none
                // is left local- for a later launch to create again.
                Assert.Empty(LocalDataAdoption.UnpublishedProducts(cache));
                Assert.Equal(3, cache.Count());

                // The next launch's sweep creates nothing again.
                var again = LocalDataAdoption.PublishUnpublishedBlocking(cache, slowCreate);
                Assert.Equal(0, again.Published);
                Assert.Equal(3, creates);
            }
        }

        public void Dispose()
        {
            SqliteConnection.ClearAllPools();
            try { if (Directory.Exists(_root)) Directory.Delete(_root, true); } catch { }
        }
    }
}
