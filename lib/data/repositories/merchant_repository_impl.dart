import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/nearby_merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/search_filter.dart';
import 'package:delwaqty/data/datasources/remote/supabase_merchant_data_source.dart';
import 'package:delwaqty/core/errors/exceptions.dart';
import 'package:delwaqty/core/net/read_timeout.dart';
import 'package:delwaqty/services/logger/app_logger.dart';

final merchantRepositoryImplProvider = Provider<MerchantRepositoryImpl>((ref) {
  return MerchantRepositoryImpl(
    ref.watch(supabaseMerchantDataSourceProvider),
    ref.watch(loggerProvider),
  );
});

class MerchantRepositoryImpl implements MerchantRepository {
  MerchantRepositoryImpl(this._dataSource, this._logger);

  final SupabaseMerchantDataSource _dataSource;
  final AppLogger _logger;

  @override
  Future<List<Merchant>> getMerchants({
    MerchantType? type,
    String? city,
    bool? isOpenNow,
    SearchFilter? filter,
    int limit = 20,
    int offset = 0,
  }) async {
    try {
      return await _dataSource
          .getMerchants(
            type: type,
            city: city,
            isOpenNow: isOpenNow,
            filter: filter,
            limit: limit,
            offset: offset,
          )
          .withCustomerReadTimeout();
    } on TimeoutException {
      rethrow;
    } catch (e) {
      _logger.e('Failed to get merchants', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<List<NearbyMerchant>> getNearbyMerchants({
    required double latitude,
    required double longitude,
    int limit = 20,
  }) async {
    try {
      return await _dataSource
          .getNearbyMerchants(
            latitude: latitude,
            longitude: longitude,
            limit: limit,
          )
          .withCustomerReadTimeout();
    } on TimeoutException {
      rethrow;
    } catch (e) {
      _logger.e('Failed to get nearby merchants', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<Merchant?> getMerchantById(String id) async {
    try {
      return await _dataSource.getMerchantById(id).withCustomerReadTimeout();
    } on TimeoutException {
      rethrow;
    } catch (e) {
      _logger.e('Failed to get merchant: $id', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<Map<String, FulfillmentType>> getFulfillmentTypes(
    Set<String> ids,
  ) async {
    // Already fail-soft at the data source; keep it that way here: the
    // multi-store guard treats an id missing from the map as unknown.
    //
    // The timeout lands where the failure already lands. A stalled read would
    // otherwise wait on the socket while the customer's add-to-cart waits on
    // this call, before the conflict dialog is even built; bounded, it returns
    // the same empty map a failed query returns, so the guard keeps failing
    // closed to the replace-only dialog instead of throwing into the cart.
    try {
      return await _dataSource
          .getFulfillmentTypes(ids)
          .withCustomerReadTimeout();
    } on TimeoutException {
      _logger.w(
        'fulfillment types unanswered for $ids; treating all as unknown',
      );
      return const {};
    }
  }

  @override
  Future<List<Merchant>> getFeaturedMerchants() async {
    try {
      return await _dataSource.getFeaturedMerchants().withCustomerReadTimeout();
    } on TimeoutException {
      rethrow;
    } catch (e) {
      _logger.e('Failed to get featured merchants', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<List<Merchant>> searchMerchants(String query) async {
    try {
      return await _dataSource.searchMerchants(query).withCustomerReadTimeout();
    } on TimeoutException {
      rethrow;
    } catch (e) {
      _logger.e('Failed to search merchants: $query', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<List<Merchant>> getMerchantsByType(MerchantType type) async {
    try {
      return await _dataSource
          .getMerchantsByType(type)
          .withCustomerReadTimeout();
    } on TimeoutException {
      rethrow;
    } catch (e) {
      _logger.e('Failed to get merchants by type: ${type.name}', e);
      throw ServerException(message: e.toString());
    }
  }
}
