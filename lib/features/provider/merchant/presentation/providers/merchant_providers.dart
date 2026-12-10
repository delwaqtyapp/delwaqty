import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/features/provider/capability/presentation/providers/provider_capability_providers.dart';
import 'package:delwaqty/features/provider/merchant/data/datasources/remote/supabase_merchant_dashboard_data_source.dart';
import 'package:delwaqty/features/provider/merchant/merchant_module.dart';
import 'package:delwaqty/features/provider/merchant/domain/repositories/merchant_products_counter.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

final merchantDashboardDataSourceProvider =
    supabaseMerchantDashboardDataSourceProvider;

/// Resolves the Provider app's merchant/provider account id.
///
/// The caller's real `merchants.id`.
///
/// The old comment here claimed the merchants row id equals the auth uid, and
/// the old provider did exactly that. It is false: `merchants` is keyed by its
/// own id and linked to the owner through `owner_user_id`, so passing
/// `auth.uid()` as `merchant_id` filtered every merchant-scoped query on a
/// uuid that can never match a `merchants.id`. The id is now resolved
/// server-side (migration 109) and RLS still enforces ownership.
final providerMerchantIdProvider = FutureProvider<String>((ref) async {
  // Bound to the signed-in account so an account switch never reuses the
  // previous account's merchant id.
  ref.watch(providerUidProvider);
  ref.watch(providerProfilesProvider);
  final client = ref.watch(supabaseClientProvider);
  // merchants.id is NOT auth.uid(): the merchants table is keyed by its own
  // id and linked to the owner through owner_user_id, so passing the auth
  // uid as merchant_id made every merchant-scoped query return nothing.
  // The server resolves the real id (109_resolve_my_merchant).
  final id = await client.rpc('resolve_my_merchant');
  return id as String? ?? '';
});

/// Shared merchant products provider so both the products list page and
/// the product form page watch/invalidate the exact same provider instance.
final merchantProductsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
      final repo = ref.watch(merchantDashboardRepositoryProvider);
      final merchantId = await ref.watch(providerMerchantIdProvider.future);
      return repo.getMerchantProducts(merchantId);
    });

/// Exact catalog size for the products screen.
///
/// Watches [merchantProductsProvider] first, so every existing
/// `ref.invalidate(merchantProductsProvider)` refreshes this count too and the
/// two numbers can never describe different moments.
///
/// Null means "nobody measured it": a repository that cannot count (a fake in
/// a test, a build without the RPC). The notice then stays off rather than
/// printing a total the client made up.
final merchantProductsCountProvider = FutureProvider.autoDispose<int?>((
  ref,
) async {
  await ref.watch(merchantProductsProvider.future);
  final repo = ref.watch(merchantDashboardRepositoryProvider);
  if (repo is! MerchantProductsCounter) return null;
  final merchantId = await ref.watch(providerMerchantIdProvider.future);
  return (repo as MerchantProductsCounter).getMerchantProductsCount(merchantId);
});
