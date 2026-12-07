import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/_shared/privacy/phone_share_prompt.dart';
import 'package:delwaqty/features/customer/settings/data/phone_sharing_repository.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../helpers/golden_harness.dart';

/// Stands in for the server: records what the widget writes.
class _FakePhoneSharing extends PhoneSharingRepository {
  _FakePhoneSharing({this.standing = false, this.choice, this.hang = false})
    : super(
        SupabaseClient(
          'http://localhost:1',
          'test-key',
          // No auth refresh timer: the test binding fails a pending timer.
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );

  bool standing;
  String? choice;
  final bool hang;
  final List<String> writes = [];
  final Completer<void> gate = Completer<void>();

  Future<T> _maybeHang<T>(T value) async {
    if (hang) await gate.future;
    return value;
  }

  @override
  Future<bool> shareDuringOrders() => _maybeHang(standing);

  @override
  Future<void> setShareDuringOrders(bool value) async {
    standing = value;
    writes.add('standing:$value');
  }

  @override
  Future<String?> orderChoice(String orderId) => _maybeHang(choice);

  @override
  Future<void> setOrderChoice(String orderId, OrderShareChoice c) async {
    choice = c.name;
    writes.add('${c.name}:$orderId');
  }
}

Widget _app(
  _FakePhoneSharing repo, {
  PhoneShareAudience audience = PhoneShareAudience.customer,
}) {
  return ProviderScope(
    overrides: [phoneSharingRepositoryProvider.overrideWithValue(repo)],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: PhoneSharePrompt(orderId: 'order-1', audience: audience),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: <int>[400, 500, 600, 700],
      materialIcons: true,
    );
  });

  testWidgets('offers to share when nothing is shared yet', (tester) async {
    await tester.pumpWidget(_app(_FakePhoneSharing()));
    await tester.pump();

    expect(find.text('Share your number with the captain?'), findsOneWidget);
    expect(find.text('Share my number'), findsOneWidget);
  });

  testWidgets('stays quiet while the answers are still loading', (
    tester,
  ) async {
    final repo = _FakePhoneSharing(hang: true);
    await tester.pumpWidget(_app(repo));
    await tester.pump();

    expect(find.text('Share your number with the captain?'), findsNothing);

    repo.gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Share your number with the captain?'), findsOneWidget);
  });

  testWidgets('sharing writes the grant for this order', (tester) async {
    final repo = _FakePhoneSharing();
    await tester.pumpWidget(_app(repo));
    await tester.pump();

    await tester.tap(find.text('Share my number'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(repo.writes, contains('share:order-1'));
    expect(find.text('Share your number with the captain?'), findsNothing);
  });

  testWidgets('"Not now" records the decline and keeps it hidden', (
    tester,
  ) async {
    final repo = _FakePhoneSharing();
    await tester.pumpWidget(_app(repo));
    await tester.pump();

    await tester.tap(find.text('Not now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(repo.writes, contains('decline:order-1'));
    expect(find.text('Share your number with the captain?'), findsNothing);
  });

  testWidgets('stays hidden when the standing preference is on', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_FakePhoneSharing(standing: true)));
    await tester.pump();

    expect(find.text('Share your number with the captain?'), findsNothing);
  });

  testWidgets('stays hidden after an earlier decline', (tester) async {
    await tester.pumpWidget(_app(_FakePhoneSharing(choice: 'decline')));
    await tester.pump();

    expect(find.text('Share your number with the captain?'), findsNothing);
  });

  test('the offer is gated to live orders', () {
    expect(orderNumberShareIsLive('delivering'), isTrue);
    expect(orderNumberShareIsLive('picked_up'), isTrue);
    expect(orderNumberShareIsLive('confirmed'), isTrue);
    expect(orderNumberShareIsLive('delivered'), isFalse);
    expect(orderNumberShareIsLive('completed'), isFalse);
    expect(orderNumberShareIsLive('cancelled'), isFalse);
    expect(orderNumberShareIsLive(null), isFalse);
  });

  testWidgets('the captain gets the mirrored offer', (tester) async {
    await tester.pumpWidget(
      _app(_FakePhoneSharing(), audience: PhoneShareAudience.captain),
    );
    await tester.pump();

    expect(find.text('Share your number with the customer?'), findsOneWidget);
  });

  testWidgets('both actions stay readable at 360dp Arabic 2x', (tester) async {
    setGoldenViewport(tester, size: const Size(360, 800));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          phoneSharingRepositoryProvider.overrideWithValue(_FakePhoneSharing()),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: Builder(
            builder: (BuildContext ctx) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                textScaler: const TextScaler.linear(2),
              ),
              child: const Scaffold(
                body: Padding(
                  padding: EdgeInsets.all(16),
                  child: PhoneSharePrompt(orderId: 'order-1'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    final Object? err = tester.takeException();
    expect(err, isNull, reason: 'the action row overflowed: $err');
    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byType(PhoneSharePrompt)),
    );
    for (final String label in <String>[
      l10n.phoneShareNotNow,
      l10n.phoneShareAction,
    ]) {
      final Rect box = tester.getRect(find.text(label));
      expect(box.left, greaterThanOrEqualTo(0));
      expect(box.right, lessThanOrEqualTo(360));
      debugPrint('prompt "$label" rect=$box');
    }
  });
}
