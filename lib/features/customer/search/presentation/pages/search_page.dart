import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/price_tag.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Full search screen behind `/search`.
///
/// The route used to build the cart, so submitting a query from the home
/// search panel (or tapping "see all") landed the customer in their cart
/// instead of on results. This page runs the same product search the home
/// panel uses and opens the merchant that sells the tapped product.
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.initialQuery = ''});

  final String initialQuery;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late final TextEditingController _controller;
  Timer? _debounce;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery);
    _query = widget.initialQuery.trim();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final results = _query.length < 2
        ? const AsyncValue<List<Product>>.data(<Product>[])
        : ref.watch(_searchResultsProvider(_query));
    return Scaffold(
      appBar: AppBar(title: Text(l10n.search)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.d16),
            child: TextField(
              controller: _controller,
              autofocus: widget.initialQuery.isEmpty,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: l10n.searchHint,
                prefixIcon: const Icon(Icons.search_rounded),
              ),
              onChanged: _onChanged,
              onSubmitted: (value) => setState(() => _query = value.trim()),
            ),
          ),
          Expanded(
            child: results.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l10n.error),
                    const SizedBox(height: AppSpacing.d12),
                    FilledButton(
                      onPressed: () =>
                          ref.invalidate(_searchResultsProvider(_query)),
                      child: Text(l10n.retry),
                    ),
                  ],
                ),
              ),
              data: (products) {
                if (_query.length < 2) {
                  return Center(child: Text(l10n.searchHint));
                }
                if (products.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.d24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.search_off_rounded, size: 40),
                          const SizedBox(height: AppSpacing.d12),
                          Text(
                            l10n.searchNoResults,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: AppSpacing.d8),
                          Text(
                            l10n.searchNoResultsMessage,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  );
                }
                return ListView.builder(
                  itemCount: products.length,
                  itemBuilder: (context, index) {
                    final product = products[index];
                    return ListTile(
                      leading: const Icon(Icons.fastfood_rounded),
                      title: Text(product.name),
                      subtitle: product.description == null
                          ? null
                          : Text(
                              product.description!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                      trailing: PriceTag(price: product.price, size: 'small'),
                      onTap: () => context.push(
                        '/market/merchant/${product.merchantId}',
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

final _searchResultsProvider = FutureProvider.autoDispose
    .family<List<Product>, String>((ref, query) async {
      final q = query.trim();
      if (q.length < 2) return const <Product>[];
      return ref
          .watch(productRepositoryProvider)
          .searchProducts(q)
          .timeout(const Duration(seconds: 10));
    });
