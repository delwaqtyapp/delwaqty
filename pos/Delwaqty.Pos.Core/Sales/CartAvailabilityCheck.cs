using System;
using System.Collections.Generic;
using Delwaqty.Pos.Core.Catalog;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>
    /// The cart is a snapshot: a line copies the product id, name and price
    /// when it is rung, and nothing re-reads the product after that. A
    /// catalogue import (or a sync pull) can mark a product unavailable
    /// while its line is already sitting in an open cart; search hides the
    /// product from then on, but the snapshot line stayed payable and the
    /// sale committed. <see cref="RetailProduct.Available"/> carries no
    /// reason, so "unavailable" cannot be told apart from a regulatory or
    /// licence withdrawal — the open cart gets no exception.
    ///
    /// This check re-reads every cart line's product at pay time and names
    /// the lines whose product this till may no longer put on a sale line
    /// (<see cref="RetailProduct.SellableAtThisTill"/>). Quick lines carry
    /// no product id and are exempt: there is no catalogue row to re-read.
    /// A line whose product id no longer resolves is blocked too: a full
    /// pull leaves unavailable products out of the server list and the
    /// cached row is deleted, and a hard delete arrives as a tombstone —
    /// so "row gone" is exactly how a withdrawal can reach an open cart.
    /// A stranded line is recoverable (remove it, re-ring); a committed
    /// sale of a withdrawn product is not.
    /// </summary>
    public static class CartAvailabilityCheck
    {
        /// <summary>
        /// The cart lines that must not be sold now, in cart order.
        /// <paramref name="byId"/> re-reads the current catalogue row for a
        /// product id (RetailCatalogCache.ById at the till); it is called
        /// once per distinct product id.
        /// </summary>
        public static List<SaleLine> BlockedLines(
            IEnumerable<SaleLine> lines, Func<string, RetailProduct> byId)
        {
            if (lines == null) throw new ArgumentNullException("lines");
            if (byId == null) throw new ArgumentNullException("byId");
            var blocked = new List<SaleLine>();
            var seen = new Dictionary<string, RetailProduct>();
            foreach (var line in lines)
            {
                if (line == null || string.IsNullOrEmpty(line.ProductId)) continue;
                RetailProduct product;
                if (!seen.TryGetValue(line.ProductId, out product))
                {
                    product = byId(line.ProductId);
                    seen[line.ProductId] = product;
                }
                if (product == null || !product.SellableAtThisTill)
                    blocked.Add(line);
            }
            return blocked;
        }

        /// <summary>
        /// The Arabic refusal shown at the till, naming every blocked line
        /// so the cashier can take exactly those lines off the cart. The
        /// cart itself is left untouched by the refusal.
        /// </summary>
        public static string RefusalMessage(IReadOnlyList<SaleLine> blocked)
        {
            if (blocked == null) throw new ArgumentNullException("blocked");
            var names = new List<string>();
            foreach (var line in blocked)
                if (line != null && !string.IsNullOrWhiteSpace(line.Name))
                    names.Add(line.Name.Trim());
            return "لا يمكن إتمام البيع: الأصناف التالية لم تعد متاحة للبيع على هذا الكاشير: "
                + string.Join("، ", names)
                + ". احذفها من الفاتورة ثم حاول مرة أخرى — الفاتورة كما هي ولم يُسجَّل أي بيع.";
        }
    }
}
