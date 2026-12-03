import 'package:flutter/material.dart';

import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/merchant_share_sheet.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The text shared for a merchant: name, then the address when known.
String composeMerchantShareText({
  required String merchantName,
  required String appName,
  String? address,
}) {
  final buffer = StringBuffer('$merchantName - $appName');
  if (address != null && address.trim().isNotEmpty) {
    buffer.write('\n$address');
  }
  return buffer.toString();
}

/// App-bar share action for a merchant/restaurant page. Opens the share
/// sheet: QR code of the store deep link, copy link, and the platform share.
class ShareMerchantButton extends StatelessWidget {
  const ShareMerchantButton({super.key, required this.merchant});

  final Merchant merchant;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return IconButton(
      tooltip: l10n.share,
      icon: const Icon(Icons.share_outlined),
      onPressed: () => showMerchantShareSheet(context, merchant),
    );
  }
}
