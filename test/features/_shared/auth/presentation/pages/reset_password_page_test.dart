import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/reset_password_page.dart';
import 'package:delwaqty/features/_shared/auth/presentation/recovery_state.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

Widget _app() => const ProviderScope(
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: Locale('en'),
    home: ResetPasswordPage(),
  ),
);

void main() {
  test('recovery guard keeps the member on the reset screen only', () {
    expect(recoveryRedirect(pending: false, location: '/home'), isNull);
    expect(
      recoveryRedirect(pending: true, location: '/home'),
      resetPasswordRoute,
    );
    expect(
      recoveryRedirect(pending: true, location: resetPasswordRoute),
      isNull,
    );
  });

  testWidgets('short and mismatching passwords are rejected', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app());
    await t.pump();
    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(2));
    await t.enterText(fields.at(0), 'short');
    await t.enterText(fields.at(1), 'other');
    await t.tap(find.text('Save password'));
    await t.pump();
    expect(find.text('Password must be at least 8 characters'), findsOneWidget);
    expect(find.text('Passwords do not match'), findsOneWidget);
  });
}
