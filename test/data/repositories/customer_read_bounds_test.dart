import 'dart:async';

import 'package:delwaqty/core/errors/exceptions.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:delwaqty/data/datasources/remote/supabase_merchant_data_source.dart';
import 'package:delwaqty/data/datasources/remote/supabase_review_data_source.dart';
import 'package:delwaqty/data/repositories/merchant_repository_impl.dart';
import 'package:delwaqty/data/repositories/review_repository_impl.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:flutter_test/flutter_test.dart';

// Three reads the reviewer found still unbounded at head 8763e82e, each with
// its own landing place. Bounding them is not enough on its own: the timeout
// has to end where the failure already ends, or it turns a stall into a
// different defect. The cart's fulfillment read must fail closed to "every
// store unknown"; the two review-eligibility reads must fail as the timeout the
// UI already words as "the request took too long".

void main() {
  testWidgets('a stalled fulfillment read fails closed, it does not throw', (
    tester,
  ) async {
    final repo = MerchantRepositoryImpl(_StalledMerchant(), AppLogger());
    Map<String, FulfillmentType>? types;
    Object? error;
    repo
        .getFulfillmentTypes({'m1'})
        .then((value) => types = value, onError: (Object e) => error = e);

    await tester.pump(const Duration(seconds: 19));
    expect(types, isNull, reason: 'a slow read must not read as a broken one');

    await tester.pump(const Duration(seconds: 2));
    expect(error, isNull, reason: 'the guard fails closed, it does not throw');
    expect(
      types,
      isEmpty,
      reason: 'every id unknown is the fail-closed answer',
    );
  });

  for (final read in [
    'hasOrderlessMerchantReview',
    'hasDeliveredOrderForMerchant',
  ]) {
    testWidgets('a stalled $read fails as the app timeout', (tester) async {
      final repo = ReviewRepositoryImpl(_StalledReviews());
      Object? error;
      Future<bool> call() => read == 'hasOrderlessMerchantReview'
          ? repo.hasOrderlessMerchantReview('m1')
          : repo.hasDeliveredOrderForMerchant('m1');
      call().catchError((Object e) {
        error = e;
        return false;
      });

      await tester.pump(const Duration(seconds: 19));
      expect(
        error,
        isNull,
        reason: 'a slow read must not read as a broken one',
      );

      await tester.pump(const Duration(seconds: 2));
      expect(
        error,
        isA<TimeoutException>(),
        reason: 'the customer reads "took too long", not "our side broke"',
      );
    });
  }
}

class _StalledMerchant implements SupabaseMerchantDataSource {
  @override
  Future<Map<String, FulfillmentType>> getFulfillmentTypes(Set<String> ids) =>
      Completer<Map<String, FulfillmentType>>().future;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _StalledReviews implements SupabaseReviewDataSource {
  @override
  Future<bool> hasOrderlessMerchantReview(String merchantId) =>
      Completer<bool>().future;

  @override
  Future<bool> hasDeliveredOrderForMerchant(String merchantId) =>
      Completer<bool>().future;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}
