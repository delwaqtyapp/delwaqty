/// Why `admin_set_merchant_status` refused a status change.
///
/// The RPC raises five distinct refusals
/// (supabase/migrations/1035_admin_set_merchant_status.sql:81,84,90,95,99) and
/// the executor adds a sixth when the caller holds no EXECUTE on the function,
/// which it raises before the body runs. The panel used to collapse all of
/// them into "Something went wrong", so an admin could not tell a permission
/// problem from a missing row or from being outside the merchant's region.
enum MerchantStatusRefusal {
  /// The RPC's own `Not authenticated` branch (28000). It is reachable by a
  /// caller that holds EXECUTE with no session.
  signedOut,

  /// 42501 from the executor: this session may not call the function at all.
  /// Raised below the RPC, so it is a different cause from [signedOut] and is
  /// not reported as one: a signed-in admin whose grant went missing would
  /// otherwise be told they are signed out.
  sessionNotAllowed,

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

  /// Reads the SQLSTATE first, because it is the executor's own verdict and
  /// does not depend on wording, then the message.
  ///
  /// Messages are compared whole, trimmed and case-insensitive, not by
  /// substring: `contains('merchant not found')` would also match
  /// `Merchant not found in cache`, and telling an admin that a shop does not
  /// exist when it does is worse than falling back to the generic line. The one
  /// exception is a message whose value varies by design, which is matched by
  /// its fixed part.
  static MerchantStatusRefusal fromFailure(String message, {String? code}) {
    if (code == '42501') return MerchantStatusRefusal.sessionNotAllowed;
    if (code == '28000') return MerchantStatusRefusal.signedOut;

    final text = message.trim().toLowerCase();
    if (text == 'not authenticated') return MerchantStatusRefusal.signedOut;
    if (text == 'not authorized') return MerchantStatusRefusal.notAuthorized;
    if (text == 'merchant not found') {
      return MerchantStatusRefusal.merchantNotFound;
    }
    if (text == 'outside authorized region') {
      return MerchantStatusRefusal.outsideRegion;
    }
    // 'Invalid merchant status: <value>' - the value is the status the caller
    // sent, so this one legitimately varies and is matched by its fixed part.
    if (text.startsWith('invalid merchant status:')) {
      return MerchantStatusRefusal.invalidStatus;
    }
    return MerchantStatusRefusal.unknown;
  }
}
