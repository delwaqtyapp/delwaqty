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

/// Whether the customer can spend from the wallet.
///
/// One fact, one place. The checkout offers a wallet tile only when this is
/// true, and every customer top-up entry point is offered only when it is
/// true, so the two can never disagree. A top-up offered while nothing can
/// spend the balance takes real money - the customer transfers it to the
/// platform's receiving account before submitting anything - and gives
/// nothing usable back.
///
/// False today: checkout is cash-only for the trial (see checkout_page.dart),
/// so a balance could be added and never spent. The server is the authority
/// for whether a debit is accepted (create_order, 623); this flag only decides
/// what the app offers. It flips when the wallet tile returns at checkout,
/// wired to the same server-readable capability the server-side guard uses,
/// not to a second constant that can drift from it.
///
/// When the checkout wallet tile returns it reads THIS provider - not its own
/// flag, not a local constant. Two switches drift, and the drift that hurts is
/// the one where a customer can still top up while checkout refuses the
/// balance.
final walletSpendEnabledProvider = Provider<bool>((ref) => false);

class WalletModule extends FeatureModule {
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
    ),
  ];

  @override
  List<RouteBase> get standaloneRoutes => [
    GoRoute(
      path: '/wallet',
      builder: (context, state) => const WalletPage(),
      routes: [
        GoRoute(
          path: 'topup',
          builder: (context, state) => const WalletTopUpPage(),
        ),
        GoRoute(
          path: 'transactions',
          builder: (context, state) => const WalletTransactionsPage(),
        ),
      ],
    ),
  ];
}
