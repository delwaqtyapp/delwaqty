import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/insurance/data/insurance_api.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The way into the insurance wallet from the main wallet screen.
///
/// It appears only when the server says the wallet is visible: the platform
/// switch is on, or it is off but this holder still has money inside. With the
/// switch off and an empty wallet it renders nothing at all.
class InsuranceEntryTile extends ConsumerWidget {
  const InsuranceEntryTile({
    super.key,
    required this.captain,
    required this.route,
  });

  final bool captain;
  final String route;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(
      captain
          ? driverInsuranceOverviewProvider
          : merchantInsuranceOverviewProvider,
    );
    final o = async.asData?.value;
    if (o == null || !o.visible) return const SizedBox.shrink();
    return Card(
      child: ListTile(
        leading: const Icon(Icons.shield_outlined),
        title: Text(AppLocalizations.of(context).insInsurance),
        subtitle: Text(
          o.enabled
              ? AppLocalizations.of(context)
                    .insBalanceEgp((o.balance.toStringAsFixed(2)).toString())
              : AppLocalizations.of(context).insStoppedYourBalanceIsEgp(
                  (o.balance.toStringAsFixed(2)).toString(),
                ),
        ),
        trailing: const Icon(Icons.chevron_left),
        onTap: () => context.push(route),
      ),
    );
  }
}
