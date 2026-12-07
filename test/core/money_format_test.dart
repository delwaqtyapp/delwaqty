import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/utils/money_format.dart';

/// The figures that are not money and may keep zero decimals. Keyed by the
/// file that holds them; every entry is the exact text of the line, so a line
/// that moves or changes shape comes back for review instead of being
/// grandfathered. The reason is on the entry.
const Map<String, List<String>> _permittedZeroDecimals = {
  // Percentages: a rate reads as a whole number, it is not a figure charged.
  'lib/features/driver/presentation/pages/driver_dashboard_page.dart': [
    'performance.acceptanceRate.toStringAsFixed(0)',
    'performance.cancellationRate.toStringAsFixed(0)',
  ],
  'lib/features/admin/member_management/presentation/pages/member_drawer.dart':
      [
        '(responseRate * 100).toStringAsFixed(0)',
        '(completionRate * 100).toStringAsFixed(0)',
        'commissionRate.toStringAsFixed(0)',
      ],
  'lib/features/admin/presentation/pages/admin_transaction_ledger_page.dart': [
    'item.commissionRate.toStringAsFixed(0)',
  ],
  'lib/features/_shared/order_payments/merchant_order_payments_sheet.dart': [
    "p.toStringAsFixed(0)}%",
  ],
  'lib/features/customer/restaurant/presentation/pages/restaurant_offers_page.dart':
      ["offer.discountValue.toStringAsFixed(0)}%"],
  'lib/features/provider/merchant/presentation/pages/merchant_offers_page.dart':
      ["offer.discountValue.toStringAsFixed(0)}%"],
  'lib/features/customer/restaurant/presentation/widgets/offer_banner_card.dart':
      ['percentageOff(offer.discountValue.toStringAsFixed(0))'],
  // A compass heading in degrees.
  'lib/features/admin/location_tracking/presentation/pages/admin_live_tracking_page.dart':
      ['d.heading!.toStringAsFixed(0)'],
  // The driver's distance and weight filters, in kilometres and kilograms.
  'lib/features/driver/presentation/pages/driver_delivery_hub_page.dart': [
    '_maxDistance.toStringAsFixed(0)',
    '_maxWeight.toStringAsFixed(0)',
  ],
  // The top-up screen's preset amounts are whole pounds by construction, and
  // they seed the field the customer types in.
  'lib/features/customer/wallet/presentation/pages/wallet_topup_page.dart': [
    'amount.toStringAsFixed(0)',
  ],
};

/// Every line in [sources] that formats a figure with zero decimals without
/// being on the permitted list, as `path:line: text`.
List<String> zeroDecimalOffenders(Map<String, String> sources) {
  final offenders = <String>[];
  sources.forEach((path, source) {
    final permitted = _permittedZeroDecimals[path] ?? const <String>[];
    final lines = source.split('\n');
    for (var i = 0; i < lines.length; i++) {
      if (!lines[i].contains('.toStringAsFixed(0)')) continue;
      if (permitted.any(lines[i].contains)) continue;
      offenders.add('$path:${i + 1}: ${lines[i].trim()}');
    }
  });
  return offenders;
}

Map<String, String> _libSources() {
  final sources = <String, String>{};
  for (final entity in Directory('lib').listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    sources[entity.path.replaceAll(r'\', '/')] = entity.readAsStringSync();
  }
  return sources;
}

void main() {
  group('formatMoney keeps the piastres the server charges', () {
    test('a figure with piastres keeps both of them', () {
      expect(formatMoney(12.5), '12.50');
      expect(formatMoney(33.4), '33.40');
      expect(formatMoney(240.5), '240.50');
      expect(formatMoney(7.5), '7.50');
      expect(formatMoney(0.01), '0.01');
      expect(formatMoney(1 / 3), '0.33');
    });

    test('a whole pound still shows its two decimals', () {
      expect(formatMoney(13), '13.00');
      expect(formatMoney(0), '0.00');
      expect(formatMoney(-0.0), '0.00');
      expect(formatMoney(1234567), '1234567.00');
    });

    test('a negative figure keeps its sign', () {
      expect(formatMoney(-2.5), '-2.50');
    });

    test('a missing figure never becomes a made-up zero', () {
      expect(formatMoney(null), '');
      expect(formatMoney(null, whenNull: '-'), '-');
      expect(formatMoney(double.nan), '');
      expect(formatMoney(double.infinity), '');
    });

    test('the currency picks the decimals', () {
      expect(moneyDecimalsByCurrency['EGP'], 2);
      expect(formatMoney(12.5, currency: 'egp'), '12.50');
      expect(formatMoney(12.5, currency: 'USD'), '12.50');
    });

    test('every rendered figure matches pounds and piastres', () {
      final shape = RegExp(r'^-?\d+\.\d{2}$');
      for (final value in <num>[
        0,
        1,
        7.5,
        12.5,
        33.4,
        240.5,
        0.001,
        99999.99,
      ]) {
        expect(shape.hasMatch(formatMoney(value)), isTrue, reason: '$value');
      }
    });

    // The measured case: a product at 12.50, two of them, plus a 7.50
    // delivery fee is charged as 32.50.
    test('the 32.50 cart reads its piastres on every line', () {
      const unitPrice = 12.5;
      const quantity = 2;
      const deliveryFee = 7.5;
      expect(formatMoney(unitPrice), '12.50');
      expect(formatMoney(unitPrice * quantity), '25.00');
      expect(formatMoney(deliveryFee), '7.50');
      expect(formatMoney(unitPrice * quantity + deliveryFee), '32.50');
    });
  });

  group('the zero-decimal guard', () {
    test('no figure in lib is formatted with zero decimals', () {
      expect(
        zeroDecimalOffenders(_libSources()),
        isEmpty,
        reason:
            'A money figure formatted with zero decimals charges more than '
            'the customer read. Use formatMoney from '
            'lib/core/utils/money_format.dart; if the figure is not money, '
            'add it to _permittedZeroDecimals with its reason.',
      );
    });

    test('a money figure with zero decimals is caught', () {
      expect(
        zeroDecimalOffenders({
          'lib/sample.dart': r"Text('${total.toStringAsFixed(0)} EGP')",
        }),
        isNotEmpty,
      );
      expect(
        zeroDecimalOffenders({
          'lib/sample.dart': r"Text('${total.toStringAsFixed(2)} EGP')",
        }),
        isEmpty,
      );
    });

    test('every permitted line still exists, so the list cannot rot', () {
      final sources = _libSources();
      _permittedZeroDecimals.forEach((path, snippets) {
        final source = sources[path];
        expect(source, isNotNull, reason: '$path is gone');
        for (final snippet in snippets) {
          expect(
            source!.contains(snippet),
            isTrue,
            reason: '$path no longer holds "$snippet"; drop the permission',
          );
        }
      });
    });
  });
}
