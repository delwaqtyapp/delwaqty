import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/router/route_not_found_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// A customer who lands on a location this app no longer registers must get a
/// readable Arabic screen with a way out, not a blank page and not a crash.
///
/// The page is what the router's errorBuilder shows, so it is tested directly:
/// the router itself needs auth, Supabase and the device lock, none of which
/// this assertion is about.
void main() {
  testWidgets('an unknown location explains itself and offers a way home', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('ar'));
    var backHome = 0;

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: RouteNotFoundPage(
          location: '/wallet/topup',
          onBackToHome: () => backHome++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.pageNotFound), findsWidgets);
    expect(find.text(l10n.backToHome), findsOneWidget);
    // The path is kept, small, for support.
    expect(find.text('/wallet/topup'), findsOneWidget);
    // Nothing blank: a real icon and a real button, not an empty Scaffold.
    expect(find.byIcon(Icons.explore_off_rounded), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);

    await tester.tap(find.text(l10n.backToHome));
    await tester.pumpAndSettle();
    expect(backHome, 1);
  });

  testWidgets('a location-less failure still renders the message', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('ar'));
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: RouteNotFoundPage(onBackToHome: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.pageNotFound), findsWidgets);
    expect(find.text(l10n.backToHome), findsOneWidget);
  });

  test('the app router sends an unmatched location to this page', () {
    final source = File('lib/core/router/app_router.dart').readAsStringSync();
    expect(
      source.contains('RouteNotFoundPage('),
      isTrue,
      reason: 'the errorBuilder no longer shows RouteNotFoundPage',
    );
    expect(
      source.contains('errorBuilder'),
      isTrue,
      reason: 'the router has no errorBuilder, so an unknown route is blank',
    );
  });
}
