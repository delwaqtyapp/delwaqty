import 'dart:io';

import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/domain/enums/verification_status.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/settings/presentation/pages/privacy/data_privacy_page.dart';
import 'package:delwaqty/features/customer/settings/presentation/pages/privacy_security_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _user = User(
  id: 'u1',
  email: 'c@example.com',
  fullName: 'Test',
  username: 'test',
  phone: '01000000000',
  verificationStatus: VerificationStatus.approved,
  createdAt: DateTime(2024),
);

class _Auth extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(user: _user);
}

Widget _app(Widget home, Locale locale) => ProviderScope(
  overrides: [authStateProvider.overrideWith(_Auth.new)],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    home: home,
  ),
);

void main() {
  test('no raw ScaffoldMessenger.showSnackBar calls outside the tracker', () {
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.path.endsWith('core/extensions/context_extensions.dart')) continue;
      if (f.readAsStringSync().contains('.showSnackBar(')) {
        offenders.add(f.path);
      }
    }
    expect(offenders, isEmpty);
  });

  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets('data privacy title appears once (${locale.languageCode})', (
      t,
    ) async {
      await t.pumpWidget(_app(const DataPrivacyPage(), locale));
      await t.pump();
      final title = AppLocalizations.of(t.element(find.byType(DataPrivacyPage)))
          .dataPrivacy;
      expect(find.text(title), findsOneWidget);
    });

    testWidgets(
      'privacy & security title appears once (${locale.languageCode})',
      (t) async {
        await t.pumpWidget(_app(const PrivacySecurityPage(), locale));
        await t.pump();
        final title = AppLocalizations.of(
          t.element(find.byType(PrivacySecurityPage)),
        ).privacySecurity;
        expect(find.text(title), findsOneWidget);
      },
    );
  }

  testWidgets('snackbar is closed on a later route change, kept if fresh', (
    t,
  ) async {
    late BuildContext ctx;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    ScaffoldMessenger.of(ctx)
        .showTrackedSnackBar(const SnackBar(content: Text('fresh')));
    await t.pump();
    SnackBarRouteGuard.onRouteChanged();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('fresh'), findsOneWidget);

    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1600)),
    );
    SnackBarRouteGuard.onRouteChanged();
    await t.pumpAndSettle();
    expect(find.text('fresh'), findsNothing);
  });
}
