import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/features/_shared/auth/presentation/email_verified_dialog.dart';
import 'package:delwaqty/features/_shared/auth/presentation/recovery_state.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    RecoveryGate.resetForTest();
  });

  test('guard: stay while pending, leave to login when finished', () {
    expect(recoveryRedirect(pending: false, location: '/home'), isNull);
    expect(
      recoveryRedirect(pending: true, location: '/home'),
      resetPasswordRoute,
    );
    expect(
      recoveryRedirect(pending: true, location: resetPasswordRoute),
      isNull,
    );
    expect(
      recoveryRedirect(pending: false, location: resetPasswordRoute),
      '/login',
    );
  });

  test('the flag survives an app restart for the same user only', () async {
    await RecoveryGate.mark('user-1');
    RecoveryGate.pending.value = false; // simulated cold start
    await RecoveryGate.restore('user-1');
    expect(RecoveryGate.pending.value, isTrue);

    RecoveryGate.pending.value = false;
    await RecoveryGate.restore('user-2');
    expect(RecoveryGate.pending.value, isFalse);
    // the stale flag was dropped
    await RecoveryGate.restore('user-1');
    expect(RecoveryGate.pending.value, isFalse);
  });

  test('clear removes the persisted flag', () async {
    await RecoveryGate.mark('user-1');
    await RecoveryGate.clear();
    await RecoveryGate.restore('user-1');
    expect(RecoveryGate.pending.value, isFalse);
  });

  testWidgets('the flag survives a full provider-scope reset', (t) async {
    final seen = <bool>[];
    Widget host(String key) => ProviderScope(
      key: ValueKey<String>(key),
      child: Consumer(
        builder: (context, ref, _) {
          seen.add(ref.watch(passwordRecoveryPendingProvider));
          return const SizedBox();
        },
      ),
    );
    await t.pumpWidget(host('none'));
    RecoveryGate.pending.value = true;
    await t.pump();
    // AuthScopeGate swaps the keyed scope when the user id changes.
    await t.pumpWidget(host('user-1'));
    expect(seen.last, isTrue);
  });

  testWidgets('a PKCE ?code= callback never shows the email-verified dialog '
      'while recovery is pending, even if the event arrives late', (t) async {
    final navKey = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          navigatorKey: navKey,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Consumer(
            builder: (context, ref, _) => ElevatedButton(
              onPressed: () =>
                  handleEmailConfirmedDeepLink(ref, navigatorKey: navKey),
              child: const Text('link'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('link'));
    await t.pump(const Duration(milliseconds: 500));
    RecoveryGate.pending.value = true; // the recovery event arrives late
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Your email is confirmed'), findsNothing);
  });
}
