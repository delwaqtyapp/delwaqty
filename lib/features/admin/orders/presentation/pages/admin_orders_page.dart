import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/admin/orders/domain/entities/admin_order.dart';
import 'package:delwaqty/features/admin/orders/presentation/admin_orders_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The admin order list: an order an admin could not open before this work
/// (workstream E, migration 813). Status, date range and search filters, with
/// paging over what the caller's region scope allows - the RPC is SECURITY
/// INVOKER, so the rows here are exactly the rows RLS lets this admin see.
class AdminOrdersPage extends ConsumerStatefulWidget {
  const AdminOrdersPage({super.key});

  @override
  ConsumerState<AdminOrdersPage> createState() => _AdminOrdersPageState();
}

class _AdminOrdersPageState extends ConsumerState<AdminOrdersPage> {
  final TextEditingController _searchController = TextEditingController();

  static const List<String> _statuses = <String>[
    'pending',
    'confirmed',
    'preparing',
    'ready',
    'delivering',
    'delivered',
    'cancelled',
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final filters = ref.watch(adminOrderFiltersProvider);
    final notifier = ref.read(adminOrderFiltersProvider.notifier);
    final orders = ref.watch(adminOrdersProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.adminOrdersTitle),
        actions: <Widget>[
          IconButton(
            tooltip: l10n.adminOrdersRefresh,
            onPressed: () => ref.invalidate(adminOrdersProvider),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: l10n.adminOrdersSearchHint,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onSubmitted: notifier.setSearch,
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(l10n.adminOrdersFilterAll),
                    selected: filters.status == null,
                    onSelected: (_) => notifier.setStatus(null),
                  ),
                ),
                for (final status in _statuses)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(_statusLabel(status, l10n)),
                      selected: filters.status == status,
                      onSelected: (_) => notifier.setStatus(status),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: orders.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object error, StackTrace _) => _ErrorBody(
                message: appErrorMessage(l10n, error),
                onRetry: () => ref.invalidate(adminOrdersProvider),
              ),
              data: (AdminOrderPage page) {
                if (page.rows.isEmpty) {
                  return Center(child: Text(l10n.adminOrdersEmpty));
                }
                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(adminOrdersProvider),
                  child: ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: page.rows.length,
                    itemBuilder: (BuildContext context, int index) {
                      final order = page.rows[index];
                      return _OrderCard(
                        order: order,
                        onTap: () => context.push('/admin/orders/${order.id}'),
                      );
                    },
                  ),
                );
              },
            ),
          ),
          _PagerBar(
            filters: filters,
            onNext: notifier.nextPage,
            onPrevious: notifier.previousPage,
            total: orders.asData?.value.total,
            shown: orders.asData?.value.rows.length,
          ),
        ],
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order, required this.onTap});

  final AdminOrderSummary order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: onTap,
        title: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                order.merchantName ?? order.merchantId ?? order.id,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              order.totalAmount == null
                  ? ''
                  : '${order.totalAmount!.toStringAsFixed(2)} ${l10n.adminOrdersCurrency}',
              style: theme.textTheme.titleSmall,
            ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const SizedBox(height: 4),
            Text(
              '${_statusLabel(order.status, l10n)} · '
              '${order.paymentStatus ?? '-'} · '
              '${order.createdAt?.toLocal() ?? '-'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (order.hasDelivery)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '${l10n.adminOrdersDelivery}: '
                  '${order.rideStatus ?? '-'}'
                  '${order.driverId == null ? '' : ' · ${l10n.adminOrdersAssigned}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
        trailing: const Icon(Icons.chevron_left_rounded),
      ),
    );
  }
}

class _PagerBar extends StatelessWidget {
  const _PagerBar({
    required this.filters,
    required this.onNext,
    required this.onPrevious,
    required this.total,
    required this.shown,
  });

  final AdminOrderFilters filters;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final int? total;
  final int? shown;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final int resolvedTotal = total ?? 0;
    final int resolvedShown = shown ?? 0;
    final bool canGoBack = filters.offset > 0;
    final bool canGoForward = filters.offset + resolvedShown < resolvedTotal;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: <Widget>[
            IconButton(
              tooltip: l10n.adminOrdersPreviousPage,
              onPressed: canGoBack ? onPrevious : null,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
            Expanded(
              child: Text(
                l10n.adminOrdersPageSummary(resolvedShown, resolvedTotal),
                textAlign: TextAlign.center,
              ),
            ),
            IconButton(
              tooltip: l10n.adminOrdersNextPage,
              onPressed: canGoForward ? onNext : null,
              icon: const Icon(Icons.chevron_left_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBody extends StatelessWidget {
  const _ErrorBody({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.error_outline_rounded, size: 40),
            const SizedBox(height: 8),
            Text(l10n.adminOrdersLoadFailed, textAlign: TextAlign.center),
            const SizedBox(height: 4),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: onRetry,
              child: Text(l10n.adminOrdersRetry),
            ),
          ],
        ),
      ),
    );
  }
}

String _statusLabel(String status, AppLocalizations l10n) {
  switch (status) {
    case 'pending':
      return l10n.adminOrdersStatusPending;
    case 'confirmed':
      return l10n.adminOrdersStatusConfirmed;
    case 'preparing':
      return l10n.adminOrdersStatusPreparing;
    case 'ready':
      return l10n.adminOrdersStatusReady;
    case 'delivering':
      return l10n.adminOrdersStatusDelivering;
    case 'delivered':
      return l10n.adminOrdersStatusDelivered;
    case 'cancelled':
      return l10n.adminOrdersStatusCancelled;
    default:
      return status;
  }
}
