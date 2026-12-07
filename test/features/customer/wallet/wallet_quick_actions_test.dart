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
  AuthState build() =>
      AuthState.authenticated(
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

  Future<void> pump(WidgetTester tester, {double scale = 2}) async {
    setGoldenViewport(tester, size: const Size(320, 1400));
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
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: Builder(
            builder: (BuildContext ctx) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                textScaler: TextScaler.linear(scale),
              ),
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
      reason: 'the label "$label" is squeezed into a narrower box than it needs',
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
    final Rect topUp = tester.getRect(find.text('شحن الرصيد').first);
    final Rect tx = tester.getRect(find.text('المعاملات').first);
    expect(topUp.center.dx, closeTo(tx.center.dx, 1.0));
    expect(tx.top, greaterThan(topUp.bottom));

    await tester.pump(const Duration(seconds: 1));
  });
}
