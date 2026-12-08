import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';

class _MockMerchantRepository extends Mock implements MerchantRepository {}

Merchant _merchant({
  required bool isOpenNow,
  double? minimumOrder,
  int? deliveryMinutes,
}) => Merchant(
  id: 'm1',
  name: 'Test',
  type: MerchantType.restaurant,
  latitude: 0,
  longitude: 0,
  isOpenNow: isOpenNow,
  minimumOrder: minimumOrder,
  estimatedDeliveryMinutes: deliveryMinutes,
  createdAt: DateTime(2024),
);

void main() {
  group('merchantOpenStatusProvider', () {
    test('known open when the merchant is open', () async {
      final repo = _MockMerchantRepository();
      when(() => repo.getMerchantById('m1'))
          .thenAnswer((_) async => _merchant(isOpenNow: true));
      final container = ProviderContainer(
        overrides: [merchantRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      final result = await container.read(
        merchantOpenStatusProvider('m1').future,
      );
      expect(result.isUnknown, isFalse);
      expect(result.valueOrNull, isTrue);
    });

    test('known closed when the merchant is closed', () async {
      final repo = _MockMerchantRepository();
      when(() => repo.getMerchantById('m1'))
          .thenAnswer((_) async => _merchant(isOpenNow: false));
      final container = ProviderContainer(
        overrides: [merchantRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      final result = await container.read(
        merchantOpenStatusProvider('m1').future,
      );
      expect(result.isUnknown, isFalse);
      expect(result.valueOrNull, isFalse);
    });

    // The input the three providers disagreed about: not a mock answering
    // false, a fetch that fails. Nothing on the path may say open.
    test('a failed lookup is unknown, and unknown is never open', () async {
      final repo = _MockMerchantRepository();
      when(() => repo.getMerchantById('m1')).thenThrow(Exception('offline'));
      final container = ProviderContainer(
        overrides: [merchantRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      final result = await container.read(
        merchantOpenStatusProvider('m1').future,
      );
      expect(result.isUnknown, isTrue);
      expect(result.valueOrNull, isNot(isTrue));
      expect(result.valueOrNull, isNull);
    });

    test('a merchant the repository cannot find is unknown too', () async {
      final repo = _MockMerchantRepository();
      when(() => repo.getMerchantById('m1')).thenAnswer((_) async => null);
      final container = ProviderContainer(
        overrides: [merchantRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      final result = await container.read(
        merchantOpenStatusProvider('m1').future,
      );
      expect(result.isUnknown, isTrue);
    });
  });

  group('the cart merchant values fail closed too', () {
    test(
      'minimum order: a failed lookup is unknown, not a thrown provider',
      () async {
        final repo = _MockMerchantRepository();
        when(() => repo.getMerchantById('m1')).thenThrow(Exception('offline'));
        final container = ProviderContainer(
          overrides: [merchantRepositoryProvider.overrideWithValue(repo)],
        );
        addTearDown(container.dispose);

        final result = await container.read(
          cartMerchantMinOrderProvider('m1').future,
        );
        expect(result.isUnknown, isTrue);
        expect(result.valueOrNull, isNull);
      },
    );

    test('delivery minutes: a failed lookup is unknown', () async {
      final repo = _MockMerchantRepository();
      when(() => repo.getMerchantById('m1')).thenThrow(Exception('offline'));
      final container = ProviderContainer(
        overrides: [merchantRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      final result = await container.read(
        cartMerchantDeliveryMinutesProvider('m1').future,
      );
      expect(result.isUnknown, isTrue);
      expect(result.valueOrNull, isNull);
    });

    test('a known merchant keeps its real values', () async {
      final repo = _MockMerchantRepository();
      when(() => repo.getMerchantById('m1')).thenAnswer(
        (_) async =>
            _merchant(isOpenNow: true, minimumOrder: 75, deliveryMinutes: 25),
      );
      final container = ProviderContainer(
        overrides: [merchantRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      final min = await container.read(
        cartMerchantMinOrderProvider('m1').future,
      );
      final minutes = await container.read(
        cartMerchantDeliveryMinutesProvider('m1').future,
      );
      expect(min.isUnknown, isFalse);
      expect(min.valueOrNull, 75);
      expect(minutes.isUnknown, isFalse);
      expect(minutes.valueOrNull, 25);
    });
  });
}
