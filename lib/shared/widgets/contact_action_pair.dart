import 'package:flutter/material.dart';

import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Call and WhatsApp for one phone number, as a pair.
///
/// The two labels are words, not icons, so they carry a width that does not
/// shrink with the screen: at 320dp the pair measured 136.5dp of label in a
/// 139.1dp box and painted "اتصال..." and "واتسا..." - a captain reading
/// "اتصال" cannot tell call from chat. Side by side the pair has to truncate;
/// stacked it never does. So below 360dp, or above 1.3x text, each action
/// takes a full-width line of its own.
class ContactActionPair extends StatelessWidget {
  const ContactActionPair({
    super.key,
    required this.onCall,
    required this.onWhatsApp,
  });

  final VoidCallback onCall;
  final VoidCallback onWhatsApp;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final bool stacked =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(1) > 1.3;

    final Widget call = OutlinedButton.icon(
      onPressed: onCall,
      icon: const Icon(Icons.call_rounded, size: 18),
      label: Text(l10n.callCustomer),
    );
    final Widget whatsapp = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.successLight,
      ),
      onPressed: onWhatsApp,
      icon: const Icon(Icons.chat_rounded, size: 18),
      label: Text(l10n.whatsappCustomer),
    );

    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          call,
          const SizedBox(height: 8),
          whatsapp,
        ],
      );
    }
    return Row(
      children: <Widget>[
        Expanded(child: call),
        const SizedBox(width: 10),
        Expanded(child: whatsapp),
      ],
    );
  }
}
