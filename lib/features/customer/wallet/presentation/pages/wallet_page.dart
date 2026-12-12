import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/customer/wallet/wallet_flags.dart';
import 'package:delwaqty/features/customer/wallet/wallet_module.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_transaction.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';

/// Primary text color: deep indigo on light, near-white on dark.
Color _primaryText(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? AppColors.surfaceLight
    : AppColors.textPrimary;

/// Muted text color: the theme's muted token in both modes. The fixed
/// slate (textMuted #6B7280) is 4.41:1 on the lavender tile — below the
/// 4.5:1 floor — while onSurfaceVariant is ~8.5:1 light / ~9.5:1 dark.
Color _mutedText(BuildContext context) =>
    Theme.of(context).colorScheme.onSurfaceVariant;

class WalletPage extends ConsumerWidget {
  const WalletPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    final authState = ref.watch(authStateProvider);

    final userId = authState is AuthAuthenticated ? authState.user.id : null;
    if (userId == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.wallet)),
        body: Center(
          child: AppEmptyState(
            art: GenieKind.loginRequired,
            icon: Icons.account_balance_wallet_outlined,
            title: l10n.login,
            message: l10n.loginToViewWallet,
            actionLabel: l10n.login,
            onAction: () => context.push('/login'),
          ),
        ),
      );
    }

    final balanceAsync = ref.watch(walletBalanceProvider(userId));
    final transactionsAsync = ref.watch(walletTransactionsProvider(userId));

    // Off until the wallet can be spent: a top-up takes real money and
    // credits a balance nothing debits. The tile is not drawn, and the
    // transaction tile takes the row on its own.
    final topUpEnabled = ref.watch(walletTopUpEnabledProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.wallet)),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(walletBalanceProvider(userId));
          ref.invalidate(walletTransactionsProvider(userId));
        },
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.d16),
          children: [
            AnimatedFadeIn(
              child: balanceAsync.when(
                skipLoadingOnRefresh: true,
                data: (balance) => Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.d24),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.topStart,
                      end: AlignmentDirectional.bottomEnd,
                      colors: [
                        AppColors.brandViolet,
                        AppColors.brandPurple,
                        AppColors.brandPurpleDeep,
                      ],
                    ),
                    borderRadius: AppSpacing.borderRadiusCard,
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.shadowFloat,
                        blurRadius: 16,
                        offset: Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: AppColors.surfaceLight.withValues(alpha: 0.18),
                          borderRadius: AppSpacing.borderRadiusXl,
                        ),
                        child: const Icon(
                          Icons.account_balance_wallet_outlined,
                          color: AppColors.surfaceLight,
                          size: 24,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.d12),
                      Text(
                        l10n.availableBalance,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: AppColors.surfaceLight.withValues(alpha: 0.85),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.d8),
                      Text(
                        l10n.amountWithCurrency(
                          balance.balance.toStringAsFixed(2),
                          l10n.currencySymbol,
                        ),
                        style: AppTextStyles.priceHero.copyWith(
                          color: AppColors.surfaceLight,
                        ),
                      ),
                    ],
                  ),
                ),
                loading: () => const ShimmerCard(height: 140),
                error: (e, _) => AppEmptyState(
                  art: GenieKind.error,
                  icon: Icons.error_outline,
                  title: l10n.error,
                  message: appErrorText(context, e),
                  actionLabel: l10n.retry,
                  onAction: () => ref.invalidate(walletBalanceProvider(userId)),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.d20),
            // Tips are a separate line, not part of the spendable balance
            // story: 100% to the captain, no commission. The sum covers
            // the fetched recent transactions only (limit 20), and the
            // label says so instead of posing as an all-time total.
            transactionsAsync.when(
              skipLoadingOnRefresh: true,
              data: (transactions) {
                final tips = transactions
                    .where((tx) => tx.type == TransactionType.tip)
                    .fold<double>(0, (sum, tx) => sum + tx.amount);
                if (tips <= 0) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.d20),
                  child: Row(
                    children: [
                      const Icon(Icons.volunteer_activism_rounded, size: 20),
                      const SizedBox(width: AppSpacing.d8),
                      Expanded(child: Text(l10n.tipRecentTransactions)),
                      Text(
                        l10n.amountWithCurrency(
                          tips.toStringAsFixed(2),
                          l10n.currencySymbol,
                        ),
                      ),
                    ],
                  ),
                );
              },
              loading: () => const SizedBox.shrink(),
              error: (e, _) => const SizedBox.shrink(),
            ),
            AnimatedFadeIn(
              delay: const Duration(milliseconds: 100),
              child: Row(
                children: [
                  if (topUpEnabled) ...[
                    Expanded(
                      child: _QuickAction(
                        key: const Key('wallet_topup_tile'),
                        icon: Icons.add_rounded,
                        label: l10n.topUp,
                        subtitle:
                            '${l10n.paymentInstapay} • ${l10n.paymentVodafoneCash}',
                        onTap: () => context.push('/wallet/topup'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.d12),
                  ],
                  Expanded(
                    child: _QuickAction(
                      icon: Icons.receipt_long_rounded,
                      label: l10n.transactions,
                      onTap: () => context.push('/wallet/transactions'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.d24),
            AnimatedFadeIn(
              delay: const Duration(milliseconds: 200),
              child: Text(
                l10n.recentTransactions,
                style: AppTextStyles.titleMedium.copyWith(
                  color: _primaryText(context),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.d8),
            AnimatedFadeIn(
              delay: const Duration(milliseconds: 300),
              child: transactionsAsync.when(
                skipLoadingOnRefresh: true,
                data: (transactions) {
                  if (transactions.isEmpty) {
                    return AppEmptyState(
                      art: GenieKind.emptyWallet,
                      icon: Icons.receipt_long_outlined,
                      title: l10n.noTransactions,
                      // No invitation to a door that is not there: while
                      // top-up is off the line says only what is true.
                      message: topUpEnabled
                          ? l10n.topUpToGetStarted
                          : l10n.walletNoActivity,
                      actionLabel: topUpEnabled ? l10n.topUp : null,
                      onAction: topUpEnabled
                          ? () => context.push('/wallet/topup')
                          : null,
                    );
                  }
                  return Column(
                    children: transactions.take(5).map((tx) {
                      return _TransactionTile(transaction: tx);
                    }).toList(),
                  );
                },
                loading: () => Column(
                  children: List.filled(
                    3,
                    const Padding(
                      padding: EdgeInsets.only(bottom: AppSpacing.d8),
                      child: ShimmerCard(height: 60),
                    ),
                  ),
                ),
                error: (e, _) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.d24),
                  child: AppEmptyState(
                    art: GenieKind.error,
                    icon: Icons.error_outline,
                    title: l10n.error,
                    message: appErrorText(context, e),
                    actionLabel: l10n.retry,
                    onAction: () =>
                        ref.invalidate(walletTransactionsProvider(userId)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    super.key,
    required this.icon,
    required this.label,
    this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String label;

  /// Small hint under the label, e.g. the top-up methods.
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.d16),
        decoration: BoxDecoration(
          color: isDark
              ? AppColors.brandPurpleDeep.withValues(alpha: 0.22)
              : AppColors.brandLavenderSoft,
          borderRadius: AppSpacing.borderRadiusLg,
          border: Border.all(
            color: isDark
                ? AppColors.brandViolet.withValues(alpha: 0.35)
                : AppColors.brandPurple.withValues(alpha: 0.15),
          ),
        ),
        child: Column(
          children: [
            Icon(
              icon,
              color: isDark ? AppColors.brandViolet : AppColors.brandPurple,
              size: 28,
            ),
            const SizedBox(height: AppSpacing.d4),
            Text(
              label,
              style: AppTextStyles.labelLarge.copyWith(
                fontWeight: FontWeight.w600,
                color: _primaryText(context),
              ),
              textAlign: TextAlign.center,
            ),
            if (subtitle != null) ...[
              const SizedBox(height: AppSpacing.d4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.d8),
                child: Text(
                  subtitle!,
                  style: AppTextStyles.labelSmall.copyWith(
                    color: _mutedText(context),
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TransactionTile extends StatelessWidget {
  const _TransactionTile({required this.transaction});

  final WalletTransaction transaction;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isCredit =
        transaction.type == TransactionType.topup ||
        transaction.type == TransactionType.refund;
    final amountColor = isCredit
        ? (isDark ? AppColors.successDark : AppColors.successLight)
        : (isDark ? AppColors.errorDark : AppColors.errorLight);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.d8),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.d12),
        decoration: BoxDecoration(
          color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
          borderRadius: AppSpacing.borderRadiusLg,
          border: Border.all(
            color: isDark
                ? AppColors.brandViolet.withValues(alpha: 0.2)
                : AppColors.borderSubtle,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: amountColor.withValues(alpha: 0.12),
                borderRadius: AppSpacing.borderRadiusLg,
              ),
              child: Icon(
                _getIcon(transaction.type),
                color: amountColor,
                size: 20,
              ),
            ),
            const SizedBox(width: AppSpacing.d12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    transaction.type == TransactionType.tip &&
                            transaction.description.isEmpty
                        ? l10n.tip
                        : transaction.description,
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.w500,
                      color: _primaryText(context),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: AppSpacing.d4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      _formatDate(transaction.createdAt),
                      maxLines: 1,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: _mutedText(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${isCredit ? '+' : '-'}${l10n.amountWithCurrency(transaction.amount.toStringAsFixed(2), l10n.currencySymbol)}',
                  style: AppTextStyles.price.copyWith(color: amountColor),
                  maxLines: 1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _getIcon(TransactionType type) {
    switch (type) {
      case TransactionType.topup:
        return Icons.add_circle_outline;
      case TransactionType.payment:
        return Icons.payment_rounded;
      case TransactionType.refund:
        return Icons.replay_rounded;
      case TransactionType.withdrawal:
        return Icons.money_off_rounded;
      case TransactionType.transfer:
        return Icons.swap_horiz_rounded;
      case TransactionType.tip:
        return Icons.volunteer_activism_rounded;
    }
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }
}
