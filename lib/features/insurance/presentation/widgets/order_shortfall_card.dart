import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/insurance/data/insurance_api.dart';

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
      context.showAppSnackBar('وافقت. النقص عليك لو الكابتن ورّد أقل.');
      setState(() {
        _future = ref.read(insuranceApiProvider).orderCover(widget.orderId);
      });
    } catch (e) {
      if (mounted)
        context.showAppSnackBar(insuranceErrorText(e), isError: true);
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
                const Text('تأمين الكابتن مش مغطي الطلب كله'),
                Text(
                  'مغطي ${c.covered.toStringAsFixed(2)} من '
                  '${c.goods.toStringAsFixed(2)} جنيه. '
                  'الناقص ${c.shortfall.toStringAsFixed(2)} جنيه.',
                ),
                if (c.accepted)
                  const Text('وافقت على الفرق ده.')
                else ...[
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _busy ? null : _accept,
                    child: const Text('أوافق وأتحمل الفرق'),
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
