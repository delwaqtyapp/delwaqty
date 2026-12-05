import 'package:flutter/material.dart';
import 'package:delwaqty/features/insurance/presentation/widgets/insurance_wallet_view.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// محفظة تأمين الكابتن.
class DriverInsurancePage extends StatelessWidget {
  const DriverInsurancePage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(AppLocalizations.of(context).insCaptainInsurance),
    ),
    body: const InsuranceWalletView(captain: true),
  );
}

/// محفظة تأمين التاجر.
class MerchantInsurancePage extends StatelessWidget {
  const MerchantInsurancePage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context).insShopInsurance)),
    body: const InsuranceWalletView(captain: false),
  );
}
