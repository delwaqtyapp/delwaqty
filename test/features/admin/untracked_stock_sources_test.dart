import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The three call sites that turned "no count given" into 0.
///
/// `products.stock_quantity` is nullable and NULL means untracked: always
/// sellable, never decremented. The parse rule itself is tested in
/// `test/core/utils/stock_input_test.dart` and the POS tile in
/// `test/features/provider/merchant/merchant_pos_untracked_stock_test.dart`.
/// These two have no widget seam that can reach the defect - the admin product
/// editor is private to a page that needs a live admin repository, and the
/// repository talks to Supabase - so they are pinned at the source, which is
/// where the `?? 0` lived.
String _read(String path) => File(path).readAsStringSync();

void main() {
  test('an admin edit that names no stock sends null, not zero', () {
    final source = _read('lib/data/repositories/admin_repository.dart');
    expect(source, contains("'p_stock_quantity': product['stock_quantity'],"));
    expect(
      source,
      isNot(contains("'p_stock_quantity': product['stock_quantity'] ?? 0")),
    );
  });

  test('the admin product dialog shows an untracked product as empty', () {
    final source = _read(
      'lib/features/admin/presentation/pages/admin_merchants_page.dart',
    );
    expect(source, contains("text: p?['stock_quantity']?.toString() ?? '',"));
    expect(source, isNot(contains("(p?['stock_quantity'] ?? 0).toString()")));
    // And it refuses a non-number instead of saving 0.
    expect(source, contains('isStockInputInvalid(_stockController.text)'));
  });

  test('the POS stops reading a missing count as zero', () {
    final source = _read(
      'lib/features/provider/merchant/presentation/pages/merchant_pos_page.dart',
    );
    expect(source, isNot(contains("int.tryParse(stockText) ?? 0")));
    expect(
      source,
      isNot(contains("(product['stock_quantity'] as num?)?.toInt() ?? 0")),
    );
    expect(
      source,
      isNot(contains("(match['stock_quantity'] as num?)?.toInt() ?? 0")),
    );
    // A quick-added product with no count is untracked, not zero.
    expect(source, contains('final stockCtrl = TextEditingController();'));
    // The cart's + stepper is the fourth read of the same pattern: a null
    // count must not stop it at one unit.
    expect(source, contains('if (stock == null || cur < stock) {'));
  });
}
