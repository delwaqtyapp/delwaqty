/// What the admin product editor sends to `admin_upsert_product`.
///
/// The stock quantity is the reason this file exists. `admin_upsert_product`
/// took `p_stock_quantity integer DEFAULT 0` and its UPDATE branch wrote
/// `stock_quantity = COALESCE(p_stock_quantity, 0)`, so a caller that sent
/// nothing zeroed the product's stock, and since 983 that zeroing is recorded
/// as a count adjustment: the ledger claims somebody counted, and nobody did.
///
/// The RPC is getting a nullable argument where NULL means "leave stock alone".
/// This is the client half: the editor sends a number only when the admin
/// actually changed the stock field, and sends nothing when they did not. That
/// closes the case the argument alone cannot, because the field is pre-filled
/// from the row: a product whose `stock_quantity` is NULL opens showing 0, and
/// before this a plain rename wrote that 0 back and wiped the column.
///
/// Ordering matters and is not optional: this is only correct once the server
/// accepts NULL for "leave alone". Against the old signature, sending nothing
/// falls back to the DEFAULT 0 and zeroes the stock, which is the very bug.
library;

/// The stock value to send, or null to leave the product's stock alone.
///
/// [stockText] is the raw text field; [originalStock] is the row's current
/// value; [isNew] is true for a product that does not exist yet, where the
/// field is the only source of truth and a blank box means zero.
int? adminProductStockToSend({
  required String stockText,
  required Object? originalStock,
  required bool isNew,
}) {
  final text = stockText.trim();
  if (isNew) return int.tryParse(text) ?? 0;
  // Compared against the text the field was pre-filled with, not against the
  // parsed number. A NULL stock pre-fills as an empty field, and treating an
  // untouched empty field as "0" is how a rename used to start tracking an
  // untracked product at zero (986 turns that write into an opening batch).
  final prefilled = originalStock?.toString() ?? '';
  if (text == prefilled) return null;
  return int.tryParse(text) ?? 0;
}

/// The map the editor hands to `AdminService.upsertProduct`.
///
/// The `stock_quantity` key is absent when the admin did not change it, which
/// is how "leave it alone" travels through a map-shaped API.
Map<String, dynamic> buildAdminProductPayload({
  required String merchantId,
  required String name,
  required double price,
  required bool isAvailable,
  required String stockText,
  required Object? originalStock,
  String? id,
  String? description,
  double? compareAtPrice,
  String? category,
  String? imageUrl,
}) {
  final stock = adminProductStockToSend(
    stockText: stockText,
    originalStock: originalStock,
    isNew: id == null,
  );
  return {
    if (id != null) 'id': id,
    'merchant_id': merchantId,
    'name': name,
    'description': description,
    'price': price,
    'compare_at_price': compareAtPrice,
    'category': category,
    'image_url': imageUrl,
    'is_available': isAvailable,
    if (stock != null) 'stock_quantity': stock,
  };
}
