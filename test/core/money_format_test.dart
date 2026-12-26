import 'dart:io';
import 'dart:math';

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
      ['percentageOff(offer.discountValue.toStringAsFixed(0))'],
  'lib/features/provider/merchant/presentation/pages/merchant_offers_page.dart':
      ['percentageOff(offer.discountValue.toStringAsFixed(0))'],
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
  // An average star rating, not a figure charged: one decimal, shown next to
  // the stars and never billed.
  'lib/features/customer/home_services/data/datasources/supabase_service_review_data_source.dart':
      ['double.parse((sum / total).toStringAsFixed(1))'],
};

/// Formats that show a figure with fewer decimals than its currency has, or cut
/// its fraction off.
final RegExp _fewerDecimalsOrTruncated = RegExp(
  r'toStringAsFixed\((?:0|1)\)|\.round\(\)|\.truncate\(\)|~/',
);

/// Rounding a number by printing it and parsing it back: the same under-round on
/// an exact half as the forms above, whichever number of decimals it asks for.
/// A figure that is not money and does this is on the permitted list with its
/// reason.
final RegExp _printedAndParsed = RegExp(r'\.parse\([^;]*toStringAsFixed\(');

/// What makes a figure money rather than a count, a rate or a distance. A
/// declaration that names its currency counts: `roundEgp`, `fixedPriceEgp` and
/// `unitPriceEgp` carry the marker in their own names, so a money helper cannot
/// stay outside the window by keeping its currency in its name and its
/// arithmetic on its own line.
final RegExp _currencyInContext = RegExp(
  r'currencySymbol|amountWithCurrency|formatMoney\(|ج\.م|جنيه|EGP|Egp',
);

/// How many lines each way a currency marker still counts as the same figure.
/// Money expressions wrap across two or three lines, so two each way covers
/// them. An expression split further apart than that can slip past, and so can
/// a figure built with `toInt`, `floor` or `ceil`: this guard is a floor under
/// the rule, not a proof of it.
const int _contextLines = 2;

/// The server's `round(x, 2)`. ORACLE: it never calls the code under test -
/// it is written from the rule, so a wrong `roundMoney` cannot agree with a
/// wrong oracle. Halves away from zero on the exact decimal, and the exact
/// decimal the app holds is the one its double prints as. The first dropped
/// digit decides: a tail starting 5 is at or above half, one starting 4 is
/// below, so the shortcut below is the rule and not an approximation of it.
double _serverRound2(num value) {
  final String text = value.toString();
  if (text.contains('e') || text.contains('E')) {
    return double.parse(value.toStringAsFixed(2));
  }
  final bool negative = text.startsWith('-');
  final String unsigned = negative ? text.substring(1) : text;
  final List<String> parts = unsigned.split('.');
  final String fraction = parts.length > 1 ? parts[1] : '';
  final String piastres = fraction.padRight(2, '0').substring(0, 2);
  final String dropped = fraction.length > 2 ? fraction.substring(2) : '';
  var minor = int.parse(parts[0] + piastres);
  if (dropped.isNotEmpty && dropped.codeUnitAt(0) >= 0x35) minor += 1;
  final double rounded = minor / 100;
  return negative && minor != 0 ? -rounded : rounded;
}

/// What a permitted entry and a line are compared as: the expression, not the
/// layout. Whitespace is dropped and a trailing comma before the closing paren
/// is ignored, so the same call matches whether it sits on one line or is
/// wrapped across three by the formatter. A permit that only matched one
/// formatting would switch itself off the first time somebody ran `dart
/// format`, which is the same rot the list test exists to prevent.
String _normalised(String text) =>
    text.replaceAll(RegExp(r'\s+'), '').replaceAll(RegExp(r',\)'), ')');

/// Every line in [sources] that formats money with fewer decimals than its
/// currency has, or truncates it, without being on the permitted list, as
/// `path:line: text`.
///
/// `toStringAsFixed(0)` and a print-then-parse round trip are refused wherever
/// they appear, because that is the shape every screen used for money before
/// this helper existed. The other forms are refused where a currency marker
/// sits within [_contextLines] lines, so a `.round()` working out a page count
/// is left alone while `'${total.round()} EGP'` is not. Comment lines are
/// skipped: the guard reads code, and the docstrings that explain the old form
/// are allowed to name it.
List<String> moneyFormatOffenders(Map<String, String> sources) {
  final offenders = <String>[];
  sources.forEach((path, source) {
    final permitted = _permittedFewerDecimals[path] ?? const <String>[];
    final lines = source.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.trimLeft().startsWith('//')) continue;
      final printedAndParsed = _printedAndParsed.hasMatch(line);
      if (!printedAndParsed && !_fewerDecimalsOrTruncated.hasMatch(line)) {
        continue;
      }
      final from = i - _contextLines < 0 ? 0 : i - _contextLines;
      final to = i + _contextLines + 1 > lines.length
          ? lines.length
          : i + _contextLines + 1;
      final money =
          line.contains('.toStringAsFixed(0)') ||
          printedAndParsed ||
          _currencyInContext.hasMatch(lines.sublist(from, to).join('\n'));
      if (!money) continue;
      // Compare against the whole window, normalised, so a permitted call that
      // wraps across lines still matches the same entry as a call on one line.
      final window = _normalised(lines.sublist(from, to).join('\n'));
      if (permitted.any((snippet) => window.contains(_normalised(snippet)))) {
        continue;
      }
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

    test('a whole pound prints as a whole number', () {
      // The merchant's rule, in his words: an invoice with no piastres in it
      // prints the figure whole. No decimal point, no trailing zeros.
      expect(formatMoney(13), '13');
      expect(formatMoney(12.00), '12');
      expect(formatMoney(0), '0');
      expect(formatMoney(-0.0), '0');
      expect(formatMoney(1234567), '1234567');
    });

    test('a pound with any fraction keeps two decimals, never one', () {
      // The other side of the same rule: a figure that has a fraction shows
      // the fraction at full decimals, so 1.50 never reads as 1.5.
      expect(formatMoney(1.5), '1.50');
      expect(formatMoney(12.05), '12.05');
      expect(formatMoney(0.5), '0.50');
      expect(formatMoney(-2.5), '-2.50');
      expect(formatMoney(1250.5), '1250.50');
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
      expect(formatMoney(9.999), '10');
      expect(formatMoney(-1.005), '-1.01');
    });

    test('a hair under a half still rounds down', () {
      expect(formatMoney(1.0049), '1');
      expect(formatMoney(0.0049), '0');
      expect(formatMoney(-0.0049), '0');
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

    test('every rendered figure is whole or carries exactly two decimals', () {
      // The shape the merchant asked for: a whole amount has no decimal point
      // at all, and an amount with a fraction carries two decimals, never one.
      final shape = RegExp(r'^-?\d+(\.\d{2})?$');
      const whole = <num>[0, 1, 12.00, 1234567];
      const fractional = <num>[7.5, 12.5, 33.4, 240.5, 99999.99];
      for (final value in <num>[...whole, ...fractional]) {
        expect(shape.hasMatch(formatMoney(value)), isTrue, reason: '$value');
      }
      for (final value in whole) {
        expect(formatMoney(value).contains('.'), isFalse, reason: '$value');
      }
      for (final value in fractional) {
        expect(formatMoney(value).contains('.'), isTrue, reason: '$value');
      }
    });

    // The measured case: a product at 12.50, two of them, plus a 7.50
    // delivery fee is charged as 32.50.
    test('the 32.50 cart reads its piastres on every line', () {
      const unitPrice = 12.5;
      const quantity = 2;
      const deliveryFee = 7.5;
      expect(formatMoney(unitPrice), '12.50');
      expect(formatMoney(unitPrice * quantity), '25');
      expect(formatMoney(deliveryFee), '7.50');
      expect(formatMoney(unitPrice * quantity + deliveryFee), '32.50');
    });
  });

  group('roundMoney applies the same half rule to the value', () {
    // The oracle is the server's: Postgres rounds `numeric` with round(x, 2),
    // halves away from zero on the exact decimal, and the exact decimal the app
    // holds is the one its double prints as. Every value below is one that
    // `(value * 100).round() / 100` got wrong - it multiplies the binary double
    // first, and 1.005 * 100 is 100.49999999999999.
    test('the halves the server rounds up are rounded up here', () {
      expect(roundMoney(1.005), 1.01);
      expect(roundMoney(0.145), 0.15);
      expect(roundMoney(9.995), 10);
      expect(roundMoney(2.675), 2.68);
      expect(roundMoney(0.005), 0.01);
      expect(roundMoney(1.015), 1.02);
      expect(roundMoney(-1.005), -1.01);
      expect(roundMoney(0.004), 0.0);
      expect(roundMoney(12.5), 12.5);
      expect(roundMoney(33.4), 33.4);
      expect(roundMoney(0), 0.0);
    });

    test('a figure that is not finite comes back unchanged', () {
      expect(roundMoney(double.nan).isNaN, isTrue);
      expect(roundMoney(double.infinity), double.infinity);
    });

    // Twenty thousand figures, seeded so a failure reproduces. The oracle is
    // written from the server's rule rather than by calling the code under
    // test, so a revert to `(value * 100).round() / 100` fails here.
    test('twenty thousand figures round the way the server rounds them', () {
      final rng = Random(7);
      final mismatches = <String>[];
      for (var i = 0; i < 20000; i++) {
        final places = 1 + rng.nextInt(4);
        final value = double.parse(
          (rng.nextDouble() * 10000 - 5000).toStringAsFixed(places),
        );
        final got = roundMoney(value);
        final want = _serverRound2(value);
        if (got != want) mismatches.add('$value -> $got, server $want');
      }
      expect(
        mismatches,
        isEmpty,
        reason:
            '${mismatches.length} of 20000: ${mismatches.take(5).join('; ')}',
      );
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
        r'final f = double.parse(total.toStringAsFixed(2));',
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
        final normalisedSource = _normalised(source!);
        for (final snippet in snippets) {
          expect(
            normalisedSource.contains(_normalised(snippet)),
            isTrue,
            reason: '$path no longer holds "$snippet"; drop the permission',
          );
        }
      });
    });

    test('a permitted call is permitted however the formatter wraps it', () {
      // The normalisation is what makes a permit describe an expression rather
      // than a line. Without this test nobody can tell whether it works or the
      // permits happen to match the current layout.
      const path =
          'lib/features/customer/restaurant/presentation/pages/restaurant_offers_page.dart';
      final oneLine = moneyFormatOffenders({
        path: 'final label = percentageOff(offer.discountValue.toStringAsFixed(0));',
      });
      expect(oneLine, isEmpty, reason: 'one line');

      final wrapped = moneyFormatOffenders({
        path:
            'final label = percentageOff(\n'
            '  offer.discountValue.toStringAsFixed(0),\n'
            ');',
      });
      expect(wrapped, isEmpty, reason: 'wrapped across three lines');

      // And the same call on a file with no permission is still refused, so the
      // normalisation widened the permit and not the guard.
      final unpermitted = moneyFormatOffenders({
        'lib/features/customer/somewhere_else.dart':
            'final label = percentageOff(\n'
            '  offer.discountValue.toStringAsFixed(0),\n'
            ');',
      });
      expect(unpermitted, isNotEmpty, reason: 'unpermitted file');
    });
  });
}
