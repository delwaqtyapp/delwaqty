import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_order_card.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_common.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/pending_handoffs.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/remittance_extensions.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class DriverDirectOrdersPage extends ConsumerStatefulWidget {
  const DriverDirectOrdersPage({super.key});
  @override
  ConsumerState<DriverDirectOrdersPage> createState() =>
      _DriverDirectOrdersPageState();
}

class _DriverDirectOrdersPageState
    extends ConsumerState<DriverDirectOrdersPage> {
  late Future<List<String>> _future;
  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = ref.read(directPaymentsApiProvider).driverOrders();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          l.directOffersShort,
          style: const TextStyle(fontFamily: 'Cairo'),
        ),
        actions: [
          IconButton(
            onPressed: () => setState(_reload),
            icon: const Icon(Icons.refresh),
            tooltip: l.refresh,
          ),
        ],
      ),
      body: FutureBuilder<List<String>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done)
            return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError)
            return ErrorState(
              message: directErrorText(l, snapshot.error),
              onRetry: () => setState(_reload),
            );
          final ids = snapshot.data ?? [];
          return ListView(
            padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
            children: [
              // Cash the captain still owes a shop, with the one-hour
              // extension ask (749/854) before the two hours run out.
              const RemittanceObligationsSection(
                actor: RemittanceActor.driver,
              ),
              const PendingHandoffsSection(),
              if (ids.isEmpty)
                AppEmptyState(
                  icon: Icons.local_shipping_outlined,
                  title: l.directNoOffers,
                  message: l.directDriverHelp,
                ),
              for (final id in ids)
                DirectOrderCard(
                  key: ValueKey(id),
                  orderId: id,
                  actor: DirectActor.driver,
                ),
            ],
          );
        },
      ),
    );
  }
}
