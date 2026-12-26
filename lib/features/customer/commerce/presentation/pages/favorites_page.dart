import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/favorite.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/merchant_card.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/product_card.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/category_visuals.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_booking_repository_impl.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/empty_state.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

final _favoritesProvider = FutureProvider<List<Favorite>>((ref) async {
  final repo = ref.watch(favoriteRepositoryProvider);
  return repo.getFavorites();
});

final _favoriteMerchantsProvider = FutureProvider<List<Merchant>>((ref) async {
  final favs = await ref.watch(_favoritesProvider.future);
  final merchantFavs = favs.where((f) => f.type == FavoriteType.merchant);
  final repo = ref.watch(merchantRepositoryProvider);
  final results = await Future.wait(
    merchantFavs.map((fav) => repo.getMerchantById(fav.targetId)),
  );
  return results.whereType<Merchant>().toList();
});

final _favoriteProductsProvider = FutureProvider<List<Product>>((ref) async {
  final favs = await ref.watch(_favoritesProvider.future);
  final productFavs = favs.where((f) => f.type == FavoriteType.product);
  final repo = ref.watch(productRepositoryProvider);
  final results = await Future.wait(
    productFavs.map((fav) => repo.getProductById(fav.targetId)),
  );
  return results.whereType<Product>().toList();
});

final _favoriteProvidersProvider = FutureProvider<List<ServiceProvider>>((
  ref,
) async {
  final favs = await ref.watch(_favoritesProvider.future);
  final providerFavs = favs.where((f) => f.type == FavoriteType.provider);
  final repo = ref.watch(serviceBookingRepositoryProvider);
  final results = await Future.wait(
    providerFavs.map((fav) => repo.getProvider(fav.targetId)),
  );
  return results.whereType<ServiceProvider>().toList();
});

class FavoritesPage extends ConsumerStatefulWidget {
  const FavoritesPage({super.key});

  @override
  ConsumerState<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends ConsumerState<FavoritesPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (ref.watch(authStateProvider) is! AuthAuthenticated) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.myFavorites)),
        body: Center(
          child: AppEmptyState(
            art: GenieKind.loginRequired,
            icon: Icons.favorite_border_rounded,
            title: l10n.login,
            message: l10n.loginToViewFavorites,
            actionLabel: l10n.login,
            onAction: () => context.push('/login'),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.myFavorites),
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: l10n.favoriteMerchants),
            Tab(text: l10n.favoriteProducts),
            Tab(text: l10n.favoriteProviders),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(_favoritesProvider);
          ref.invalidate(_favoriteMerchantsProvider);
          ref.invalidate(_favoriteProductsProvider);
          ref.invalidate(_favoriteProvidersProvider);
        },
        child: TabBarView(
          controller: _tabController,
          children: [
            _MerchantFavoritesTab(l10n: l10n),
            _ProductFavoritesTab(l10n: l10n),
            _ProviderFavoritesTab(l10n: l10n),
          ],
        ),
      ),
    );
  }
}

class _ProviderFavoritesTab extends ConsumerWidget {
  const _ProviderFavoritesTab({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final providersAsync = ref.watch(_favoriteProvidersProvider);
    final theme = Theme.of(context);

    return providersAsync.when(
      data: (providers) {
        if (providers.isEmpty) {
          return ListView(
            children: [
              SizedBox(
                height: MediaQuery.sizeOf(context).height * 0.7,
                child: EmptyState(
                  art: GenieKind.emptyFavorites,
                  icon: Icons.favorite_border_rounded,
                  title: l10n.noFavorites,
                  message: l10n.noFavoriteProvidersMessage,
                ),
              ),
            ],
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: providers.length,
          itemBuilder: (context, index) {
            final provider = providers[index];
            return AnimatedFadeIn(
              delay: Duration(milliseconds: 80 * index),
              child: Card(
                // Card defaults to 1dp and surface tint; its fill and hairline carry the edge.
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  title: Text(
                    provider.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    serviceTypeLabel(provider.categoryType, l10n),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.star_rounded, size: 16),
                      const SizedBox(width: 2),
                      Text(provider.rating.toStringAsFixed(1)),
                    ],
                  ),
                  onTap: () => context.push(
                    '/home-services/category/${provider.categoryType.name}',
                    extra: provider,
                  ),
                ),
              ),
            );
          },
        );
      },
      loading: () => ListView(
        children: const [
          SizedBox(height: 16),
          SkeletonCard(),
          SkeletonCard(),
          SkeletonCard(),
        ],
      ),
      error: (e, _) => ErrorState(
        art: GenieKind.error,
        title: l10n.error,
        message: appErrorText(context, e),
        // The services tab read the favourites list first, so a retry has to
        // re-read that one too: invalidating only this provider would replay
        // the same failed parent.
        onRetry: () {
          ref.invalidate(_favoritesProvider);
          ref.invalidate(_favoriteProvidersProvider);
        },
      ),
    );
  }
}

class _MerchantFavoritesTab extends ConsumerWidget {
  const _MerchantFavoritesTab({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final merchantsAsync = ref.watch(_favoriteMerchantsProvider);

    return merchantsAsync.when(
      data: (merchants) {
        if (merchants.isEmpty) {
          return ListView(
            children: [
              SizedBox(
                height: MediaQuery.sizeOf(context).height * 0.7,
                child: EmptyState(
                  art: GenieKind.emptyFavorites,
                  icon: Icons.favorite_border_rounded,
                  title: l10n.noFavorites,
                  message: l10n.noFavoriteMerchantsMessage,
                ),
              ),
            ],
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: merchants.length,
          itemBuilder: (context, index) {
            final merchant = merchants[index];
            return AnimatedFadeIn(
              delay: Duration(milliseconds: 80 * index),
              child: MerchantCard(
                merchant: merchant,
                onTap: () => context.push('/market/merchant/${merchant.id}'),
              ),
            );
          },
        );
      },
      loading: () => ListView(
        children: const [
          SizedBox(height: 16),
          SkeletonCard(),
          SkeletonCard(),
          SkeletonCard(),
        ],
      ),
      error: (e, _) => ErrorState(
        art: GenieKind.error,
        title: l10n.error,
        message: appErrorText(context, e),
        onRetry: () => ref.invalidate(_favoriteMerchantsProvider),
        retryLabel: l10n.retry,
      ),
    );
  }
}

class _ProductFavoritesTab extends ConsumerWidget {
  const _ProductFavoritesTab({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final productsAsync = ref.watch(_favoriteProductsProvider);

    return productsAsync.when(
      data: (products) {
        if (products.isEmpty) {
          return ListView(
            children: [
              SizedBox(
                height: MediaQuery.sizeOf(context).height * 0.7,
                child: EmptyState(
                  art: GenieKind.emptyFavorites,
                  icon: Icons.favorite_border_rounded,
                  title: l10n.noFavorites,
                  message: l10n.noFavoriteProductsMessage,
                ),
              ),
            ],
          );
        }
        return GridView.builder(
          padding: const EdgeInsets.all(16),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            // Above 1.3x text one card per row, for the same reason as the
            // merchant menu: a price with its currency needs the full width.
            crossAxisCount: MediaQuery.textScalerOf(context).scale(1) > 1.3
                ? 1
                : 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            // Taller cells at large text scales, so the price under the
            // product name is never squeezed out of the card.
            childAspectRatio: MediaQuery.textScalerOf(context).scale(1) > 1.3
                ? 0.68
                : 0.75 / MediaQuery.textScalerOf(context).scale(1),
          ),
          itemCount: products.length,
          itemBuilder: (context, index) {
            final product = products[index];
            return AnimatedFadeIn(
              delay: Duration(milliseconds: 80 * index),
              child: ProductCard(
                product: product,
                onTap: () => context.push(
                  '/market/merchant/${product.merchantId}/product/${product.id}',
                ),
              ),
            );
          },
        );
      },
      loading: () => const Center(child: AppLoaderCircular()),
      error: (e, _) => ErrorState(
        art: GenieKind.error,
        title: l10n.error,
        message: appErrorText(context, e),
        onRetry: () => ref.invalidate(_favoriteProductsProvider),
        retryLabel: l10n.retry,
      ),
    );
  }
}
