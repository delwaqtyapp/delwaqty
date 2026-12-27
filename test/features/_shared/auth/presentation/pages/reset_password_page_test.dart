import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/reset_password_page.dart';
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

  // Same class as #2217 (#1538) on register: empty equals empty, so a
  // confirm validator that only compares against the password field
  // validated clean with both fields empty. The first two tests fail on
  // the old validator: no 'This field is required' was rendered for the
  // confirm field (empty+empty showed only the too-short error, and
  // filled+empty showed the mismatch error instead).
  testWidgets('rejects empty password and empty confirm', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app());
    await t.pump();
    await t.tap(find.text('Save password'));
    await t.pump();
    expect(find.text('Password must be at least 8 characters'), findsOneWidget);
    expect(find.text('This field is required'), findsOneWidget);
  });

  testWidgets('rejects filled password with empty confirm', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app());
    await t.pump();
    await t.enterText(find.byType(TextFormField).at(0), 'password123');
    await t.tap(find.text('Save password'));
    await t.pump();
    expect(find.text('This field is required'), findsOneWidget);
    expect(find.text('Passwords do not match'), findsNothing);
  });

  testWidgets('rejects mismatched confirm with valid password', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app());
    await t.pump();
    final fields = find.byType(TextFormField);
    await t.enterText(fields.at(0), 'password123');
    await t.enterText(fields.at(1), 'different123');
    await t.tap(find.text('Save password'));
    await t.pump();
    expect(find.text('Passwords do not match'), findsOneWidget);
    expect(find.text('This field is required'), findsNothing);
  });
}
