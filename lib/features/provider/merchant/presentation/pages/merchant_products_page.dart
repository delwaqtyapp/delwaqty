import 'package:delwaqty/features/provider/merchant/domain/catalog_change.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_stock_providers.dart';
import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/provider/capability/domain/provider_profile.dart';
import 'package:delwaqty/features/provider/capability/presentation/providers/provider_capability_providers.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/provider/merchant/merchant_module.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/constants/storage_keys.dart';
import 'package:delwaqty/features/_shared/feature_tour/feature_tour_gate.dart';
import 'package:delwaqty/core/theme/app_colors.dart';

export 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart'
    show merchantProductsProvider;

class MerchantProductsPage extends ConsumerStatefulWidget {
  const MerchantProductsPage({super.key});

  @override
  ConsumerState<MerchantProductsPage> createState() =>
      _MerchantProductsPageState();
}

class _MerchantProductsPageState extends ConsumerState<MerchantProductsPage> {
  final _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showFeatureTourOnce(
        context,
        ref,
        storageKey: StorageKeys.merchantProductGuideSeen,
        stepsBuilder: buildMerchantProductGuideSteps,
      );
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final productsAsync = ref.watch(merchantProductsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          ref
              .watch(providerProfileProvider)
              .label(
                ProviderLabel.manageProducts,
                AppLocalizations.of(context),
              ),
        ),
        actions: [
          IconButton(
            tooltip: l10n.merchantGuideOpenTooltip,
            icon: const Icon(Icons.help_outline_rounded),
            onPressed: () => showFeatureTour(
              context,
              stepsBuilder: buildMerchantProductGuideSteps,
            ),
          ),
          if (ref.watch(providerProfileProvider).hasInventory ||
              ref.watch(providerProfileProvider).isNeutral)
            IconButton(
              tooltip: l10n.inventory,
              icon: const Icon(Icons.inventory_2_outlined),
              onPressed: () => context.push('/merchant-dashboard/inventory'),
            ),
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(merchantProductsProvider),
          ),
        ],
      ),
      floatingActionButton: Padding(
        // Keep the FAB above the shell's floating bottom navigation bar.
        padding: const EdgeInsets.only(bottom: 96),
        child: FloatingActionButton.extended(
          onPressed: () => context.push('/merchant-dashboard/products/new'),
          icon: const Icon(Icons.add),
          label: Text(l10n.addProduct),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: l10n.searchProducts,
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        tooltip: l10n.clear,
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
              ),
              onChanged: (value) => setState(() => _searchQuery = value),
            ),
          ),
          _CatalogCapNotice(
            shown: productsAsync.value?.length,
            total: ref.watch(merchantProductsCountProvider).value,
          ),
          Expanded(
            child: productsAsync.when(
              loading: () => ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: 5,
                itemBuilder: (_, _) => const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: ShimmerCard(height: 80),
                ),
              ),
              error: (e, _) => Center(
                child: PremiumEmptyState(
                  art: GenieKind.error,
                  icon: Icons.error_outline_rounded,
                  title: l10n.error,
                  message: l10n.errorLoading,
                  actionLabel: l10n.retry,
                  onAction: () => ref.invalidate(merchantProductsProvider),
                ),
              ),
              data: (products) {
                final filtered = _searchQuery.isEmpty
                    ? products
                    : products.where((p) {
                        final name = (p['name'] as String? ?? '').toLowerCase();
                        return name.contains(_searchQuery.toLowerCase());
                      }).toList();

                if (filtered.isEmpty) {
                  return Center(
                    child: PremiumEmptyState(
                      art: GenieKind.merchantInventory,
                      icon: Icons.inventory_2_outlined,
                      title: l10n.noProductsFound,
                      message: _searchQuery.isNotEmpty
                          ? l10n.noResultsFound
                          : l10n.noProductsFound,
                      actionLabel: _searchQuery.isEmpty
                          ? l10n.addProduct
                          : null,
                      onAction: _searchQuery.isEmpty
                          ? () =>
                                context.push('/merchant-dashboard/products/new')
                          : null,
                    ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async =>
                      ref.invalidate(merchantProductsProvider),
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final product = filtered[index];
                      return AnimatedFadeIn(
                        delay: Duration(milliseconds: index * 50),
                        child: _ProductCard(
                          product: product,
                          onTap: () {
                            final id = product['id'] as String;
                            context.push(
                              '/merchant-dashboard/products/$id/edit',
                            );
                          },
                          onDelete: () => _confirmDelete(context, ref, product),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> product,
  ) {
    final l10n = AppLocalizations.of(context);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.deleteProduct),
        content: Text(
          '${l10n.areYouSureYouWantToDelete} ${product['name'] as String? ?? ''}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              try {
                final repo = ref.read(merchantDashboardRepositoryProvider);
                final id = product['id'] as String;
                await deleteProductThenRefresh(
                  delete: () => repo.deleteProduct(id),
                  refreshProducts: () =>
                      ref.invalidate(merchantProductsProvider),
                  catalogChanged: () =>
                      ref.read(stockNotifierProvider).catalogChanged(),
                );
                if (context.mounted) {
                  context.showAppSnackBar(l10n.productDeleted);
                }
              } catch (e) {
                if (context.mounted) {
                  context.showAppSnackBar(
                    appErrorText(context, e),
                    isError: true,
                  );
                }
              }
            },
            child: Text(
              l10n.delete,
              style: TextStyle(
                color: Theme.of(dialogContext).colorScheme.error,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductCard extends ConsumerWidget {
  const _ProductCard({
    required this.product,
    required this.onTap,
    required this.onDelete,
  });

  final Map<String, dynamic> product;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final id = product['id'] as String? ?? '';
    final name = product['name'] as String? ?? '';
    final price = (product['price'] as num?)?.toDouble() ?? 0;
    final isAvailable = product['is_available'] as bool? ?? true;
    final imageUrl = product['image_url'] as String?;

    return Dismissible(
      key: ValueKey(product['id']),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: 24),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: theme.colorScheme.error,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Icon(
          Icons.delete_outline_rounded,
          color: theme.colorScheme.onError,
        ),
      ),
      confirmDismiss: (_) async {
        onDelete();
        return false;
      },
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Card(
          child: ListTile(
            onTap: onTap,
            contentPadding: const EdgeInsets.all(12),
            leading: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              clipBehavior: Clip.antiAlias,
              child: imageUrl != null && imageUrl.isNotEmpty
                  ? Image.network(
                      imageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.image_outlined,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  : Icon(
                      Icons.image_outlined,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
            ),
            title: Text(
              name,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            // Title gets the full tile width; the availability switch wraps
            // below instead of starving the product name.
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        '${l10n.currencySymbol} ${price.toStringAsFixed(2)}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color:
                            (isAvailable
                                    ? AppColors.successLight
                                    : AppColors.errorLight)
                                .withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        isAvailable ? l10n.available : l10n.unavailable,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: isAvailable
                              ? AppColors.successLight
                              : AppColors.errorLight,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Tooltip(
                        message: l10n.toggleProductAvailability,
                        child: Switch(
                          value: isAvailable,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          onChanged: (value) async {
                            try {
                              await ref
                                  .read(merchantDashboardDataSourceProvider)
                                  .updateProduct(id, {'is_available': value});
                              ref.invalidate(merchantProductsProvider);
                            } catch (e) {
                              if (context.mounted) {
                                context.showAppSnackBar(
                                  appErrorText(context, e),
                                  isError: true,
                                );
                              }
                            }
                          },
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Says out loud that the list below is shorter than the catalog.
///
/// The products read is a set-returning RPC, so PostgREST's `max_rows` (1000)
/// cuts it off with no error and no marker; the screen used to present whatever
/// arrived as the merchant's whole catalog. The total comes from
/// `get_my_products_count`, and this draws nothing at all unless that total is
/// known and genuinely larger than what loaded, so a normal merchant never sees
/// a line about a cap that is not touching them.
class _CatalogCapNotice extends StatelessWidget {
  const _CatalogCapNotice({required this.shown, required this.total});

  final int? shown;
  final int? total;

  @override
  Widget build(BuildContext context) {
    final shownCount = shown;
    final totalCount = total;
    if (shownCount == null || totalCount == null || totalCount <= shownCount) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.warningLight.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: AppColors.warningLight,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.merchantProductsCappedNotice(shownCount, totalCount),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.warningTextLight),
            ),
          ),
        ],
      ),
    );
  }
}
