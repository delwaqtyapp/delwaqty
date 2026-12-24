import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_transaction.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_balance.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_page.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_transactions_page.dart';
import 'package:delwaqty/features/customer/wallet/wallet_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// A wallet row is money a customer reads and adds up. The app's standard
/// (`lib/core/utils/money_format.dart`) prints a whole amount whole and a
/// fractional one at both decimals, and says screens must call it rather than
/// format money themselves. These rows used `toStringAsFixed(2)`, so a 50-pound
/// top-up read `50.00` on a screen where every other figure reads `50`.
void main() {
  const userId = 'user-1';

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: (count, error) => null,
        overrides: [
          authStateProvider.overrideWith(_SignedIn.new),
          walletTransactionsProvider(userId).overrideWith(
            (ref) async => [
              WalletTransaction(
                id: 't1',
                walletId: 'w1',
                type: TransactionType.topup,
                amount: 50,
                description: 'top up',
                createdAt: DateTime(2026, 12, 20),
              ),
              WalletTransaction(
                id: 't2',
                walletId: 'w1',
                type: TransactionType.payment,
                amount: 12.5,
                description: 'order',
                createdAt: DateTime(2026, 12, 21),
              ),
            ],
          ),
        ],
        child: const MaterialApp(
          locale: Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: WalletTransactionsPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets(
    'a whole amount reads whole, a fractional one keeps its piastres',
    (tester) async {
      await pump(tester);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(WalletTransactionsPage)),
      );
      expect(
        find.text(
          '+${l10n.amountWithCurrency(formatMoney(50), l10n.currencySymbol)}',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          '-${l10n.amountWithCurrency(formatMoney(12.5), l10n.currencySymbol)}',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('50.00'), findsNothing);
    },
  );

  testWidgets('the balance hero prints the same way the rows do', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: (count, error) => null,
        overrides: [
          authStateProvider.overrideWith(_SignedIn.new),
          walletBalanceProvider(userId).overrideWith(
            (ref) async => WalletBalance(
              id: 'b1',
              userId: userId,
              balance: 50,
              updatedAt: DateTime(2026, 12, 20),
            ),
          ),
          walletTransactionsProvider(userId).overrideWith((ref) async => []),
        ],
        child: const MaterialApp(
          locale: Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: WalletPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final l10n = AppLocalizations.of(tester.element(find.byType(WalletPage)));
    // The hero is the biggest figure on the screen. It used to print 50.00
    // while every row under it printed 50.
    expect(
      find.text(l10n.amountWithCurrency(formatMoney(50), l10n.currencySymbol)),
      findsOneWidget,
    );
    expect(find.textContaining('50.00'), findsNothing);
  });
}

class _SignedIn extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    user: User(
      id: 'user-1',
      email: 'customer@delwaqty.test',
      createdAt: DateTime(2026, 12, 1),
    ),
  );
}
