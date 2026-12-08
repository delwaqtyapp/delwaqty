import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_stock_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';

/// Stock control for the merchant panel.
///
/// `product_inventory` (with its RLS and realtime publication) and
/// `products.stock_quantity` both existed, and the customer app already
/// shipped a full inventory data source — but no merchant page consumed
/// any of it, so a merchant could neither restock a product nor see what
/// was running low.
class MerchantInventoryPage extends ConsumerWidget {
  const MerchantInventoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final merchantIdAsync = ref.watch(providerMerchantIdProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.inventory),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              final id = merchantIdAsync.value;
              if (id != null && id.isNotEmpty) {
                ref.invalidate(merchantStockProvider(id));
                ref.invalidate(merchantStockTotalProvider(id));
              }
            },
          ),
        ],
      ),
      body: merchantIdAsync.when(
        loading: () => const Center(child: AppLoaderCircular()),
        error: (e, _) => PremiumEmptyState(
          art: GenieKind.error,
          icon: Icons.error_outline,
          title: l10n.error,
          message: l10n.failedToLoad,
          actionLabel: l10n.retry,
          onAction: () => ref.invalidate(providerMerchantIdProvider),
        ),
        data: (merchantId) {
          if (merchantId.isEmpty) {
            return PremiumEmptyState(
              art: GenieKind.merchantStore,
              icon: Icons.storefront_outlined,
              title: l10n.noMerchantAccount,
              message: l10n.noMerchantAccountDescription,
            );
          }
          return _InventoryBody(merchantId: merchantId);
        },
      ),
    );
  }
}

class _InventoryBody extends ConsumerStatefulWidget {
  const _InventoryBody({required this.merchantId});

  final String merchantId;

  @override
  ConsumerState<_InventoryBody> createState() => _InventoryBodyState();
}

class _InventoryBodyState extends ConsumerState<_InventoryBody> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final stockAsync = ref.watch(merchantStockProvider(widget.merchantId));
    final rawTotal = ref
        .watch(merchantStockTotalProvider(widget.merchantId))
        .value;

    return stockAsync.when(
      loading: () => const Center(child: AppLoaderCircular()),
      error: (e, _) => PremiumEmptyState(
        art: GenieKind.error,
        icon: Icons.error_outline,
        title: l10n.error,
        message: l10n.failedToLoad,
        actionLabel: l10n.retry,
        onAction: () =>
            ref.invalidate(merchantStockProvider(widget.merchantId)),
      ),
      data: (items) {
        if (items.isEmpty) {
          return PremiumEmptyState(
            art: GenieKind.merchantInventory,
            icon: Icons.inventory_2_outlined,
            title: l10n.noInventoryItems,
            message: l10n.noInventoryItemsDescription,
          );
        }

        final outOfStock = items.where((i) => i.isOutOfStock).length;
        final lowStock = items.where((i) => i.isLowStock).length;
        final visible = items
            .where((i) => stockItemMatchesQuery(i, _query))
            .toList();
        // A page, not the catalog: every read is capped at max_rows and the
        // lowest stock comes first, so a product past the cap cannot be
        // reached from this screen. Saying so is the difference between a
        // limit and a silent lie.
        // A count below the rows already loaded cannot be true: the page is a
        // subset of the catalog. It is a failed seed or a count read before a
        // product was added, and a number that cannot be reconciled with the
        // list is not shown as a number. It becomes "unavailable", which says
        // so, instead of a zero that looks like an answer.
        final total = (rawTotal != null && rawTotal < items.length)
            ? null
            : rawTotal;
        final capped = total != null && total > items.length;
        // The catalog total, not the page. Everything the cap cuts is the
        // HIGHEST stock, because the read sorts stock_quantity ascending,
        // so the page is guaranteed to hold every out-of-stock and every
        // low-stock row. That is why those two chips count the page and
        // this one counts the catalog: they are complete, it is not. If the
        // sort order ever changes, this comment is wrong and so are they.
        final catalogTotal = total ?? items.length;
        // While a query is up the chips describe the catalog rather than
        // what is on screen, so they go quiet instead of contradicting the
        // filtered list. The notice stays: it is the only thing that
        // explains a miss.
        final searching = _query.trim().isNotEmpty;
        // Two sentences, because the notice answers two different questions.
        // Without a query it reports the page against the catalog and names
        // the sort. With a query up it reports the search's REACH: the box
        // only ever sees the page, so a miss proves nothing about the
        // catalog. The sort clause goes with the list it described, and the
        // count is the page the search ran over, not the rows it left, so a
        // merchant looking at one row is never told he has four.
        final notice = searching
            ? (total == null
                  ? l10n.inventorySearchScopeUnknown
                  : l10n.inventorySearchScope(items.length, total))
            : (total == null
                  ? l10n.inventoryTotalUnavailable(items.length)
                  : l10n.inventoryShownOfTotal(items.length, total));

        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(merchantStockProvider(widget.merchantId));
            ref.invalidate(merchantStockTotalProvider(widget.merchantId));
          },
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    onChanged: (value) => setState(() => _query = value),
                    decoration: InputDecoration(
                      hintText: l10n.searchProducts,
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: l10n.clear,
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                _search.clear();
                                setState(() => _query = '');
                              },
                            ),
                    ),
                  ),
                ),
              ),
              // The notice stays up in a search: the search only sees the
              // rows the cap returned, so without it "no results" reads as
              // "this product does not exist" when the truth is "not among
              // the products shown".
              if (capped || total == null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.warningLight.withValues(alpha: 0.10),
                        borderRadius: AppSpacing.borderRadiusMd,
                        border: Border.all(
                          color: AppColors.warningLight.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            size: 18,
                            color: AppColors.warningLight,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(notice, style: AppTextStyles.bodySmall),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (!searching)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: _SummaryChip(
                            label: l10n.products,
                            value: '$catalogTotal',
                            color: AppColors.brandPurple,
                            icon: Icons.inventory_2_outlined,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _SummaryChip(
                            label: l10n.lowStock,
                            value: '$lowStock',
                            color: AppColors.warningLight,
                            icon: Icons.trending_down_rounded,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _SummaryChip(
                            label: l10n.outOfStock,
                            value: '$outOfStock',
                            color: AppColors.errorLight,
                            icon: Icons.remove_shopping_cart_outlined,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (visible.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 32, 16, 32),
                    child: Text(
                      l10n.inventoryNoSearchResults,
                      textAlign: TextAlign.center,
                      style: AppTextStyles.bodyMedium,
                    ),
                  ),
                )
              else
                SliverList.separated(
                  itemCount: visible.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _StockTile(
                      item: visible[index],
                      merchantId: widget.merchantId,
                    ),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        );
      },
    );
  }
}

class _SummaryChip extends StatelessWidget {
  const _SummaryChip({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  final String label;
  final String value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: AppSpacing.borderRadiusMd,
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 6),
          Text(
            value,
            style: AppTextStyles.titleMedium.copyWith(
              color: color,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: AppTextStyles.labelSmall.copyWith(
              color: color.withValues(alpha: 0.85),
            ),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _StockTile extends ConsumerStatefulWidget {
  const _StockTile({required this.item, required this.merchantId});

  final MerchantStockItem item;
  final String merchantId;

  @override
  ConsumerState<_StockTile> createState() => _StockTileState();
}

class _StockTileState extends ConsumerState<_StockTile> {
  bool _busy = false;

  Future<void> _apply(int delta) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(stockNotifierProvider)
          .adjustBy(
            merchantId: widget.merchantId,
            productId: widget.item.productId,
            delta: delta,
            currentQuantity: widget.item.stockQuantity,
            lowStockThreshold: widget.item.lowStockThreshold,
          );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).somethingWentWrong),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editExact() async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController(
      text: '${widget.item.stockQuantity}',
    );
    final threshold = TextEditingController(
      text: '${widget.item.lowStockThreshold}',
    );

    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(widget.item.productName),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: l10n.stockQuantity),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: threshold,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: l10n.lowStockThreshold),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.save),
            ),
          ],
        ),
      );

      if (saved != true || !mounted) return;
      final qty = int.tryParse(controller.text.trim());
      final low = int.tryParse(threshold.text.trim());
      if (qty == null || qty < 0) return;

      setState(() => _busy = true);
      try {
        await ref
            .read(stockNotifierProvider)
            .setStock(
              merchantId: widget.merchantId,
              productId: widget.item.productId,
              quantity: qty,
              lowStockThreshold: (low != null && low >= 0)
                  ? low
                  : widget.item.lowStockThreshold,
            );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showTrackedSnackBar(
            SnackBar(content: Text(l10n.somethingWentWrong)),
          );
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    } finally {
      controller.dispose();
      threshold.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final item = widget.item;
    final statusColor = item.isOutOfStock
        ? AppColors.errorLight
        : item.isLowStock
        ? AppColors.warningLight
        : AppColors.successLight;
    final statusLabel = item.isOutOfStock
        ? l10n.outOfStock
        : item.isLowStock
        ? l10n.lowStock
        : l10n.inStock;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: AppSpacing.borderRadiusMd,
        border: Border.all(
          color: item.isLowStock || item.isOutOfStock
              ? statusColor.withValues(alpha: 0.35)
              : Theme.of(context).colorScheme.outlineVariant
                    .withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: item.imageUrl != null && item.imageUrl!.isNotEmpty
                    ? Image.network(
                        item.imageUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Icon(
                          Icons.inventory_2_outlined,
                          color: statusColor,
                        ),
                      )
                    : Icon(Icons.inventory_2_outlined, color: statusColor),
              ),
              const SizedBox(width: 12),
              // The name and status get the full remaining width; the
              // action controls moved to their own line below.
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.productName,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$statusLabel · ${l10n.availableLabel} ${item.availableQuantity}',
                      style: AppTextStyles.labelSmall.copyWith(
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _StepButton(
                icon: Icons.remove,
                enabled: !_busy && item.stockQuantity > 0,
                onTap: () => _apply(-1),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  '${item.stockQuantity}',
                  style: AppTextStyles.titleMedium.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              _StepButton(
                icon: Icons.add,
                enabled: !_busy,
                onTap: () => _apply(1),
              ),
              IconButton(
                tooltip: l10n.edit,
                onPressed: _busy ? null : _editExact,
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: enabled
          ? AppColors.brandPurple.withValues(alpha: 0.10)
          : Colors.grey.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: enabled ? onTap : null,
        child: SizedBox(
          width: 36,
          height: 36,
          child: Icon(
            icon,
            size: 18,
            color: enabled
                ? AppColors.brandPurple
                : Theme.of(context).disabledColor,
          ),
        ),
      ),
    );
  }
}
