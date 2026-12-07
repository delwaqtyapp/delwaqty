import 'dart:io';
import 'dart:typed_data';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_balance.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_transaction.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_page.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_topup_page.dart';
import 'package:delwaqty/features/customer/wallet/wallet_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/domain/entities/user.dart';

class _Auth extends AuthStateNotifier {
  _Auth(this.state);
  final AuthState state;
  @override
  AuthState build() => state;
}

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    final bytes = File(p).readAsBytesSync();
    loader.addFont(
      Future.value(ByteData.view(Uint8List.fromList(bytes).buffer)),
    );
  }
  await loader.load();
}

User _user() => User(
  id: 'u1',
  email: 'elsayed@example.com',
  fullName: 'Elsayed Mohamed',
  phone: '+201065872071',
  createdAt: DateTime(2025),
);

Widget _app(String lang, double scale, Widget page, {required bool canSpend}) {
  return ProviderScope(
    overrides: [
      authStateProvider.overrideWith(
        () => _Auth(AuthState.authenticated(user: _user())),
      ),
      walletCheckoutEnabledProvider.overrideWith((_) async => canSpend),
      walletBalanceProvider.overrideWith(
        (_, userId) async => WalletBalance(
          id: 'b1',
          userId: userId,
          balance: 0,
          updatedAt: DateTime(2025),
        ),
      ),
      topupReceiversProvider.overrideWith(
        (_) async => <Map<String, dynamic>>[
          {
            'method': 'instapay',
            'label': 'InstaPay',
            'account': 'delwaqty@instapay',
            'holder': 'Delwaqty',
          },
          {
            'method': 'vodafone_cash',
            'label': 'Vodafone Cash',
            'account': '01012345678',
            'holder': 'Delwaqty',
          },
        ],
      ),
      walletTransactionsProvider.overrideWith(
        (_, userId) async => <WalletTransaction>[],
      ),
    ],
    child: MaterialApp(
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: AppTheme.lightTheme(fontFamily: 'Cairo').copyWith(
        // The AppBar title otherwise falls back to the test font, which paints
        // as solid blocks and would hide any real truncation.
        appBarTheme: AppTheme.lightTheme(fontFamily: 'Cairo').appBarTheme
            .copyWith(
              titleTextStyle: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
      ),
      debugShowCheckedModeBanner: false,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: page,
        ),
      ),
    ),
  );
}

/// The icon font lives inside whichever Flutter SDK is running this test, not
/// at a path on the machine it was written on. Resolve it from the SDK, and
/// skip it when the SDK does not hand it over: the assertion is about the
/// painted line, and a missing glyph font cannot change that.
String? _materialIconsPath() {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null && root.isNotEmpty) {
    final direct = File(
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (direct.existsSync()) return direct.path;
  }
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    for (final candidate in [
      '${dir.path}/artifacts/material_fonts/MaterialIcons-Regular.otf',
      '${dir.path}/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      '${dir.path}/bin/cache/artifacts/material_fonts/'
          'MaterialIcons-Regular.otf',
    ]) {
      final file = File(candidate);
      if (file.existsSync()) return file.path;
    }
    dir = dir.parent;
  }
  return null;
}

void main() {
  setUpAll(() async {
    await _loadFont('Cairo', [
      'assets/fonts/Cairo-400.ttf',
      'assets/fonts/Cairo-600.ttf',
      'assets/fonts/Cairo-700.ttf',
    ]);
    final icons = _materialIconsPath();
    if (icons != null) await _loadFont('MaterialIcons', [icons]);
  });

  /// The painted line count, not the property: a Text with no maxLines never
  /// reports that it exceeded them, so a property assertion passes while the
  /// screen shows "0.00 EG" over "P". computeLineMetrics counts what was
  /// actually drawn.
  testWidgets('the wallet page paints its balance and its quick-action label '
      'on one line each at text scale 2 on 320dp', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app('en', 2.0, const WalletPage(), canSpend: false),
    );
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    RenderParagraph? balance;
    RenderParagraph? label;
    for (final element in find.byType(RichText).evaluate()) {
      final render = element.renderObject;
      if (render is! RenderParagraph) continue;
      final text = render.text.toPlainText();
      if (text.contains('EGP') && text.contains('0.00')) balance = render;
      if (text == 'Transactions') label = render;
    }

    int paintedLines(RenderParagraph p) {
      final probe = TextPainter(
        text: TextSpan(text: p.text.toPlainText(), style: p.text.style),
        textDirection: p.textDirection,
        textScaler: const TextScaler.linear(2.0),
        maxLines: 1,
      )..layout();
      return (p.size.height / probe.height).round();
    }

    expect(balance, isNotNull, reason: 'the balance is not painted at all');
    expect(
      paintedLines(balance!),
      1,
      reason:
          'the balance breaks across lines at text scale 2 on 320dp, so '
          'the currency is separated from the number it belongs to',
    );

    expect(label, isNotNull, reason: 'the Transactions label is not painted');
    expect(
      paintedLines(label!),
      1,
      reason:
          'the quick-action label breaks mid-word at text scale 2 on '
          '320dp, which reads as a broken screen rather than a small one',
    );
  });
}
