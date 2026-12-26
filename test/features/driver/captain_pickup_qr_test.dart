import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:postgrest/postgrest.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/customer/delivery/data/datasources/remote/supabase_delivery_data_source.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/delivery_order.dart';
import 'package:delwaqty/features/customer/delivery/domain/repositories/delivery_repository.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/features/driver/presentation/pages/captain_pickup_qr_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

import '../../helpers/golden_harness.dart';

/// Records every RPC call and answers each with [result].
class _PickupClient extends Fake implements SupabaseClient {
  _PickupClient(this.result, {this.error});

  final Map<String, dynamic> result;
  final Object? error;
  final List<({String fn, Map<String, dynamic>? params})> rpcCalls = [];

  @override
  PostgrestFilterBuilder<T> rpc<T>(
    String fn, {
    Map<String, dynamic>? params,
    get = false,
  }) {
    rpcCalls.add((fn: fn, params: params));
    if (error != null) throw error!;
    return _CompletedRpc<T>(result);
  }
}

/// A PostgrestFilterBuilder whose await completes with [value]. Only [then]
/// is exercised by `await`; every other member stays the Fake noSuchMethod.
class _CompletedRpc<T> extends Fake implements PostgrestFilterBuilder<T> {
  _CompletedRpc(this.value);

  final Object? value;

  @override
  Future<R> then<R>(
    FutureOr<R> Function(T value) onValue, {
    Function? onError,
  }) => Future<T>.value(value as T).then(onValue, onError: onError);
}

/// Answers each read of the ride with the next status in [statuses], then
/// keeps answering with the last one.
class _RideRepo extends Fake implements DeliveryRepository {
  _RideRepo(this.statuses);

  final List<String> statuses;
  int reads = 0;

  @override
  Future<DeliveryOrder?> getDeliveryOrderById(String id) async {
    final index = reads < statuses.length ? reads : statuses.length - 1;
    final status = statuses[index];
    reads++;
    return DeliveryOrder(
      id: id,
      serviceType: 'food_delivery',
      pickupLatitude: 0,
      pickupLongitude: 0,
      dropoffLatitude: 0,
      dropoffLongitude: 0,
      status: status,
    );
  }
}

/// Answers with the status it held when the read started, and can hold a
/// read open until [hold] completes.
class _SlowRideRepo extends Fake implements DeliveryRepository {
  String status = 'arrived';
  Completer<void>? hold;
  int reads = 0;

  @override
  Future<DeliveryOrder?> getDeliveryOrderById(String id) async {
    reads++;
    final seen = status;
    final held = hold;
    if (held != null) await held.future;
    return DeliveryOrder(
      id: id,
      serviceType: 'food_delivery',
      pickupLatitude: 0,
      pickupLongitude: 0,
      dropoffLatitude: 0,
      dropoffLongitude: 0,
      status: seen,
    );
  }
}

Map<String, dynamic> _issued() {
  final expires = DateTime.now().add(CaptainPickupQrPage.tokenLifetime);
  return {
    'ok': true,
    'token': 'tok-1',
    'expires_at': expires.toIso8601String(),
  };
}

Widget _host(
  _PickupClient client,
  DeliveryRepository repo,
  void Function(bool? result) onResult, {
  Locale locale = const Locale('en'),
  double textScale = 1,
  CreateCaptainPickupToken? createPickupToken,
}) {
  return ProviderScope(
    overrides: [
      supabaseClientProvider.overrideWithValue(client),
      deliveryRepositoryProvider.overrideWithValue(repo),
      if (createPickupToken != null)
        createCaptainPickupTokenProvider.overrideWithValue(createPickupToken),
    ],
    child: RepaintBoundary(
      key: const ValueKey('capture'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final result = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => const CaptainPickupQrPage(rideId: 'ride-1'),
                  ),
                );
                onResult(result);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Hide Flutter's debug ribbon so it cannot become part of the UI golden.
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [300, 400, 500, 600, 700, 800, 900],
      materialIcons: true,
    );
  });

  final en = lookupAppLocalizations(const Locale('en'));

  testWidgets('pickup QR failure frame at 320 ar 2x', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ar = lookupAppLocalizations(const Locale('ar'));
    await tester.pumpWidget(
      _host(
        _PickupClient(_issued(), error: Exception('network connection failed')),
        _RideRepo(['arrived']),
        (_) {},
        locale: const Locale('ar'),
        textScale: 2,
      ),
    );
    await _open(tester);
    expect(find.text(ar.noConnection), findsOneWidget);
    expect(find.text(ar.retry), findsOneWidget);
    await expectLater(
      find.byKey(const ValueKey('capture')),
      matchesGoldenFile('goldens/captain_pickup_qr_320_ar_2x.png'),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('network failure can retry through the injected creator', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      _host(
        _PickupClient(_issued()),
        _RideRepo(['arrived']),
        (_) {},
        locale: const Locale('ar'),
        createPickupToken: (rideId) async {
          expect(rideId, 'ride-1');
          calls++;
          if (calls == 1) throw Exception('network connection failed');
          return _issued();
        },
      ),
    );
    await _open(tester);
    final ar = lookupAppLocalizations(const Locale('ar'));
    expect(find.text(ar.noConnection), findsOneWidget);
    await tester.tap(find.text(ar.retry));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(calls, 2);
    expect(find.byType(QrImageView), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'the QR is made on open, and the page closes with true once the cashier '
    'scan moves the ride to inTrip',
    (tester) async {
      final client = _PickupClient(_issued());
      final repo = _RideRepo(['arrived', 'inTrip']);
      var returned = false;
      bool? result;
      void onResult(bool? r) {
        returned = true;
        result = r;
      }

      await tester.pumpWidget(_host(client, repo, onResult));
      await _open(tester);

      expect(client.rpcCalls, hasLength(1));
      expect(client.rpcCalls.single.fn, 'captain_create_pickup_token');
      expect(client.rpcCalls.single.params, {'p_ride_id': 'ride-1'});
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.textContaining(en.pickupQrExpiresIn('')), findsOneWidget);

      await tester.pump(CaptainPickupQrPage.pollInterval);
      expect(repo.reads, 1);
      expect(returned, isFalse);

      await tester.pump(CaptainPickupQrPage.pollInterval);
      await tester.pump(const Duration(milliseconds: 500));
      expect(repo.reads, 2);
      expect(returned, isTrue);
      expect(result, isTrue);
      expect(find.byType(CaptainPickupQrPage), findsNothing);

      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('an expired QR is hidden, says so, and a new one can be made', (
    tester,
  ) async {
    final client = _PickupClient(_issued());
    final repo = _RideRepo(['arrived']);
    await tester.pumpWidget(_host(client, repo, (_) {}));
    await _open(tester);
    expect(find.byType(QrImageView), findsOneWidget);

    await tester.pump(
      CaptainPickupQrPage.tokenLifetime + const Duration(seconds: 2),
    );
    await tester.pump();
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text(en.pickupQrExpired), findsOneWidget);
    final readsAtExpiry = repo.reads;

    // A few last reads catch a scan that landed at the end, then they stop.
    await tester.pump(
      CaptainPickupQrPage.pollInterval * (CaptainPickupQrPage.finalChecks + 1),
    );
    final readsAfterFinal = repo.reads;
    expect(
      readsAfterFinal - readsAtExpiry,
      CaptainPickupQrPage.finalChecks,
      reason: 'each last check is a real read',
    );
    await tester.pump(CaptainPickupQrPage.pollInterval * 3);
    expect(repo.reads, readsAfterFinal, reason: 'no checks without a QR');

    await tester.tap(find.text(en.pickupQrCreate));
    await tester.pump();
    await tester.pump();
    expect(client.rpcCalls, hasLength(2));
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text(en.pickupQrExpired), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a read still open at expiry does not use up the last checks, so a scan '
    'that landed at the end still closes the page',
    (tester) async {
      final client = _PickupClient(_issued());
      final repo = _SlowRideRepo()..hold = Completer<void>();
      var returned = false;
      bool? result;
      await tester.pumpWidget(
        _host(client, repo, (r) {
          returned = true;
          result = r;
        }),
      );
      await _open(tester);

      // The first poll hangs past expiry; the cashier scans at the end.
      await tester.pump(
        CaptainPickupQrPage.tokenLifetime + const Duration(seconds: 2),
      );
      await tester.pump();
      expect(find.text(en.pickupQrExpired), findsOneWidget);
      repo.status = 'inTrip';
      await tester.pump(
        CaptainPickupQrPage.pollInterval *
            (CaptainPickupQrPage.finalChecks + 1),
      );
      expect(repo.reads, 1, reason: 'no read starts while one is open');

      // The hung read answers with what it saw before the scan.
      final held = repo.hold!;
      repo.hold = null;
      held.complete();
      await tester.pump();
      expect(returned, isFalse);

      await tester.pump(CaptainPickupQrPage.pollInterval);
      await tester.pump(const Duration(milliseconds: 500));
      expect(returned, isTrue);
      expect(result, isTrue);

      await tester.pumpWidget(const SizedBox());
    },
  );

  test('every pickup QR refusal code has human text', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      for (final code in [
        'ORDER_NOT_READY',
        'NOT_YOUR_ORDER',
        'NO_ACTIVE_RIDE',
        'CAPTAIN_NOT_OPERATIONAL',
        'UNAUTHENTICATED',
        'NOT_A_DRIVER',
        'ORDER_NOT_FOUND',
      ]) {
        final text = pickupQrErrorText(l10n, code);
        expect(text, isNotEmpty);
        expect(text, isNot(contains(code)));
        expect(text, isNot(l10n.error), reason: code);
      }
    }
  });

  test('the OTP start refused for the cashier QR is recognised', () {
    final refusal = DeliveryException(DeliveryException.useCashierQrScan);
    expect(refusal.isUseCashierQrScan, isTrue);
    expect(isUseCashierQrScanError(refusal), isTrue);
    expect(
      isUseCashierQrScanError(DeliveryException('driver_not_operational')),
      isFalse,
    );
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      expect(appErrorMessage(l10n, refusal), l10n.pickupQrUseCashierScan);
    }
  });

  test('the countdown reads minutes:seconds and never 0:00 early', () {
    expect(formatPickupQrCountdown(const Duration(minutes: 5)), '5:00');
    expect(formatPickupQrCountdown(const Duration(seconds: 61)), '1:01');
    expect(formatPickupQrCountdown(const Duration(milliseconds: 300)), '0:01');
    expect(formatPickupQrCountdown(const Duration(seconds: -2)), '0:00');
  });

  test('a phone clock far from the server falls back to the token life', () {
    final now = DateTime.utc(2026, 1, 1, 10);
    String at(Duration d) => now.add(d).toIso8601String();
    const life = CaptainPickupQrPage.tokenLifetime;
    expect(
      pickupQrRemaining(at(const Duration(minutes: 4)), now),
      const Duration(minutes: 4),
    );
    expect(pickupQrRemaining(at(const Duration(minutes: 9)), now), life);
    expect(pickupQrRemaining(at(const Duration(minutes: -1)), now), life);
    expect(pickupQrRemaining(null, now), life);
    expect(pickupQrRemaining('not a time', now), life);
  });
}
