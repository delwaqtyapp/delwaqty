import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/admin/shop_type_requests/domain/shop_type_request.dart';

/// Contract tests for the shop-type request entity: the JSON shape
/// is the `admin_list_shop_type_requests` row, and the 29-type list
/// is the client mirror of the server's is_cashier_type.
void main() {
  group('ShopTypeRequest.fromJson', () {
    test('parses a full pending row', () {
      final request = ShopTypeRequest.fromJson({
        'id': '11111111-1111-1111-1111-111111111111',
        'merchant_id': '22222222-2222-2222-2222-222222222222',
        'merchant_name': 'محل النور',
        'merchant_type': 'other',
        'requested_name': 'مستلزمات طبية وصحية',
        'status': 'pending',
        'approved_type': null,
        'review_note': null,
        'created_at': '2026-12-14T10:30:00Z',
        'reviewed_at': null,
      });

      expect(request.id, '11111111-1111-1111-1111-111111111111');
      expect(request.merchantId, '22222222-2222-2222-2222-222222222222');
      expect(request.merchantName, 'محل النور');
      expect(request.merchantType, 'other');
      expect(request.requestedName, 'مستلزمات طبية وصحية');
      expect(request.status, ShopTypeRequestStatus.pending);
      expect(request.isPending, isTrue);
      expect(request.approvedType, isNull);
      expect(request.reviewNote, isNull);
      expect(request.createdAt, DateTime.utc(2026, 12, 14, 10, 30));
      expect(request.reviewedAt, isNull);
    });

    test('parses a decided row with type, note and review time', () {
      final request = ShopTypeRequest.fromJson({
        'id': '33333333-3333-3333-3333-333333333333',
        'merchant_id': '44444444-4444-4444-4444-444444444444',
        'merchant_name': 'ShowMasr Store',
        'merchant_type': 'other',
        'requested_name': 'عطور وإكسسوارات',
        'status': 'approved',
        'approved_type': 'perfumes',
        'review_note': 'نشاط عطور واضح',
        'created_at': '2026-12-13T09:00:00Z',
        'reviewed_at': '2026-12-14T08:15:00Z',
      });

      expect(request.status, ShopTypeRequestStatus.approved);
      expect(request.isPending, isFalse);
      expect(request.approvedType, 'perfumes');
      expect(request.reviewNote, 'نشاط عطور واضح');
      expect(request.reviewedAt, DateTime.utc(2026, 12, 14, 8, 15));
    });

    test('missing optional fields decode empty instead of throwing', () {
      final request = ShopTypeRequest.fromJson({
        'id': '55555555-5555-5555-5555-555555555555',
        'status': 'rejected',
      });

      expect(request.merchantName, '');
      expect(request.requestedName, '');
      expect(request.status, ShopTypeRequestStatus.rejected);
      expect(request.createdAt, isNull);
      expect(request.reviewedAt, isNull);
    });

    test('an unknown status decodes as unknown, raw kept', () {
      final request = ShopTypeRequest.fromJson({
        'id': '66666666-6666-6666-6666-666666666666',
        'status': 'escalated',
      });

      expect(request.status, ShopTypeRequestStatus.unknown);
      expect(request.statusRaw, 'escalated');
      expect(request.isPending, isFalse);
    });

    test('an unparseable timestamp decodes as null', () {
      final request = ShopTypeRequest.fromJson({
        'id': '77777777-7777-7777-7777-777777777777',
        'status': 'pending',
        'created_at': 'not-a-date',
      });

      expect(request.createdAt, isNull);
    });
  });

  group('ShopTypeDecisionResult.fromJson', () {
    test('parses the decide answer', () {
      final result = ShopTypeDecisionResult.fromJson({
        'request_id': '11111111-1111-1111-1111-111111111111',
        'status': 'approved',
        'merchant_id': '22222222-2222-2222-2222-222222222222',
        'type': 'perfumes',
      });

      expect(result.requestId, '11111111-1111-1111-1111-111111111111');
      expect(result.status, ShopTypeRequestStatus.approved);
      expect(result.merchantId, '22222222-2222-2222-2222-222222222222');
      expect(result.type, 'perfumes');
    });
  });

  group('cashierShopTypes', () {
    test('mirrors the server list: 29 unique codes', () {
      expect(cashierShopTypes, hasLength(29));
      expect(cashierShopTypes.toSet(), hasLength(29));
    });

    test('pins the full server list literally, in order', () {
      // The whole list, not samples: a single-code typo anywhere
      // must fail here, not only at the server's refusal.
      expect(cashierShopTypes, [
        'grocery',
        'supermarket',
        'restaurant',
        'cafe',
        'bakery',
        'sweets',
        'butcher',
        'meat',
        'seafood',
        'vegetables',
        'fruits',
        'dairy',
        'spices',
        'juice_shop',
        'food',
        'pharmacy',
        'electronics',
        'mobile',
        'fashion',
        'clothing',
        'shoes',
        'accessories',
        'perfumes',
        'flowers',
        'petShop',
        'furniture',
        'home',
        'advertising',
        'general',
      ]);
      expect(cashierShopTypes, isNot(contains('other')));
      expect(cashierShopTypes, isNot(contains('pet_shop')));
    });

    test('isCashierShopType agrees with the list', () {
      expect(isCashierShopType('grocery'), isTrue);
      expect(isCashierShopType('petShop'), isTrue);
      expect(isCashierShopType('other'), isFalse);
      expect(isCashierShopType(''), isFalse);
    });
  });
}
