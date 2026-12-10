import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/gen/assets.gen.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/shared/widgets/edge_fade.dart';

/// Filter value for the In progress card and tab: every status except
/// delivered and cancelled, the same definition AdminOrderCounts.active uses.
const kAdminOrdersActive = 'active';

class AdminOrdersPage extends ConsumerStatefulWidget {
  const AdminOrdersPage({super.key});

  @override
  ConsumerState<AdminOrdersPage> createState() => _AdminOrdersPageState();
}

class _AdminOrdersPageState extends ConsumerState<AdminOrdersPage> {
  String? _status;
  // Page size, not a fixed cap: grows by 50 on every load-more tap and the
  // repository ranges [0, limit) server-side (F6).
  int _limit = 50;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final search = ref.watch(adminOrdersSearchProvider);
    final query = AdminOrdersQuery(
      search: search.trim().isEmpty ? null : search.trim(),
      status: _status,
      limit: _limit,
    );
    final ordersAsync = ref.watch(adminOrdersProvider(query));
    final canManage =
        ref.watch(adminCanProvider('ORDER_MANAGE')).value ?? false;
    final canCancel =
        ref.watch(adminCanProvider('ORDER_CANCEL')).value ?? false;

    return Scaffold(
      appBar: AppBar(
        leading: MediaQuery.sizeOf(context).width < 1100
            ? const AdminMenuButton()
            : null,
        title: Text(l10n.orderManagement),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.invalidate(adminOrdersProvider(query));
              ref.invalidate(adminOrderCountsProvider);
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              0,
            ),
            child: _OrderCountCards(
              counts: ref.watch(adminOrderCountsProvider),
              selected: _status,
              onSelect: (v) => setState(() => _status = v),
              l10n: l10n,
              onRetry: () => ref.invalidate(adminOrderCountsProvider),
            ),
          ),
          SizedBox(
            height: 112 + 32 * (_textScale(context) - 1),
            child: EdgeFade(
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                children: [
                  _OrderQuickAction(
                    icon: Icons.delivery_dining_rounded,
                    label: l10n.adminDeliveries,
                    color: AppColors.warningLight,
                    onTap: () => context.push('/admin/deliveries'),
                  ),
                  _OrderQuickAction(
                    icon: Icons.local_shipping_rounded,
                    label: l10n.adminDrivers,
                    color: AppColors.brandBlue,
                    onTap: () => context.push('/admin/drivers'),
                  ),

                  _OrderQuickAction(
                    icon: Icons.chat_bubble_rounded,
                    label: l10n.supportChat,
                    color: AppColors.successLight,
                    onTap: () => context.push('/admin/support-chat'),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: l10n.searchOrders,
                      prefixIcon: const Icon(Icons.search),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusFull,
                        ),
                        borderSide: const BorderSide(
                          color: AppColors.brandLavender,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusFull,
                        ),
                        borderSide: const BorderSide(
                          color: AppColors.brandLavender,
                        ),
                      ),
                    ),
                    onChanged: (value) {
                      ref
                          .read(adminOrdersSearchProvider.notifier)
                          .update(value);
                    },
                  ),
                ),
                const SizedBox(width: 8),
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
                            for (final e in <(String, String)>[
                              ('confirmed', l10n.confirmed),
                              ('preparing', l10n.preparing),
                              ('ready', l10n.ready),
                            ])
                              ListTile(
                                leading: const Icon(
                                  Icons.hourglass_top_rounded,
                                ),
                                title: Text(e.$2),
                                trailing: _status == e.$1
                                    ? const Icon(Icons.check_rounded)
                                    : null,
                                onTap: () {
                                  setState(() {
                                    _status = e.$1;
                                    _limit = 50;
                                  });
                                  Navigator.pop(ctx);
                                },
                              ),
                            ListTile(
                              leading: const Icon(
                                Icons.local_shipping_outlined,
                              ),
                              title: Text(l10n.inTransit),
                              trailing: _status == 'delivering'
                                  ? const Icon(Icons.check_rounded)
                                  : null,
                              onTap: () {
                                setState(() => _status = 'delivering');
                                Navigator.pop(ctx);
                              },
                            ),
                            ListTile(
                              leading: const Icon(Icons.check_circle_outline),
                              title: Text(l10n.delivered),
                              trailing: _status == 'delivered'
                                  ? const Icon(Icons.check_rounded)
                                  : null,
                              onTap: () {
                                setState(() => _status = 'delivered');
                                Navigator.pop(ctx);
                              },
                            ),
                            ListTile(
                              leading: const Icon(Icons.cancel_outlined),
                              title: Text(l10n.cancelled),
                              trailing: _status == 'cancelled'
                                  ? const Icon(Icons.check_rounded)
                                  : null,
                              onTap: () {
                                setState(() => _status = 'cancelled');
                                Navigator.pop(ctx);
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          SizedBox(
            height: 44,
            child: EdgeFade(
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.xs,
                ),
                children: [
                  for (final e in <(String?, String)>[
                    (null, l10n.all),
                    (kAdminOrdersActive, l10n.inProgress),
                    ('pending', l10n.pending),
                    ('confirmed', l10n.confirmed),
                    ('preparing', l10n.preparing),
                    ('ready', l10n.ready),
                    ('delivering', l10n.inTransit),
                    ('delivered', l10n.delivered),
                    ('cancelled', l10n.cancelled),
                  ])
                    _OrderStatusChip(
                      label: e.$2,
                      selected: _status == e.$1,
                      onTap: () => setState(() {
                        _status = e.$1;
                        _limit = 50;
                      }),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Expanded(
            child: ordersAsync.when(
              loading: () => const Center(child: AppLoaderCircular()),
              error: (e, _) => Center(
                child: PremiumEmptyState(
                  art: GenieKind.error,
                  icon: Icons.error_outline_rounded,
                  title: l10n.error,
                  message: l10n.errorLoading,
                  actionLabel: l10n.retry,
                  onAction: () => ref.invalidate(adminOrdersProvider(query)),
                ),
              ),
              data: (orders) {
                if (orders.isEmpty) {
                  return PremiumEmptyState(
                    art: GenieKind.scooter,
                    icon: Icons.receipt_long_rounded,
                    title: l10n.noOrdersFound,
                    message: l10n.noOrdersFound,
                  );
                }
                // A full page means there may be more orders server-side;
                // a short page means this is all of them.
                final hasMore = orders.length >= _limit;
                return Column(
                  children: [
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: orders.length,
                        itemBuilder: (context, index) {
                          final order = orders[index];
                          return AnimatedFadeIn(
                            delay: Duration(milliseconds: index * 50),
                            child: _OrderTile(
                              order: order,
                              l10n: l10n,
                              canManage: canManage,
                              canCancel: canCancel,
                              onStatusChanged: (status) async {
                                // Cancelling refunds and releases stock: confirm first.
                                if (status == 'cancelled' &&
                                    !await showAdminCancelOrderDialog(
                                      context,
                                      l10n,
                                    )) {
                                  return;
                                }
                                if (!context.mounted) return;
                                final adminService = ref.read(
                                  adminServiceProvider,
                                );
                                final res = await adminService
                                    .updateOrderStatus(
                                      order['id'] as String,
                                      status,
                                    );
                                // Refresh either way: a failure can mean the order
                                // changed under us.
                                ref.invalidate(adminOrdersProvider(query));
                                ref.invalidate(adminOrderCountsProvider);
                                if (!context.mounted) return;
                                context.showAppSnackBar(
                                  res.ok
                                      ? l10n.adminOrderStatusUpdated
                                      : adminOrderStatusMessage(res.code, l10n),
                                  isError: !res.ok,
                                );
                              },
                            ),
                          );
                        },
                      ),
                    ),
                    if (hasMore)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        child: FilledButton.tonalIcon(
                          onPressed: () => setState(() => _limit += 50),
                          icon: const Icon(Icons.expand_more_rounded),
                          label: Text(l10n.loadMore),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderTile extends StatelessWidget {
  const _OrderTile({
    required this.order,
    required this.l10n,
    required this.onStatusChanged,
    required this.canManage,
    required this.canCancel,
  });

  final Map<String, dynamic> order;
  final AppLocalizations l10n;
  final Function(String) onStatusChanged;
  final bool canManage;
  final bool canCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final orderId = order['id'] as String? ?? '';
    final totalAmount = (order['total_amount'] as num?)?.toDouble() ?? 0;
    final status = order['status'] as String? ?? 'pending';
    final users = order['users'] as Map<String, dynamic>?;
    final merchants = order['merchants'] as Map<String, dynamic>?;
    final customerName = users?['full_name'] as String? ?? '';
    final merchantName =
        merchants?['name'] as String? ??
        (order['merchant_id'] == null ? l10n.merchantRemoved : '');

    final statusColor = adminOrderStatusColor(
      status,
      Theme.of(context).colorScheme,
    );

    final statusLabel = adminOrderStatusLabel(status, l10n);
    final actions = adminOrderActions(
      status,
      hasDriver: order['driver_id'] != null,
      canManage: canManage,
      canCancel: canCancel,
    );

    // Stacked card: id + amount share the header (amount scales down),
    // customer/merchant get the full width, status on its own chip.
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: Colors.white,
      elevation: 0,
      shadowColor: AppColors.shadowBrand,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        side: const BorderSide(color: AppColors.brandLavender),
      ),
      child: InkWell(
        onTap: () => _showOrderDetailsSheet(
          context,
          order,
          l10n,
          onStatusChanged,
          canManage: canManage,
          canCancel: canCancel,
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: statusColor.withValues(alpha: 0.1),
                    child: Icon(
                      Icons.receipt_outlined,
                      color: statusColor,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      orderId.length > 8 ? orderId.substring(0, 8) : orderId,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${l10n.currencySymbol} ${totalAmount.toStringAsFixed(2)}',
                        maxLines: 1,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                  if (actions.isNotEmpty)
                    PopupMenuButton<String>(
                      onSelected: (value) => onStatusChanged(value),
                      itemBuilder: (context) => [
                        if (actions.contains('delivering'))
                          PopupMenuItem(
                            value: 'delivering',
                            child: Text(l10n.markDelivering),
                          ),
                        if (actions.contains('cancelled'))
                          PopupMenuItem(
                            value: 'cancelled',
                            child: Text(
                              l10n.cancelOrder,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        customerName,
                        merchantName,
                      ].where((p) => p.isNotEmpty).join(' • '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      statusLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.bold,
                      ),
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

  void _showOrderDetailsSheet(
    BuildContext context,
    Map<String, dynamic> order,
    AppLocalizations l10n,
    Function(String) onStatusChanged, {
    required bool canManage,
    required bool canCancel,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final orderId = order['id'] as String? ?? '';
    final totalAmount = (order['total_amount'] as num?)?.toDouble() ?? 0;
    final status = order['status'] as String? ?? 'pending';
    final createdAt = order['created_at'] as String? ?? '';
    final users = order['users'] as Map<String, dynamic>?;
    final merchants = order['merchants'] as Map<String, dynamic>?;
    final customerName = users?['full_name'] as String? ?? '';
    final customerEmail = users?['email'] as String? ?? '';
    final merchantName =
        merchants?['name'] as String? ??
        (order['merchant_id'] == null ? l10n.merchantRemoved : '');

    final statusColor = adminOrderStatusColor(
      status,
      Theme.of(context).colorScheme,
    );

    final statusLabel = adminOrderStatusLabel(status, l10n);
    final actions = adminOrderActions(
      status,
      hasDriver: order['driver_id'] != null,
      canManage: canManage,
      canCancel: canCancel,
    );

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
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      Icons.receipt_long_rounded,
                      color: statusColor,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                orderId,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              tooltip: l10n.copyCode,
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: orderId));
                                ScaffoldMessenger.of(context)
                                    .showTrackedSnackBar(
                                      SnackBar(
                                        content: Text(l10n.copiedToClipboard),
                                      ),
                                    );
                              },
                            ),
                          ],
                        ),
                        if (createdAt.isNotEmpty)
                          Text(
                            createdAt.split('.').first.replaceFirst('T', ' '),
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
                      color: statusColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      statusLabel,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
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
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.person_rounded,
                            size: 20,
                            color: cs.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  customerName.isNotEmpty
                                      ? customerName
                                      : l10n.customer,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (customerEmail.isNotEmpty)
                                  Text(
                                    customerEmail,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 20),
                      Row(
                        children: [
                          const Icon(
                            Icons.storefront_rounded,
                            size: 20,
                            color: AppColors.brandPurple,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              merchantName.isNotEmpty
                                  ? merchantName
                                  : l10n.merchant,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            l10n.total,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${l10n.currencySymbol} ${totalAmount.toStringAsFixed(2)}',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: cs.primary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  l10n.status,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (actions.contains('delivering'))
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(
                            Icons.local_shipping_outlined,
                            size: 18,
                          ),
                          label: Text(l10n.markDelivering),
                          onPressed: () {
                            Navigator.pop(ctx);
                            onStatusChanged('delivering');
                          },
                        ),
                      ),
                  ],
                ),
                if (actions.contains('cancelled')) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: TextButton.icon(
                      icon: Icon(
                        Icons.cancel_outlined,
                        size: 18,
                        color: cs.error,
                      ),
                      label: Text(
                        l10n.cancelOrder,
                        style: TextStyle(color: cs.error),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        onStatusChanged('cancelled');
                      },
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OrderQuickAction extends StatelessWidget {
  const _OrderQuickAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 96,
          margin: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
            border: Border.all(color: AppColors.brandLavender),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Color.lerp(color, Colors.black, 0.25)!,
                      Color.lerp(color, Colors.black, 0.1)!,
                    ],
                    begin: AlignmentDirectional.topStart,
                    end: AlignmentDirectional.bottomEnd,
                  ),
                  borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                ),
                child: Icon(icon, size: 20, color: Colors.white),
              ),
              const SizedBox(height: AppSpacing.xs),
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: t.labelSmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

double _textScale(BuildContext context) {
  final k = MediaQuery.textScalerOf(context).scale(14) / 14;
  return k < 1 ? 1 : k;
}

class _OrderStatusChip extends StatefulWidget {
  const _OrderStatusChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_OrderStatusChip> createState() => _OrderStatusChipState();
}

class _OrderStatusChipState extends State<_OrderStatusChip> {
  @override
  void didUpdateWidget(_OrderStatusChip old) {
    super.didUpdateWidget(old);
    if (widget.selected && !old.selected) _reveal();
  }

  @override
  void initState() {
    super.initState();
    if (widget.selected) _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 200),
        alignment: 0.5,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.label;
    final selected = widget.selected;
    final onTap = widget.onTap;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          margin: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
          decoration: BoxDecoration(
            color: selected ? AppColors.brandPurple : Colors.white,
            borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
            border: Border.all(
              color: selected ? AppColors.brandPurple : AppColors.brandLavender,
            ),
          ),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: selected ? Colors.white : AppColors.textPrimary,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// Color for an order status. Covers every value orders_status_check allows.
@visibleForTesting
Color adminOrderStatusColor(String status, ColorScheme cs) => switch (status) {
  'delivered' => AppColors.successLight,
  'confirmed' || 'preparing' || 'ready' || 'delivering' => AppColors.infoLight,
  'pending' => AppColors.warningLight,
  'cancelled' => AppColors.errorLight,
  _ => cs.onSurfaceVariant,
};

/// Localized label for an order status (never the raw DB value for the
/// seven allowed statuses).
@visibleForTesting
String adminOrderStatusLabel(String status, AppLocalizations l10n) =>
    switch (status) {
      'pending' => l10n.pending,
      'confirmed' => l10n.confirmed,
      'preparing' => l10n.preparing,
      'ready' => l10n.ready,
      'delivering' => l10n.delivering,
      'delivered' => l10n.delivered,
      'cancelled' => l10n.cancelled,
      _ => status,
    };

/// Status changes an admin may make from the order menu. Terminal orders
/// (delivered, cancelled) offer none; "delivering" only from ready with an
/// assigned driver and ORDER_MANAGE; "cancelled" needs ORDER_CANCEL (the RPCs
/// enforce both, this only hides what would be refused).
@visibleForTesting
List<String> adminOrderActions(
  String status, {
  required bool hasDriver,
  required bool canManage,
  required bool canCancel,
}) {
  if (status == 'delivered' || status == 'cancelled') return const [];
  return [
    if (status == 'ready' && hasDriver && canManage) 'delivering',
    if (canCancel) 'cancelled',
  ];
}

/// Total / in progress / cancelled from the real per-status counts (502).
/// While loading or on error the cards show a dash, never a made-up zero.
class _OrderCountCards extends StatelessWidget {
  const _OrderCountCards({
    required this.counts,
    required this.selected,
    required this.onSelect,
    required this.l10n,
    required this.onRetry,
  });

  final String? selected;
  final ValueChanged<String?> onSelect;

  final AsyncValue<AdminOrderCounts> counts;
  final AppLocalizations l10n;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = counts.value;
    String v(int? n) => n == null ? '\u2014' : '$n';
    Widget card(String value, String label, Color color, String? filter) =>
        Expanded(
          child: Semantics(
            button: true,
            selected: selected == filter,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
              onTap: () => onSelect(filter),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.md,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
                  border: Border.all(
                    color: selected == filter ? color : AppColors.brandLavender,
                    width: selected == filter ? 2 : 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        value,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              color: color,
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                    ),
                    Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (c != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text(
              l10n.adminOrdersToday(c.today),
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: AppColors.textMuted),
            ),
          ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              card(v(c?.total), l10n.totalOrders, AppColors.textPrimary, null),
              const SizedBox(width: AppSpacing.sm),
              card(
                v(c?.active),
                l10n.inProgress,
                AppColors.warningLight,
                kAdminOrdersActive,
              ),
              const SizedBox(width: AppSpacing.sm),
              card(
                v(c?.cancelled),
                l10n.cancelled,
                AppColors.errorLight,
                'cancelled',
              ),
            ],
          ),
        ),
        if (counts.hasError)
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: Text('${l10n.errorLoading} \u00B7 ${l10n.retry}'),
          ),
      ],
    );
  }
}

/// Localized text for an update_order_status / cancel_order result code.
/// Never shows the raw code.
@visibleForTesting
String adminOrderStatusMessage(String code, AppLocalizations l10n) =>
    switch (code) {
      'UNAUTHENTICATED' => l10n.adminOrderMsgUnauthenticated,
      'NOT_FOUND' => l10n.adminOrderMsgNotFound,
      'FORBIDDEN' => l10n.adminOrderMsgForbidden,
      'INVALID_STATUS' => l10n.adminOrderMsgInvalidStatus,
      'TERMINAL_STATE' => l10n.adminOrderMsgTerminal,
      'USE_COMPLETION_FLOW' => l10n.adminOrderMsgCompletionFlow,
      'INVALID_TRANSITION' => l10n.adminOrderMsgInvalidTransition,
      'DRIVER_REQUIRED' => l10n.adminOrderMsgDriverRequired,
      'USE_ASSIGNED_DELIVERY_FLOW' => l10n.adminOrderMsgAssignedFlow,
      'NOT_CANCELLABLE' => l10n.adminOrderMsgNotCancellable,
      'OUT_FOR_DELIVERY' => l10n.adminOrderMsgOutForDelivery,
      _ => l10n.somethingWentWrong,
    };

/// Confirm before an admin cancel: it refunds a paid order and releases
/// stock, and cannot be undone. Returns true only on an explicit confirm.
@visibleForTesting
Future<bool> showAdminCancelOrderDialog(
  BuildContext context,
  AppLocalizations l10n,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: ClipRRect(
        borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        child: Image(
          image: Assets.egypt.delwaqtyLogoMark.provider(),
          width: 52,
          height: 52,
          fit: BoxFit.contain,
        ),
      ),
      title: Text(
        l10n.adminOrderCancelConfirmTitle,
        textAlign: TextAlign.center,
      ),
      content: Text(
        l10n.adminOrderCancelConfirmBody,
        textAlign: TextAlign.center,
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l10n.adminOrderKeepOrder),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(ctx).colorScheme.error,
            foregroundColor: Theme.of(ctx).colorScheme.onError,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(l10n.cancelOrder),
        ),
      ],
    ),
  );
  return ok ?? false;
}
