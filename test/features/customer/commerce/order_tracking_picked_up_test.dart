import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/order_tracking_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';

/// The captain section must stay visible at pickedUp: the captain has the
/// order then, so hiding him at exactly that step leaves the customer with
/// no captain while the food is on its way.
void main() {
  test('captain section shows at pickedUp and inTransit', () {
    expect(orderTrackingShowsDriver(OrderStatus.pickedUp), isTrue);
    expect(orderTrackingShowsDriver(OrderStatus.inTransit), isTrue);
  });

  test('captain section shows from confirmation to ready', () {
    expect(orderTrackingShowsDriver(OrderStatus.confirmed), isTrue);
    expect(orderTrackingShowsDriver(OrderStatus.preparing), isTrue);
    expect(orderTrackingShowsDriver(OrderStatus.ready), isTrue);
  });

  test('captain section hides before confirmation and after the trip', () {
    expect(orderTrackingShowsDriver(OrderStatus.pending), isFalse);
    expect(orderTrackingShowsDriver(OrderStatus.delivered), isFalse);
    expect(orderTrackingShowsDriver(OrderStatus.cancelled), isFalse);
  });

  // #1534: pickedUp and inTransit shared one label, so the customer saw
  // the same words at both moments and concluded nothing had happened.
  test('pickedUp and inTransit labels differ (ar)', () {
    final l10n = lookupAppLocalizations(const Locale('ar'));
    final picked = orderTrackingStatusLabel(l10n, OrderStatus.pickedUp);
    final transit = orderTrackingStatusLabel(l10n, OrderStatus.inTransit);
    expect(picked, 'الكابتن استلم طلبك');
    expect(transit, 'في الطريق إليك');
    expect(picked, isNot(transit));
  });

  test('pickedUp and inTransit labels differ in every locale', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      expect(
        orderTrackingStatusLabel(l10n, OrderStatus.pickedUp),
        isNot(orderTrackingStatusLabel(l10n, OrderStatus.inTransit)),
        reason: locale.languageCode,
      );
    }
  });
}
