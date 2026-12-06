import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/features/admin/presentation/pages/merchant_delivery_policy_dialog.dart';

/// The delivery-policy dialog used to read fulfillment_type straight from
/// public.merchants, where authenticated has no SELECT, catch the error with an
/// empty catch, and fall back to 'delivery'. A shipping store was shown
/// 'delivery' as though somebody had read it. These tests fail if that
/// fallback comes back: absence has to stay absent, and the dialog has to say
/// so instead of showing a value.

void main() {
  group('merchantFulfillmentType', () {
    test(
      'a row that does not carry the column yields null, never a default',
      () {
        expect(merchantFulfillmentType({'id': 'm1', 'name': 'shop'}), isNull);
      },
    );

    test('a null value yields null', () {
      expect(merchantFulfillmentType({'fulfillment_type': null}), isNull);
    });

    test('an empty value yields null', () {
      expect(merchantFulfillmentType({'fulfillment_type': '   '}), isNull);
    });

    test('a value the app does not know yields null rather than a guess', () {
      expect(merchantFulfillmentType({'fulfillment_type': 'express'}), isNull);
    });

    test('the two real values pass through', () {
      expect(
        merchantFulfillmentType({'fulfillment_type': 'delivery'}),
        'delivery',
      );
      expect(
        merchantFulfillmentType({'fulfillment_type': 'shipping'}),
        'shipping',
      );
      expect(
        merchantFulfillmentType({'fulfillment_type': ' shipping '}),
        'shipping',
      );
    });
  });

  testWidgets('the dialog says the type is unavailable when the row has none', (
    tester,
  ) async {
    // autoRefreshToken off: the client's refresh timer otherwise outlives the
    // tree and fails the test as a pending timer.
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test-anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [supabaseClientProvider.overrideWithValue(client)],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: Consumer(
                  builder: (context, ref, _) => TextButton(
                    onPressed: () => showMerchantDeliveryPolicyDialog(
                      context,
                      ref,
                      {'id': 'm1', 'name': 'shop', 'delivery_fee': 15},
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.text('Unavailable'), findsOneWidget);
    // No selector, and above all no confident 'delivery' answer.
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
  });

  group('changedDeliveryPolicyFields', () {
    const merchant = {
      'delivery_fee': 15,
      'min_order': 0,
      'delivery_time_min': 30,
    };
    final prefilled = parseDeliveryPolicy(
      fee: '15',
      minOrder: '0',
      minutes: '30',
    );

    test('a type-only edit sends no numeric field at all', () {
      // The whole point: tapping save with only the fulfillment type changed
      // must not re-send the prefilled numbers over a concurrent edit, and it
      // must leave exactly one RPC to make.
      expect(
        changedDeliveryPolicyFields(
          parsed: prefilled,
          merchant: merchant,
          feeText: '15',
          minOrderText: '0',
          minutesText: '30',
        ),
        isEmpty,
      );
    });

    test('only the field that moved is sent', () {
      final changed = changedDeliveryPolicyFields(
        parsed: parseDeliveryPolicy(fee: '20', minOrder: '0', minutes: '30'),
        merchant: merchant,
        feeText: '20',
        minOrderText: '0',
        minutesText: '30',
      );
      expect(changed.keys, ['p_delivery_fee']);
      expect(changed['p_delivery_fee'], 20);
    });

    test('nothing parsed sends nothing', () {
      expect(
        changedDeliveryPolicyFields(
          parsed: null,
          merchant: merchant,
          feeText: '',
          minOrderText: '',
          minutesText: '',
        ),
        isEmpty,
      );
    });
  });
}
