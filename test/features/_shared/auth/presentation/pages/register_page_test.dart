import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/domain/enums/user_type.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/register_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

class _Call {
  _Call({
    required this.email,
    required this.fullName,
    required this.phone,
    required this.contactPhone,
    required this.challenge,
    required this.userType,
    required this.hasFiles,
  });

  final String email;
  final String? fullName;
  final String? phone;
  final String? contactPhone;
  final String? challenge;
  final UserType userType;
  final bool hasFiles;
}

class _RecordingNotifier extends AuthStateNotifier {
  _RecordingNotifier(this.calls);

  final List<_Call> calls;

  @override
  AuthState build() => const AuthState.unauthenticated();

  @override
  Future<void> signUp({
    required String email,
    required String password,
    String? fullName,
    String? phone,
    String? phoneVerificationChallenge,
    String? contactPhone,
    UserType userType = UserType.customer,
    String language = 'en',
    Uint8List? idCardBytes,
    String? idCardFileName,
    Uint8List? profilePhotoBytes,
    String? profilePhotoFileName,
    Uint8List? tradeLicenseBytes,
    String? tradeLicenseFileName,
    Uint8List? drivingLicenseBytes,
    String? drivingLicenseFileName,
  }) async {
    calls.add(
      _Call(
        email: email,
        fullName: fullName,
        phone: phone,
        contactPhone: contactPhone,
        challenge: phoneVerificationChallenge,
        userType: userType,
        hasFiles: idCardBytes != null || tradeLicenseBytes != null,
      ),
    );
  }
}

Widget _app(List<_Call> calls, {String locale = 'en'}) => ProviderScope(
  overrides: [
    authStateProvider.overrideWith(() => _RecordingNotifier(calls)),
    authMethodsProvider.overrideWith(
      (ref) async => const AuthMethods(email: true),
    ),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: Locale(locale),
    home: const RegisterPage(),
  ),
);

Future<void> _fill(
  WidgetTester tester, {
  String name = 'Sara Ali',
  String phone = '01012345678',
  String email = 'Sara@Example.com',
  String password = 'password123',
  String confirm = 'password123',
}) async {
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.at(0), name);
  await tester.enterText(fields.at(1), phone);
  await tester.enterText(fields.at(2), email);
  await tester.enterText(fields.at(3), password);
  await tester.enterText(fields.at(4), confirm);
}

void main() {
  late List<_Call> calls;

  setUp(() => calls = []);

  void bigScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
  }

  testWidgets('signs up a customer with the number as contact only', (
    tester,
  ) async {
    bigScreen(tester);
    await tester.pumpWidget(_app(calls));
    await tester.pumpAndSettle();
    await _fill(tester);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.byType(AuthGradientButton));
    await tester.pumpAndSettle();

    expect(calls, hasLength(1));
    final c = calls.single;
    expect(c.userType, UserType.customer);
    expect(c.email, 'sara@example.com');
    expect(c.fullName, 'Sara Ali');
    expect(c.contactPhone, '+201012345678');
    expect(c.phone, isNull);
    expect(c.challenge, isNull);
    expect(c.hasFiles, isFalse);
  });

  testWidgets('has no OTP, WhatsApp or role step', (tester) async {
    bigScreen(tester);
    await tester.pumpWidget(_app(calls));
    await tester.pumpAndSettle();
    expect(find.textContaining('WhatsApp'), findsNothing);
    expect(find.textContaining('Merchant'), findsNothing);
    expect(find.textContaining('Driver'), findsNothing);
    // Referral removed completely (no flag): no invite-code field, so
    // the form is back to five fields and shows no invite hint. Both
    // assertions fail if the invite AuthField returns: its hint renders
    // as text and the field count goes back to six.
    expect(find.textContaining('Invite code (optional)'), findsNothing);
    expect(find.textContaining('Invite'), findsNothing);
    expect(find.byType(TextFormField), findsNWidgets(5));
  });

  testWidgets('has no referral invite-code field in Arabic either', (
    tester,
  ) async {
    bigScreen(tester);
    await tester.pumpWidget(_app(calls, locale: 'ar'));
    await tester.pumpAndSettle();
    // Arabic referral hint (referralInviteCodeHint): absent with the field.
    expect(find.textContaining('كود الدعوة'), findsNothing);
    expect(find.byType(TextFormField), findsNWidgets(5));
  });

  testWidgets('requires accepting the terms', (tester) async {
    bigScreen(tester);
    await tester.pumpWidget(_app(calls));
    await tester.pumpAndSettle();
    await _fill(tester);
    await tester.tap(find.byType(AuthGradientButton));
    await tester.pumpAndSettle();

    expect(calls, isEmpty);
    expect(find.text('You need to accept the terms to continue.'), findsOne);
  });

  testWidgets('rejects a bad mobile number and mismatched passwords', (
    tester,
  ) async {
    bigScreen(tester);
    await tester.pumpWidget(_app(calls));
    await tester.pumpAndSettle();
    await _fill(tester, phone: '12345', confirm: 'different');
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.byType(AuthGradientButton));
    await tester.pumpAndSettle();

    expect(calls, isEmpty);
    expect(find.text('Enter a valid phone number'), findsOneWidget);
    expect(find.text('Passwords do not match'), findsOneWidget);
  });

  // #1538: empty equals empty, so a confirm validator that only compares
  // against the password field validated clean with both fields empty
  // while every field above it showed its error. These three tests fail
  // on the old validator: no 'This field is required' was rendered for
  // the confirm field in the first two cases.
  testWidgets('rejects empty password and empty confirm (#1538)', (
    tester,
  ) async {
    bigScreen(tester);
    await tester.pumpWidget(_app(calls));
    await tester.pumpAndSettle();
    await _fill(tester, password: '', confirm: '');
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.byType(AuthGradientButton));
    await tester.pumpAndSettle();

    expect(calls, isEmpty);
    expect(
      find.text('Password must be at least 8 characters'),
      findsOneWidget,
    );
    expect(find.text('This field is required'), findsOneWidget);
  });

  testWidgets('rejects filled password with empty confirm (#1538)', (
    tester,
  ) async {
    bigScreen(tester);
    await tester.pumpWidget(_app(calls));
    await tester.pumpAndSettle();
    await _fill(tester, confirm: '');
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.byType(AuthGradientButton));
    await tester.pumpAndSettle();

    expect(calls, isEmpty);
    expect(find.text('This field is required'), findsOneWidget);
    expect(find.text('Passwords do not match'), findsNothing);
  });

  testWidgets('rejects mismatched confirm with everything else valid', (
    tester,
  ) async {
    bigScreen(tester);
    await tester.pumpWidget(_app(calls));
    await tester.pumpAndSettle();
    await _fill(tester, confirm: 'different123');
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.byType(AuthGradientButton));
    await tester.pumpAndSettle();

    expect(calls, isEmpty);
    expect(find.text('Passwords do not match'), findsOneWidget);
  });
}
