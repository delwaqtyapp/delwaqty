import 'package:flutter/material.dart';

import 'package:delwaqty/shared/widgets/adaptive_button_pair.dart';

/// The call and WhatsApp buttons for the customer on a delivery.
///
/// Pulled out of the delivery detail page so it can be tested at all: inside
/// that page the row sits below a map platform view in a lazy ListView, so a
/// widget test cannot reach it without scrolling far enough to build the map,
/// which throws MissingPluginException. The row that truncated its own labels
/// was therefore invisible to every test. Note left where the next person meets
/// it: a stub for the map platform view is still the thing to build when
/// someone needs to assert something below the map on that page.
///
/// The pair stacks instead of shortening the words - see AdaptiveButtonPair.
class DriverContactActions extends StatelessWidget {
  const DriverContactActions({
    super.key,
    required this.callLabel,
    required this.whatsappLabel,
    required this.onCall,
    required this.onWhatsApp,
    this.whatsappColor,
  });

  final String callLabel;
  final String whatsappLabel;
  final VoidCallback onCall;
  final VoidCallback onWhatsApp;
  final Color? whatsappColor;

  @override
  Widget build(BuildContext context) {
    return AdaptiveButtonPair(
      first: OutlinedButton.icon(
        onPressed: onCall,
        icon: const Icon(Icons.call_rounded, size: 18),
        label: Text(callLabel),
      ),
      second: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(foregroundColor: whatsappColor),
        onPressed: onWhatsApp,
        icon: const Icon(Icons.chat_rounded, size: 18),
        label: Text(whatsappLabel),
      ),
    );
  }
}
