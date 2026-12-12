import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/domain/enums/verification_status.dart';
import 'package:delwaqty/domain/repositories/profile_repository.dart';
import 'package:delwaqty/domain/usecases/profile/profile_usecases.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/register_page.dart';
import 'package:delwaqty/features/customer/profile/presentation/pages/profile_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Owner decision 2026-12-09: the referral UI is removed everywhere, not
/// hidden behind a flag. These tests pin the absence: no invite card on the
/// profile, no invite-code field on register, and no referral code or copy
/// left under lib/. The backend RPCs stay on purpose; nothing here reads
/// them.
class _MockProfileRepository extends Mock implements ProfileRepository {}

final _user = User(
  id: 'u1',
  email: 'customer@example.com',
  fullName: 'Test Customer',
  username: 'customer',
  phone: '01000000000',
  verificationStatus: VerificationStatus.approved,
  createdAt: DateTime(2024),
);

class _FakeAuthNotifier extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(user: _user);
}

class _GuestAuthNotifier extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

void main() {
  test('no referral code or copy remains under lib/', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File) continue;
      final path = entity.path;
      if (!path.endsWith('.dart') && !path.endsWith('.arb')) continue;
      final text = entity.readAsStringSync().toLowerCase();
      if (text.contains('referral') || text.contains('invitecode')) {
        offenders.add(path);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'referral UI must be deleted, not flagged: $offenders',
    );
    expect(
      File(
        'lib/features/customer/commerce/data/referral_api.dart',
      ).existsSync(),
      isFalse,
    );
  });

  testWidgets('register form has no invite-code field', (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_GuestAuthNotifier.new),
          authMethodsProvider.overrideWith(
            (ref) async => const AuthMethods(email: true),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: RegisterPage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.textContaining('Invite code'), findsNothing);
    // Name, phone, email, password, confirm — and nothing after confirm.
    expect(find.byType(TextFormField), findsNWidgets(5));
  });

  testWidgets('profile shows no invite card', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = SharedPreferencesService(
      await SharedPreferences.getInstance(),
    );
    final repo = _MockProfileRepository();
    when(() => repo.watchProfile(any()))
        .thenAnswer((_) => Stream.value(_user));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          profileRepositoryProvider.overrideWithValue(repo),
          sharedPreferencesProvider.overrideWithValue(prefs),
          authStateProvider.overrideWith(_FakeAuthNotifier.new),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: ProfilePage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text('Invite friends'), findsNothing);
    expect(find.textContaining('Copy code'), findsNothing);
  });
}
