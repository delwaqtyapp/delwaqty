/// Deleting a product: the delete, then both caches that hold the product list.
///
/// The product list and the stock board are separate providers. A delete that
/// refreshes only the first leaves the stock screen showing a product that no
/// longer exists, so both refreshes live here, in one place with a test,
/// instead of as two lines a page can lose in a copy.
///
/// Neither refresh runs when the delete throws: nothing changed.
Future<void> deleteProductThenRefresh({
  required Future<void> Function() delete,
  required void Function() refreshProducts,
  required void Function() catalogChanged,
}) async {
  await delete();
  refreshProducts();
  catalogChanged();
}
