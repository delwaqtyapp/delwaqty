import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/insurance/data/insurance_api.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Shown on a merchant's order when the assigned captain's insurance does not
/// cover the goods. The merchant sees the gap and may accept it (he carries it).
/// Renders nothing when insurance is off, the order is not cash, the cover is
/// complete, or the gap was already accepted.
class OrderShortfallCard extends ConsumerStatefulWidget {
  const OrderShortfallCard({super.key, required this.orderId});
  final String orderId;

  @override
  ConsumerState<OrderShortfallCard> createState() => _OrderShortfallCardState();
}

class _OrderShortfallCardState extends ConsumerState<OrderShortfallCard> {
  late Future<OrderCover> _future;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _future = ref.read(insuranceApiProvider).orderCover(widget.orderId);
  }

  Future<void> _accept() async {
    setState(() => _busy = true);
    try {
      await ref.read(insuranceApiProvider).acceptOrderShortfall(widget.orderId);
      if (!mounted) return;
      context.showAppSnackBar(
        AppLocalizations.of(context).insAcceptedTheShortfallIsOn,
      );
      setState(() {
        _future = ref.read(insuranceApiProvider).orderCover(widget.orderId);
      });
    } catch (e) {
      if (mounted)
        context.showAppSnackBar(
          insuranceErrorText(AppLocalizations.of(context), e),
          isError: true,
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<OrderCover>(
      future: _future,
      builder: (context, snap) {
        final c = snap.data;
        if (c == null || !c.applies || c.shortfall <= 0) {
          return const SizedBox.shrink();
        }
        return Card(
          color: Theme.of(context).colorScheme.tertiaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(AppLocalizations.of(context).insCaptainCoverIncomplete),
                Text(
                  AppLocalizations.of(context).insCoverLine(
                    (c.covered.toStringAsFixed(2)).toString(),
                    (c.goods.toStringAsFixed(2)).toString(),
                    (c.shortfall.toStringAsFixed(2)).toString(),
                  ),
                ),
                if (c.accepted)
                  Text(
                    AppLocalizations.of(context).insYouAcceptedThisDifference,
                  )
                else ...[
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _busy ? null : _accept,
                    child: Text(
                      AppLocalizations.of(context)
                          .insAcceptAndCarryTheDifference,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
