import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_topup_page.dart';
import 'package:delwaqty/features/customer/wallet/wallet_module.dart';
import 'package:delwaqty/features/driver/financial/presentation/pages/driver_topup_request_page.dart';
import 'package:delwaqty/features/provider/financial/presentation/pages/topup_request_page.dart';
import 'package:delwaqty/features/provider/financial/presentation/providers/financial_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';

// The three topup fields read a typed amount with parseMoneyAmount
// (#1932: `1,000` is 1000, never 1) and refuse everything that is not
// a positive, finite amount before the confirmation dialog and before
// any RPC or upload (#1342: NaN and Infinity used to pass a
// null-and-sign check). These tests prove both sides together on each
// field: a refused amount shows the invalid-amount message and no
// dialog opens, so nothing downstream of the guard can run.

const _insta = {
  'method_type': 'instapay',
  'display_name': 'InstaPay',
  'account_name': 'Delwaqty',
  'wallet_number': 'delwaqty@instapay',
  'instructions': 'Send the exact amount, then add the reference.',
};

class _FakeAuth extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    user: User(id: 'u1', email: 'u1@example.com', createdAt: DateTime(2026)),
  );
}

Widget _walletApp() => ProviderScope(
  overrides: [
    topupReceiversProvider.overrideWith((_) async => [_insta]),
    authStateProvider.overrideWith(() => _FakeAuth()),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: const WalletTopUpPage(),
  ),
);

Widget _driverApp() => ProviderScope(
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: const DriverTopupRequestPage(),
  ),
);

Widget _topupApp() => ProviderScope(
  overrides: [
    receiverProvider.overrideWith((_) async => <String, dynamic>{}),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: const TopupRequestPage(),
  ),
);

void _useTallView(WidgetTester t) {
  t.view.physicalSize = const Size(800, 2000);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

Future<void> _enterAndSubmit(
  WidgetTester t,
  Finder field,
  Finder submit,
  String text,
) async {
  await t.ensureVisible(field);
  await t.pumpAndSettle();
  if (text.isNotEmpty) {
    await t.enterText(field, text);
    await t.pumpAndSettle();
  }
  await t.ensureVisible(submit);
  await t.pumpAndSettle();
  await t.tap(submit);
  await t.pump();
  await t.pump(const Duration(seconds: 1));
}

Future<void> _drainSnackBar(WidgetTester t) async {
  await t.pump(const Duration(seconds: 5));
  await t.pumpAndSettle();
}

void _expectRefused(Finder dialog) {
  expect(find.text('Enter a valid amount greater than zero'), findsOneWidget);
  expect(dialog, findsNothing);
}

void main() {
  group('wallet topup field', () {
    testWidgets('NaN is refused before the confirmation dialog', (t) async {
      _useTallView(t);
      await t.pumpWidget(_walletApp());
      await t.pumpAndSettle();

      await _enterAndSubmit(
        t,
        find.widgetWithText(TextField, 'Select Amount'),
        find.text('Confirm Top Up'),
        'NaN',
      );

      _expectRefused(find.byType(GlassDialog));
      await _drainSnackBar(t);
    });

    testWidgets('1,000 reaches the dialog as 1,000', (t) async {
      _useTallView(t);
      await t.pumpWidget(_walletApp());
      await t.pumpAndSettle();

      await _enterAndSubmit(
        t,
        find.widgetWithText(TextField, 'Select Amount'),
        find.text('Confirm Top Up'),
        '1,000',
      );

      expect(find.byType(GlassDialog), findsOneWidget);
      expect(find.text('Top up your wallet with 1,000 EGP?'), findsOneWidget);

      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(find.byType(GlassDialog), findsNothing);
    });
  });

  group('driver topup field', () {
    testWidgets('invalid amounts are refused before the dialog', (t) async {
      _useTallView(t);
      for (final raw in ['Infinity', '0', '-5', '0,500', '1e9', '']) {
        await t.pumpWidget(_driverApp());
        await t.pumpAndSettle();

        await _enterAndSubmit(
          t,
          find.widgetWithText(TextField, 'Amount'),
          find.text('Submit request'),
          raw,
        );

        _expectRefused(find.byType(AlertDialog));
        await _drainSnackBar(t);
      }
    });

    testWidgets('1,000 reaches the dialog as 1,000', (t) async {
      _useTallView(t);
      await t.pumpWidget(_driverApp());
      await t.pumpAndSettle();

      await _enterAndSubmit(
        t,
        find.widgetWithText(TextField, 'Amount'),
        find.text('Submit request'),
        '1,000',
      );

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('1,000 EGP'), findsOneWidget);

      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('0,50 reaches the dialog as 0.50', (t) async {
      _useTallView(t);
      await t.pumpWidget(_driverApp());
      await t.pumpAndSettle();

      await _enterAndSubmit(
        t,
        find.widgetWithText(TextField, 'Amount'),
        find.text('Submit request'),
        '0,50',
      );

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('0.50 EGP'), findsOneWidget);

      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('provider topup field', () {
    testWidgets('NaN is refused before the confirmation dialog', (t) async {
      _useTallView(t);
      await t.pumpWidget(_topupApp());
      await t.pumpAndSettle();

      await _enterAndSubmit(
        t,
        find.widgetWithText(TextField, 'Amount'),
        find.text('Submit request'),
        'NaN',
      );

      _expectRefused(find.byType(AlertDialog));
      await _drainSnackBar(t);
    });

    testWidgets('1,000 reaches the dialog as 1,000', (t) async {
      _useTallView(t);
      await t.pumpWidget(_topupApp());
      await t.pumpAndSettle();

      await _enterAndSubmit(
        t,
        find.widgetWithText(TextField, 'Amount'),
        find.text('Submit request'),
        '1,000',
      );

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('1,000 EGP'), findsOneWidget);

      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  });
}
