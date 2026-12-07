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

/// The precision `products.stock_quantity` enforces once it is `numeric(12,3)`:
/// nine integer digits and three decimals.
const int kStockScale = 3;
const int kStockIntegerDigits = 9;

/// Why [stockText] cannot be saved, or null when it can.
///
/// The column is `numeric(12,3)`, so a fractional quantity is legitimate and
/// rejecting every non-integer would be wrong the moment the merchant lane
/// sells by weight. What it cannot take is more precision than the column keeps,
/// a value too large for its nine integer digits, or text that is not a number.
/// Blank is valid: zero on a new product, "unchanged" on an existing one.
String? adminProductStockError(String stockText) {
  final text = stockText.trim();
  if (text.isEmpty) return null;
  if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(text)) return 'not_a_number';
  final dot = text.indexOf('.');
  if (dot >= 0 && text.length - dot - 1 > kStockScale) return 'too_precise';
  final digits = dot >= 0 ? text.substring(0, dot) : text;
  final significant = digits.replaceFirst(RegExp(r'^0+'), '');
  if (significant.length > kStockIntegerDigits) return 'too_large';
  return null;
}

num _parseStock(String text) {
  final value = num.parse(text);
  return value % 1 == 0 ? value.toInt() : value;
}

/// True when the box still holds the value it was pre-filled with.
///
/// Nothing about stock will be sent in that case, so there is nothing to
/// validate: an edit form must be able to save a value it loaded itself, even a
/// legacy one the current rule would refuse if the admin retyped it.
bool adminProductStockUnchanged({
  required String stockText,
  required Object? originalStock,
  required bool isNew,
}) {
  if (isNew) return false;
  return stockText.trim() == (originalStock?.toString() ?? '');
}

/// The stock value to send, or null to leave the product's stock alone.
///
/// [stockText] is the raw text field; [originalStock] is the row's current
/// value; [isNew] is true for a product that does not exist yet, where the
/// field is the only source of truth and a blank box means zero.
///
/// Text [adminProductStockError] refuses returns null rather than a number: the
/// editor refuses to close on it, so this is the defensive path, and leaving the
/// stock alone is the least destructive thing to do when the value is unusable.
num? adminProductStockToSend({
  required String stockText,
  required Object? originalStock,
  required bool isNew,
}) {
  final text = stockText.trim();
  final usable = adminProductStockError(text) == null;
  if (isNew) return usable && text.isNotEmpty ? _parseStock(text) : 0;
  // Compared against the text the field was pre-filled with, not against the
  // parsed number. A NULL stock pre-fills as an empty field, and treating an
  // untouched empty field as "0" is how a rename used to start tracking an
  // untracked product at zero (986 turns that write into an opening batch).
  final prefilled = originalStock?.toString() ?? '';
  if (text == prefilled) return null;
  if (!usable) return null;
  return text.isEmpty ? 0 : _parseStock(text);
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
