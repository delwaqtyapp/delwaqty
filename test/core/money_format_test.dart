import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/utils/money_format.dart';

/// The figures that are not money and may keep fewer decimals than a currency
/// has, or be truncated. Keyed by the file that holds them; every entry is the
/// exact text of the line, so a line that moves or changes shape comes back for
/// review instead of being grandfathered. The reason is on the entry.
const Map<String, List<String>> _permittedFewerDecimals = {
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
  // The top-up screen's preset amounts seed and read back the field the
  // customer types in. The chip that shows them goes through formatMoney.
  'lib/features/customer/wallet/presentation/pages/wallet_topup_page.dart': [
    '_amountController.text == amount.toStringAsFixed(0)',
    '_amountController.text = amount.toStringAsFixed(0)',
  ],
  // Money arithmetic, not display: it rounds a value to whole piastres before
  // it is summed. What a person reads still goes through formatMoney.
  'lib/core/units/selling_units.dart': ['(value * 100).round() / 100'],
};

/// Formats that show a figure with fewer decimals than its currency has, or cut
/// its fraction off.
final RegExp _fewerDecimalsOrTruncated = RegExp(
  r'toStringAsFixed\((?:0|1)\)|\.round\(\)|\.truncate\(\)|~/',
);

/// What makes a figure money rather than a count, a rate or a distance.
final RegExp _currencyInContext = RegExp(
  r'currencySymbol|amountWithCurrency|formatMoney\(|ج\.م|جنيه|EGP',
);

/// How many lines each way a currency marker still counts as the same figure.
/// Money expressions wrap across two or three lines, so two each way covers
/// them. An expression split further apart than that can slip past, and so can
/// a figure built with `toInt`, `floor` or `ceil`: this guard is a floor under
/// the rule, not a proof of it.
const int _contextLines = 2;

/// Every line in [sources] that formats money with fewer decimals than its
/// currency has, or truncates it, without being on the permitted list, as
/// `path:line: text`.
///
/// `toStringAsFixed(0)` is refused wherever it appears, because that is the
/// format every screen used for money before this helper existed. The other
/// forms are refused where a currency marker sits within [_contextLines] lines,
/// so a `.round()` working out a page count is left alone while
/// `'${total.round()} EGP'` is not.
List<String> moneyFormatOffenders(Map<String, String> sources) {
  final offenders = <String>[];
  sources.forEach((path, source) {
    final permitted = _permittedFewerDecimals[path] ?? const <String>[];
    final lines = source.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (!_fewerDecimalsOrTruncated.hasMatch(line)) continue;
      final from = i - _contextLines < 0 ? 0 : i - _contextLines;
      final to = i + _contextLines + 1 > lines.length
          ? lines.length
          : i + _contextLines + 1;
      final money =
          line.contains('.toStringAsFixed(0)') ||
          _currencyInContext.hasMatch(lines.sublist(from, to).join('\n'));
      if (!money) continue;
      if (permitted.any(line.contains)) continue;
      offenders.add('$path:${i + 1}: ${line.trim()}');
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

    test('a half piastre rounds away from zero, never under the server', () {
      // The double nearest 1.005 is a hair under it, so toStringAsFixed gives
      // 1.00 and the customer reads one piastre less than he is charged. That
      // is the shape of #1054's total-changed dialog.
      expect(formatMoney(1.005), '1.01');
      expect(formatMoney(2.675), '2.68');
      expect(formatMoney(0.125), '0.13');
      expect(formatMoney(0.005), '0.01');
      expect(formatMoney(9.999), '10.00');
      expect(formatMoney(-1.005), '-1.01');
    });

    test('a hair under a half still rounds down', () {
      expect(formatMoney(1.0049), '1.00');
      expect(formatMoney(0.0049), '0.00');
      expect(formatMoney(-0.0049), '0.00');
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

  group('the fewer-decimals guard', () {
    test(
      'no money figure in lib is formatted with fewer decimals, or cut off',
      () {
        expect(
          moneyFormatOffenders(_libSources()),
          isEmpty,
          reason:
              'A money figure with fewer decimals than its currency has reads '
              'less than the server charges. Use formatMoney from '
              'lib/core/utils/money_format.dart; if the figure is not money, '
              'add it to _permittedFewerDecimals with its reason.',
        );
      },
    );

    test('every way of dropping a money fraction is caught', () {
      for (final source in <String>[
        r"Text('${total.toStringAsFixed(0)} ${l10n.currencySymbol}')",
        r"Text('${total.toStringAsFixed(1)} ${l10n.currencySymbol}')",
        r"Text('${total.round()} ${l10n.currencySymbol}')",
        r"Text('${total.truncate()} ${l10n.currencySymbol}')",
        r"Text('${total ~/ 100} ${l10n.currencySymbol}')",
      ]) {
        expect(
          moneyFormatOffenders({'lib/sample.dart': source}),
          isNotEmpty,
          reason: source,
        );
      }
    });

    test('a figure with its decimals, and arithmetic that is not display, are '
        'left alone', () {
      expect(
        moneyFormatOffenders({
          'lib/sample.dart': r"Text('${total.toStringAsFixed(2)} EGP')",
        }),
        isEmpty,
      );
      expect(
        moneyFormatOffenders({
          'lib/sample.dart': 'final pages = (count / 20).ceil();',
        }),
        isEmpty,
      );
      expect(
        moneyFormatOffenders({
          'lib/sample.dart': r"Text('${p.toStringAsFixed(1)}%')",
        }),
        isEmpty,
        reason: 'a percentage away from any currency marker is not money',
      );
    });

    test('every permitted line still exists, so the list cannot rot', () {
      final sources = _libSources();
      _permittedFewerDecimals.forEach((path, snippets) {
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
