import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:postgrest/postgrest.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/provider/merchant/presentation/widgets/merchant_pickup_scan_button.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Records every RPC call and answers each with [result].
class _ScanClient extends Fake implements SupabaseClient {
  _ScanClient(this.result);

  final Map<String, dynamic> result;
  final List<({String fn, Map<String, dynamic>? params})> rpcCalls = [];

  @override
  PostgrestFilterBuilder<T> rpc<T>(
    String fn, {
    Map<String, dynamic>? params,
    get = false,
  }) {
    rpcCalls.add((fn: fn, params: params));
    return _CompletedRpc<T>(result);
  }
}

/// A PostgrestFilterBuilder whose await completes with [value].
class _CompletedRpc<T> extends Fake implements PostgrestFilterBuilder<T> {
  _CompletedRpc(this.value);

  final Object? value;

  @override
  Future<R> then<R>(
    FutureOr<R> Function(T value) onValue, {
    Function? onError,
  }) => Future<T>.value(value as T).then(onValue, onError: onError);
}

Widget _host(
  _ScanClient client, {
  required PickupQrScanner scanner,
  VoidCallback? onStarted,
  Locale locale = const Locale('en'),
}) {
  return ProviderScope(
    overrides: [supabaseClientProvider.overrideWithValue(client)],
    child: MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: Center(
          child: MerchantPickupScanButton(
            orderId: 'order-1',
            scanner: scanner,
            onStarted: onStarted,
          ),
        ),
      ),
    ),
  );
}

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final ar = lookupAppLocalizations(const Locale('ar'));

  testWidgets(
    'a scanned captain QR is sent with the order, and a started delivery '
    'says so and refreshes the list',
    (tester) async {
      final client = _ScanClient({'ok': true, 'status': 'delivering'});
      var started = 0;
      await tester.pumpWidget(
        _host(
          client,
          scanner: (_) async => '  tok-1 \n',
          onStarted: () => started++,
        ),
      );

      expect(find.text(en.merchantScanCaptainQr), findsOneWidget);
      await tester.tap(find.text(en.merchantScanCaptainQr));
      await tester.pumpAndSettle();

      expect(client.rpcCalls, hasLength(1));
      expect(client.rpcCalls.single.fn, 'merchant_start_delivery');
      expect(client.rpcCalls.single.params, {
        'p_order_id': 'order-1',
        'p_token': 'tok-1',
      });
      expect(find.text(en.merchantPickupStarted), findsOneWidget);
      expect(started, 1);
    },
  );

  testWidgets('a refused scan shows the human text, not the code', (
    tester,
  ) async {
    final client = _ScanClient({'ok': false, 'code': 'TOKEN_USED'});
    var started = 0;
    await tester.pumpWidget(
      _host(client, scanner: (_) async => 'tok-1', onStarted: () => started++),
    );

    await tester.tap(find.text(en.merchantScanCaptainQr));
    await tester.pumpAndSettle();

    expect(find.text(en.merchantPickupTokenUsed), findsOneWidget);
    expect(find.textContaining('TOKEN_USED'), findsNothing);
    expect(started, 0);
  });

  testWidgets('the refusal reads in Arabic for an Arabic merchant', (
    tester,
  ) async {
    final client = _ScanClient({'ok': false, 'code': 'PRICE_NOT_AGREED'});
    await tester.pumpWidget(
      _host(client, scanner: (_) async => 'tok-1', locale: const Locale('ar')),
    );

    await tester.tap(find.text(ar.merchantScanCaptainQr));
    await tester.pumpAndSettle();

    expect(find.text(ar.merchantPickupPriceNotAgreed), findsOneWidget);
  });

  testWidgets('a cancelled scan calls nothing', (tester) async {
    final client = _ScanClient({'ok': true});
    await tester.pumpWidget(_host(client, scanner: (_) async => null));

    await tester.tap(find.text(en.merchantScanCaptainQr));
    await tester.pumpAndSettle();

    expect(client.rpcCalls, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  test('every merchant_start_delivery refusal code has human text', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      final seen = <String>{};
      for (final code in [
        'NOT_FOUND',
        'NOT_ALLOWED',
        'TOKEN_INVALID',
        'TOKEN_USED',
        'TOKEN_EXPIRED',
        'TOKEN_ORDER_MISMATCH',
        'CAPTAIN_MISMATCH',
        'RIDE_NOT_READY',
        'ORDER_NOT_READY',
        'PRICE_NOT_AGREED',
        'CAPTAIN_NOT_OPERATIONAL',
        'UNAUTHENTICATED',
        'USE_CASHIER_QR_SCAN',
      ]) {
        final text = merchantPickupScanErrorText(l10n, code);
        expect(text, isNotEmpty, reason: code);
        expect(text, isNot(contains(code)), reason: code);
        expect(text, isNot(l10n.error), reason: code);
        seen.add(text);
      }
      // Each refusal says something different, so the merchant knows which.
      expect(seen, hasLength(13), reason: locale.toString());
      expect(merchantPickupScanErrorText(l10n, 'SOMETHING_NEW'), l10n.error);
    }
  });

  test('the scan is offered while the order waits for its captain', () {
    expect(merchantPickupScanStatuses, {'preparing', 'ready'});
  });
}
