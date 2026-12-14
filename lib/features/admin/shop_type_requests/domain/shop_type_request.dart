import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Lifecycle of one shop-type request, as the server names it in
/// `admin_list_shop_type_requests` rows. Anything the server adds
/// later decodes as [unknown] instead of throwing, so an old build
/// still renders the queue.
enum ShopTypeRequestStatus { pending, approved, rejected, unknown }

ShopTypeRequestStatus shopTypeRequestStatusOf(String? raw) {
  return switch (raw) {
    'pending' => ShopTypeRequestStatus.pending,
    'approved' => ShopTypeRequestStatus.approved,
    'rejected' => ShopTypeRequestStatus.rejected,
    _ => ShopTypeRequestStatus.unknown,
  };
}

/// One row of the shop-type request queue: a merchant whose shop type
/// was recorded as "other" (or otherwise wrong) wrote the activity in
/// [requestedName], and an admin decides which cashier type it is.
///
/// The shape mirrors the `admin_list_shop_type_requests` contract
/// exactly: {id, merchant_id, merchant_name, merchant_type,
/// requested_name, status, approved_type, review_note, created_at,
/// reviewed_at}. Parsing is defensive — a missing optional field
/// decodes as null/empty rather than breaking the whole queue.
class ShopTypeRequest {
  const ShopTypeRequest({
    required this.id,
    required this.merchantId,
    required this.merchantName,
    required this.merchantType,
    required this.requestedName,
    required this.status,
    required this.statusRaw,
    this.approvedType,
    this.reviewNote,
    this.createdAt,
    this.reviewedAt,
  });

  factory ShopTypeRequest.fromJson(Map<String, dynamic> json) {
    final statusRaw = json['status']?.toString() ?? '';
    return ShopTypeRequest(
      id: json['id']?.toString() ?? '',
      merchantId: json['merchant_id']?.toString() ?? '',
      merchantName: json['merchant_name']?.toString() ?? '',
      merchantType: json['merchant_type']?.toString() ?? '',
      requestedName: json['requested_name']?.toString() ?? '',
      status: shopTypeRequestStatusOf(statusRaw),
      statusRaw: statusRaw,
      approvedType: json['approved_type']?.toString(),
      reviewNote: json['review_note']?.toString(),
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? ''),
      reviewedAt: DateTime.tryParse(json['reviewed_at']?.toString() ?? ''),
    );
  }

  final String id;
  final String merchantId;
  final String merchantName;

  /// The merchant's current type code (may be `other` or a retired
  /// code — the label layer falls back to the raw code).
  final String merchantType;

  /// The activity the merchant typed by hand. This is the thing the
  /// admin actually judges, so the card shows it prominently.
  final String requestedName;

  final ShopTypeRequestStatus status;
  final String statusRaw;
  final String? approvedType;
  final String? reviewNote;
  final DateTime? createdAt;
  final DateTime? reviewedAt;

  bool get isPending => status == ShopTypeRequestStatus.pending;
}

/// The server's answer to a successful decision:
/// {request_id, status, merchant_id, type}.
class ShopTypeDecisionResult {
  const ShopTypeDecisionResult({
    required this.requestId,
    required this.status,
    required this.merchantId,
    this.type,
  });

  factory ShopTypeDecisionResult.fromJson(Map<String, dynamic> json) {
    return ShopTypeDecisionResult(
      requestId: json['request_id']?.toString() ?? '',
      status: shopTypeRequestStatusOf(json['status']?.toString()),
      merchantId: json['merchant_id']?.toString() ?? '',
      type: json['type']?.toString(),
    );
  }

  final String requestId;
  final ShopTypeRequestStatus status;
  final String merchantId;
  final String? type;
}

/// The 29 shop types the cashier accepts — a client mirror of the
/// server's `is_cashier_type`, spelling included (`petShop` is
/// camelCase on the server too). The server stays the authority: it
/// refuses anything else with 'Not a cashier type: X', and the
/// approve dialog keeps that refusal on screen. This list only
/// bounds what the picker offers.
const List<String> cashierShopTypes = [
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
];

bool isCashierShopType(String code) => cashierShopTypes.contains(code);

/// Why a shop-type request call refused. The server owns every rule
/// (permission, region scope, the cashier-type check, one decision
/// per request); the client only turns the answer into a state.
enum ShopTypeRequestError {
  /// The RPCs are not deployed yet (migration not applied): PostgREST
  /// answers PGRST202 / 'Could not find the function'. The screen
  /// shows a clear "not available yet" state with retry.
  unavailable,

  /// 'Not authorized' — the caller lacks MERCHANT_EDIT.
  forbidden,

  /// 'Outside authorized region' — the merchant is outside the
  /// caller's region scope.
  outsideRegion,

  /// 'Request already decided' — someone else decided first.
  alreadyDecided,

  /// 'Not a cashier type: X' — the chosen type failed the server's
  /// is_cashier_type check; the request stays pending.
  notCashierType,

  /// 'Type request not found'.
  requestNotFound,

  /// 'Merchant not found'.
  merchantNotFound,

  other,
}

/// Pure mapping from the server's refusal text to a client state.
/// [code] is the PostgREST error code when there is one (PGRST202 is
/// how a missing function reports before the migration lands).
ShopTypeRequestError shopTypeRequestErrorForText(String text, {String? code}) {
  if (code == 'PGRST202' ||
      text.contains('PGRST202') ||
      text.contains('Could not find the function')) {
    return ShopTypeRequestError.unavailable;
  }
  if (text.contains('Not a cashier type')) {
    return ShopTypeRequestError.notCashierType;
  }
  if (text.contains('Request already decided')) {
    return ShopTypeRequestError.alreadyDecided;
  }
  if (text.contains('Outside authorized region')) {
    return ShopTypeRequestError.outsideRegion;
  }
  if (text.contains('Not authorized')) {
    return ShopTypeRequestError.forbidden;
  }
  if (text.contains('Type request not found')) {
    return ShopTypeRequestError.requestNotFound;
  }
  if (text.contains('Merchant not found')) {
    return ShopTypeRequestError.merchantNotFound;
  }
  return ShopTypeRequestError.other;
}

ShopTypeRequestError shopTypeRequestErrorOf(Object error) {
  if (error is PostgrestException) {
    return shopTypeRequestErrorForText(
      '${error.message} ${error.details ?? ''} ${error.hint ?? ''}',
      code: error.code,
    );
  }
  return shopTypeRequestErrorForText(error.toString());
}

/// True when the refusal means the row on screen is stale and the
/// queue should be re-read before the admin decides anything else.
bool shopTypeRequestErrorNeedsRefresh(ShopTypeRequestError error) {
  return error == ShopTypeRequestError.alreadyDecided ||
      error == ShopTypeRequestError.requestNotFound ||
      error == ShopTypeRequestError.merchantNotFound;
}

/// Formats a server timestamp for the admin's clock, with the same
/// tool the other admin queues use: convert to local time, then
/// 'yyyy-MM-dd HH:mm'. The server sends UTC; the admin reads Cairo
/// local time, so the value is converted with [DateTime.toLocal]
/// before formatting — raw UTC is never shown (the #1940 lesson).
String formatShopTypeRequestDate(DateTime? value) {
  if (value == null) return '';
  return DateFormat('yyyy-MM-dd HH:mm').format(value.toLocal());
}
