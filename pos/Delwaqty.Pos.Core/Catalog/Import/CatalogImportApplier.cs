using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;

namespace Delwaqty.Pos.Core.Catalog.Import
{
    /// <summary>Where the pictures are and where the shop keeps them.</summary>
    public sealed class CatalogImportApplyOptions
    {
        /// <summary>The folder next to the CSV that holds the pictures it names.</summary>
        public string ImageFolder;
        /// <summary>
        /// The shop's own images folder. The picture is copied here, which is what makes a
        /// product's picture work offline and what item 5 replaces with an upload.
        /// </summary>
        public string ImageDestination;
        /// <summary>Stamped on every row written; null means now.</summary>
        public DateTime? Now;
    }

    /// <summary>A row the validator passed and the applier refused, and why.</summary>
    public sealed class CatalogImportApplyRejection
    {
        public CatalogImportRow Row;
        /// <summary>The picture file name that was not on disk.</summary>
        public string File;
        public string ReasonText;
    }

    public sealed class CatalogImportApplyResult
    {
        public int Created;
        public int Updated;
        /// <summary>Rows the validator had already rejected, counted so one list has everything.</summary>
        public int AlreadyRejected;
        public List<CatalogImportApplyRejection> Rejected = new List<CatalogImportApplyRejection>();
        public string Error;
    }

    /// <summary>
    /// Writes a previewed plan into the shop's own catalogue, local first: a shop has to be
    /// able to set itself up on a PC with no network. Pushing the catalogue to the platform is
    /// a separate step and needs the merchant type (item 5 of the build order).
    ///
    /// Three rules are load-bearing here, and two of them are the contract's:
    ///
    /// 1. A blank cell never blanks a value. The row carries null for a cell the file left
    ///    empty, and this is where null means "keep what the shop has", field by field.
    ///
    /// 2. A rejected row never stops the good rows. The rows the validator rejected are
    ///    skipped, not fatal, and the plan's own counts already told the merchant about them.
    ///
    /// 3. A picture that is named but not on disk at the moment of apply rejects THAT row with
    ///    the file's name in the reason, rather than importing the product without its picture.
    ///    A product with a dangling picture is worse than a product that was not imported: the
    ///    merchant will not notice the first, and he will notice the second.
    /// </summary>
    public static class CatalogImportApplier
    {
        public static CatalogImportApplyResult Apply(CatalogImportPlan plan, RetailCatalogCache cache,
            CatalogImportApplyOptions options)
        {
            var result = new CatalogImportApplyResult();
            if (plan == null)
            {
                result.Error = CatalogImportMessages.FileEmpty;
                return result;
            }
            if (plan.FileError != null)
            {
                result.Error = plan.FileError;
                return result;
            }
            if (cache == null)
            {
                result.Error = CatalogImportMessages.NoCatalogue;
                return result;
            }

            var opts = options ?? new CatalogImportApplyOptions();
            var stamp = (opts.Now ?? DateTime.UtcNow).ToString("o", CultureInfo.InvariantCulture);
            var copied = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            result.AlreadyRejected = plan.RejectedCount;

            foreach (var row in plan.Rows)
            {
                if (row.State == CatalogImportState.Rejected) continue;

                if (row.Image != null)
                {
                    var source = FindImage(opts.ImageFolder, row.Image);
                    if (source == null)
                    {
                        result.Rejected.Add(new CatalogImportApplyRejection
                        {
                            Row = row,
                            File = row.Image,
                            ReasonText = CatalogImportMessages.Reason(CatalogImportReason.ImageNotFound, row.Image),
                        });
                        continue;
                    }
                    // One file, one copy: two rows may name the same picture, and the contract
                    // says each picture is handled once.
                    if (copied.Add(row.Image)) CopyImage(source, opts.ImageDestination, row.Image);
                }

                cache.Upsert(Compose(row, stamp));
                if (row.Existing == null) result.Created++;
                else result.Updated++;
            }
            return result;
        }

        /// <summary>
        /// The product to write: the shop's row, with every field the file actually filled
        /// replaced and every field it left blank kept as it was.
        /// </summary>
        private static RetailProduct Compose(CatalogImportRow row, string stamp)
        {
            var existing = row.Existing;
            var product = new RetailProduct
            {
                Id = existing != null && existing.Id != null ? existing.Id : "local-" + Guid.NewGuid().ToString("N"),
                Name = row.NameEn ?? (existing != null && existing.Name != null ? existing.Name : row.NameAr),
                NameAr = row.NameAr,
                Price = row.Price ?? (existing != null ? existing.Price : 0m),
                Stock = row.Stock ?? (existing != null ? existing.Stock : null),
                Unit = row.Unit ?? (existing != null ? existing.Unit : null),
                Barcode = row.Barcode ?? (existing != null ? existing.Barcode : null),
                Category = row.Category ?? (existing != null ? existing.Category : null),
                Image = row.Image ?? (existing != null ? existing.Image : null),
                ImageUrl = row.ImageUrl ?? (existing != null ? existing.ImageUrl : null),
                CompareAtPrice = row.CompareAtPrice ?? (existing != null ? existing.CompareAtPrice : null),
                Sku = row.Sku ?? (existing != null ? existing.Sku : null),
                Available = row.AvailableGiven
                    ? row.Available
                    : (existing != null ? existing.Available : true),
                ScientificName = row.ScientificName ?? (existing != null ? existing.ScientificName : null),
                Form = row.Form ?? (existing != null ? existing.Form : null),
                Concentration = row.Concentration ?? (existing != null ? existing.Concentration : null),
                PackSize = row.PackSize ?? (existing != null ? existing.PackSize : null),
                Prescription = row.Prescription ?? (existing != null ? existing.Prescription : null),
                UpdatedAt = stamp,
                // Recompute the search key rather than carry the old one: a rename that keeps
                // the old key leaves the product unfindable under the name it now has.
                SearchNorm = null,
            };
            return product;
        }

        /// <summary>
        /// Windows names files without case and a phone that copied them may not, so a name
        /// that does not match exactly is looked for without case before it is called missing.
        /// </summary>
        private static string FindImage(string folder, string name)
        {
            if (string.IsNullOrEmpty(folder) || string.IsNullOrEmpty(name)) return null;
            if (!Directory.Exists(folder)) return null;
            var direct = Path.Combine(folder, name);
            if (File.Exists(direct)) return direct;
            foreach (var candidate in Directory.GetFiles(folder))
            {
                if (string.Equals(Path.GetFileName(candidate), name, StringComparison.OrdinalIgnoreCase))
                    return candidate;
            }
            return null;
        }

        private static void CopyImage(string source, string destination, string name)
        {
            if (string.IsNullOrEmpty(destination)) return;
            try
            {
                Directory.CreateDirectory(destination);
                var target = Path.Combine(destination, name);
                if (!File.Exists(target)) File.Copy(source, target);
            }
            catch (IOException)
            {
                // The product still imports: a picture that could not be copied is worth
                // reporting, but it is not worth refusing a catalogue row the merchant
                // will otherwise have to type by hand.
            }
            catch (UnauthorizedAccessException)
            {
            }
        }
    }
}
