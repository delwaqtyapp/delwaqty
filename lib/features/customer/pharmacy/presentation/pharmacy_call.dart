import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/customer/pharmacy/domain/pharmacy_phone.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Opens the dialler on the pharmacy's number.
///
/// Deliberately does not gate on `canLaunchUrl`: on Android 11+ that answers
/// false for `tel:` unless the manifest declares the DIAL query, and refusing
/// to dial a number that is real is exactly the failure this screen exists to
/// prevent. `launchUrl` itself is not package-visibility filtered. When it
/// fails, the customer gets the number in the message plus a copy action, so
/// the counter is still reachable by hand.
Future<void> callPharmacy(BuildContext context, String? storedNumber) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final number = dialablePharmacyNumber(storedNumber);
  if (number == null) {
    messenger.showTrackedSnackBar(
      SnackBar(content: Text(l10n.pharmacyNoPhone)),
    );
    return;
  }
  var opened = false;
  try {
    opened = await launchUrl(
      Uri.parse('tel:$number'),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    opened = false;
  }
  if (opened) return;
  messenger.showTrackedSnackBar(
    SnackBar(
      content: Text(l10n.pharmacyCallFailed(number)),
      duration: const Duration(seconds: 8),
      action: SnackBarAction(
        label: l10n.pharmacyCopyNumber,
        onPressed: () {
          unawaited(
            Clipboard.setData(ClipboardData(text: number)).then((_) {
              messenger.hideCurrentSnackBar();
              messenger.showTrackedSnackBar(
                SnackBar(content: Text(l10n.pharmacyNumberCopied)),
              );
            }),
          );
        },
      ),
    ),
  );
}
