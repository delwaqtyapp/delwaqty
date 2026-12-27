import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_order_card.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_common.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Chooses one transfer UI. On a failed context read, fail closed instead of
/// offering the legacy transfer form that might conflict with an active flow.
class OrderTransferFlow extends ConsumerStatefulWidget {
  const OrderTransferFlow({
    super.key,
    required this.orderId,
    required this.actor,
    required this.legacy,
    this.revision,
  });
  final String orderId;
  final DirectActor actor;
  final Object? revision;
  final Widget legacy;
  @override
  ConsumerState<OrderTransferFlow> createState() => _OrderTransferFlowState();
}

class _OrderTransferFlowState extends ConsumerState<OrderTransferFlow> {
  late Future<Map<String, dynamic>> _future;
  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant OrderTransferFlow old) {
    super.didUpdateWidget(old);
    if (old.orderId != widget.orderId || old.revision != widget.revision)
      _refresh();
  }

  void _refresh() {
    _future = ref.read(directPaymentsApiProvider).getOrder(widget.orderId);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _future,
    builder: (context, snapshot) {
      final l = AppLocalizations.of(context);
      if (snapshot.connectionState != ConnectionState.done)
        return const LinearProgressIndicator();
      if (snapshot.hasError || !snapshot.hasData)
        return _TransferContextFailure(
          label: l.paymentMethod,
          message: directErrorText(l, snapshot.error),
          retryLabel: l.retry,
          onRetry: () => setState(_refresh),
        );
      final data = snapshot.data!;
      final direct =
          data['direct'] == true ||
          (widget.actor == DirectActor.customer &&
              ((data['methods'] as List?)?.isNotEmpty ?? false));
      return direct
          ? (widget.actor == DirectActor.merchant
                ? SingleChildScrollView(
                    child: DirectOrderCard(
                      orderId: widget.orderId,
                      actor: widget.actor,
                      revision: widget.revision,
                    ),
                  )
                : DirectOrderCard(
                    orderId: widget.orderId,
                    actor: widget.actor,
                    revision: widget.revision,
                  ))
          : widget.legacy;
    },
  );
}

/// A failed context read, said where it belongs.
///
/// The flow fails closed on purpose: without the context it cannot know whether
/// a direct transfer is already in progress, and offering the legacy form could
/// put two transfer flows on one order. What it must not do is drop a bare
/// sentence into the page - this widget is embedded in OrderTrackingPage, where
/// the order itself has loaded fine, so an unlabelled failure under it reads as
/// "your order is broken". The label is the section the failure belongs to.
class _TransferContextFailure extends StatelessWidget {
  const _TransferContextFailure({
    required this.label,
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  final String label;
  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.info_outline,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            message,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(onPressed: onRetry, child: Text(retryLabel)),
          ),
        ],
      ),
    );
  }
}
