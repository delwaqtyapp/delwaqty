import 'dart:async';

import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/shared/widgets/inline_retry_notice.dart';
import 'package:delwaqty/shared/widgets/skeleton_loader.dart';
import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/core/theme/app_colors.dart';

/// 721 (R4-09): the chips come from the merchant's full distinct category
/// set, loaded once and independently of the displayed product list — not
/// from catalog_categories (platform UUID ids that can never match a
/// product's free-text category) and not from the products on screen, so
/// tapping a chip, searching or paging never collapses or shifts the row.
final _categoriesProvider = FutureProvider.autoDispose
    .family<List<String>, String>((ref, merchantId) {
      return ref
          .watch(productRepositoryProvider)
          .getProductCategories(merchantId);
    });

class MenuState {
  const MenuState({
    this.products = const [],
    this.hasMore = true,
    this.isLoadingMore = false,
    this.offset = 0,
    this.categoryId,
    this.searchQuery = '',
  });
  final List<Product> products;
  final bool hasMore;
  final bool isLoadingMore;
  final int offset;
  final String? categoryId;
  final String searchQuery;

  MenuState copyWith({
    List<Product>? products,
    bool? hasMore,
    bool? isLoadingMore,
    int? offset,
    String? categoryId,
    bool clearCategory = false,
    String? searchQuery,
  }) {
    return MenuState(
      products: products ?? this.products,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      offset: offset ?? this.offset,
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      searchQuery: searchQuery ?? this.searchQuery,
    );
  }
}

class RestaurantMenuNotifier extends AsyncNotifier<MenuState> {
  RestaurantMenuNotifier(this.merchantId);

  final String merchantId;
  static const _limit = 20;

  @override
  FutureOr<MenuState> build() async {
    final repo = ref.watch(productRepositoryProvider);
    final products = await repo.getProducts(merchantId: merchantId);
    return MenuState(
      products: products,
      hasMore: products.length >= _limit,
      offset: products.length,
    );
  }

  Future<void> loadNextPage() async {
    final currentState = state.value;
    if (currentState == null ||
        currentState.isLoadingMore ||
        !currentState.hasMore)
      return;

    state = AsyncValue.data(currentState.copyWith(isLoadingMore: true));

    try {
      final repo = ref.read(productRepositoryProvider);
      final products = await repo.getProducts(
        merchantId: merchantId,
        categoryId: currentState.categoryId,
        offset: currentState.offset,
      );

      final newProducts = [...currentState.products, ...products];
      state = AsyncValue.data(
        currentState.copyWith(
          products: newProducts,
          hasMore: products.length >= _limit,
          isLoadingMore: false,
          offset: currentState.offset + products.length,
        ),
      );
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
    }
  }

  Future<void> setCategory(String? categoryId) async {
    final currentState = state.value;
    if (currentState == null || currentState.categoryId == categoryId) return;

    state = const AsyncValue.loading();

    try {
      final repo = ref.read(productRepositoryProvider);
      final products = await repo.getProducts(
        merchantId: merchantId,
        categoryId: categoryId,
      );

      state = AsyncValue.data(
        MenuState(
          products: products,
          hasMore: products.length >= _limit,
          offset: products.length,
          categoryId: categoryId,
          searchQuery: currentState.searchQuery,
        ),
      );
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
    }
  }

  Future<void> setSearchQuery(String query) async {
    final currentState = state.value;
    if (currentState == null) return;

    state = const AsyncValue.loading();

    try {
      final repo = ref.read(productRepositoryProvider);
      List<Product> products;
      if (query.isEmpty) {
        products = await repo.getProducts(
          merchantId: merchantId,
          categoryId: currentState.categoryId,
        );
      } else {
        products = await repo.searchProducts(query, merchantId: merchantId);
      }

      state = AsyncValue.data(
        MenuState(
          products: products,
          hasMore: query.isEmpty ? products.length >= _limit : false,
          offset: products.length,
          categoryId: currentState.categoryId,
          searchQuery: query,
        ),
      );
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
    }
  }
}

final restaurantMenuProvider = AsyncNotifierProvider.autoDispose
    .family<RestaurantMenuNotifier, MenuState, String>(
      (merchantId) => RestaurantMenuNotifier(merchantId),
    );

class RestaurantMenuPage extends ConsumerStatefulWidget {
  const RestaurantMenuPage({
    super.key,
    required this.merchantId,
    this.merchantName,
  });

  final String merchantId;
  final String? merchantName;

  @override
  ConsumerState<RestaurantMenuPage> createState() => _RestaurantMenuPageState();
}

class _RestaurantMenuPageState extends ConsumerState<RestaurantMenuPage> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      ref
          .read(restaurantMenuProvider(widget.merchantId).notifier)
          .loadNextPage();
    }
  }

  void _debounceSearch(String query) {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) {
        ref
            .read(restaurantMenuProvider(widget.merchantId).notifier)
            .setSearchQuery(query.trim());
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final categoriesAsync = ref.watch(
      _categoriesProvider(widget.merchantId),
    );
    final categories = categoriesAsync.value ?? [];
    final menuStateAsync = ref.watch(restaurantMenuProvider(widget.merchantId));
    final selectedCategoryId = menuStateAsync.value?.categoryId;

    return Scaffold(
      appBar: AppBar(title: Text(widget.merchantName ?? l10n.menu)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (value) {
                setState(() {});
                _debounceSearch(value);
              },
              decoration: InputDecoration(
                hintText: l10n.searchMenu,
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        tooltip: l10n.clear,
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {});
                          ref
                              .read(
                                restaurantMenuProvider(widget.merchantId)
                                    .notifier,
                              )
                              .setSearchQuery('');
                        },
                      )
                    : null,
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.5,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          // A failed categories read used to vanish into an empty chip row,
          // indistinguishable from a menu with no categories.
          if (categoriesAsync.hasError)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: InlineRetryNotice(
                message: appErrorMessage(l10n, categoriesAsync.error),
                onRetry: () =>
                    ref.invalidate(_categoriesProvider(widget.merchantId)),
              ),
            ),
          if (categories.isNotEmpty)
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  _CategoryChip(
                    label: l10n.allCategories,
                    isSelected: selectedCategoryId == null,
                    onTap: () => ref
                        .read(
                          restaurantMenuProvider(widget.merchantId).notifier,
                        )
                        .setCategory(null),
                  ),
                  const SizedBox(width: 8),
                  ...categories.map(
                    (category) => Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: _CategoryChip(
                        label: category,
                        isSelected: selectedCategoryId == category,
                        onTap: () => ref
                            .read(
                              restaurantMenuProvider(widget.merchantId)
                                  .notifier,
                            )
                            .setCategory(category),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: menuStateAsync.when(
              data: (menuState) {
                final products = menuState.products;
                if (products.isEmpty) {
                  return PremiumEmptyState(
                    art: GenieKind.merchantInventory,
                    icon: Icons.restaurant_menu_rounded,
                    title: l10n.noProductsInCategory,
                    message: l10n.searchNoResultsMessage,
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(restaurantMenuProvider(widget.merchantId));
                    ref.invalidate(_categoriesProvider(widget.merchantId));
                  },
                  child: ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(16),
                    itemCount: products.length + (menuState.hasMore ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == products.length) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      final product = products[index];
                      return AnimatedFadeIn(
                        delay: Duration(milliseconds: index * 50),
                        child: _ProductListTile(
                          product: product,
                          onTap: () => context.push(
                            '/market/merchant/${widget.merchantId}/product/${product.id}',
                            extra: widget.merchantName,
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
              loading: () => const RestaurantMenuSkeleton(),
              // The copy says "try again", so the state has to offer the
              // press: retry re-reads the menu and the categories, the
              // same pair pull-to-refresh invalidates in the data branch.
              error: (_, _) => Center(
                child: ErrorState(
                  art: GenieKind.error,
                  message: AppLocalizations.of(context).errorLoading,
                  onRetry: () {
                    ref.invalidate(restaurantMenuProvider(widget.merchantId));
                    ref.invalidate(_categoriesProvider(widget.merchantId));
                  },
                  retryLabel: l10n.retry,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FilterChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => onTap(),
      selectedColor: theme.colorScheme.primaryContainer,
      labelStyle: theme.textTheme.labelMedium?.copyWith(
        color: isSelected ? theme.colorScheme.primaryForeground : null,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: isSelected
              ? theme.colorScheme.primary
              : theme.colorScheme.outline.withValues(alpha: 0.3),
        ),
      ),
    );
  }
}

class _ProductListTile extends StatelessWidget {
  const _ProductListTile({required this.product, required this.onTap});

  final Product product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: product.imageUrl != null
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(
                            product.imageUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Icon(
                              Icons.fastfood_outlined,
                              color: theme.colorScheme.onSurfaceVariant
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                        )
                      : Icon(
                          Icons.fastfood_outlined,
                          color: theme.colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.4,
                          ),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (product.description != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          product.description!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              '${formatMoney(product.price)} ${l10n.egp}',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.primaryForeground,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (product.originalPrice != null &&
                              product.originalPrice! > product.price) ...[
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                '${formatMoney(product.originalPrice)} ${l10n.egp}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  decoration: TextDecoration.lineThrough,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                if (!product.isAvailable)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.error.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      l10n.outOfStock,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  )
                else
                  Icon(
                    Icons.chevron_right,
                    color: theme.colorScheme.onSurfaceVariant.withValues(
                      alpha: 0.5,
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
