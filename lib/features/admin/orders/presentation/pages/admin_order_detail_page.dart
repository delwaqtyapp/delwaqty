import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/admin/orders/data/admin_orders_api.dart';
import 'package:delwaqty/features/admin/orders/domain/entities/admin_order.dart';
import 'package:delwaqty/features/admin/orders/presentation/admin_orders_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// One order, its delivery, its offers and its audit trail, with the two admin
/// recovery actions: force-cancel and reassign (workstream E, migration 813).
class AdminOrderDetailPage extends ConsumerWidget {
  const AdminOrderDetailPage({required this.orderId, super.key});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final detail = ref.watch(adminOrderDetailProvider(orderId));

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.adminOrderDetailTitle),
        actions: <Widget>[
          IconButton(
            tooltip: l10n.adminOrdersRefresh,
            onPressed: () => ref.invalidate(adminOrderDetailProvider(orderId)),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              '${l10n.adminOrdersLoadFailed}\n${appErrorMessage(l10n, error)}',
            ),
          ),
        ),
        data: (AdminOrderDetail? value) {
          if (value == null) {
            return Center(child: Text(l10n.adminOrderNotFound));
          }
          return _DetailBody(detail: value);
        },
      ),
    );
  }
}

class _DetailBody extends ConsumerWidget {
  const _DetailBody({required this.detail});

  final AdminOrderDetail detail;

  bool get _canCancel =>
      detail.status != 'delivered' && detail.status != 'cancelled';

  bool get _canReassign {
    final rideStatus = detail.rideStatus;
    if (detail.rideId == null || rideStatus == null) return false;
    return rideStatus != 'completed' && rideStatus != 'cancelled';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final order = detail.order;
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Text(
          order['merchant_name'] as String? ?? detail.id,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        _Field(label: l10n.adminOrdersFieldStatus, value: detail.status),
        _Field(
          label: l10n.adminOrdersFieldPayment,
          value: (order['payment_status'] as String?) ?? '-',
        ),
        _Field(
          label: l10n.adminOrdersFieldTotal,
          value: order['total_amount']?.toString() ?? '-',
        ),
        _Field(
          label: l10n.adminOrdersFieldAddress,
          value: (order['delivery_address'] as String?) ?? '-',
        ),
        _Field(
          label: l10n.adminOrdersFieldCreated,
          value: (order['created_at'] as String?) ?? '-',
        ),
        if (detail.rideId != null) ...<Widget>[
          const Divider(height: 28),
          Text(l10n.adminOrdersDelivery, style: theme.textTheme.titleSmall),
          _Field(
            label: l10n.adminOrdersFieldRideStatus,
            value: detail.rideStatus ?? '-',
          ),
          _Field(
            label: l10n.adminOrdersFieldCaptain,
            value: detail.rideDriverName ?? '-',
          ),
        ],
        const Divider(height: 28),
        Text(l10n.adminOrderOffersTitle, style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        if (detail.offers.isEmpty)
          Text(l10n.adminOrderOffersEmpty)
        else
          for (final offer in detail.offers)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.person_pin_circle_outlined),
              title: Text(offer.captainName ?? offer.driverId),
              subtitle: Text(
                '${offer.status} · ${offer.offeredAt?.toLocal() ?? '-'}',
              ),
            ),
        const Divider(height: 28),
        Text(l10n.adminOrderAuditTitle, style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        if (detail.audit.isEmpty)
          Text(l10n.adminOrderAuditEmpty)
        else
          for (final entry in detail.audit)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.history_rounded),
              title: Text(entry.action),
              subtitle: Text(
                '${entry.createdAt?.toLocal() ?? '-'}'
                '${entry.reason == null ? '' : ' · ${entry.reason}'}',
              ),
            ),
        const SizedBox(height: 20),
        if (_canCancel)
          FilledButton.tonalIcon(
            onPressed: () => _confirmForceCancel(context, ref),
            icon: const Icon(Icons.cancel_outlined),
            label: Text(l10n.adminOrderForceCancel),
          ),
        if (_canReassign) ...<Widget>[
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            onPressed: () => _confirmReassign(context, ref),
            icon: const Icon(Icons.swap_horiz_rounded),
            label: Text(l10n.adminOrderReassign),
          ),
        ],
      ],
    );
  }

  Future<void> _confirmForceCancel(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final String? reason = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => const _ReasonDialog(),
    );
    if (reason == null) return;
    try {
      final result = await ref.read(adminForceCancelProvider)(
        orderId: detail.id,
        reason: reason,
      );
      if (!context.mounted) return;
      _showResult(context, result, l10n);
    } on AdminOrdersException catch (e) {
      if (!context.mounted) return;
      _showFailure(context, e.message, l10n);
    }
  }

  Future<void> _confirmReassign(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final _ReassignInput? input = await showDialog<_ReassignInput>(
      context: context,
      builder: (BuildContext context) => const _ReassignDialog(),
    );
    if (input == null) return;
    try {
      final result = await ref.read(adminReassignProvider)(
        orderId: detail.id,
        driverId: input.driverId,
        reason: input.reason,
      );
      if (!context.mounted) return;
      _showResult(context, result, l10n);
    } on AdminOrdersException catch (e) {
      if (!context.mounted) return;
      _showFailure(context, e.message, l10n);
    }
  }

  void _showResult(
    BuildContext context,
    AdminActionResult result,
    AppLocalizations l10n,
  ) {
    final String message = result.ok
        ? l10n.adminOrderActionSucceeded
        : _codeLabel(result.code, l10n);
    context.showAppSnackBar(message);
  }

  void _showFailure(
    BuildContext context,
    String message,
    AppLocalizations l10n,
  ) {
    context.showAppSnackBar(
      '${l10n.adminOrderActionFailed}: $message',
      isError: true,
    );
  }
}

/// What the reassign dialog collects. Both fields are mandatory: the RPC
/// refuses a blank reason, and a driver id is the only way to name the new
/// captain without a captain picker the admin app does not have yet.
class _ReassignInput {
  const _ReassignInput({required this.driverId, required this.reason});

  final String driverId;
  final String reason;
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog();

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _valid = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.adminOrderForceCancel),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 3,
        decoration: InputDecoration(
          labelText: l10n.adminOrderReasonLabel,
          hintText: l10n.adminOrderReasonHint,
          border: const OutlineInputBorder(),
        ),
        onChanged: (String value) =>
            setState(() => _valid = value.trim().isNotEmpty),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.adminOrderCancelAction),
        ),
        FilledButton(
          onPressed: _valid
              ? () => Navigator.of(context).pop(_controller.text.trim())
              : null,
          child: Text(l10n.adminOrderConfirmAction),
        ),
      ],
    );
  }
}

class _ReassignDialog extends StatefulWidget {
  const _ReassignDialog();

  @override
  State<_ReassignDialog> createState() => _ReassignDialogState();
}

class _ReassignDialogState extends State<_ReassignDialog> {
  final TextEditingController _driverController = TextEditingController();
  final TextEditingController _reasonController = TextEditingController();

  @override
  void dispose() {
    _driverController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.adminOrderReassign),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            controller: _driverController,
            decoration: InputDecoration(
              labelText: l10n.adminOrderDriverIdLabel,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _reasonController,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: l10n.adminOrderReasonLabel,
              hintText: l10n.adminOrderReasonHint,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.adminOrderCancelAction),
        ),
        FilledButton(
          onPressed: _canSubmit
              ? () => Navigator.of(context).pop(
                  _ReassignInput(
                    driverId: _driverController.text.trim(),
                    reason: _reasonController.text.trim(),
                  ),
                )
              : null,
          child: Text(l10n.adminOrderConfirmAction),
        ),
      ],
    );
  }

  bool get _canSubmit =>
      _driverController.text.trim().isNotEmpty &&
      _reasonController.text.trim().isNotEmpty;
}

String _codeLabel(String code, AppLocalizations l10n) {
  switch (code) {
    case 'MISSING_REASON':
      return l10n.adminOrderCodeMissingReason;
    case 'FORBIDDEN':
      return l10n.adminOrderCodeForbidden;
    case 'TERMINAL_STATE':
      return l10n.adminOrderCodeTerminalState;
    case 'RIDE_TERMINAL':
      return l10n.adminOrderCodeRideTerminal;
    case 'SAME_DRIVER':
      return l10n.adminOrderCodeSameDriver;
    case 'NO_LINKED_DELIVERY':
      return l10n.adminOrderCodeNoLinkedDelivery;
    case 'DRIVER_NOT_FOUND':
      return l10n.adminOrderCodeDriverNotFound;
    case 'NOT_FOUND':
      return l10n.adminOrderNotFound;
    default:
      return code;
  }
}

class _Field extends StatelessWidget {
  const _Field({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(width: 120, child: Text(label)),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}
