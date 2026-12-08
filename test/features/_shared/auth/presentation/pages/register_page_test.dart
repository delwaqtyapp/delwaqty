import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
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
    // The invite code is collapsed behind one link: five fields, not six.
    expect(find.byType(TextFormField), findsNWidgets(5));
    expect(find.text('Have an invite code?'), findsOneWidget);
    await tester.tap(find.text('Have an invite code?'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNWidgets(6));
    expect(find.text('Have an invite code?'), findsNothing);

    // The revealed field takes focus, so the person can type the code
    // straight away. Exactly one field opts in, and it is the one holding
    // focus: if autofocus on a mid-build field silently does nothing, this
    // fails here instead of on someone's phone.
    final invite = find.byWidgetPredicate((w) => w is AuthField && w.autofocus);
    expect(invite, findsOneWidget);
    final input = find.descendant(
      of: invite,
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
  });

  testWidgets('the invite line is a button and opens from the keyboard', (
    tester,
  ) async {
    bigScreen(tester);
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_app(calls));
    await tester.pumpAndSettle();

    // Role and label: a screen reader has to be told this is a control.
    final data = tester
        .getSemantics(find.bySemanticsLabel('Have an invite code?'))
        .getSemanticsData();
    expect(data.flagsCollection.isButton, isTrue);
    expect(data.hasAction(SemanticsAction.tap), isTrue);

    // No pointer: walk to it with Tab, then activate it.
    var reached = false;
    for (var i = 0; i < 12 && !reached; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      reached = Focus.of(tester.element(find.text('Have an invite code?')))
          .hasFocus;
    }
    expect(reached, isTrue, reason: 'the invite line must take focus on Tab');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNWidgets(6));
    semantics.dispose();
  });

  testWidgets('the terms box carries the label and a 48dp target', (
    tester,
  ) async {
    bigScreen(tester);
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_app(calls));
    await tester.pumpAndSettle();

    final box = find.byType(Checkbox);
    final size = tester.getSize(box);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));

    // The box speaks for the consent line, not for an unlabelled row.
    final boxData = tester.getSemantics(box).getSemanticsData();
    expect(boxData.label, contains('I agree to the'));
    expect(boxData.hasAction(SemanticsAction.tap), isTrue);

    // The terms link is a SECOND node with its own tap action. Merging the
    // two would leave one tap handler for two different jobs - tick consent
    // and open the terms - and the customer would lose one of them.
    expect(
      boxData.label,
      isNot(contains('Terms and Conditions')),
      reason: 'the link must not be folded into the checkbox node',
    );
    final linkNode = tester.getSemantics(
      find.bySemanticsLabel('Terms and Conditions'),
    );
    final linkData = linkNode.getSemanticsData();
    expect(linkData.hasAction(SemanticsAction.tap), isTrue);
    expect(linkData.flagsCollection.isButton, isTrue);
    expect(
      linkNode.id,
      isNot(tester.getSemantics(box).id),
      reason: 'two controls, two nodes',
    );
    semantics.dispose();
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
}
