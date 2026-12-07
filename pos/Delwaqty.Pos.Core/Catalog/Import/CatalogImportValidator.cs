using System;
using System.Collections.Generic;
using System.Globalization;
using Delwaqty.Pos.Core.Sales;

namespace Delwaqty.Pos.Core.Catalog.Import
{
    /// <summary>
    /// Reads one file against one shop and says, row by row, what would happen: new, update,
    /// or rejected with a reason. Nothing is written here, which is what makes a preview
    /// possible at all.
    ///
    /// Two rules from the contract are load-bearing in this file and are not preferences:
    ///
    /// 1. A rejected row never stops the good rows. Every row is judged on its own and the
    ///    plan carries all of them, because the contract says a merchant fixes the file and
    ///    re-imports - and the second import updates what the first created, matching by
    ///    barcode. Stopping at the first bad row would mean one typo in 400 lines costs him
    ///    a second pass over the file he just fixed.
    ///
    /// 2. Where the contract is silent, the reading that makes the merchant's file simplest
    ///    wins over the reading that is easiest to parse. That is why an unknown extra column
    ///    is reported and ignored rather than rejected (a wholesaler's export has columns we
    ///    never heard of), why a row that stops short of the last column is blank-filled
    ///    rather than rejected, why Arabic-Indic digits and an Arabic decimal point are read
    ///    as numbers, and why a name matches its own alef and teh-marbuta variants. The one
    ///    place this rule does not apply is money: "1,200" is refused rather than guessed at.
    /// </summary>
    public static class CatalogImportValidator
    {
        /// <summary>The units the contract allows. Blank means a piece.</summary>
        public static readonly string[] Units = { "piece", "kg", "g", "litre", "pack" };

        public static CatalogImportPlan Validate(CatalogImportFile file, CatalogImportContext context)
        {
            var plan = new CatalogImportPlan();
            if (file == null)
            {
                plan.FileError = CatalogImportMessages.FileEmpty;
                return plan;
            }
            plan.IgnoredColumns.AddRange(file.IgnoredColumns);
            if (file.FileError != null)
            {
                plan.FileError = file.FileError;
                return plan;
            }

            var shop = context ?? new CatalogImportContext();
            var byBarcode = new Dictionary<string, RetailProduct>(StringComparer.Ordinal);
            var byName = new Dictionary<string, RetailProduct>(StringComparer.Ordinal);
            if (shop.Existing != null)
            {
                foreach (var product in shop.Existing)
                {
                    if (product == null) continue;
                    var barcode = CatalogImportText.CanonicalBarcode(product.Barcode);
                    if (barcode != null && !byBarcode.ContainsKey(barcode)) byBarcode[barcode] = product;
                    var key = CatalogImportText.NameKey(product.NameAr ?? product.Name);
                    if (key != null && !byName.ContainsKey(key)) byName[key] = product;
                }
            }

            // Which line claimed each barcode first. The first row carrying a barcode keeps
            // it even if that row is itself rejected for another reason: the alternative is a
            // duplicate reason that points at a line the merchant is about to fix, and then
            // the collision reappears on the next import.
            var firstLine = new Dictionary<string, int>(StringComparer.Ordinal);

            foreach (var record in file.Records)
            {
                var row = new CatalogImportRow { Line = record.Line };
                plan.Rows.Add(row);

                if (record.Cells.Count > file.Headers.Count)
                {
                    Reject(row, CatalogImportReason.TooManyFields,
                        record.Cells.Count.ToString(CultureInfo.InvariantCulture) + "/" +
                        file.Headers.Count.ToString(CultureInfo.InvariantCulture));
                    continue;
                }

                row.Barcode = CatalogImportText.CanonicalBarcode(file.Cell(record, "barcode"));
                row.NameAr = CatalogImportText.Trim(file.Cell(record, "name_ar"));
                row.NameEn = CatalogImportText.Trim(file.Cell(record, "name_en"));
                row.Category = CatalogImportText.Trim(file.Cell(record, "category"));
                row.Sku = CatalogImportText.Trim(file.Cell(record, "sku"));
                row.Image = CatalogImportText.Trim(file.Cell(record, "image"));
                row.ImageUrl = CatalogImportText.Trim(file.Cell(record, "image_url"));
                row.ScientificName = CatalogImportText.Trim(file.Cell(record, "scientific_name"));
                row.Form = CatalogImportText.Trim(file.Cell(record, "form"));
                row.Concentration = CatalogImportText.Trim(file.Cell(record, "concentration"));
                row.PackSize = CatalogImportText.Trim(file.Cell(record, "pack_size"));

                if (row.Barcode != null)
                {
                    int earlier;
                    if (firstLine.TryGetValue(row.Barcode, out earlier))
                    {
                        Reject(row, CatalogImportReason.DuplicateBarcodeInFile,
                            earlier.ToString(CultureInfo.InvariantCulture));
                        continue;
                    }
                    firstLine[row.Barcode] = record.Line;
                }

                if (row.NameAr == null)
                {
                    Reject(row, CatalogImportReason.MissingNameAr, null);
                    continue;
                }

                row.Existing = Find(byBarcode, byName, row.Barcode, row.NameAr);

                // Price. Required on a new product - a product that imports at zero is sold
                // at zero - and optional on an existing one, where a blank cell leaves the
                // price the shop set alone.
                var priceText = CatalogImportText.Trim(file.Cell(record, "price"));
                if (priceText == null)
                {
                    if (row.Existing == null)
                    {
                        Reject(row, CatalogImportReason.PriceRequired, null);
                        continue;
                    }
                }
                else
                {
                    decimal price;
                    if (!CatalogImportText.TryDecimal(priceText, out price))
                    {
                        Reject(row, CatalogImportReason.PriceNotANumber, priceText);
                        continue;
                    }
                    if (price < 0m)
                    {
                        Reject(row, CatalogImportReason.PriceNegative, CatalogImportText.Number(price));
                        continue;
                    }
                    row.Price = price;
                }

                var unitText = CatalogImportText.Trim(file.Cell(record, "unit"));
                if (unitText != null)
                {
                    var unit = unitText.ToLowerInvariant();
                    if (Array.IndexOf(Units, unit) < 0)
                    {
                        Reject(row, CatalogImportReason.UnknownUnit, unitText);
                        continue;
                    }
                    row.Unit = unit;
                }

                var stockText = CatalogImportText.Trim(file.Cell(record, "stock"));
                if (stockText != null)
                {
                    decimal stock;
                    if (!CatalogImportText.TryDecimal(stockText, out stock))
                    {
                        Reject(row, CatalogImportReason.StockNotANumber, stockText);
                        continue;
                    }
                    if (stock < 0m)
                    {
                        Reject(row, CatalogImportReason.StockNegative, CatalogImportText.Number(stock));
                        continue;
                    }
                    // The contract allows a fractional quantity only for kg and g. A half of
                    // a piece is not rounded away silently: the shop counted that number.
                    if (stock != decimal.Truncate(stock) && !SaleLine.IsWeightUnit(row.Unit))
                    {
                        Reject(row, CatalogImportReason.StockFractionalForCount, CatalogImportText.Number(stock));
                        continue;
                    }
                    row.Stock = stock;
                }

                var compareText = CatalogImportText.Trim(file.Cell(record, "compare_at_price"));
                if (compareText != null)
                {
                    decimal compareAt;
                    if (!CatalogImportText.TryDecimal(compareText, out compareAt))
                    {
                        Reject(row, CatalogImportReason.CompareAtPriceNotANumber, compareText);
                        continue;
                    }
                    if (compareAt < 0m)
                    {
                        Reject(row, CatalogImportReason.CompareAtPriceNegative, CatalogImportText.Number(compareAt));
                        continue;
                    }
                    row.CompareAtPrice = compareAt;
                }

                var availableText = CatalogImportText.Trim(file.Cell(record, "available"));
                if (availableText != null)
                {
                    bool available;
                    if (!CatalogImportText.TryFlag(availableText, out available))
                    {
                        Reject(row, CatalogImportReason.AvailableNotAFlag, availableText);
                        continue;
                    }
                    row.Available = available;
                    row.AvailableGiven = true;
                }

                var prescriptionText = CatalogImportText.Trim(file.Cell(record, "prescription"));
                if (prescriptionText != null)
                {
                    bool prescription;
                    if (!CatalogImportText.TryFlag(prescriptionText, out prescription))
                    {
                        Reject(row, CatalogImportReason.PrescriptionNotAFlag, prescriptionText);
                        continue;
                    }
                    row.Prescription = prescription;
                }

                if (row.Barcode != null && shop.BarcodesOtherShops != null && shop.BarcodesOtherShops.Contains(row.Barcode))
                {
                    Reject(row, CatalogImportReason.BarcodeOtherShop, null);
                    continue;
                }

                // A picture named but not in the folder is a rejection, not a fallback: a
                // product that quietly loses its picture is the kind of thing nobody notices
                // until a customer is looking at a blank card.
                if (row.Image != null)
                {
                    var names = shop.ImageFileNames;
                    if (names == null || !names.Contains(row.Image))
                    {
                        Reject(row, CatalogImportReason.ImageNotFound, row.Image);
                        continue;
                    }
                }

                row.State = row.Existing == null ? CatalogImportState.New : CatalogImportState.Update;
            }
            return plan;
        }

        /// <summary>
        /// The contract's matching rule: the barcode, or the name when there is no barcode.
        /// A row that carries a barcode is never matched by name - a shop that puts the same
        /// product on the shelf with a new barcode means a new item, not a rename.
        /// </summary>
        private static RetailProduct Find(Dictionary<string, RetailProduct> byBarcode,
            Dictionary<string, RetailProduct> byName, string barcode, string nameAr)
        {
            RetailProduct product;
            if (barcode != null) return byBarcode.TryGetValue(barcode, out product) ? product : null;
            var key = CatalogImportText.NameKey(nameAr);
            if (key != null && byName.TryGetValue(key, out product)) return product;
            return null;
        }

        private static void Reject(CatalogImportRow row, CatalogImportReason reason, string detail)
        {
            row.State = CatalogImportState.Rejected;
            row.Reason = reason;
            row.ReasonDetail = detail;
        }
    }
}
