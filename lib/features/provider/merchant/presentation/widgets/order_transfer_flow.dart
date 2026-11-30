import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_order_card.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_common.dart';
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
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(directErrorText(l, snapshot.error)),
            TextButton(
              onPressed: () => setState(_refresh),
              child: Text(l.retry),
            ),
          ],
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
