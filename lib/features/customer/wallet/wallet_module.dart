import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/features/customer/wallet/domain/repositories/wallet_repository.dart';
import 'package:delwaqty/features/customer/wallet/data/datasources/remote/supabase_wallet_data_source.dart';
import 'package:delwaqty/features/customer/wallet/data/repositories/wallet_repository_impl.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_balance.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_transaction.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_page.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_topup_page.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_transactions_page.dart';
import 'package:delwaqty/features/platform_features/presentation/platform_feature_gate.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

final supabaseWalletRepositoryImplProvider = Provider<WalletRepositoryImpl>((
  ref,
) {
  return WalletRepositoryImpl(ref.watch(supabaseWalletDataSourceProvider));
});

final topupReceiversProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>(
      (ref) => ref.watch(supabaseWalletDataSourceProvider).getTopupReceivers(),
    );

final walletRepositoryProvider = Provider<WalletRepository>(
  (ref) => ref.watch(supabaseWalletRepositoryImplProvider),
);

final walletBalanceProvider = FutureProvider.family<WalletBalance, String>((
  ref,
  userId,
) async {
  final repo = ref.watch(walletRepositoryProvider);
  return repo.getBalance(userId);
});

final walletTransactionsProvider =
    FutureProvider.family<List<WalletTransaction>, String>((ref, userId) async {
      final repo = ref.watch(walletRepositoryProvider);
      return repo.getTransactions(userId);
    });

class WalletModule extends FeatureModule {
  /// The platform switch the customer wallet sits behind. Off, or absent from
  /// platform_features, and the wallet is not offered: the drawer entry is not
  /// drawn and the three routes render nothing. The product removed the
  /// customer wallet on 2026-12-06 (cash on delivery only) and the removal
  /// never reached the tree; this key is what makes it reachable again with a
  /// row and a switch rather than a rebuild.
  static const featureKeyName = 'customer_wallet';

  @override
  String get id => 'wallet';

  @override
  String name(BuildContext context) => AppLocalizations.of(context).wallet;

  @override
  IconData? get icon => Icons.account_balance_wallet_outlined;

  @override
  bool get isNavModule => false;

  @override
  int get navPriority => 0;

  @override
  Set<ModuleCapability> get capabilities => {
    ModuleCapability.hasPayments,
    ModuleCapability.requiresWallet,
  };

  @override
  List<DrawerEntry> get drawerEntries => [
    DrawerEntry(
      id: 'wallet',
      label: (ctx) => AppLocalizations.of(ctx).wallet,
      icon: Icons.account_balance_wallet_outlined,
      onTap: (ctx, ref) {
        ctx.push('/wallet');
      },
      featureKey: featureKeyName,
    ),
  ];

  @override
  List<RouteBase> get standaloneRoutes => [
    GoRoute(
      path: '/wallet',
      builder: (context, state) => const PlatformFeatureGate(
        featureKey: featureKeyName,
        child: WalletPage(),
      ),
      routes: [
        GoRoute(
          path: 'topup',
          builder: (context, state) => const PlatformFeatureGate(
            featureKey: featureKeyName,
            child: WalletTopUpPage(),
          ),
        ),
        GoRoute(
          path: 'transactions',
          builder: (context, state) => const PlatformFeatureGate(
            featureKey: featureKeyName,
            child: WalletTransactionsPage(),
          ),
        ),
      ],
    ),
  ];
}
