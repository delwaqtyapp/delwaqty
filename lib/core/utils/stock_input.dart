/// Reading a stock field the way the database means it.
///
/// `products.stock_quantity` is nullable and NULL means untracked: always
/// sellable, never decremented. So an empty field is not a zero - it is "no
/// count given", which on a new product opens it untracked and on an edit
/// leaves the row's own count alone. A field that holds something that is not
/// a whole number is a mistake to refuse, never to save as 0.
library;

/// The count in [text], or null when the field says nothing about stock.
int? parseStockInput(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  return int.tryParse(trimmed);
}

/// True when [text] holds something that is neither empty nor a whole number.
bool isStockInputInvalid(String text) {
  final trimmed = text.trim();
  return trimmed.isNotEmpty && int.tryParse(trimmed) == null;
}
