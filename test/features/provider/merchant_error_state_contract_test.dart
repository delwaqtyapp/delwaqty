import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// One failure, one shape, on every screen a merchant sees: the genie, the
/// heading, the mapped sentence and a retry. These screens each grew their own
/// version of it - a bare sentence, a sentence with a button, a heading that
/// repeated the app bar - so the same failure read as four different screens.
/// The guard is a source contract because the shape is a widget choice, not a
/// value a runtime test can catch on a page it cannot reach.
const Map<String, String> _failureScreens = {
  'lib/features/provider/merchant/presentation/pages/merchant_customers_page.dart':
      'ErrorState',
  'lib/features/provider/merchant/presentation/pages/merchant_direct_methods_page.dart':
      'ErrorState',
  'lib/features/provider/merchant/presentation/pages/merchant_wallet_page.dart':
      'ErrorState',
  'lib/features/provider/merchant/presentation/pages/merchant_storefront_page.dart':
      'AppEmptyState',
  'lib/features/provider/documents/presentation/pages/provider_documents_page.dart':
      'ErrorState',
  'lib/features/provider/services/presentation/pages/provider_services_page.dart':
      'AppEmptyState',
};

/// Pages whose failure sentence is a fixed string today; the mapped one comes
/// from the shared classifier so a timeout reads as a timeout.
const List<String> _mappedSentenceScreens = [
  'lib/features/provider/merchant/presentation/pages/merchant_storefront_page.dart',
  'lib/features/provider/documents/presentation/pages/provider_documents_page.dart',
  'lib/features/provider/services/presentation/pages/provider_services_page.dart',
];

void main() {
  test('every merchant failure screen draws the shared shape', () {
    for (final entry in _failureScreens.entries) {
      final source = File(entry.key).readAsStringSync();
      expect(source, contains(entry.value), reason: entry.key);
      expect(source, contains('GenieKind.error'), reason: entry.key);
      // The constructor call, not the bare name: the pages may name the
      // deprecated alias in a comment explaining why they stopped using it.
      expect(source, isNot(contains('PremiumEmptyState(')), reason: entry.key);
      expect(
        source,
        isNot(contains('premium_empty_state.dart')),
        reason: entry.key,
      );
    }
  });

  test('the failure sentence is the mapped one, not a fixed line', () {
    for (final path in _mappedSentenceScreens) {
      final source = File(path).readAsStringSync();
      expect(source, contains('appErrorText('), reason: path);
      expect(
        source,
        isNot(contains('message: l10n.failedToLoad')),
        reason: path,
      );
      expect(
        source,
        isNot(contains('message: l10n.errorLoading')),
        reason: path,
      );
    }
  });
}
