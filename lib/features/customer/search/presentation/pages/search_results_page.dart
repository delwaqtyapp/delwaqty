import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/price_tag.dart';
import 'package:delwaqty/features/customer/home/domain/entities/platform_category.dart';
import 'package:delwaqty/features/customer/home/domain/home_domain.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/category_visuals.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Full search results for the query typed in the home search panel.
///
/// The panel shows a capped preview (6 stores, 4 products) and its
/// "see all" row used to open the cart page (V1-010). This page shows the
/// same matches uncapped, with an editable search field on top so the
/// customer can refine the query without going back.
final _resultsProductSearchProvider = FutureProvider.autoDispose
    .family<List<Product>, String>((ref, query) async {
  final q = query.trim();
  if (q.length < 2) return const <Product>[];
  return ref
      .watch(productRepositoryProvider)
      .searchProducts(q)
      .timeout(const Duration(seconds: 6));
});

class SearchResultsPage extends ConsumerStatefulWidget {
  const SearchResultsPage({super.key, this.initialQuery});

  /// Query carried from the home search panel via `state.extra`.
  final String? initialQuery;

  @override
  ConsumerState<SearchResultsPage> createState() => _SearchResultsPageState();
}

class _SearchResultsPageState extends ConsumerState<SearchResultsPage> {
  late final TextEditingController _controller;
  late String _query;
  String _productQuery = '';
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _query = (widget.initialQuery ?? '').trim().toLowerCase();
    _productQuery = _query;
    _controller = TextEditingController(text: widget.initialQuery ?? '');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    final q = value.trim().toLowerCase();
    _debounce?.cancel();
    setState(() => _query = q);
    // Products go through the RPC: debounce like the home panel so every
    // keystroke does not fire a request.
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _productQuery = q);
    });
  }

  void _push(String route, {Object? extra}) {
    unawaited(context.push(route, extra: extra));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final ar = Directionality.of(context) == TextDirection.rtl;
    final q = _query;

    final categoriesAsync = ref.watch(activeCategoriesProvider);
    final entriesAsync = ref.watch(discoveryEntriesProvider);
    final nearbyAsync = ref.watch(nearbyMerchantsProvider);
    final productsAsync = ref.watch(
      _resultsProductSearchProvider(_productQuery),
    );

    final categories =
        categoriesAsync.asData?.value ?? const <PlatformCategory>[];
    final entries = entriesAsync.asData?.value ?? const <DiscoveryEntry>[];
    final nearby = nearbyAsync.asData?.value ?? const <Merchant>[];
    final products = productsAsync.asData?.value ?? const <Product>[];

    // The product search is unsettled while the debounce lags or the RPC is
    // in flight; an AsyncError counts as settled (it adds no rows).
    final productsPending =
        q.length >= 2 && (q != _productQuery || productsAsync.isLoading);
    final listsLoading =
        categoriesAsync.isLoading &&
        entriesAsync.isLoading &&
        nearbyAsync.isLoading;

    // Same matching rules the home search panel always used, uncapped.
    final matchedServiceType = categoryNameToServiceType(q);
    final services = [
      for (final s in serviceCategoryPriority)
        if (serviceTypeLabel(s, l10n).toLowerCase().contains(q) ||
            s.name.toLowerCase().contains(q) ||
            matchedServiceType == s)
          s,
    ];
    final cats = categories.where((c) {
      final combined = '${c.name} ${c.nameAr ?? ''} ${c.nameEn ?? ''}'
          .toLowerCase();
      return q.isNotEmpty && combined.contains(q);
    }).toList();

    final all = <DiscoveryEntry>[...entries];
    final seen = <String>{
      for (final e in entries)
        if (e is MerchantDiscoveryEntry) e.merchant.id,
    };
    for (final m in nearby) {
      if (!seen.contains(m.id)) all.add(MerchantDiscoveryEntry(m));
    }
    final matched = all.where((entry) {
      if (entry is MerchantDiscoveryEntry) {
        final m = entry.merchant;
        return m.name.toLowerCase().contains(q) ||
            merchantTypeLabel(m.type, l10n).toLowerCase().contains(q) ||
            (m.description?.toLowerCase().contains(q) ?? false);
      }
      if (entry is ProviderDiscoveryEntry) {
        final p = entry.provider;
        return p.name.toLowerCase().contains(q) ||
            serviceTypeLabel(p.categoryType, l10n).toLowerCase().contains(q) ||
            (p.description?.toLowerCase().contains(q) ?? false);
      }
      return false;
    }).toList();

    final categoryRows = <Widget>[];
    for (final c in cats) {
      categoryRows.add(
        _ResultRow(
          icon: merchantCategoryIcon('${c.name} ${c.nameAr ?? ''}'),
          title: c.displayName(ar),
          onTap: () {
            final combined = '${c.name} ${c.nameAr ?? ''} ${c.nameEn ?? ''}';
            final sType = categoryNameToServiceType(combined);
            final mType = categoryNameToMerchantType(combined);
            if (sType != null) {
              _push('/home-services/providers/${sType.name}');
            } else if (mType?.name == 'home' ||
                combined.toLowerCase().contains('home service')) {
              _push('/home-services');
            } else {
              _push('/market?type=${mType?.name ?? 'other'}');
            }
          },
        ),
      );
    }
    for (final s in services) {
      categoryRows.add(
        _ResultRow(
          icon: serviceCategoryIcon(s),
          title: serviceTypeLabel(s, l10n),
          onTap: () => _push('/home-services/providers/${s.name}'),
        ),
      );
    }

    final storeRows = <Widget>[];
    for (final e in matched) {
      if (e is MerchantDiscoveryEntry) {
        final m = e.merchant;
        storeRows.add(
          _ResultRow(
            icon: merchantCategoryIcon(m.type.name),
            title: m.name,
            subtitle: merchantTypeLabel(m.type, l10n),
            rating: m.rating,
            onTap: () => _push('/market/merchant/${m.id}'),
          ),
        );
      } else if (e is ProviderDiscoveryEntry) {
        final p = e.provider;
        storeRows.add(
          _ResultRow(
            icon: serviceCategoryIcon(p.categoryType),
            title: p.name,
            subtitle: serviceTypeLabel(p.categoryType, l10n),
            rating: p.rating,
            onTap: () => _push(
              '/home-services/category/${p.categoryType.name}',
              extra: p,
            ),
          ),
        );
      }
    }
    for (final p in products) {
      storeRows.add(
        _ResultRow(
          icon: Icons.fastfood_rounded,
          title: p.name,
          trailing: PriceTag(price: p.price, size: 'small'),
          onTap: () => _push('/market/merchant/${p.merchantId}'),
        ),
      );
    }

    final hasResults = categoryRows.isNotEmpty || storeRows.isNotEmpty;
    final showEmpty =
        q.isNotEmpty &&
        !listsLoading &&
        !productsPending &&
        !hasResults;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.search)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.d16),
            child: TextField(
              controller: _controller,
              onChanged: _onChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: l10n.searchMerchantsProducts,
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () {
                          _controller.clear();
                          _onChanged('');
                        },
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.d12),
                ),
              ),
            ),
          ),
          Expanded(
            child: listsLoading && q.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : showEmpty
                    ? _EmptyResults(query: q)
                    : q.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.d16),
                              child: Text(
                                l10n.searchMerchantsProducts,
                                textAlign: TextAlign.center,
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: cs.onSurfaceVariant,
                                  letterSpacing: 0,
                                ),
                              ),
                            ),
                          )
                        : ListView(
                            children: [
                              if (categoryRows.isNotEmpty) ...[
                                _SectionHeader(
                                  title: l10n.homeSearchSectionCategories,
                                ),
                                ...categoryRows,
                              ],
                              if (storeRows.isNotEmpty) ...[
                                _SectionHeader(
                                  title: l10n.homeSearchSectionMerchants,
                                ),
                                ...storeRows,
                              ],
                              if (productsPending)
                                const Padding(
                                  padding: EdgeInsets.all(AppSpacing.d16),
                                  child: Center(
                                    child: CircularProgressIndicator(),
                                  ),
                                ),
                            ],
                          ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.d16,
        AppSpacing.d16,
        AppSpacing.d16,
        AppSpacing.d8,
      ),
      child: Text(
        title,
        style: AppTextStyles.bodySmall.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({
    required this.icon,
    required this.title,
    this.subtitle,
    this.rating,
    this.trailing,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final double? rating;
  final Widget? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: cs.surfaceContainerHighest,
        child: Icon(icon, color: cs.onSurfaceVariant),
      ),
      title: Text(title, style: AppTextStyles.bodySmall),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: AppTextStyles.labelXSmall.copyWith(
                color: cs.onSurfaceVariant,
                letterSpacing: 0,
              ),
            ),
      trailing: trailing ??
          (rating == null || rating! <= 0
              ? null
              : Text(
                  '★ ${rating!.toStringAsFixed(1)}',
                  style: AppTextStyles.labelXSmall.copyWith(
                    color: cs.onSurfaceVariant,
                    letterSpacing: 0,
                  ),
                )),
      onTap: onTap,
    );
  }
}

class _EmptyResults extends StatelessWidget {
  const _EmptyResults({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.d16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search_off_rounded,
              size: AppSpacing.d24,
              color: cs.onSurfaceVariant,
            ),
            const SizedBox(height: AppSpacing.d8),
            Text(
              l10n.searchNoResults,
              textAlign: TextAlign.center,
              style: AppTextStyles.bodySmall.copyWith(
                color: cs.onSurface,
                fontWeight: FontWeight.w700,
                letterSpacing: 0,
              ),
            ),
            Text(
              l10n.searchNoResultsMessage,
              textAlign: TextAlign.center,
              style: AppTextStyles.labelXSmall.copyWith(
                color: cs.onSurfaceVariant,
                letterSpacing: 0,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
