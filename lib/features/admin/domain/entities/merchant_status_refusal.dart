/// Why `admin_set_merchant_status` refused a status change.
///
/// The RPC raises five distinct refusals
/// (supabase/migrations/1035_admin_set_merchant_status.sql:81,84,90,95,99) and
/// the panel used to collapse all of them into "Something went wrong", so an
/// admin could not tell a permission problem from a missing row or from being
/// outside the merchant's region. Each case reaches the page separately now.
enum MerchantStatusRefusal {
  /// 28000 from the RPC: the caller has no session. The one case the admin can
  /// fix on their own, by signing in again.
  signedOut,

  /// The caller is not an admin, or holds no MERCHANT_EDIT permission.
  notAuthorized,

  /// The row is gone, or is not visible to this admin at all.
  merchantNotFound,

  /// The merchant sits outside the region this admin writes to.
  outsideRegion,

  /// The status is not in the RPC's whitelist.
  invalidStatus,

  /// Anything else, including a transport failure. Keeps the generic line.
  unknown;

  /// Maps the server's message to a case. The RPC's texts are fixed and
  /// asserted by supabase/tests/1035_admin_set_merchant_status_test.sql, so
  /// this matches known sentences rather than parsing free text.
  static MerchantStatusRefusal fromMessage(String message) {
    final text = message.toLowerCase();
    if (text.contains('not authenticated')) {
      return MerchantStatusRefusal.signedOut;
    }
    if (text.contains('not authorized')) {
      return MerchantStatusRefusal.notAuthorized;
    }
    if (text.contains('merchant not found')) {
      return MerchantStatusRefusal.merchantNotFound;
    }
    if (text.contains('outside authorized region')) {
      return MerchantStatusRefusal.outsideRegion;
    }
    if (text.contains('invalid merchant status')) {
      return MerchantStatusRefusal.invalidStatus;
    }
    return MerchantStatusRefusal.unknown;
  }
}
