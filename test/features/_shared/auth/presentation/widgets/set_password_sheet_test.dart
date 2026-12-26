import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/_shared/auth/presentation/widgets/set_password_sheet.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

Widget _app() => ProviderScope(
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: Consumer(
      builder: (context, ref, _) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => showSetPasswordSheet(context, ref),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ),
);

Future<void> _openSheet(WidgetTester t) async {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.75;
  addTearDown(t.view.reset);
  await t.pumpWidget(_app());
  await t.pump();
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  expect(find.byType(TextFormField), findsNWidgets(2));
}

void main() {
  // Same class as #2217 (#1538) on register: empty equals empty, so a
  // confirm validator that only compares against the password field
  // validated clean with both fields empty. The first two tests fail on
  // the old validator: no 'This field is required' was rendered for the
  // confirm field (empty+empty showed only the too-short error, and
  // filled+empty showed the mismatch error instead).
  testWidgets('rejects empty password and empty confirm', (t) async {
    await _openSheet(t);
    await t.tap(find.text('Set password'));
    await t.pump();
    expect(find.text('Password must be at least 8 characters'), findsOneWidget);
    expect(find.text('This field is required'), findsOneWidget);
  });

  testWidgets('rejects filled password with empty confirm', (t) async {
    await _openSheet(t);
    await t.enterText(find.byType(TextFormField).at(0), 'password123');
    await t.tap(find.text('Set password'));
    await t.pump();
    expect(find.text('This field is required'), findsOneWidget);
    expect(find.text('Passwords do not match'), findsNothing);
  });

  testWidgets('rejects mismatched confirm with valid password', (t) async {
    await _openSheet(t);
    final fields = find.byType(TextFormField);
    await t.enterText(fields.at(0), 'password123');
    await t.enterText(fields.at(1), 'different123');
    await t.tap(find.text('Set password'));
    await t.pump();
    expect(find.text('Passwords do not match'), findsOneWidget);
    expect(find.text('This field is required'), findsNothing);
  });
}
