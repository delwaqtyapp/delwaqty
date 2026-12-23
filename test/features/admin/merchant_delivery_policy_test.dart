import 'package:delwaqty/features/admin/presentation/pages/merchant_delivery_policy_dialog.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _blockedDialogApp(List<int> counts, {double textScale = 1}) =>
    MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: ThemeData(fontFamily: 'Cairo'),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: FulfillmentBlockedDialog(
        title: lookupAppLocalizations(const Locale('ar'))
            .merchantDeliveryPolicyFailed,
        otherStoreCounts: counts,
      ),
    );

Future<void> _loadCairoFont() async {
  await (FontLoader(
    'Cairo',
  )..addFont(rootBundle.load('fonts/Cairo-400.ttf'))).load();
}

void main() {
  setUpAll(_loadCairoFont);
  test('blank fields are left out, valid ones typed', () {
    final p = parseDeliveryPolicy(minOrder: '12.5', minutes: '40');
    expect(p, {'p_min_order': 12.5, 'p_delivery_time_min': 40});
  });
  test('no fee parameter is ever produced (1383: fixed platform price)', () {
    final p = parseDeliveryPolicy(minOrder: '50', minutes: '30');
    expect(p, isNotNull);
    expect(p!.containsKey('p_delivery_fee'), isFalse);
  });
  test('type comes from the list row, a missing one hides the selector', () {
    expect(
      fulfillmentTypeFromMerchant({'fulfillment_type': 'shipping'}),
      'shipping',
    );
    expect(
      fulfillmentTypeFromMerchant({'fulfillment_type': 'delivery'}),
      'delivery',
    );
    expect(fulfillmentTypeFromMerchant({'id': 'x'}), isNull);
    expect(
      fulfillmentTypeFromMerchant({'fulfillment_type': 'wholesale'}),
      isNull,
    );
    expect(fulfillmentTypeFromMerchant(const {}), isNull);
  });
  test('a blanked field that had a value is a clear, not a no-op', () {
    expect(
      clearedDeliveryPolicyFields(
        minOrder: '',
        minutes: '30',
        initialMinOrder: '50',
        initialMinutes: '30',
      ),
      ['min_order'],
    );
    expect(
      clearedDeliveryPolicyFields(
        minOrder: '50',
        minutes: '',
        initialMinOrder: '',
        initialMinutes: '30',
      ),
      ['delivery_time_min'],
    );
    expect(
      clearedDeliveryPolicyFields(
        minOrder: '50',
        minutes: '30',
        initialMinOrder: '50',
        initialMinutes: '30',
      ),
      isEmpty,
    );
  });
  test('bad fields flag only the two editable fields', () {
    expect(deliveryPolicyBadFields(minOrder: '-1', minutes: '40'), (
      minOrder: true,
      minutes: false,
    ));
    expect(deliveryPolicyBadFields(minOrder: '', minutes: '999'), (
      minOrder: false,
      minutes: true,
    ));
    expect(deliveryPolicyBadFields(minOrder: '', minutes: ''), (
      minOrder: false,
      minutes: false,
    ));
  });
  test('out of range, non numeric or empty input is refused', () {
    expect(parseDeliveryPolicy(minOrder: '-1', minutes: ''), isNull);
    expect(parseDeliveryPolicy(minOrder: '10001', minutes: ''), isNull);
    expect(parseDeliveryPolicy(minOrder: '', minutes: '4'), isNull);
    expect(parseDeliveryPolicy(minOrder: '', minutes: '241'), isNull);
    expect(parseDeliveryPolicy(minOrder: 'abc', minutes: ''), isNull);
    expect(parseDeliveryPolicy(minOrder: '', minutes: ''), isNull);
  });

  // 1408: the refusal is a returned payload, not a thrown error, and REFUSAL IS THE DEFAULT.
  // The first cut branched on "the blocked list is non-empty" and fell through to the success
  // snackbar for everything else, so every shape below except the last told the admin the terms
  // were saved. These four cases are the shapes that used to lie.
  test('a 1415 refusal yields one other-store count per checkout group', () {
    final refusal = {
      'ok': false,
      'code': 'FULFILLMENT_CHANGE_BLOCKED',
      'blocked': [
        {
          'checkout_group_id': 'g1',
          'started_at': '2026-12-19T20:00:00Z',
          'other_stores': 2,
        },
        {
          'checkout_group_id': 'g2',
          'started_at': '2026-12-19T20:01:00Z',
          'other_stores': 0,
        },
      ],
    };
    final outcome = deliveryPolicySaveOutcome(
      refusal,
      refusedMerchantId: 'refused',
    );
    expect(outcome.saved, isFalse);
    expect(outcome.blockedOtherStoreCounts, [2, 0]);
    expect(blockedOtherStoreCountsFrom(refusal, refusedMerchantId: 'refused'), [
      2,
      0,
    ]);
  });

  test('ok:false with an empty blocked list is still a refusal', () {
    final outcome = deliveryPolicySaveOutcome({
      'ok': false,
      'code': 'FULFILLMENT_CHANGE_BLOCKED',
      'blocked': <Object>[],
    }, refusedMerchantId: 'refused');
    expect(outcome.saved, isFalse);
    expect(outcome.blockedOtherStoreCounts, isEmpty);
  });

  test('another refusal code is a refusal, not a save', () {
    final outcome = deliveryPolicySaveOutcome({
      'ok': false,
      'code': 'DELIVERY_FEE_FIXED',
    }, refusedMerchantId: 'refused');
    expect(outcome.saved, isFalse);
    expect(outcome.blockedOtherStoreCounts, isEmpty);
  });

  test('a payload with no ok key is a refusal, not a save', () {
    // the pre-1408 shape: four keys, no discriminator. It cannot be proven to be a save.
    final outcome = deliveryPolicySaveOutcome({
      'fulfillment_type': 'delivery',
      'delivery_fee': 15,
      'min_order': 0,
      'delivery_time_min': 30,
    }, refusedMerchantId: 'refused');
    expect(outcome.saved, isFalse);
  });

  test('a 1408 refusal counts distinct other merchants, not orders', () {
    final legacyRefusal = {
      'ok': false,
      'code': 'FULFILLMENT_CHANGE_BLOCKED',
      'blocked': [
        {
          'checkout_group_id': 'g1',
          'stores': [
            {'merchant_id': 'refused', 'merchant_name': 'refused merchant'},
            {'merchant_id': 'm2', 'merchant_name': 'legacy merchant two'},
            {'merchant_id': 'm2', 'merchant_name': 'duplicate order from m2'},
            {'merchant_id': 'm3', 'merchant_name': 'legacy merchant three'},
          ],
        },
        {
          'checkout_group_id': 'g2',
          'stores': [
            {'merchant_id': 'refused', 'merchant_name': 'refused merchant'},
            {'merchant_id': 'refused', 'merchant_name': 'second refused order'},
          ],
        },
      ],
    };

    final outcome = deliveryPolicySaveOutcome(
      legacyRefusal,
      refusedMerchantId: 'refused',
    );
    expect(outcome.saved, isFalse);
    expect(outcome.blockedOtherStoreCounts, [2, 0]);
    expect(
      blockedOtherStoreCountsFrom(legacyRefusal, refusedMerchantId: 'refused'),
      [2, 0],
    );
  });

  test('an explicit 1415 zero takes precedence over a legacy stores list', () {
    expect(
      blockedOtherStoreCountsFrom({
        'blocked': [
          {
            'other_stores': 0,
            'stores': [
              {'merchant_id': 'm1', 'merchant_name': 'not shown'},
            ],
          },
        ],
      }, refusedMerchantId: 'refused'),
      [0],
    );
  });

  test('malformed explicit 1415 count does not fall back to 1408 stores', () {
    expect(
      blockedOtherStoreCountsFrom({
        'blocked': [
          {
            'other_stores': null,
            'stores': [
              {'merchant_id': 'm1', 'merchant_name': 'not shown'},
            ],
          },
        ],
      }, refusedMerchantId: 'refused'),
      isEmpty,
    );
  });

  test('a payload that is not a map at all is a refusal', () {
    expect(
      deliveryPolicySaveOutcome(null, refusedMerchantId: 'refused').saved,
      isFalse,
    );
    expect(
      deliveryPolicySaveOutcome('ok', refusedMerchantId: 'refused').saved,
      isFalse,
    );
  });

  test('only ok:true is a save, and it carries no blocked counts', () {
    final outcome = deliveryPolicySaveOutcome({
      'ok': true,
      'fulfillment_type': 'shipping',
      'delivery_fee': 15,
      'min_order': 0,
      'delivery_time_min': 30,
      'blocked': <Object>[],
    }, refusedMerchantId: 'refused');
    expect(outcome.saved, isTrue);
    expect(outcome.blockedOtherStoreCounts, isEmpty);
  });

  testWidgets('the zero-count message gives an action in Arabic at 1x and 2x', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final l10n = lookupAppLocalizations(const Locale('ar'));
    final message = l10n.merchantDeliveryPolicyOpenGroup(0);
    for (final scale in [1.0, 2.0]) {
      await tester.pumpWidget(_blockedDialogApp([0], textScale: scale));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(message, contains('0'));
      expect(message, contains('استنى'));
      expect(message, contains('الدعم'));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('multiple groups say when other stores are involved in Arabic', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final l10n = lookupAppLocalizations(const Locale('ar'));
    final message = l10n.merchantDeliveryPolicyOpenGroupsWithOthers(2);
    for (final scale in [1.0, 2.0]) {
      await tester.pumpWidget(_blockedDialogApp([2, 0], textScale: scale));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(message, contains('2'));
      expect(message, contains('متاجر أخرى'));
      expect(message, contains('استنى'));
      expect(message, contains('الدعم'));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('multiple groups with zero companions say they are store-only', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final l10n = lookupAppLocalizations(const Locale('ar'));
    final message = l10n.merchantDeliveryPolicyOpenGroupsOwnStore(2);
    for (final scale in [1.0, 2.0]) {
      await tester.pumpWidget(_blockedDialogApp([0, 0], textScale: scale));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(message, contains('2'));
      expect(message, contains('المتجر ده بس'));
      expect(message, contains('استنى'));
      expect(message, contains('الدعم'));
      expect(tester.takeException(), isNull);
    }
  });
}
