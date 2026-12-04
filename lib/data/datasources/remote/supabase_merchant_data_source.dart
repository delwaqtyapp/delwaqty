import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:delwaqty/data/datasources/remote/postgrest_escape.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/search_filter.dart';
import 'package:delwaqty/features/customer/commerce/domain/services/merchant_open_now.dart';

final supabaseMerchantDataSourceProvider = Provider<SupabaseMerchantDataSource>(
  (ref) {
    return SupabaseMerchantDataSource(
      ref.watch(supabaseClientProvider),
      ref.watch(loggerProvider),
    );
  },
);

class SupabaseMerchantDataSource {
  SupabaseMerchantDataSource(this._client, this._logger);

  final SupabaseClient _client;
  final AppLogger _logger;

  static const String _tableName = 'merchants_public';

  // 449 app switch: reads hit the public view (450 revokes base-table
  // SELECT); only these columns exist there.
  static const List<String> _publicColumns = [
    'id',
    'name',
    'type',
    'status',
    'description',
    'logo_url',
    'cover_url',
    'phone',
    'address',
    'latitude',
    'longitude',
    'rating',
    'total_reviews',
    'total_orders',
    'delivery_fee',
    'min_order',
    'delivery_time_min',
    'is_featured',
    'is_open',
    'created_at',
    'updated_at',
  ];

  Map<String, dynamic> _rowToMap(dynamic row) => row as Map<String, dynamic>;

  Merchant? _fromRow(Map<String, dynamic> row) => parseMerchantRow(row);

  Future<List<Merchant>> getMerchants({
    MerchantType? type,
    String? city,
    bool? isOpenNow,
    SearchFilter? filter,
    int limit = 100,
    int offset = 0,
  }) async {
    try {
      // Only merchant types the platform serves may surface on any
      // customer discovery surface; legacy rows of retired types stay hidden.
      var query = _client
          .from(_tableName)
          .select(_publicColumns.join(', '))
          .eq('status', 'active')
          .neq('type', 'pharmacy');

      if (type != null) {
        query = query.eq('type', type.name);
      }

      if (filter?.minRating != null) {
        query = query.gte('rating', filter!.minRating!);
      }

      final data = await query
          .order('is_featured', ascending: false)
          .order('rating', ascending: false)
          .range(offset, offset + limit - 1);

      final merchants = (data as List)
          .map((row) => _fromRow(_rowToMap(row)))
          .whereType<Merchant>()
          .toList();
      return _withScheduleOpen(merchants);
    } catch (e, stack) {
      _logger.e('Failed to get merchants', e, stack);
      rethrow;
    }
  }

  /// Schedule answers for a set of merchants, from the batch wrapper
  /// (migration 728). Returns merchant id -> working_hours_open_at, where
  /// null means the merchant has no schedule rows (unconstrained, 398).
  /// A failure maps to an empty map, so the overlay below keeps the raw
  /// flag: a server without 728 (or a transient failure) must not break
  /// the merchant list, it only loses the schedule correction.
  Future<Map<String, bool?>> _scheduleOpenNow(Set<String> ids) async {
    if (ids.isEmpty) return const {};
    try {
      final data = await _client.rpc(
        'working_hours_open_at_many',
        params: {'p_merchant_ids': ids.toList()},
      );
      return {
        for (final row in data as List)
          (row as Map)['merchant_id'] as String:
              (row['is_open_now'] as bool?),
      };
    } catch (e, stack) {
      _logger.e('Failed to read working-hours status: $ids', e, stack);
      return const {};
    }
  }

  /// Overlays the weekly schedule onto the raw is_open flag, so every
  /// surface that renders a Merchant (home badge, open-only filter,
  /// detail page, add-to-cart guard) agrees with checkout instead of
  /// showing "open" at 02:00 for a store that closed at 23:00 (V3-001).
  /// An id missing from the RPC answer keeps its raw flag.
  Future<List<Merchant>> _withScheduleOpen(List<Merchant> merchants) async {
    if (merchants.isEmpty) return merchants;
    final schedule = await _scheduleOpenNow({
      for (final m in merchants) m.id,
    });
    if (schedule.isEmpty) return merchants;
    return [
      for (final m in merchants)
        if (schedule.containsKey(m.id))
          m.copyWith(
            isOpenNow: merchantOpenNow(
              isOpenFlag: m.isOpenNow,
              scheduleOpen: schedule[m.id],
            ),
          )
        else
          m,
    ];
  }

  /// 672: fulfillment types for the multi-store guard. Not part of
  /// [_publicColumns]: a server without the 672 column would fail every
  /// merchant read if it were. A failure here maps to an empty map (every
  /// id unknown), and the guard refuses to mix what it cannot prove is a
  /// delivery store.
  Future<Map<String, FulfillmentType>> getFulfillmentTypes(
    Set<String> ids,
  ) async {
    if (ids.isEmpty) return const {};
    try {
      final data = await _client
          .from(_tableName)
          .select('id, fulfillment_type')
          .inFilter('id', ids.toList());
      return {
        for (final row in data as List)
          (row as Map)['id'] as String: row['fulfillment_type'] == 'shipping'
              ? FulfillmentType.shipping
              : FulfillmentType.delivery,
      };
    } catch (e, stack) {
      _logger.e('Failed to get fulfillment types: $ids', e, stack);
      return const {};
    }
  }

  Future<Merchant?> getMerchantById(String id) async {
    try {
      final data = await _client
          .from(_tableName)
          .select(_publicColumns.join(', '))
          .eq('id', id)
          .neq('type', 'pharmacy')
          .maybeSingle();
      if (data == null) return null;
      // Fail closed: a retired/unsupported merchant type is not found,
      // never a generic merchant.
      final merchant = _fromRow(_rowToMap(data));
      if (merchant == null) return null;
      return (await _withScheduleOpen([merchant])).first;
    } catch (e, stack) {
      _logger.e('Failed to get merchant: $id', e, stack);
      rethrow;
    }
  }

  Future<List<Merchant>> getFeaturedMerchants() async {
    try {
      final data = await _client
          .from(_tableName)
          .select(_publicColumns.join(', '))
          .eq('status', 'active')
          .eq('is_featured', true)
          .neq('type', 'pharmacy')
          .order('rating', ascending: false)
          .limit(10);
      final merchants = (data as List)
          .map((row) => _fromRow(_rowToMap(row)))
          .whereType<Merchant>()
          .toList();
      return _withScheduleOpen(merchants);
    } catch (e, stack) {
      _logger.e('Failed to get featured merchants', e, stack);
      rethrow;
    }
  }

  Future<List<Merchant>> searchMerchants(String query) async {
    try {
      final safe = escapePostgrestLike(query);
      final data = await _client
          .from(_tableName)
          .select(_publicColumns.join(', '))
          .or('name.ilike.%$safe%,description.ilike.%$safe%')
          .neq('type', 'pharmacy')
          .order('rating', ascending: false)
          .limit(20);
      final merchants = (data as List)
          .map((row) => _fromRow(_rowToMap(row)))
          .whereType<Merchant>()
          .toList();
      return _withScheduleOpen(merchants);
    } catch (e, stack) {
      _logger.e('Failed to search merchants: $query', e, stack);
      rethrow;
    }
  }

  Future<List<Merchant>> getMerchantsByType(MerchantType type) async {
    try {
      final data = await _client
          .from(_tableName)
          .select(_publicColumns.join(', '))
          .eq('type', type.name)
          .neq('type', 'pharmacy')
          .order('rating', ascending: false);
      final merchants = (data as List)
          .map((row) => _fromRow(_rowToMap(row)))
          .whereType<Merchant>()
          .toList();
      return _withScheduleOpen(merchants);
    } catch (e, stack) {
      _logger.e('Failed to get merchants by type: ${type.name}', e, stack);
      rethrow;
    }
  }
}

/// Parses one merchants-table row into a [Merchant], or returns null when
/// the row's type is not a currently supported [MerchantType] (a retired
/// type such as the pre-purge pharmacy row, or anything unrecognized).
/// Customer surfaces must fail closed: never render a retired merchant as
/// a generic one.
@visibleForTesting
Merchant? parseMerchantRow(Map<String, dynamic> row) {
  final rawType = (row['type'] as String? ?? 'other').trim().toLowerCase();
  final normalizedType = switch (rawType) {
    'food' || 'restaurants' || 'fast_food' => 'restaurant',
    'super_market' || 'hypermarket' => 'supermarket',
    'fruit' => 'fruits',
    'vegetable' => 'vegetables',
    'clothes' => 'clothing',
    _ => rawType,
  };
  MerchantType? type;
  for (final t in MerchantType.values) {
    if (t.name.toLowerCase() == normalizedType) {
      type = t;
      break;
    }
  }
  if (type == null) return null;
  return Merchant(
    id: row['id'] as String,
    name: row['name'] as String,
    type: type,
    latitude: (row['latitude'] as num?)?.toDouble() ?? 0.0,
    longitude: (row['longitude'] as num?)?.toDouble() ?? 0.0,
    address: row['address'] as String?,
    rating: (row['rating'] as num?)?.toDouble() ?? 0.0,
    ratingCount:
        (row['total_reviews'] as int?) ?? (row['total_orders'] as int?) ?? 0,
    imageUrl: row['logo_url'] as String?,
    description: row['description'] as String?,
    isVerified: (row['status'] as String?) == 'active',
    isFeatured: (row['is_featured'] as bool?) ?? false,
    isOpenNow: (row['is_open'] as bool?) ?? false,
    deliveryFee: (row['delivery_fee'] as num?)?.toDouble(),
    minimumOrder: (row['min_order'] as num?)?.toDouble(),
    estimatedDeliveryMinutes: (row['delivery_time_min'] as num?)?.toInt(),
    deliveryAvailable: true,
    pickupAvailable: true,
    // Present only on rows from a server with 672 applied; older rows keep
    // the entity default (delivery, the server default).
    fulfillmentType: row['fulfillment_type'] == 'shipping'
        ? FulfillmentType.shipping
        : FulfillmentType.delivery,
    createdAt: DateTime.parse(row['created_at'] as String),
    updatedAt: row['updated_at'] != null
        ? DateTime.parse(row['updated_at'] as String)
        : null,
  );
}
