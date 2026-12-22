import 'package:flutter/material.dart';
import 'package:delwaqty/core/utils/money_parse.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Asks the person to confirm a withdrawal of [amount], showing the
/// interpreted amount grouped («هتسحب 1,000 ج.م؟») so a misread
/// separator is visible before any request is sent. Returns true only
/// when the person confirms; dismissing or cancelling returns false
/// and nothing is sent.
///
/// This is the step the merchant payout flow was missing: the amount
/// dialog sent its parsed value straight to the server, so a typed
/// `1,000` that parsed as 1 EGP left as a 1 EGP request nobody saw.
Future<bool> showWithdrawConfirmDialog(
  BuildContext context, {
  required String title,
  required num amount,
}) async {
  final l10n = AppLocalizations.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(
        l10n.confirmWithdrawAmount(
          formatGroupedMoney(amount),
          l10n.currencySymbol,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(l10n.confirm),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
