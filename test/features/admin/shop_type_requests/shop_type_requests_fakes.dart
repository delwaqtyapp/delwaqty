import 'package:delwaqty/features/admin/shop_type_requests/data/shop_type_requests_repository.dart';
import 'package:delwaqty/features/admin/shop_type_requests/domain/shop_type_request.dart';

/// In-memory stand-in for the two RPC doors. Pages are keyed
/// 'status:offset'; a missing key is an empty page. Errors are
/// thrown verbatim so tests can drive every mapped state.
class FakeShopTypeRequestsRepository implements ShopTypeRequestsRepository {
  FakeShopTypeRequestsRepository({
    Map<String, List<ShopTypeRequest>>? pages,
    this.listError,
    this.decideError,
  }) : pages = pages ?? {};

  final Map<String, List<ShopTypeRequest>> pages;
  Object? listError;
  Object? decideError;

  int listCalls = 0;
  final List<({String requestId, bool approve, String? type, String? note})>
  decisions = [];

  @override
  Future<List<ShopTypeRequest>> list({
    required String status,
    int limit = 50,
    int offset = 0,
  }) async {
    listCalls++;
    final error = listError;
    if (error != null) throw error;
    return pages['$status:$offset'] ?? const [];
  }

  @override
  Future<ShopTypeDecisionResult> decide({
    required String requestId,
    required bool approve,
    String? type,
    String? note,
  }) async {
    decisions.add((
      requestId: requestId,
      approve: approve,
      type: type,
      note: note,
    ));
    final error = decideError;
    if (error != null) throw error;
    return ShopTypeDecisionResult(
      requestId: requestId,
      status: approve
          ? ShopTypeRequestStatus.approved
          : ShopTypeRequestStatus.rejected,
      merchantId: 'merchant-1',
      type: type,
    );
  }
}

ShopTypeRequest pendingRequest({
  String id = 'req-1',
  String merchantName = 'محل النور',
  String merchantType = 'other',
  String requestedName = 'مستلزمات طبية وصحية',
}) {
  return ShopTypeRequest(
    id: id,
    merchantId: 'merchant-1',
    merchantName: merchantName,
    merchantType: merchantType,
    requestedName: requestedName,
    status: ShopTypeRequestStatus.pending,
    statusRaw: 'pending',
    createdAt: DateTime.utc(2026, 12, 14, 10, 30),
  );
}

ShopTypeRequest approvedRequest() {
  return ShopTypeRequest(
    id: 'req-approved',
    merchantId: 'merchant-2',
    merchantName: 'ShowMasr Store',
    merchantType: 'other',
    requestedName: 'عطور وإكسسوارات',
    status: ShopTypeRequestStatus.approved,
    statusRaw: 'approved',
    approvedType: 'perfumes',
    reviewNote: 'نشاط عطور واضح',
    createdAt: DateTime.utc(2026, 12, 13, 9),
    reviewedAt: DateTime.utc(2026, 12, 14, 8, 15),
  );
}

ShopTypeRequest rejectedRequest() {
  return ShopTypeRequest(
    id: 'req-rejected',
    merchantId: 'merchant-3',
    merchantName: 'محل السلام',
    merchantType: 'general',
    requestedName: 'خدمات صيانة',
    status: ShopTypeRequestStatus.rejected,
    statusRaw: 'rejected',
    reviewNote: 'نشاط خدمات وليس محلًا',
    createdAt: DateTime.utc(2026, 12, 12, 12),
    reviewedAt: DateTime.utc(2026, 12, 13, 12),
  );
}
