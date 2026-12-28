import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_balance.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_transaction.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_page.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_transactions_page.dart';
import 'package:delwaqty/features/customer/wallet/wallet_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/golden_harness.dart';

const _userId = 'wallet-layout-user';

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

  for (final locale in [const Locale('ar'), const Locale('en')]) {
    for (final textScale in [1.0, 2.0]) {
      testWidgets(
        'WalletPage rows ${locale.languageCode} scale $textScale at 320dp',
        (tester) => _measureRows(
          tester,
          locale: locale,
          textScale: textScale,
          page: const WalletPage(),
          pageName: 'WalletPage',
        ),
      );
      testWidgets(
        'WalletTransactionsPage rows ${locale.languageCode} scale $textScale at 320dp',
        (tester) => _measureRows(
          tester,
          locale: locale,
          textScale: textScale,
          page: const WalletTransactionsPage(),
          pageName: 'WalletTransactionsPage',
        ),
      );
    }
  }
}

Future<void> _measureRows(
  WidgetTester tester, {
  required Locale locale,
  required double textScale,
  required Widget page,
  required String pageName,
}) async {
  tester.view.physicalSize = const Size(320, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final transactions = _transactions(locale);
  final appTheme = AppTheme.lightTheme(fontFamily: 'Cairo');
  // TODO(#2037): Remove this test-only pin once the app-bar fallback fix lands.
  final probeTheme = appTheme.copyWith(
    appBarTheme: appTheme.appBarTheme.copyWith(
      titleTextStyle: appTheme.appBarTheme.titleTextStyle?.copyWith(
        fontFamily: 'Cairo',
      ),
    ),
  );

  await tester.pumpWidget(
    ProviderScope(
      retry: (count, error) => null,
      overrides: [
        authStateProvider.overrideWith(_SignedIn.new),
        walletBalanceProvider(_userId).overrideWith(
          (ref) async => WalletBalance(
            id: 'wallet-1',
            userId: _userId,
            balance: 250,
            updatedAt: DateTime(2026, 12, 20),
          ),
        ),
        walletTransactionsProvider(_userId)
            .overrideWith((ref) async => transactions),
      ],
      child: MaterialApp(
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: probeTheme,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: page,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();

  expectEveryGlyphHasALoadedFont(
    tester,
    loadedFamilies: const {'Cairo', 'MaterialIcons'},
  );

  final l10n = AppLocalizations.of(
    tester.element(find.byType(page.runtimeType)),
  );
  final readings = <_RowReading>[];
  for (final transaction in transactions) {
    final titleFinder = find.text(transaction.description);
    expect(titleFinder, findsOneWidget);
    final isCredit =
        transaction.type == TransactionType.topup ||
        transaction.type == TransactionType.refund;
    final amountText =
        '${isCredit ? '+' : '-'}${l10n.amountWithCurrency(formatMoney(transaction.amount), l10n.currencySymbol)}';
    final rowFinder = find
        .ancestor(of: titleFinder, matching: find.byType(Row))
        .first;
    final amountFinder = find.descendant(
      of: rowFinder,
      matching: find.text(amountText),
    );
    expect(amountFinder, findsOneWidget);

    final titleParagraph = tester.renderObject<RenderParagraph>(titleFinder);
    final amountParagraph = tester.renderObject<RenderParagraph>(amountFinder);
    final titleRect = tester.getRect(titleFinder);
    final amountRect = tester.getRect(amountFinder);
    final rowRect = tester.getRect(rowFinder);
    final direction = Directionality.of(tester.element(titleFinder));
    final gap = direction == TextDirection.rtl
        ? titleRect.left - amountRect.right
        : amountRect.left - titleRect.right;
    final amountIntrinsicWidth = amountParagraph.getMaxIntrinsicWidth(
      double.infinity,
    );
    final fitScale = amountIntrinsicWidth == 0
        ? 1.0
        : amountRect.width / amountIntrinsicWidth;
    final declaredFontSize = tester.widget<Text>(amountFinder).style!.fontSize!;
    final renderedFontSize = declaredFontSize * textScale * fitScale;
    final reading = _RowReading(
      transaction: transaction,
      titleRect: titleRect,
      titleChars: transaction.description.runes.length,
      titleIntrinsicWidth: titleParagraph.getMaxIntrinsicWidth(double.infinity),
      titleExceeds: titleParagraph.didExceedMaxLines,
      amountText: amountText,
      amountRect: amountRect,
      amountIntrinsicWidth: amountIntrinsicWidth,
      amountFitScale: fitScale,
      declaredFontSize: declaredFontSize,
      renderedFontSize: renderedFontSize,
      rowRect: rowRect,
      gap: gap,
    );
    expect(reading.amountFitScale, closeTo(1.0, 0.001));
    expect(reading.rowRect.width, closeTo(262, 0.01));
    if (textScale == 1.0) {
      expect(reading.titleExceeds, isFalse);
    }
    readings.add(reading);
    debugPrint('$pageName ${locale.languageCode} $textScale $reading');
  }
  expect(tester.takeException(), isNull);
  expect(readings, hasLength(2));
}

List<WalletTransaction> _transactions(Locale locale) {
  final isArabic = locale.languageCode == 'ar';
  return [
    WalletTransaction(
      id: 'topup-250',
      walletId: 'wallet-1',
      type: TransactionType.topup,
      amount: 250,
      description: isArabic ? 'شحن المحفظة' : 'Wallet top-up',
      createdAt: DateTime(2026, 12, 20),
    ),
    WalletTransaction(
      id: 'payment-90',
      walletId: 'wallet-1',
      type: TransactionType.payment,
      amount: -90,
      description: isArabic ? 'دفع طلب' : 'Order payment',
      createdAt: DateTime(2026, 12, 22),
    ),
  ];
}

class _RowReading {
  const _RowReading({
    required this.transaction,
    required this.titleRect,
    required this.titleChars,
    required this.titleIntrinsicWidth,
    required this.titleExceeds,
    required this.amountText,
    required this.amountRect,
    required this.amountIntrinsicWidth,
    required this.amountFitScale,
    required this.declaredFontSize,
    required this.renderedFontSize,
    required this.rowRect,
    required this.gap,
  });

  final WalletTransaction transaction;
  final Rect titleRect;
  final int titleChars;
  final double titleIntrinsicWidth;
  final bool titleExceeds;
  final String amountText;
  final Rect amountRect;
  final double amountIntrinsicWidth;
  final double amountFitScale;
  final double declaredFontSize;
  final double renderedFontSize;
  final Rect rowRect;
  final double gap;

  @override
  String toString() =>
      'tx=${transaction.id} title="${transaction.description}" chars=$titleChars '
      'titleRect=$titleRect titleIntrinsic=$titleIntrinsicWidth titleExceeds=$titleExceeds '
      'amount="$amountText" amountRect=$amountRect amountIntrinsic=$amountIntrinsicWidth '
      'amountFitScale=$amountFitScale amountStyle=$declaredFontSize '
      'textScaledRenderedFont=$renderedFontSize rowRect=$rowRect '
      'rowWidth=${rowRect.width} gap=$gap';
}

class _SignedIn extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    user: User(
      id: _userId,
      email: 'wallet@example.test',
      createdAt: DateTime(2026, 12, 1),
    ),
  );
}
