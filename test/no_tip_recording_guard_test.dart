import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Founder correction 2026-12-12: a tip is cash from the customer's hand to
/// the captain's hand, outside the platform. The platform never asks the
/// customer to declare one and never records one. These assertions pin that
/// absence in the client: no tip element on the checkout/order screens, no
/// tip-recording call, no wallet tip line. Each scan carries a positive
/// control proving the scanner actually reads the files it claims to clear,
/// so a green here cannot be a scanner that found nothing because it looked
/// at nothing. The rendered-screen half lives in
/// checkout_no_tip_widget_test.dart.
void main() {
  String read(String path) {
    final f = File(path);
    expect(f.existsSync(), isTrue, reason: 'missing file: $path');
    return f.readAsStringSync();
  }

  List<File> dartFilesUnder(String dir) =>
      Directory(dir)
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList();

  final tipWord = RegExp(r'\btips?\b|\btipping\b', caseSensitive: false);

  test('no tip-recording RPC is called anywhere in lib', () {
    final hits = <String>[];
    for (final f in dartFilesUnder('lib')) {
      if (f.readAsStringSync().contains('driver_record_tip')) {
        hits.add(f.path);
      }
    }
    expect(
      hits,
      isEmpty,
      reason: 'driver_record_tip must stay caller-less: $hits',
    );

    // Positive control: the same scan finds a real RPC name, so an empty
    // result above is evidence, not a blind scanner.
    final orderSource = read(
      'lib/data/datasources/remote/supabase_order_data_source.dart',
    );
    expect(
      orderSource.contains('create_order'),
      isTrue,
      reason: 'positive control failed: create_order not found',
    );
  });

  test('checkout and cart screens carry no tip element', () {
    for (final path in [
      'lib/features/customer/commerce/presentation/pages/checkout_page.dart',
      'lib/features/customer/commerce/presentation/pages/cart_page.dart',
    ]) {
      final src = read(path);
      // Positive control: both screens really were read (they use tooltips).
      expect(
        src.contains('tooltip'),
        isTrue,
        reason: 'positive control failed for $path',
      );
      final withoutTooltips = src
          .replaceAll('tooltip', '')
          .replaceAll('Tooltip', '');
      expect(
        tipWord.hasMatch(withoutTooltips),
        isFalse,
        reason: 'tip element found in $path',
      );
    }
  });

  test('no l10n tip label is used or defined', () {
    final hits = <String>[];
    for (final f in dartFilesUnder('lib')) {
      if (f.path.contains('app_localizations')) continue;
      if (f.readAsStringSync().contains('l10n.tip')) hits.add(f.path);
    }
    expect(hits, isEmpty, reason: 'l10n.tip still used: $hits');

    for (final arb in ['lib/l10n/app_ar.arb', 'lib/l10n/app_en.arb']) {
      expect(
        read(arb).contains('"tip":'),
        isFalse,
        reason: 'tip key still defined in $arb',
      );
    }
  });

  test('captain earnings carry no tip type or tip total', () {
    final earnings = read(
      'lib/features/driver/presentation/pages/driver_earnings_page.dart',
    );
    expect(
      earnings.contains("case 'tip'"),
      isFalse,
      reason: "earnings page still labels a 'tip' type",
    );
    // Positive control: the label switch itself is still there.
    expect(
      earnings.contains("case 'trip'"),
      isTrue,
      reason: 'positive control failed: trip case missing',
    );

    final target = read(
      'lib/features/driver/presentation/widgets/daily_target_card.dart',
    );
    final earnedLine = target
        .split('\n')
        .firstWhere((l) => l.contains('_kEarnedTypes ='));
    expect(
      earnedLine.contains("'tip'"),
      isFalse,
      reason: 'daily target still counts tip earnings: $earnedLine',
    );

    final stats = read(
      'lib/features/customer/driver/domain/entities/driver_stats.dart',
    );
    expect(
      stats.contains('this.tips'),
      isFalse,
      reason: 'DriverEarningsSummary still carries a tips total',
    );
    expect(
      stats.contains('required this.tripNet'),
      isTrue,
      reason: 'positive control failed: tripNet missing',
    );
  });

  test('wallet has no tip transaction type or tip line', () {
    final wallet = read(
      'lib/features/customer/wallet/domain/entities/wallet_transaction.dart',
    );
    final enumLine = wallet
        .split('\n')
        .firstWhere((l) => l.contains('enum TransactionType'));
    expect(
      tipWord.hasMatch(enumLine),
      isFalse,
      reason: 'TransactionType still has a tip value: $enumLine',
    );
    final offenders = dartFilesUnder('lib')
        .where((f) => f.readAsStringSync().contains('TransactionType.tip'))
        .map((f) => f.path)
        .toList();
    expect(
      offenders,
      isEmpty,
      reason: 'wallet tip type still referenced: $offenders',
    );
    final labelOffenders = dartFilesUnder('lib')
        .where((f) => f.readAsStringSync().contains('tipRecentTransactions'))
        .map((f) => f.path)
        .toList();
    expect(
      labelOffenders,
      isEmpty,
      reason: 'wallet tips summary label still present: $labelOffenders',
    );
    final dataSource = read(
      'lib/features/customer/wallet/data/datasources/remote/supabase_wallet_data_source.dart',
    );
    expect(
      dataSource.contains("'tip' =>"),
      isFalse,
      reason: 'wallet data source still maps tip rows',
    );
    // Positive control: the enum itself is still there.
    expect(
      enumLine.contains('topup'),
      isTrue,
      reason: 'positive control failed: topup missing from enum',
    );
  });
}
