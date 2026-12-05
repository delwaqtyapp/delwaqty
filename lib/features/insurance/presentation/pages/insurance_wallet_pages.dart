import 'package:flutter/material.dart';
import 'package:delwaqty/features/insurance/presentation/widgets/insurance_wallet_view.dart';

/// محفظة تأمين الكابتن.
class DriverInsurancePage extends StatelessWidget {
  const DriverInsurancePage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('تأمين الكابتن')),
    body: const InsuranceWalletView(captain: true),
  );
}

/// محفظة تأمين التاجر.
class MerchantInsurancePage extends StatelessWidget {
  const MerchantInsurancePage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('تأمين المحل')),
    body: const InsuranceWalletView(captain: false),
  );
}
