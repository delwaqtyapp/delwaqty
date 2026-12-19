import 'dart:async';

import 'package:delwaqty/core/errors/exceptions.dart' as app_errors;
import 'package:delwaqty/data/datasources/remote/supabase_merchant_data_source.dart';
import 'package:delwaqty/data/repositories/merchant_repository_impl.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/branch.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/delivery_zone.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/offer.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/restaurant_settings.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/working_hours.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/branch_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/offer_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/restaurant_settings_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/working_hours_repository.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/pages/restaurant_detail_page.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/widgets/delivery_zone_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/inline_retry_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;

/// The store page is the frame the founder was shown on 19 Dec, and it had
/// two ways to leave a customer with nothing to act on:
///
///  * a read that stalled (a village connection that drops packets rather
///    than refusing the socket) left the skeleton up forever, because no
///    read on the customer path had a bound;
///  * a section read that failed was swallowed into `SizedBox.shrink()`, so
///    branches, hours and offers simply vanished with no word and no retry.
///
/// Both tests fail on the code as it stood: the first never leaves the
/// loading state, the second finds no retry control anywhere on the page.
void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  Future<void> pumpStorePage(WidgetTester tester, List<Override> overrides) {
    return tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          deliveryZonesProvider.overrideWith(
            (ref, id) async => const <DeliveryZone>[],
          ),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RestaurantDetailPage(merchantId: 'merchant-1'),
        ),
      ),
    );
  }

  testWidgets('a stalled read fails at the customer-path bound, as a timeout', (
    tester,
  ) async {
    final repo = MerchantRepositoryImpl(
      _StalledMerchantDataSource(),
      AppLogger(),
    );
    Object? error;
    repo.getMerchantById('merchant-1').catchError((Object e) {
      error = e;
      return null;
    });

    // 19 s: still waiting. The bound must be long enough that a village
    // connection which is merely slow is never turned into an error.
    await tester.pump(const Duration(seconds: 19));
    expect(error, isNull, reason: 'a slow store must not read as a broken one');

    // Past 20 s the read fails, and it fails as the type the UI already
    // renders as "the request took too long" rather than as a server fault.
    await tester.pump(const Duration(seconds: 2));
    expect(error, isA<app_errors.TimeoutException>());
  });

  testWidgets('a failed section read says so and offers a retry', (
    tester,
  ) async {
    // Only the merchant is stubbed here: the other section repositories are
    // left to fail on their own (no server in this harness), which is exactly
    // the condition under test - a section that cannot load must say so and
    // offer a retry, not shrink to nothing.
    await pumpStorePage(tester, [
      merchantRepositoryProvider.overrideWithValue(_FixedMerchantRepository()),
      branchRepositoryProvider.overrideWithValue(_FailingBranchRepository()),
    ]);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }

    expect(
      find.byType(InlineRetryNotice),
      findsWidgets,
      reason: 'a failed section may not simply vanish from the page',
    );
    expect(find.text('Retry'), findsWidgets);
  });
}

final _merchant = Merchant(
  id: 'merchant-1',
  name: 'Store',
  type: MerchantType.restaurant,
  latitude: 30.0,
  longitude: 31.2,
  createdAt: DateTime.utc(2026, 1, 1),
);

class _StalledMerchantDataSource implements SupabaseMerchantDataSource {
  @override
  Future<Merchant?> getMerchantById(String id) => Completer<Merchant?>().future;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _FixedMerchantRepository implements MerchantRepository {
  @override
  Future<Merchant?> getMerchantById(String id) async => _merchant;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _FailingBranchRepository implements BranchRepository {
  @override
  Future<List<Branch>> getBranches(String merchantId) async =>
      throw Exception('connection lost');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _EmptyHoursRepository implements WorkingHoursRepository {
  @override
  Future<List<WorkingHours>> getHours(
    String merchantId, {
    String? branchId,
  }) async => const <WorkingHours>[];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _NoSettingsRepository implements RestaurantSettingsRepository {
  @override
  Future<RestaurantSettings?> getSettings(String merchantId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _NoOffersRepository implements OfferRepository {
  @override
  Future<List<Offer>> getActiveOffers(String merchantId) async =>
      const <Offer>[];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}
