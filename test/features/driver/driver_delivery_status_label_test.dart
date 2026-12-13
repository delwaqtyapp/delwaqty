// The delivery page's status label.
//
// The defect: the label map knew searching / matched / accepted / arrived /
// picked_up / out_for_delivery / delivered / completed / cancelled, and
// returned the raw value for anything else. The value the page actually
// receives is `rides.status`, whose delivery vocabulary is searching /
// matched / arrived / inTrip / completed / cancelled (documented in
// admin_deliveries_page.dart, and the same page branches on `status ==
// 'inTrip'` to show its "complete delivery" buttons). So the one state a
// driver is in for most of the job, inTrip, printed as the raw English
// "inTrip" in an Arabic screen.
//
// The assertion is that every status the app can receive renders as
// translated text, never as the raw value.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/driver/presentation/pages/driver_delivery_detail_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  late AppLocalizations ar;
  late AppLocalizations en;

  setUpAll(() async {
    ar = await AppLocalizations.delegate.load(const Locale('ar'));
    en = await AppLocalizations.delegate.load(const Locale('en'));
  });

  test('every rides.status delivery value is translated', () {
    const statuses = [
      'searching',
      'matched',
      'arrived',
      'inTrip',
      'completed',
      'cancelled',
    ];
    for (final status in statuses) {
      final label = driverDeliveryStatusLabel(ar, status);
      expect(label, isNot(status), reason: 'raw "$status" shown in Arabic');
      expect(label.trim(), isNotEmpty);
    }
  });

  test('inTrip is the in-transit label, not a fallback', () {
    expect(driverDeliveryStatusLabel(ar, 'inTrip'), ar.inTransit);
    expect(driverDeliveryStatusLabel(en, 'inTrip'), en.inTransit);
  });

  test('an unknown status reads as text, never as the raw value', () {
    expect(driverDeliveryStatusLabel(ar, 'some_new_state'), ar.unknown);
    expect(driverDeliveryStatusLabel(en, 'some_new_state'), en.unknown);
  });
}
