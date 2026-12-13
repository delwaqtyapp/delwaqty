import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/cashier_license_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/merchant_delivery_policy_dialog.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/admin/domain/entities/merchant_status_refusal.dart';
import 'package:delwaqty/core/theme/app_colors.dart';

import 'dart:async';

class AdminMerchantsPage extends ConsumerStatefulWidget {
  const AdminMerchantsPage({super.key});

  @override
  ConsumerState<AdminMerchantsPage> createState() => _AdminMerchantsPageState();
}

class _AdminMerchantsPageState extends ConsumerState<AdminMerchantsPage> {
  String? _status;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final search = ref.watch(adminMerchantsSearchProvider);
    final query = AdminMerchantsQuery(
      search: search.trim().isEmpty ? null : search.trim(),
      status: _status,
    );
    final merchantsAsync = ref.watch(adminMerchantsProvider(query));
    // 726: demo-shop marking and purging are owner-only (server-enforced).
    final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;

    return Scaffold(
      appBar: AppBar(
        leading: MediaQuery.sizeOf(context).width < 1100
            ? const AdminMenuButton()
            : null,
        title: Text(l10n.merchantManagement),
        actions: [
          IconButton(
            tooltip: l10n.filter,
            icon: const Icon(Icons.filter_list_outlined),
            onPressed: () {
              showModalBottomSheet(
                context: context,
                builder: (ctx) => SafeArea(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListTile(
                        leading: const Icon(Icons.list_alt_rounded),
                        title: Text(l10n.all),
                        trailing: _status == null
                            ? const Icon(Icons.check_rounded)
                            : null,
                        onTap: () {
                          setState(() => _status = null);
                          Navigator.pop(ctx);
                        },
                      ),
                      ListTile(
                        leading: const Icon(Icons.check_circle_outline),
                        title: Text(l10n.active),
                        trailing: _status == 'active'
                            ? const Icon(Icons.check_rounded)
                            : null,
                        onTap: () {
                          setState(() => _status = 'active');
                          Navigator.pop(ctx);
                        },
                      ),
                      ListTile(
                        leading: const Icon(Icons.pending_outlined),
                        title: Text(l10n.pending),
                        trailing: _status == 'pending'
                            ? const Icon(Icons.check_rounded)
                            : null,
                        onTap: () {
                          setState(() => _status = 'pending');
                          Navigator.pop(ctx);
                        },
                      ),
                      ListTile(
                        leading: const Icon(Icons.block),
                        title: Text(l10n.suspended),
                        trailing: _status == 'suspended'
                            ? const Icon(Icons.check_rounded)
                            : null,
                        onTap: () {
                          setState(() => _status = 'suspended');
                          Navigator.pop(ctx);
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(adminMerchantsProvider(query)),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              decoration: InputDecoration(
                hintText: l10n.searchMerchantsAdmin,
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onChanged: (value) {
                ref.read(adminMerchantsSearchProvider.notifier).update(value);
              },
            ),
          ),
          Expanded(
            child: merchantsAsync.when(
              loading: () => const Center(child: AppLoaderCircular()),
              error: (e, _) => Center(
                child: PremiumEmptyState(
                  art: GenieKind.error,
                  icon: Icons.error_outline_rounded,
                  title: l10n.error,
                  message: l10n.errorLoading,
                  actionLabel: l10n.retry,
                  onAction: () => ref.invalidate(adminMerchantsProvider(query)),
                ),
              ),
              data: (merchants) {
                if (merchants.isEmpty) {
                  return PremiumEmptyState(
                    art: GenieKind.merchantStore,
                    icon: Icons.store_outlined,
                    title: l10n.noMerchantsAdmin,
                    message: l10n.noMerchantsAdmin,
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: merchants.length,
                  itemBuilder: (context, index) {
                    final merchant = merchants[index];
                    return AnimatedFadeIn(
                      delay: Duration(milliseconds: index * 50),
                      child: _MerchantTile(
                        merchant: merchant,
                        l10n: l10n,
                        onStatusChanged: (status) async {
                          final service = ref.read(adminServiceProvider);
                          final refusal = await service.updateMerchantStatus(
                            merchant['id'] as String,
                            status,
                          );
                          // Every status filter and the More badge share this
                          // data: refresh all of them, not just this view.
                          ref.invalidate(adminMerchantsProvider);
                          ref.invalidate(adminPendingMerchantsCountProvider);
                          // 1035: the RPC raises five distinct refusals and
                          // this used to print one generic line over all of
                          // them, which told an admin outside the merchant's
                          // region to try again all night. Each case gets its
                          // own sentence; an unrecognised one keeps the
                          // generic line rather than showing raw Postgres text.
                          if (refusal != null && context.mounted) {
                            ScaffoldMessenger.of(context).showTrackedSnackBar(
                              SnackBar(
                                content: Text(_refusalText(l10n, refusal)),
                              ),
                            );
                          }
                        },
                        onManageProducts: () =>
                            _showManageProductsSheet(context, ref, merchant),
                        onCashierLicense: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => CashierLicensePage(
                              merchantId: merchant['id'] as String,
                              adminMode: true,
                              // Paid plans are the platform owner's alone
                              // (1353). isOwner is false while the owner
                              // check loads or fails, so the door fails
                              // closed for every non-owner admin.
                              paidIssueAllowed: isOwner,
                            ),
                          ),
                        ),
                        onDeliveryPolicy: () async {
                          await showMerchantDeliveryPolicyDialog(
                            context,
                            ref,
                            merchant,
                          );
                          ref.invalidate(adminMerchantsProvider);
                        },
                        onDeleteMerchant: () =>
                            _confirmDeleteMerchant(context, ref, merchant),
                        isOwner: isOwner,
                        onToggleDemo: () =>
                            _toggleDemoMerchant(context, ref, merchant),
                        onPurgeDemo: () =>
                            _confirmPurgeDemoMerchant(context, ref, merchant),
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

  Future<void> _showManageProductsSheet(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> merchant,
  ) async {
    final l10n = AppLocalizations.of(context);
    final pageContext = context;
    final merchantId = merchant['id'] as String;
    final merchantName = merchant['name'] as String? ?? '';
    final adminService = ref.read(adminServiceProvider);

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.6,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${l10n.manageProducts} — $merchantName',
                      style: Theme.of(ctx).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () =>
                        _openProductEditor(pageContext, ref, merchant, null),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(l10n.addProduct),
                  ),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: adminService.getMerchantProducts(merchantId),
                builder: (ctx, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Center(child: AppLoaderCircular());
                  }
                  if (snap.hasError) {
                    return PremiumEmptyState(
                      art: GenieKind.error,
                      icon: Icons.error_outline,
                      title: AppLocalizations.of(ctx).error,
                      message: AppLocalizations.of(ctx).failedToLoad,
                    );
                  }
                  final products = snap.data ?? [];
                  if (products.isEmpty) {
                    return Center(
                      child: PremiumEmptyState(
                        art: GenieKind.merchantInventory,
                        icon: Icons.inventory_2_outlined,
                        title: l10n.noData,
                        message: l10n.noData,
                      ),
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: products.length,
                    itemBuilder: (listCtx, index) {
                      final p = products[index];
                      final available = p['is_available'] == true;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: available
                                ? AppColors.successLight.withValues(alpha: 0.1)
                                : AppColors.warningLight.withValues(alpha: 0.1),
                            child: Icon(
                              Icons.inventory_2_outlined,
                              size: 20,
                              color: available
                                  ? AppColors.successLight
                                  : AppColors.warningLight,
                            ),
                          ),
                          title: Text(p['name'] as String? ?? ''),
                          subtitle: Text(
                            '${p['price'] ?? ''}'
                            '${available ? '' : ' • ${l10n.suspended}'}',
                          ),
                          trailing: IconButton(
                            tooltip: l10n.deleteProduct,
                            icon: const Icon(Icons.delete_outline_rounded),
                            color: Theme.of(listCtx).colorScheme.error,
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(listCtx);
                              final ok = await showDialog<bool>(
                                context: listCtx,
                                builder: (dCtx) => AlertDialog(
                                  title: Text(l10n.deleteProduct),
                                  content: Text(
                                    '${l10n.areYouSureYouWantToDelete} ${p['name']}?',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dCtx, false),
                                      child: Text(l10n.cancel),
                                    ),
                                    FilledButton(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: Theme.of(dCtx)
                                            .colorScheme
                                            .error,
                                      ),
                                      onPressed: () =>
                                          Navigator.pop(dCtx, true),
                                      child: Text(l10n.delete),
                                    ),
                                  ],
                                ),
                              );
                              if (ok != true) return;
                              final done = await adminService.deleteProduct(
                                p['id'] as String,
                              );
                              messenger.showTrackedSnackBar(
                                SnackBar(
                                  content: Text(
                                    done ? l10n.deleted : l10n.deleteSoftFailed,
                                  ),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                              if (ctx.mounted) {
                                Navigator.pop(ctx);
                                unawaited(
                                  _showManageProductsSheet(
                                    context,
                                    ref,
                                    merchant,
                                  ),
                                );
                              }
                            },
                          ),
                          onTap: () =>
                              _openProductEditor(pageContext, ref, merchant, p),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openProductEditor(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> merchant,
    Map<String, dynamic>? product,
  ) async {
    final l10n = AppLocalizations.of(context);
    final merchantId = merchant['id'] as String;
    final adminService = ref.read(adminServiceProvider);

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogCtx) => _ProductEditorDialog(
        product: product,
        merchantId: merchantId,
        l10n: l10n,
      ),
    );
    if (result == null) {
      if (context.mounted) {
        Navigator.pop(context);
        unawaited(_showManageProductsSheet(context, ref, merchant));
      }
      return;
    }

    final done = await adminService.upsertProduct(result);
    if (context.mounted) {
      final messenger = ScaffoldMessenger.of(context);
      messenger.showTrackedSnackBar(
        SnackBar(
          content: Text(done ? l10n.productSaved : l10n.productSaveFailed),
          behavior: SnackBarBehavior.floating,
          backgroundColor: done ? AppColors.successLight : AppColors.errorLight,
        ),
      );
      if (done) {
        Navigator.pop(context);
        unawaited(_showManageProductsSheet(context, ref, merchant));
      }
    }
  }

  Future<void> _toggleDemoMerchant(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> merchant,
  ) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final isDemo = merchant['is_demo'] == true;
    final result = await ref
        .read(adminServiceProvider)
        .setMerchantDemo(merchant['id'] as String, !isDemo);
    ref.invalidate(adminMerchantsProvider);
    messenger.showTrackedSnackBar(
      SnackBar(
        content: Text(
          result['ok'] == true
              ? (isDemo ? l10n.demoShopUnmarked : l10n.demoShopMarked)
              : l10n.error,
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _confirmPurgeDemoMerchant(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> merchant,
  ) async {
    final l10n = AppLocalizations.of(context);
    final merchantName = merchant['name'] as String? ?? '';
    final messenger = ScaffoldMessenger.of(context);
    var typed = '';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('${l10n.purgeDemoShop} — $merchantName'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.purgeDemoShopConfirm),
              const SizedBox(height: 16),
              TextField(
                decoration: InputDecoration(
                  hintText: l10n.purgeDemoShopTypeName,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (v) => setDialogState(() => typed = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
              ),
              onPressed: typed.trim() == merchantName
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: Text(l10n.purgeDemoShop),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;

    final result = await ref
        .read(adminServiceProvider)
        .purgeDemoMerchant(merchant['id'] as String, typed.trim());
    ref.invalidate(adminMerchantsProvider);
    ref.invalidate(adminPendingMerchantsCountProvider);
    messenger.showTrackedSnackBar(
      SnackBar(
        content: Text(
          result['ok'] == true ? l10n.demoShopPurged : l10n.demoShopPurgeFailed,
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _confirmDeleteMerchant(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> merchant,
  ) async {
    final l10n = AppLocalizations.of(context);
    final merchantName = merchant['name'] as String? ?? '';
    final messenger = ScaffoldMessenger.of(context);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${l10n.deleteMerchant} — $merchantName'),
        content: Text(l10n.confirmDeleteMerchant),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final done = await ref
        .read(adminServiceProvider)
        .deleteMerchant(merchant['id'] as String);
    ref.invalidate(adminMerchantsProvider);
    ref.invalidate(adminPendingMerchantsCountProvider);
    messenger.showTrackedSnackBar(
      SnackBar(
        content: Text(done ? l10n.deleted : l10n.deleteFailed),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

class _MerchantTile extends StatelessWidget {
  const _MerchantTile({
    required this.merchant,
    required this.l10n,
    required this.onStatusChanged,
    required this.onManageProducts,
    required this.onCashierLicense,
    required this.onDeliveryPolicy,
    required this.onDeleteMerchant,
    required this.isOwner,
    required this.onToggleDemo,
    required this.onPurgeDemo,
  });

  final Map<String, dynamic> merchant;
  final AppLocalizations l10n;
  final Function(String) onStatusChanged;
  final VoidCallback onManageProducts;
  final VoidCallback onCashierLicense;
  final VoidCallback onDeliveryPolicy;
  final VoidCallback onDeleteMerchant;
  // 726: demo marking and purging are owner-only (server-enforced).
  final bool isOwner;
  final VoidCallback onToggleDemo;
  final VoidCallback onPurgeDemo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = merchant['name'] as String? ?? '';
    final type = merchant['type'] as String? ?? '';
    final status = merchant['status'] as String? ?? 'pending';
    final isVerified = status == 'active' || status == 'verified';
    final isDemo = merchant['is_demo'] == true;

    final statusLabel = switch (status) {
      // The status action writes 'active', the only live state the schema has,
      // so the badge uses the same word the menu entry does.
      'active' => l10n.active,
      'verified' => l10n.verified,
      'suspended' => l10n.suspended,
      'pending' => l10n.pending,
      _ => status,
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: isVerified
              ? AppColors.successLight.withValues(alpha: 0.1)
              : AppColors.warningLight.withValues(alpha: 0.1),
          child: Icon(
            Icons.store_outlined,
            color: isVerified ? AppColors.successLight : AppColors.warningLight,
          ),
        ),
        title: Text(name),
        // Status badge and menu wrap below so the merchant name keeps the
        // full tile width.
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_merchantTypeLabel(l10n, type)),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Wrap(
                spacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (isDemo)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.warningLight.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        l10n.demoShop,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: AppColors.warningLight,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: isVerified
                          ? AppColors.successLight.withValues(alpha: 0.1)
                          : AppColors.warningLight.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      statusLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: isVerified
                            ? AppColors.successLight
                            : AppColors.warningLight,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == '__products') {
                        onManageProducts();
                      } else if (value == '__cashier') {
                        onCashierLicense();
                      } else if (value == '__delivery') {
                        onDeliveryPolicy();
                      } else if (value == '__demo') {
                        onToggleDemo();
                      } else if (value == '__purge') {
                        onPurgeDemo();
                      } else if (value == '__delete') {
                        onDeleteMerchant();
                      } else {
                        onStatusChanged(value);
                      }
                    },
                    itemBuilder: (context) => [
                      if (!isVerified)
                        PopupMenuItem(
                          value: 'active',
                          child: Text(l10n.active),
                        ),
                      if (status != 'suspended')
                        PopupMenuItem(
                          value: 'suspended',
                          child: Text(l10n.suspend),
                        ),
                      if (status != 'pending')
                        PopupMenuItem(
                          value: 'pending',
                          child: Text(l10n.setPending),
                        ),
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: '__products',
                        child: Text(l10n.manageProducts),
                      ),
                      PopupMenuItem(
                        value: '__cashier',
                        child: Text(l10n.cashierLicenseTitle),
                      ),
                      PopupMenuItem(
                        value: '__delivery',
                        child: Text(l10n.merchantDeliveryPolicyTitle),
                      ),
                      if (isOwner)
                        PopupMenuItem(
                          value: '__demo',
                          child: Text(
                            isDemo ? l10n.unmarkDemoShop : l10n.markDemoShop,
                          ),
                        ),
                      if (isOwner && isDemo)
                        PopupMenuItem(
                          value: '__purge',
                          child: Text(
                            l10n.purgeDemoShop,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      PopupMenuItem(
                        value: '__delete',
                        child: Text(
                          l10n.deleteMerchant,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        onTap: () => _showMerchantDetailsSheet(
          context,
          merchant,
          l10n,
          isVerified,
          status,
          statusLabel,
          onManageProducts,
          onStatusChanged,
          onDeleteMerchant,
        ),
      ),
    );
  }

  void _showMerchantDetailsSheet(
    BuildContext context,
    Map<String, dynamic> merchant,
    AppLocalizations l10n,
    bool isVerified,
    String status,
    String statusLabel,
    VoidCallback onManageProducts,
    Function(String) onStatusChanged,
    VoidCallback onDeleteMerchant,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final name = merchant['name'] as String? ?? '';
    final type = merchant['type'] as String? ?? '';
    final address = merchant['address'] as String? ?? '';
    final phone = merchant['phone'] as String? ?? '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: isVerified
                        ? AppColors.successLight.withValues(alpha: 0.15)
                        : AppColors.warningLight.withValues(alpha: 0.15),
                    child: Icon(
                      Icons.storefront_rounded,
                      color: isVerified
                          ? AppColors.successLight
                          : AppColors.warningLight,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _merchantTypeLabel(l10n, type),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: isVerified
                          ? AppColors.successLight.withValues(alpha: 0.15)
                          : AppColors.warningLight.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      statusLabel,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: isVerified
                            ? AppColors.successLight
                            : AppColors.warningLight,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              if (address.isNotEmpty || phone.isNotEmpty) ...[
                const SizedBox(height: 16),
                Card(
                  elevation: 0,
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: cs.outlineVariant.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        if (address.isNotEmpty)
                          Row(
                            children: [
                              Icon(
                                Icons.location_on_outlined,
                                size: 18,
                                color: cs.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  address,
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        if (address.isNotEmpty && phone.isNotEmpty)
                          const Divider(height: 16),
                        if (phone.isNotEmpty)
                          Row(
                            children: [
                              Icon(
                                Icons.phone_outlined,
                                size: 18,
                                color: cs.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  phone,
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Text(
                l10n.adminQuickActions,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                ),
                icon: const Icon(Icons.inventory_2_outlined, size: 20),
                label: Text(l10n.manageProducts),
                onPressed: () {
                  Navigator.pop(ctx);
                  onManageProducts();
                },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.receipt_long_rounded, size: 18),
                      label: Text(l10n.orders),
                      onPressed: () {
                        Navigator.pop(ctx);
                        context.push('/admin/orders');
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.rate_review_outlined, size: 18),
                      label: Text(l10n.reviews),
                      onPressed: () {
                        Navigator.pop(ctx);
                        context.push('/admin/reviews-moderation');
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  if (!isVerified)
                    Expanded(
                      child: TextButton.icon(
                        icon: const Icon(
                          Icons.verified_rounded,
                          size: 18,
                          color: Colors.green,
                        ),
                        label: Text(
                          l10n.active,
                          style: const TextStyle(color: Colors.green),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          onStatusChanged('active');
                        },
                      ),
                    ),
                  if (status != 'suspended')
                    Expanded(
                      child: TextButton.icon(
                        icon: const Icon(
                          Icons.block_rounded,
                          size: 18,
                          color: Colors.orange,
                        ),
                        label: Text(
                          l10n.suspend,
                          style: const TextStyle(color: Colors.orange),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          onStatusChanged('suspended');
                        },
                      ),
                    ),
                  Expanded(
                    child: TextButton.icon(
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        size: 18,
                        color: cs.error,
                      ),
                      label: Text(
                        l10n.delete,
                        style: TextStyle(color: cs.error),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        onDeleteMerchant();
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductEditorDialog extends StatefulWidget {
  const _ProductEditorDialog({
    required this.product,
    required this.merchantId,
    required this.l10n,
  });

  final Map<String, dynamic>? product;
  final String merchantId;
  final AppLocalizations l10n;

  @override
  State<_ProductEditorDialog> createState() => _ProductEditorDialogState();
}

class _ProductEditorDialogState extends State<_ProductEditorDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _priceController;
  late final TextEditingController _compareController;
  late final TextEditingController _categoryController;
  late final TextEditingController _stockController;
  late final TextEditingController _imageController;
  late final TextEditingController _descriptionController;
  late bool _isAvailable;

  bool get _isEditing => widget.product != null;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    _nameController = TextEditingController(text: p?['name'] as String? ?? '');
    final price = p?['price'];
    _priceController = TextEditingController(
      text: price == null ? '' : price.toString(),
    );
    final compare = p?['compare_at_price'];
    _compareController = TextEditingController(
      text: compare == null ? '' : compare.toString(),
    );
    _categoryController = TextEditingController(
      text: p?['category'] as String? ?? '',
    );
    _stockController = TextEditingController(
      text: (p?['stock_quantity'] ?? 0).toString(),
    );
    _imageController = TextEditingController(
      text: p?['image_url'] as String? ?? '',
    );
    _descriptionController = TextEditingController(
      text: p?['description'] as String? ?? '',
    );
    _isAvailable = p?['is_available'] == true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    _compareController.dispose();
    _categoryController.dispose();
    _stockController.dispose();
    _imageController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _save() {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;

    final price = double.tryParse(_priceController.text.trim()) ?? 0;
    final compare = double.tryParse(_compareController.text.trim());
    final stock = int.tryParse(_stockController.text.trim()) ?? 0;

    Navigator.of(context).pop({
      if (widget.product != null) 'id': widget.product!['id'],
      'merchant_id': widget.merchantId,
      'name': name,
      'description': _descriptionController.text.trim().isEmpty
          ? null
          : _descriptionController.text.trim(),
      'price': price,
      'compare_at_price': compare,
      'category': _categoryController.text.trim().isEmpty
          ? null
          : _categoryController.text.trim(),
      'image_url': _imageController.text.trim().isEmpty
          ? null
          : _imageController.text.trim(),
      'is_available': _isAvailable,
      'stock_quantity': stock,
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    return AlertDialog(
      title: Text(_isEditing ? l10n.editProduct : l10n.addProduct),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameController,
              decoration: InputDecoration(
                labelText: l10n.productName,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _priceController,
              decoration: InputDecoration(
                labelText: l10n.productPrice,
                border: const OutlineInputBorder(),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _compareController,
              decoration: InputDecoration(
                labelText: l10n.comparePrice,
                border: const OutlineInputBorder(),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _categoryController,
              decoration: InputDecoration(
                labelText: l10n.productCategory,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _stockController,
              decoration: InputDecoration(
                labelText: l10n.productStock,
                border: const OutlineInputBorder(),
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _imageController,
              decoration: InputDecoration(
                labelText: l10n.productImageUrl,
                border: const OutlineInputBorder(),
              ),
              keyboardType: TextInputType.url,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descriptionController,
              decoration: InputDecoration(
                labelText: l10n.productDescription,
                border: const OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.productAvailable),
              secondary: Icon(
                _isAvailable
                    ? Icons.visibility_rounded
                    : Icons.visibility_off_rounded,
              ),
              value: _isAvailable,
              onChanged: (value) => setState(() => _isAvailable = value),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(onPressed: _save, child: Text(l10n.saveProduct)),
      ],
    );
  }
}

String _merchantTypeLabel(AppLocalizations l10n, String type) {
  switch (type) {
    case 'restaurant':
      return l10n.restaurant;
    case 'grocery':
      return l10n.grocery;
    case 'market':
      return l10n.market;
    case 'bakery':
      return l10n.bakery;
    case 'cafe':
      return l10n.cafe;
    default:
      return type;
  }
}

/// The five refusals `admin_set_merchant_status` can raise, each with the
/// sentence the admin needs. A generic "try again" here is worse than nothing:
/// three of the five cannot be fixed by trying again.
String _refusalText(AppLocalizations l10n, MerchantStatusRefusal refusal) {
  switch (refusal) {
    case MerchantStatusRefusal.signedOut:
      return l10n.merchantStatusSignedOut;
    case MerchantStatusRefusal.sessionNotAllowed:
      return l10n.merchantStatusSessionNotAllowed;
    case MerchantStatusRefusal.notAuthorized:
      return l10n.merchantStatusNotAuthorized;
    case MerchantStatusRefusal.merchantNotFound:
      return l10n.merchantStatusNotFound;
    case MerchantStatusRefusal.outsideRegion:
      return l10n.merchantStatusOutsideRegion;
    case MerchantStatusRefusal.invalidStatus:
      return l10n.merchantStatusInvalid;
    case MerchantStatusRefusal.unknown:
      return l10n.somethingWentWrong;
  }
}
