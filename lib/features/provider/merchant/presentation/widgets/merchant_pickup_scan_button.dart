import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/features/provider/merchant/presentation/pages/barcode_scanner_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Opens a scanner and resolves with what it read, or null on cancel.
typedef PickupQrScanner = Future<String?> Function(BuildContext context);

/// Statuses in which an order with a captain on it waits for the pickup
/// handover: the server's merchant_start_delivery (1379) accepts exactly
/// these, and moves a preparing order through ready on the way out.
const merchantPickupScanStatuses = {'preparing', 'ready'};

/// Merchant side of the pickup handover (1379): at a shop with no cashier
/// program, the merchant (or staff working under the merchant's account)
/// scans the QR on the captain's phone, and the server starts the delivery.
/// The server decides everything: who may scan, whether the QR is live,
/// for this order and this captain, and whether the order may leave.
class MerchantPickupScanButton extends ConsumerStatefulWidget {
  const MerchantPickupScanButton({
    super.key,
    required this.orderId,
    this.onStarted,
    this.scanner,
  });

  final String orderId;

  /// Called once the server has started the delivery, so the list refreshes.
  final VoidCallback? onStarted;

  /// The camera scanner; tests pass a fake. Defaults to the shared scanner
  /// page with the captain-QR wording.
  final PickupQrScanner? scanner;

  @override
  ConsumerState<MerchantPickupScanButton> createState() =>
      _MerchantPickupScanButtonState();
}

class _MerchantPickupScanButtonState
    extends ConsumerState<MerchantPickupScanButton> {
  bool _busy = false;

  static Future<String?> _defaultScanner(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return BarcodeScannerPage.show(
      context,
      title: l10n.merchantScanCaptainQrTitle,
      aimHint: l10n.merchantScanCaptainQrAim,
      manualHint: l10n.merchantScanCaptainQrManual,
    );
  }

  Future<void> _scan() async {
    if (_busy) return;
    // The order this scan is for, fixed at the tap.
    final orderId = widget.orderId;
    setState(() => _busy = true);
    try {
      final scanned = await (widget.scanner ?? _defaultScanner)(context);
      final token = scanned?.trim() ?? '';
      if (!mounted || token.isEmpty) return;
      final l10n = AppLocalizations.of(context);
      final messenger = ScaffoldMessenger.of(context);
      var message = l10n.error;
      var started = false;
      try {
        final res = await ref
            .read(supabaseClientProvider)
            .rpc(
              'merchant_start_delivery',
              params: {'p_order_id': orderId, 'p_token': token},
            );
        final map = res is Map ? Map<String, dynamic>.from(res) : const {};
        if (map['ok'] == true) {
          started = true;
          message = l10n.merchantPickupStarted;
        } else {
          message = merchantPickupScanErrorText(l10n, map['code']);
        }
      } catch (e) {
        message = appErrorMessage(l10n, e);
      }
      messenger.hideCurrentSnackBar();
      messenger.showTrackedSnackBar(SnackBar(content: Text(message)));
      if (started) widget.onStarted?.call();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return FilledButton.icon(
      onPressed: _busy ? null : _scan,
      icon: _busy
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.qr_code_scanner_rounded, size: 18),
      label: Text(l10n.merchantScanCaptainQr),
    );
  }
}

/// Human text for every refusal merchant_start_delivery returns (1379), so
/// the merchant never sees a raw code at the counter.
String merchantPickupScanErrorText(AppLocalizations l10n, Object? code) {
  return switch (code) {
    'NOT_FOUND' => l10n.merchantPickupNotFound,
    'NOT_ALLOWED' => l10n.merchantPickupNotAllowed,
    'TOKEN_INVALID' => l10n.merchantPickupTokenInvalid,
    'TOKEN_USED' => l10n.merchantPickupTokenUsed,
    'TOKEN_EXPIRED' => l10n.merchantPickupTokenExpired,
    'TOKEN_ORDER_MISMATCH' => l10n.merchantPickupTokenOrderMismatch,
    'CAPTAIN_MISMATCH' => l10n.merchantPickupCaptainMismatch,
    'RIDE_NOT_READY' => l10n.merchantPickupRideNotReady,
    'ORDER_NOT_READY' => l10n.merchantPickupOrderNotReady,
    'PRICE_NOT_AGREED' => l10n.merchantPickupPriceNotAgreed,
    'CAPTAIN_NOT_OPERATIONAL' => l10n.merchantPickupCaptainSuspended,
    'UNAUTHENTICATED' => l10n.errorUnauthenticated,
    'USE_CASHIER_QR_SCAN' => l10n.merchantPickupUseCashier,
    _ => l10n.error,
  };
}
