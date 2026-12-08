import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_balance.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_transaction.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_page.dart';
import 'package:delwaqty/features/customer/wallet/wallet_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState, User;

import '../../../helpers/golden_harness.dart';

class _Auth extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    user: User(id: 'u1', email: 'a@b.c', createdAt: DateTime(2026, 1, 1)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: <int>[400, 500, 600, 700, 800],
      materialIcons: true,
    );
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await Supabase.initialize(url: 'http://127.0.0.1:1', anonKey: 'anon');
  });

  Future<void> pump(
    WidgetTester tester, {
    double scale = 2,
    double width = 320,
    String lang = 'ar',
  }) async {
    setGoldenViewport(tester, size: Size(width, 1400));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_Auth.new),
          walletBalanceProvider.overrideWith(
            (Ref ref, String id) async => WalletBalance(
              id: 'b1',
              userId: id,
              balance: 1234.5,
              updatedAt: DateTime(2026, 12, 7),
            ),
          ),
          walletTransactionsProvider.overrideWith(
            (Ref ref, String id) async => <WalletTransaction>[],
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: Locale(lang),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: Builder(
            builder: (BuildContext ctx) => MediaQuery(
              data: MediaQuery.of(ctx)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: const WalletPage(),
            ),
          ),
        ),
      ),
    );
    // Not pumpAndSettle: the wallet's loading shimmer animates forever.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// The label is drawn inside a box at least as wide as the text wants: a
  /// narrower box squeezes or clips it, which at 2x in two half-width tiles is
  /// what turned "المعاملات" into a word with both ends cut off.
  void expectLabelNotSqueezed(WidgetTester tester, String label) {
    final Finder finder = find.text(label);
    expect(finder, findsWidgets, reason: 'the label "$label" is not on screen');
    final RenderParagraph p = tester.renderObject<RenderParagraph>(
      finder.first,
    );
    expect(
      p.size.width + 0.5,
      greaterThanOrEqualTo(p.getMaxIntrinsicWidth(double.infinity)),
      reason:
          'the label "$label" is squeezed into a narrower box than it needs',
    );
  }

  /// Both stacked tiles are the same width and share both edges. A Column sizes
  /// each child to itself, so without a stretch the shorter label makes a
  /// narrower tile that floats centred under its neighbour.
  void expectTilesShareOneWidth(WidgetTester tester, AppLocalizations l10n) {
    Rect tile(String label) => tester.getRect(
      find
          .ancestor(
            of: find.text(label).first,
            matching: find.byType(GestureDetector),
          )
          .first,
    );
    final Rect a = tile(l10n.topUp);
    final Rect b = tile(l10n.transactions);
    debugPrint(
      'tiles: ${l10n.topUp} ${a.width.toStringAsFixed(1)}dp '
      'x${a.left.toStringAsFixed(1)}-${a.right.toStringAsFixed(1)} | '
      '${l10n.transactions} ${b.width.toStringAsFixed(1)}dp '
      'x${b.left.toStringAsFixed(1)}-${b.right.toStringAsFixed(1)}',
    );
    expect(
      b.width,
      closeTo(a.width, 0.5),
      reason:
          'the stacked tiles are different widths: '
          '${b.width.toStringAsFixed(1)}dp against ${a.width.toStringAsFixed(1)}dp',
    );
    expect(
      b.left,
      closeTo(a.left, 0.5),
      reason: 'the tiles do not share a left edge',
    );
    expect(
      b.right,
      closeTo(a.right, 0.5),
      reason: 'the tiles do not share a right edge',
    );
  }

  testWidgets('wallet quick actions at 320dp Arabic 2x: labels are not '
      'squeezed and the tiles do not overflow', (WidgetTester tester) async {
    await pump(tester);

    expect(
      tester.takeException(),
      isNull,
      reason: 'a quick action overflowed at 320dp with 2x text',
    );
    // One word, so it cannot wrap its way out: in a half-width tile at 2x it
    // was cut at both ends.
    expectLabelNotSqueezed(tester, 'المعاملات');
    expectLabelNotSqueezed(tester, 'شحن الرصيد');

    // And the two actions sit one above the other, each full width, rather
    // than side by side in half the screen.
    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byType(WalletPage)),
    );
    final Rect topUp = tester.getRect(find.text(l10n.topUp).first);
    final Rect tx = tester.getRect(find.text(l10n.transactions).first);
    expect(tx.top, greaterThan(topUp.bottom));

    expectTilesShareOneWidth(tester, l10n);

    await tester.pump(const Duration(seconds: 1));
  });

  // The parent cell: 360dp English at 2x. The label test above passed while
  // the second tile was a 154px stub centred under a 258px one, because a
  // centred stub keeps its centre aligned with its neighbour's. Width is what
  // the eye reads as "one column", so width is what this asserts.
  testWidgets('wallet quick actions at 360dp English 2x: the stacked tiles '
      'share one width', (WidgetTester tester) async {
    await pump(tester, width: 360, lang: 'en');
    expect(tester.takeException(), isNull);
    expectTilesShareOneWidth(
      tester,
      AppLocalizations.of(tester.element(find.byType(WalletPage))),
    );
    await tester.pump(const Duration(seconds: 1));
  });
}
