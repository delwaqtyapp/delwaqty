import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/founder_glass_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;

import 'golden_harness.dart';

/// The frame a customer screen's error state is accepted on.
///
/// 320dp is the narrowest phone the app supports, 2.0 the largest text scale a
/// customer can set, Arabic the longer of the two labels - and the app's real
/// bottom bar over the page, because the bar floats over content
/// (`extendBody: true`), so "is the action above the bar or behind it" is a
/// question only a rendered frame answers.
///
/// A fourth screen copies this: pump with [pumpCustomerErrorFrame], assert the
/// error state is up, and capture with [expectCustomerErrorGolden].
const Size customerErrorFrameSize = Size(320, 640);
const double customerErrorTextScale = 2.0;

Future<void> pumpCustomerErrorFrame(
  WidgetTester tester, {
  required Widget page,
  List<Override> overrides = const [],
}) async {
  setGoldenViewport(tester, size: customerErrorFrameSize);
  await tester.pumpWidget(
    ProviderScope(
      // Riverpod retries a failed provider on a backoff; the frame has to show
      // the error, not a retry that is still in flight.
      retry: (count, error) => null,
      overrides: overrides,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: _frameTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(customerErrorTextScale),
          ),
          child: child!,
        ),
        home: RepaintBoundary(
          key: const ValueKey('capture'),
          child: Scaffold(
            extendBody: true,
            body: page,
            bottomNavigationBar: FounderGlassNav(
              destinations: [
                for (final d in _barDestinations)
                  FounderNavDestination(
                    id: d.$1,
                    icon: d.$2,
                    label: d.$3,
                    onTap: () {},
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await settleCustomerErrorState(tester);
}

/// The app's own light theme, with the one thing a test has to supply and a
/// device does not: a font family on the app bar title. AppTextStyles.titleLarge
/// carries no family, so in a test the title falls back to Ahem and the frame
/// pins a row of boxes - the defect expectEveryGlyphHasALoadedFont exists to
/// catch, and the reason that assertion runs before every capture here.
ThemeData _frameTheme() {
  final theme = AppTheme.lightTheme(fontFamily: 'Cairo');
  return theme.copyWith(
    appBarTheme: theme.appBarTheme.copyWith(
      titleTextStyle:
          (theme.appBarTheme.titleTextStyle ?? theme.textTheme.titleLarge)
              ?.copyWith(fontFamily: 'Cairo'),
    ),
  );
}

/// The pages show an indefinite loader while a read is pending, so
/// `pumpAndSettle` never returns; this pumps until the error state is up.
Future<void> settleCustomerErrorState(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// Captures the frame. Pass the same name to the golden file next to the test.
Future<void> expectCustomerErrorGolden(WidgetTester tester, String name) async {
  expectEveryGlyphHasALoadedFont(
    tester,
    loadedFamilies: const {'Cairo', 'MaterialIcons'},
  );
  await expectGoldenMatches(
    tester,
    find.byKey(const ValueKey('capture')),
    name,
  );
  await drainSystemFontsChange(tester);
}

const _barDestinations = [
  ('home', Icons.home_outlined, 'الرئيسية'),
  ('cart', Icons.shopping_cart_outlined, 'السلة'),
  ('orders', Icons.receipt_long_outlined, 'طلباتي'),
  ('profile', Icons.person_outline_rounded, 'حسابي'),
];
