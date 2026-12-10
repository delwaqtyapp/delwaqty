// The wallet at 320dp with the 2x text scale the phone's accessibility
// setting actually runs at.
//
// Two defects, both of which threw nothing and both of which a reader of the
// code would have called fine:
//
//   1. The balance figure is 32sp and sat in a bare Text. Left to itself it
//      broke after the digits - "1234.50" on one line, "ج.م" alone on the
//      next - and the card grew to a third of the screen to hold it. Two
//      lines of a price read as two prices. The assertion below is on the
//      painted height of the amount: a wrapped figure is twice a line tall.
//
//   2. The two quick-action tiles sit in a Row. The top-up tile carries a
//      subtitle and the transactions tile does not, so the boxes came out
//      different heights - one tall, one short, side by side. The labels both
//      fitted, so nothing overflowed and nothing complained, and the pair
//      still read as broken layout. The assertion is that the two boxes are
//      the same height.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState, User;

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/domain/entities/user.dart' show User;
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_balance.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_transaction.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_page.dart';
import 'package:delwaqty/features/customer/wallet/wallet_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../support/render_fonts.dart';

class _Auth extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    user: User(id: 'u1', email: 'a@b.c', createdAt: DateTime(2026, 1, 1)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await loadRenderFonts();
    final FontLoader cairo = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-400.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-600.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-700.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-800.ttf'));
    await cairo.load();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(url: 'http://127.0.0.1:1', anonKey: 'anon');
  });

  Future<void> pumpWallet(
    WidgetTester tester, {
    required String locale,
    required double width,
    required double textScale,
  }) async {
    tester.view.physicalSize = Size(width, 1400);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_Auth.new),
          walletBalanceProvider('u1').overrideWith(
            (ref) async => WalletBalance(
              id: 'w1',
              userId: 'u1',
              balance: 1234.50,
              updatedAt: DateTime(2026, 12, 9),
            ),
          ),
          walletTransactionsProvider('u1').overrideWith(
            (ref) async => <WalletTransaction>[
              WalletTransaction(
                id: 't1',
                walletId: 'w1',
                type: TransactionType.topup,
                amount: 500,
                description: 'شحن رصيد',
                createdAt: DateTime(2026, 12, 8),
              ),
            ],
          ),
        ],
        child: MaterialApp(
          locale: Locale(locale),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: const WalletPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  }

  for (final String locale in <String>['ar', 'en']) {
    testWidgets(
      'wallet at 320dp with 2x text: the balance stays on one line ($locale)',
      (WidgetTester tester) async {
        await pumpWallet(tester, locale: locale, width: 320, textScale: 2);

        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(WalletPage)),
        );
        final String amount = l10n.amountWithCurrency(
          '1234.50',
          l10n.currencySymbol,
        );

        final Rect painted = tester.getRect(find.text(amount));
        // One line of priceHero at 2x: 32sp * height 1.3 * 2 = 83.2dp.
        // A wrapped figure paints about twice that.
        final double oneLine =
            AppTextStyles.priceHero.fontSize! *
            AppTextStyles.priceHero.height! *
            2;
        expect(
          painted.height,
          lessThan(oneLine * 1.4),
          reason: 'the balance painted $painted, which is more than one line',
        );
        // It fits by scaling down, not by overflowing its card.
        final Rect card = tester.getRect(
          find
              .ancestor(of: find.text(amount), matching: find.byType(Container))
              .first,
        );
        expect(painted.width, lessThanOrEqualTo(card.width));
        // And it did not have to shrink past readable to get there.
        expect(painted.height, greaterThan(oneLine * 0.6));
      },
    );

    testWidgets(
      'wallet at 320dp with 2x text: the two quick actions are one height ($locale)',
      (WidgetTester tester) async {
        await pumpWallet(tester, locale: locale, width: 320, textScale: 2);

        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(WalletPage)),
        );
        Size tile(String label) => tester.getSize(
          find
              .ancestor(
                of: find.text(label),
                matching: find.byType(GestureDetector),
              )
              .first,
        );

        final Size topUp = tile(l10n.topUp);
        final Size transactions = tile(l10n.transactions);
        expect(
          topUp.height,
          closeTo(transactions.height, 0.5),
          reason:
              'top-up $topUp and transactions $transactions differ in height',
        );
        expect(topUp.width, closeTo(transactions.width, 0.5));
      },
    );
  }
}
