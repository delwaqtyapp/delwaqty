/// The exact size of a merchant's catalog, independent of any row cap on the
/// list read.
///
/// Kept separate from `MerchantDashboardRepository` on purpose: a new member on
/// that interface would break every fake that implements it, including tests
/// this change has no business editing. The data repository implements both,
/// so the products screen can ask for a count where one is available and stay
/// quiet where it is not.
abstract interface class MerchantProductsCounter {
  Future<int> getMerchantProductsCount(String merchantId);
}
