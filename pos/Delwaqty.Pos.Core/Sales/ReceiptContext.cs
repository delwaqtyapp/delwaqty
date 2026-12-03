using System;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>
    /// Fills the receipt's context from what the till already knows: the cached
    /// receipt profile (shop details, logo, owner name, the till's own name) and who
    /// is signed in. One place, so the sale screen and any later reprint print the
    /// same paper.
    /// </summary>
    public static class ReceiptContext
    {
        /// <param name="ctx">The context being built for this sale.</param>
        /// <param name="profile">The cached profile, or null when none was fetched yet.</param>
        /// <param name="isOwner">True when the owner session is ringing the sale.</param>
        /// <param name="staffName">The staff member's name; ignored for an owner sale.</param>
        /// <param name="staffRole">branch_manager / cashier / kitchen; ignored for an owner sale.</param>
        public static void Fill(ReceiptBuilder.Context ctx, ReceiptProfile profile,
                                bool isOwner, string staffName, string staffRole)
        {
            if (ctx == null) return;
            if (profile != null)
            {
                if (!string.IsNullOrWhiteSpace(profile.StoreName)) ctx.StoreName = profile.StoreName;
                if (!string.IsNullOrWhiteSpace(profile.StorePhone)) ctx.StorePhone = profile.StorePhone;
                if (!string.IsNullOrWhiteSpace(profile.StoreAddress)) ctx.StoreAddress = profile.StoreAddress;
                if (!string.IsNullOrWhiteSpace(profile.DeviceName)) ctx.DeviceName = profile.DeviceName;
            }

            // The owner is named by the shop record; a staff sale is named by whoever
            // signed in. Nothing here guesses a name it does not have.
            ctx.SellerTitle = SellerLabel.TitleFor(isOwner, staffRole);
            ctx.SellerName = isOwner ? (profile == null ? null : profile.OwnerName) : staffName;
        }
    }
}
