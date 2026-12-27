import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// One failure, one shape, on every screen a merchant sees: the genie, the
/// heading, the mapped sentence and a retry. These screens each grew their own
/// version of it, so the same failure read as four different screens. The
/// guard is a source contract because the shape is a widget choice, not a
/// value a runtime test can catch on a page it cannot reach.
const Map<String, String> _failureScreens = {
  'lib/features/provider/merchant/presentation/pages/merchant_customers_page.dart':
      'ErrorState(',
  'lib/features/provider/merchant/presentation/pages/merchant_direct_methods_page.dart':
      'ErrorState(',
  'lib/features/provider/merchant/presentation/pages/merchant_wallet_page.dart':
      'ErrorState(',
  'lib/features/provider/merchant/presentation/pages/merchant_storefront_page.dart':
      'AppEmptyState(',
  'lib/features/provider/documents/presentation/pages/provider_documents_page.dart':
      'ErrorState(',
  'lib/features/provider/services/presentation/pages/provider_services_page.dart':
      'AppEmptyState(',
};

/// The read failure must use the page's domain-aware mapper in the actual
/// error widget message. The three direct/point-of-sale screens have their
/// own mappers; they are not covered by the general appErrorText check.
const Map<String, String> _mappedFailureMappers = {
  'lib/features/provider/merchant/presentation/pages/merchant_storefront_page.dart':
      'appErrorText',
  'lib/features/provider/documents/presentation/pages/provider_documents_page.dart':
      'appErrorText',
  'lib/features/provider/services/presentation/pages/provider_services_page.dart':
      'appErrorText',
  'lib/features/provider/merchant/presentation/pages/merchant_customers_page.dart':
      'posCustomerErrorText',
  'lib/features/provider/merchant/presentation/pages/merchant_direct_methods_page.dart':
      'directErrorText',
  'lib/features/provider/merchant/presentation/pages/merchant_wallet_page.dart':
      'directErrorText',
};

bool _hasMappedFailureMessage(
  String source, {
  required String widgetCall,
  required String mapper,
}) {
  final pattern = RegExp(
    '${RegExp.escape(widgetCall)}[\\s\\S]{0,300}?'
    r'art:\s*GenieKind\.error,[\s\S]{0,300}?'
    'message:\\s*${RegExp.escape(mapper)}\\(',
  );
  return pattern.hasMatch(source);
}

void main() {
  test('every merchant failure screen draws the shared shape', () {
    for (final entry in _failureScreens.entries) {
      final source = File(entry.key).readAsStringSync();
      // Match constructor calls and named arguments, not bare tokens that a
      // comment about an old implementation could satisfy.
      expect(source, contains(entry.value), reason: entry.key);
      expect(source, contains('art: GenieKind.error'), reason: entry.key);
      expect(source, isNot(contains('PremiumEmptyState(')), reason: entry.key);
      expect(
        source,
        isNot(contains('premium_empty_state.dart')),
        reason: entry.key,
      );
    }
  });

  test('every merchant failure message uses its domain-aware mapper', () {
    expect(
      _mappedFailureMappers.keys.toSet(),
      equals(_failureScreens.keys.toSet()),
      reason: 'each failure screen must have a mapped-message assertion',
    );
    for (final entry in _mappedFailureMappers.entries) {
      final source = File(entry.key).readAsStringSync();
      expect(
        _hasMappedFailureMessage(
          source,
          widgetCall: _failureScreens[entry.key]!,
          mapper: entry.value,
        ),
        isTrue,
        reason: '${entry.key} must use ${entry.value} in its error widget',
      );
    }
  });
}
