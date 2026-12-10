import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/utils/row_parsing.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/offer.dart';
import 'package:delwaqty/features/customer/home/domain/entities/weekly_market_offer.dart';

final supabaseOfferDataSourceProvider = Provider<SupabaseOfferDataSource>((
  ref,
) {
  return SupabaseOfferDataSource(ref.watch(supabaseClientProvider));
});

class SupabaseOfferDataSource {
  SupabaseOfferDataSource(this._client);
  final SupabaseClient _client;

  /// Throws [FormatException] when the row has no usable id; list readers
  /// skip such rows via [parseListSafely] (Area A finding 25).
  Offer _fromRow(Map<String, dynamic> row) {
    final id = safeId(row, 'id');
    if (id == null) throw const FormatException('offer row has no id');
    return Offer(
      id: id,
      merchantId: safeString(row, 'merchant_id'),
      branchId: row['branch_id'] as String?,
      categoryId: row['category_id'] as String?,
      title: safeString(row, 'title'),
      description: row['description'] as String?,
      discountType: row['discount_type'] as String? ?? 'percentage',
      discountValue: safeDouble(row, 'discount_value'),
      minimumOrder: safeDouble(row, 'minimum_order'),
      maximumDiscount: row['maximum_discount'] != null
          ? safeDouble(row, 'maximum_discount')
          : null,
      productIds: row['product_ids'] != null
          ? List<String>.from(row['product_ids'] as List)
          : [],
      isActive: row['is_active'] as bool? ?? true,
      isAutomatic: row['is_automatic'] as bool? ?? false,
      weeklyMarket: row['is_weekly_market'] as bool? ?? false,
      startsAt: safeDateTime(row, 'starts_at'),
      expiresAt: safeDateTime(row, 'expires_at'),
      createdAt:
          safeDateTime(row, 'created_at') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  List<Offer> _parseList(List<dynamic> data) => parseListSafely<Offer>(
    data,
    _fromRow,
    onBadRow: (e, row) => debugPrint('Skipping bad offer row ${row['id']}: $e'),
  );

  bool _isActiveNow(Offer offer) {
    if (!offer.isActive) return false;
    final now = DateTime.now();
    if (offer.startsAt != null && offer.startsAt!.isAfter(now)) return false;
    if (offer.expiresAt != null && offer.expiresAt!.isBefore(now)) return false;
    return true;
  }

  Future<List<Offer>> getOffers(String merchantId) async {
    final data = await _client
        .from('offers')
        .select()
        .eq('merchant_id', merchantId)
        .order('created_at', ascending: false);
    return _parseList(data as List);
  }

  Future<List<Offer>> getActiveOffers(String merchantId) async {
    final all = await getOffers(merchantId);
    return all.where(_isActiveNow).toList();
  }

  Future<List<Offer>> getBranchOffers(String branchId) async {
    final data = await _client
        .from('offers')
        .select()
        .eq('branch_id', branchId)
        .order('created_at', ascending: false);
    return _parseList(data as List).where(_isActiveNow).toList();
  }

  Future<List<Offer>> getCategoryOffers(String categoryId) async {
    final data = await _client
        .from('offers')
        .select()
        .eq('category_id', categoryId)
        .order('created_at', ascending: false);
    return _parseList(data as List).where(_isActiveNow).toList();
  }

  Future<List<Offer>> getAutomaticOffers(String merchantId) async {
    final data = await _client
        .from('offers')
        .select()
        .eq('merchant_id', merchantId)
        .eq('is_automatic', true)
        .order('created_at', ascending: false);
    return _parseList(data as List).where(_isActiveNow).toList();
  }

  Future<List<WeeklyMarketOffer>> getWeeklyMarketOffers() async {
    final data = await _client.rpc(
      'list_weekly_market_offers',
      params: {'p_limit': 20},
    );
    return parseListSafely<WeeklyMarketOffer>(
      data as List,
      WeeklyMarketOffer.fromRow,
      onBadRow: (e, row) =>
          debugPrint('Skipping bad weekly market row ${row['offer_id']}: $e'),
    );
  }

  Future<Offer?> getOfferById(String id) async {
    final data = await _client
        .from('offers')
        .select()
        .eq('id', id)
        .maybeSingle();
    if (data == null) return null;
    try {
      return _fromRow(data);
    } catch (e) {
      debugPrint('Skipping bad offer row ${data['id']}: $e');
      return null;
    }
  }

  Map<String, dynamic> _offerJson(Offer offer) => {
    'id': offer.id,
    'merchant_id': offer.merchantId,
    'branch_id': offer.branchId,
    'category_id': offer.categoryId,
    'title': offer.title,
    'description': offer.description,
    'discount_type': offer.discountType,
    'discount_value': offer.discountValue,
    'minimum_order': offer.minimumOrder,
    'maximum_discount': offer.maximumDiscount,
    'product_ids': offer.productIds,
    'is_active': offer.isActive,
    'is_automatic': offer.isAutomatic,
    'is_weekly_market': offer.isWeeklyMarket,
    'starts_at': offer.startsAt?.toIso8601String(),
    'expires_at': offer.expiresAt?.toIso8601String(),
  };

  /// All writes go through the owner-only manage_offer RPC (migration 617,
  /// Area A finding 16). No direct table writes: the old code wrote offers
  /// straight from the customer-feature data source.
  Future<Offer> _manageOffer(String action, Offer offer) async {
    final res = await _client.rpc(
      'manage_offer',
      params: {'p_action': action, 'p_offer': _offerJson(offer)},
    );
    final map = Map<String, dynamic>.from(res as Map);
    if (map['ok'] != true) {
      throw StateError(
        'manage_offer $action refused: ${map['code'] ?? 'UNKNOWN'}',
      );
    }
    return _fromRow(Map<String, dynamic>.from(map['offer'] as Map));
  }

  Future<Offer> createOffer(Offer offer) => _manageOffer('create', offer);

  Future<Offer> updateOffer(Offer offer) => _manageOffer('update', offer);

  Future<void> deleteOffer(String id) async {
    final res = await _client.rpc(
      'manage_offer',
      params: {
        'p_action': 'delete',
        'p_offer': {'id': id},
      },
    );
    final map = Map<String, dynamic>.from(res as Map);
    if (map['ok'] != true) {
      throw StateError(
        'manage_offer delete refused: ${map['code'] ?? 'UNKNOWN'}',
      );
    }
  }

  double calculateDiscount(
    Offer offer,
    double orderTotal,
    List<PricedOrderLine> lines,
  ) {
    if (!_isActiveNow(offer)) return 0;
    if (offer.minimumOrder > 0 && orderTotal < offer.minimumOrder) return 0;
    double discount = 0;
    if (offer.discountType == 'percentage') {
      discount = orderTotal * (offer.discountValue / 100);
    } else if (offer.discountType == 'fixed') {
      discount = offer.discountValue;
    } else if (offer.discountType == 'bogo') {
      // Was: orderTotal * (matchingProducts * 0.5).clamp(0.0, 0.5) — a
      // made-up fraction of the whole order. Now: cheapest eligible unit
      // free (see calculateBogoDiscount).
      discount = calculateBogoDiscount(offer, lines);
    }
    if (offer.maximumDiscount != null && discount > offer.maximumDiscount!) {
      discount = offer.maximumDiscount!;
    }
    return discount;
  }
}
