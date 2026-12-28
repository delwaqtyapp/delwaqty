// One render of the merchant wallet page at 320dp, scale 1, Arabic.
//
// The page's money figures are atomic - they shrink rather than break - and
// that must cost nothing where the screen already had room. This golden is the
// picture that says so: at scale 1 a figure that fits is painted at its own
// size, so a change that starts shrinking or stacking the normal case shows up
// here as a diff instead of waiting for someone to notice on a phone.
//
// One viewport, not a matrix: the large-text behaviour is asserted in
// wallet_851_sources_test.dart, where it can name the line count it expects.
//
// This picture will go red on purpose, and the red is not this page's defect.
// The receipts card inside the page still formats its own figure with
// NumberFormat('#,##0.00', 'en') at supply_receipts_card.dart:78, so the pinned
// image carries a second money format today - the empty period under the wallet
// reads 0.00 ج.م. When the receipts change lands, that card moves to the shared
// formatter and gains the held block, and this golden fails on the region it
// shares with it. Re-render the image then; do not delete the test, and do not
// read its failure as a break in the wallet page's own figures.
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_wallet_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

DirectPaymentsApi _api() => DirectPaymentsApi(
  call: (name, params) async => switch (name) {
    'my_wallet_summary' => {
      'ok': true,
      'code': 'OK',
      'account_type': 'merchant',
      'account_id': 'm1',
      'available': 194.00,
      'shortfall': 0,
      'owed_to_you': 200.00,
      'earnings': 170.00,
      'compensations': 30.00,
      'dues': 6.00,
      'prepaid_credit': 0,
      'payouts': 0,
      'earnings_direct': 0,
      'cash_goods_held': null,
      'cash_goods_due_at': null,
      'dues_known': true,
      'has_activity': true,
      'currency': 'EGP',
      'as_of': '2026-12-06T06:00:00Z',
    },
    'merchant_wallet_status' => {
      'ok': true,
      'merchant_id': 'm1',
      'currency': 'EGP',
      'status': {
        'state': 'open',
        'balance': -6.00,
        'debt': 6.00,
        'debt_cap': 500,
        'grace_ends_at': null,
      },
      'ledger': [
        {
          'kind': 'commission',
          'order_ref': 'ABCD1234',
          'amount': -6.00,
          'balance_after': -6.00,
          'created_at': '2026-12-06T06:00:00Z',
        },
      ],
      'topups': const [],
    },
    'merchant_list_commission_topups' => {
      'ok': true,
      'topups': [
        {
          'id': 't1',
          'amount': 50.00,
          'status': 'pending',
          'created_at': '2026-12-06T06:00:00Z',
        },
      ],
    },
    // An empty period, so the card under the wallet renders its own empty
    // state rather than an error: the golden is about the money above it.
    'merchant_receipts' => {
      'ok': true,
      'merchant_id': 'm1',
      'from': '2026-12-06',
      'to': '2026-12-06',
      'count': 0,
      'total': 0,
      'fee_total': 0,
      'currency': 'EGP',
      'receipts': const [],
      'as_of': '2026-12-06T06:30:00Z',
    },
    'get_active_receiving_accounts' => {'ok': true, 'accounts': []},
    'my_pending_handoffs' => {'ok': true, 'items': []},
    // No captain owes this shop cash, so the extension section is empty
    // and the pinned image is unchanged.
    'merchant_list_open_obligations' => const [],
    _ => {'ok': true},
  },
);

void main() {
  testWidgets('the merchant wallet at 320dp, scale 1, Arabic', (tester) async {
    await loadGoldenFonts(cairoWeights: const [400, 500, 600, 700, 800]);
    setGoldenViewport(tester, size: const Size(320, 1000));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [directPaymentsApiProvider.overrideWithValue(_api())],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: const MerchantWalletPage(merchantId: 'm1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectGoldenMatches(
      tester,
      find.byType(MaterialApp),
      'goldens/merchant_wallet_page_320_ar.png',
    );
  });
}
