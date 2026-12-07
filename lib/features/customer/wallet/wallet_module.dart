import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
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

/// Whether the customer wallet is enabled: top-ups offered, and the balance
/// spendable at checkout.
///
/// One capability, one switch, and the name says the capability rather than the
/// screen that first needed it. A flag named after a screen gets reused by the
/// next screen and then means two things; two switches for one capability create
/// the half-enabled state - top-up open with the tile hidden, or the reverse - and
/// both of those read to a customer as a broken wallet rather than a wallet that
/// is switched off. If two surfaces ever genuinely need to differ, that is a
/// different flag describing the difference, not a second copy of this one.
///
/// The checkout offers a wallet tile only when this is true, and every customer
/// top-up entry point is offered only when it is true, so the two can never
/// disagree. A top-up offered while nothing can
/// spend the balance takes real money - the customer transfers it to the
/// platform's receiving account before submitting anything - and gives
/// nothing usable back.
///
/// The answer is the server's: wallet_checkout_enabled() (1016), the only
/// client-readable surface for it, false until the owner flips it. Read THIS
/// provider, never walletCheckoutEnabledProvider directly - the raw answer is
/// an AsyncValue, and a surface that reads it can mistake "not answered yet"
/// for a yes.
///
/// It is deliberately not a capability probe. Production has 623 applied, so
/// the server charges a wallet order today; a probe would answer yes and open
/// top-up into a client that has no wallet tile. This switch is about what the
/// app offers, not about what the server can charge.
///
/// When the checkout wallet tile returns it reads THIS provider - not its own
/// flag, not a local constant. Two switches drift, and the drift that hurts is
/// the one where a customer can still top up while checkout refuses the
/// balance.
final walletTopupEnabledProvider = Provider<bool>(
  (ref) => ref.watch(walletCheckoutEnabledProvider).value ?? false,
);

/// The server's own answer to "is wallet payment rolled out".
///
/// Fails closed in both places it can: any error, including a server that has
/// not shipped 1016 and therefore has no such function, reads false, and a
/// read still in flight reads false through the switch above. Off is the
/// direction that cannot take a customer's money.
final walletCheckoutEnabledProvider = FutureProvider<bool>((ref) async {
  try {
    final r = await Supabase.instance.client.rpc('wallet_checkout_enabled');
    return r == true;
  } catch (_) {
    return false;
  }
});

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
