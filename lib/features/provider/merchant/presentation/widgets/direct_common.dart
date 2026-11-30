import 'package:flutter/material.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

String directErrorText(AppLocalizations l, Object? error) => switch (error) {
  DirectPaymentException(code: 'NOT_LIVE') => l.directNotLive,
  DirectPaymentException(code: 'NO_METHOD') => l.directNeedMethod,
  DirectPaymentException(
    code: 'INVALID_PAYEE' || 'INVALID_LABEL' || 'INVALID_KIND',
  ) =>
    l.directInvalid,
  DirectPaymentException(code: 'TOO_MANY_METHODS') => l.directLimit,
  DirectPaymentException(code: 'RATE_LIMITED') => l.directRate,
  DirectPaymentException(code: 'DUPLICATE') => l.directDuplicate,
  DirectPaymentException(
    code: 'EXPIRED' || 'DRIVER_CHANGED' || 'TOTAL_CHANGED' || 'INVALID_STATE',
  ) =>
    l.directExpired,
  DirectPaymentException(code: 'FEE_OUT_OF_RANGE') => l.directFeeBounds,
  DirectPaymentException(code: 'DRIVER_NOT_ASSIGNED') => l.directNoDriver,
  DirectPaymentException(code: 'FEE_LIMITS_NOT_SET') => l.directLimitsMissing,
  DirectPaymentException(code: 'INVALID_AMOUNT') => l.walletAmountInvalid,
  DirectPaymentException(code: 'TOO_MANY_PENDING') => l.walletErrPending,
  DirectPaymentException(code: 'INVALID_PROOF') => l.walletErrProof,
  DirectPaymentException(code: 'NO_MERCHANT') => l.walletErrNoMerchant,
  DirectPaymentException(code: 'WALLET_LOCKED') => l.walletLocked,
  DirectPaymentException(code: 'WALLET_DEBT') => l.walletDebt,
  _ => l.directError,
};

String directKind(AppLocalizations l, String kind) =>
    kind == 'instapay' ? l.directInsta : l.directWallet;

/// [detail] is an optional identifier line (order reference and amount),
/// always rendered left-to-right so numbers and Latin references stay intact
/// inside an Arabic dialog.
Future<bool> directConfirm(
  BuildContext context,
  String title,
  String message, {
  String? detail,
}) async {
  final l = AppLocalizations.of(context);
  return await showDialog<bool>(
        context: context,
        // scrollable keeps title and detail reachable without overflow when
        // text is large or the keyboard shrinks the dialog.
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (detail != null && detail.isNotEmpty)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    bottom: AppSpacing.md,
                  ),
                  child: Text(
                    isolateLtr(detail),
                    style: Theme.of(ctx).textTheme.titleSmall,
                  ),
                ),
              Text(message),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                l.cancel,
                style: TextStyle(
                  fontFamily: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.fontFamily,
                ),
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                l.confirm,
                style: TextStyle(
                  fontFamily: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.fontFamily,
                ),
              ),
            ),
          ],
        ),
      ) ??
      false;
}
