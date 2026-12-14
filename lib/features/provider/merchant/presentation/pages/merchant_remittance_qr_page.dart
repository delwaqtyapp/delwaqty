import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/utils/money_parse.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Merchant side of cash remittance: count the cash the captain handed
/// over, enter the actual amount, and show the one-time QR he scans.
/// Calls merchant_create_remittance_token (token valid 10 minutes,
/// single use) — previously no Dart caller existed on either side.
class MerchantRemittanceQrPage extends ConsumerStatefulWidget {
  const MerchantRemittanceQrPage({super.key});

  @override
  ConsumerState<MerchantRemittanceQrPage> createState() =>
      _MerchantRemittanceQrPageState();
}

class _MerchantRemittanceQrPageState
    extends ConsumerState<MerchantRemittanceQrPage> {
  final _amountController = TextEditingController();
  bool _busy = false;
  String? _token;
  String? _error;

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy) return;
    // The shared money parser, like every other amount field: a grouped
    // amount ('1,000') reads as typed, and a refused amount says so
    // instead of silently doing nothing or passing three decimals on.
    final amount = parseMoneyAmount(_amountController.text);
    if (amount == null) {
      setState(() => _error = AppLocalizations.of(context).enterValidAmount);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _token = null;
    });
    try {
      final res = await ref
          .read(supabaseClientProvider)
          .rpc(
            'merchant_create_remittance_token',
            params: {'p_actual_amount': amount},
          );
      if (!mounted) return;
      final map = res is Map ? Map<String, dynamic>.from(res) : const {};
      setState(() {
        if (map['ok'] == true && map['token'] is String) {
          _token = map['token'] as String;
        } else {
          _error = switch (map['code']) {
            'NO_OPEN_OBLIGATIONS' => AppLocalizations.of(
              context,
            ).remittanceNoObligations,
            'AMOUNT_TOO_HIGH' => AppLocalizations.of(
              context,
            ).remittanceAmountTooHigh,
            _ => AppLocalizations.of(context).error,
          };
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = AppLocalizations.of(context).error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.remittanceMerchantTitle)),
      body: Padding(
        padding: const EdgeInsets.all(AppSpacing.d16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.remittanceAmountHint),
            const SizedBox(height: AppSpacing.d16),
            TextField(
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(labelText: l10n.amount),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _create(),
            ),
            const SizedBox(height: AppSpacing.d12),
            FilledButton(
              onPressed: _busy ? null : _create,
              child: Text(l10n.remittanceCreateQr),
            ),
            if (_busy) ...[
              const SizedBox(height: AppSpacing.d16),
              const Center(child: CircularProgressIndicator()),
            ],
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.d16),
              Text(_error!, textAlign: TextAlign.center),
            ],
            if (_token != null) ...[
              const SizedBox(height: AppSpacing.d24),
              Center(
                child: QrImageView(
                  data: _token!,
                  size: 220,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: AppSpacing.d12),
              Text(l10n.remittanceQrValidHint, textAlign: TextAlign.center),
              const SizedBox(height: AppSpacing.d8),
              SelectableText(_token!, textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }
}
