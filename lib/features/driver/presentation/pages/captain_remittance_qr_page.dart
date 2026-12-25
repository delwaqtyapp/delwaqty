import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/barcode_scanner_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Captain side of cash remittance: scan the merchant's QR (or type the
/// code) to confirm he handed the cash over. This calls
/// captain_confirm_remittance_qr, which settles the obligations, posts the
/// 7%/3% commissions and releases the insurance reservation — until this
/// screen existed that backend had no Dart caller at all, so the captain's
/// obligation could never be released by scanning.
class CaptainRemittanceQrPage extends ConsumerStatefulWidget {
  const CaptainRemittanceQrPage({super.key});

  @override
  ConsumerState<CaptainRemittanceQrPage> createState() =>
      _CaptainRemittanceQrPageState();
}

class _CaptainRemittanceQrPageState
    extends ConsumerState<CaptainRemittanceQrPage> {
  final _codeController = TextEditingController();
  bool _busy = false;
  String? _result;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final scanned = await BarcodeScannerPage.show(context);
    if (scanned == null || scanned.trim().isEmpty || !mounted) return;
    _codeController.text = scanned.trim();
    await _confirm();
  }

  Future<void> _confirm() async {
    final token = _codeController.text.trim();
    if (token.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      final res = await ref
          .read(supabaseClientProvider)
          .rpc('captain_confirm_remittance_qr', params: {'p_token': token});
      if (!mounted) return;
      final map = res is Map ? Map<String, dynamic>.from(res) : const {};
      setState(() {
        _result = remittanceResultText(
          AppLocalizations.of(context),
          ok: map['ok'] == true,
          code: map['code'] as String?,
          already: map['already'] == true,
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _result = AppLocalizations.of(context).error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.remittanceQrTitle)),
      body: Padding(
        padding: const EdgeInsets.all(AppSpacing.d16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.remittanceScanHint),
            const SizedBox(height: AppSpacing.d16),
            FilledButton.icon(
              onPressed: _busy ? null : _scan,
              icon: const Icon(Icons.qr_code_scanner_rounded),
              label: Text(l10n.scannerTitle),
            ),
            const SizedBox(height: AppSpacing.d16),
            TextField(
              controller: _codeController,
              decoration: InputDecoration(labelText: l10n.remittanceEnterCode),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _confirm(),
            ),
            const SizedBox(height: AppSpacing.d12),
            OutlinedButton(
              onPressed: _busy ? null : _confirm,
              child: Text(l10n.confirm),
            ),
            if (_busy) ...[
              const SizedBox(height: AppSpacing.d16),
              const Center(child: CircularProgressIndicator()),
            ],
            if (_result != null) ...[
              const SizedBox(height: AppSpacing.d16),
              Text(_result!, textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }
}

/// Human text for every refusal code captain_confirm_remittance_qr returns,
/// so the captain never sees a raw code at the shop counter.
String remittanceResultText(
  AppLocalizations l10n, {
  required bool ok,
  String? code,
  bool already = false,
}) {
  if (ok) return l10n.remittanceSuccess;
  return switch (code) {
    'TOKEN_INVALID' => l10n.remittanceTokenInvalid,
    'TOKEN_EXPIRED' => l10n.remittanceTokenExpired,
    'NO_OPEN_OBLIGATIONS' => l10n.remittanceNoObligations,
    'AMOUNT_TOO_HIGH' => l10n.remittanceAmountTooHigh,
    'NOT_A_DRIVER' => l10n.remittanceNotDriver,
    // An expired or missing session is not the same refusal as a merchant
    // scanning a captain's code with an account that is not a captain: telling
    // him he is not a driver sends him to support instead of to sign in.
    'UNAUTHENTICATED' => l10n.loginRequired,
    _ => l10n.error,
  };
}
