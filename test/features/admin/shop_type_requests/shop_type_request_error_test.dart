import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/admin/shop_type_requests/domain/shop_type_request.dart';

/// The error map is the contract between the server's refusals and
/// the screen's states. Every server string from the RPC contract
/// is pinned here: if the mapping regresses (e.g. a missing RPC
/// reads as a generic failure instead of "not available yet"), one
/// of these fails.
void main() {
  group('shopTypeRequestErrorOf', () {
    test('PGRST202 means the RPC is not deployed yet', () {
      final error = PostgrestException(
        message:
            'Could not find the function '
            'public.admin_list_shop_type_requests(p_status, p_limit, '
            'p_offset) in the schema cache',
        code: 'PGRST202',
      );
      expect(shopTypeRequestErrorOf(error), ShopTypeRequestError.unavailable);
    });

    test('the missing-function message alone means unavailable', () {
      final error = PostgrestException(
        message: 'Could not find the function public.x()',
      );
      expect(shopTypeRequestErrorOf(error), ShopTypeRequestError.unavailable);
    });

    test('Not a cashier type maps to notCashierType', () {
      final error = PostgrestException(message: 'Not a cashier type: other');
      expect(
        shopTypeRequestErrorOf(error),
        ShopTypeRequestError.notCashierType,
      );
    });

    test('Request already decided maps to alreadyDecided', () {
      final error = PostgrestException(message: 'Request already decided');
      expect(
        shopTypeRequestErrorOf(error),
        ShopTypeRequestError.alreadyDecided,
      );
    });

    test('Not authorized maps to forbidden', () {
      final error = PostgrestException(message: 'Not authorized');
      expect(shopTypeRequestErrorOf(error), ShopTypeRequestError.forbidden);
    });

    test('Outside authorized region maps to outsideRegion', () {
      final error = PostgrestException(message: 'Outside authorized region');
      expect(shopTypeRequestErrorOf(error), ShopTypeRequestError.outsideRegion);
    });

    test('Type request not found maps to requestNotFound', () {
      final error = PostgrestException(message: 'Type request not found');
      expect(
        shopTypeRequestErrorOf(error),
        ShopTypeRequestError.requestNotFound,
      );
    });

    test('Merchant not found maps to merchantNotFound', () {
      final error = PostgrestException(message: 'Merchant not found');
      expect(
        shopTypeRequestErrorOf(error),
        ShopTypeRequestError.merchantNotFound,
      );
    });

    test('the refusal is also read from details', () {
      final error = PostgrestException(
        message: 'P0001',
        details: 'Request already decided',
      );
      expect(
        shopTypeRequestErrorOf(error),
        ShopTypeRequestError.alreadyDecided,
      );
    });

    test('an unrecognised failure maps to other', () {
      expect(
        shopTypeRequestErrorOf(Exception('socket closed')),
        ShopTypeRequestError.other,
      );
      expect(
        shopTypeRequestErrorOf(PostgrestException(message: 'connection reset')),
        ShopTypeRequestError.other,
      );
    });
  });

  group('shopTypeRequestErrorNeedsRefresh', () {
    test('stale-row refusals refresh, fixable ones do not', () {
      expect(
        shopTypeRequestErrorNeedsRefresh(ShopTypeRequestError.alreadyDecided),
        isTrue,
      );
      expect(
        shopTypeRequestErrorNeedsRefresh(ShopTypeRequestError.requestNotFound),
        isTrue,
      );
      expect(
        shopTypeRequestErrorNeedsRefresh(ShopTypeRequestError.merchantNotFound),
        isTrue,
      );
      expect(
        shopTypeRequestErrorNeedsRefresh(ShopTypeRequestError.notCashierType),
        isFalse,
      );
      expect(
        shopTypeRequestErrorNeedsRefresh(ShopTypeRequestError.forbidden),
        isFalse,
      );
      expect(
        shopTypeRequestErrorNeedsRefresh(ShopTypeRequestError.unavailable),
        isFalse,
      );
      expect(
        shopTypeRequestErrorNeedsRefresh(ShopTypeRequestError.other),
        isFalse,
      );
    });
  });

  group('formatShopTypeRequestDate', () {
    test('null formats as empty', () {
      expect(formatShopTypeRequestDate(null, 'en'), '');
    });

    test('formats the local wall clock, never raw UTC text', () {
      final utc = DateTime.utc(2026, 12, 14, 10, 30);
      final expected = DateFormat(
        'yyyy-MM-dd HH:mm',
        'en',
      ).format(utc.toLocal());
      expect(formatShopTypeRequestDate(utc, 'en'), expected);
      // The raw server text must not survive into the UI.
      expect(formatShopTypeRequestDate(utc, 'en'), isNot(contains('T')));
      expect(formatShopTypeRequestDate(utc, 'en'), isNot(contains('Z')));
    });
  });
}
