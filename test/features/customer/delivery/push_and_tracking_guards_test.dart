import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Area A findings 21/22/24 as source guards (same style as the 581 tests):
// the background handler must build from data, the audience check must
// come before any mark-read, and a missing ride must error, not shimmer.
void main() {
  final pushSrc = File(
    'lib/services/push_notification/push_notification_service.dart',
  ).readAsStringSync();
  final trackSrc = File(
    'lib/features/customer/delivery/data/datasources/remote/'
    'delivery_trip_tracking_source.dart',
  ).readAsStringSync();

  test('background handler does not drop data-only messages', () {
    expect(pushSrc.contains("if (notification == null) return;"), isFalse);
    expect(pushSrc.contains("message.data['title']"), isTrue);
    // The background isolate has no Ref and never learns the flavor, so
    // _showNotification must NOT audience-gate (the old gate dropped
    // driver/merchant/provider pushes while backgrounded). The foreground
    // path still gates with the real flavor.
    final show = pushSrc.indexOf('Future<void> _showNotification');
    final showEnd = pushSrc.indexOf('Future<void> _showLocalNotification');
    final showBody = pushSrc.substring(show, showEnd);
    expect(showBody.contains('_audienceMatches'), isFalse);
    final fg = pushSrc.indexOf('void _handleForegroundMessage');
    expect(
      pushSrc.indexOf('_audienceMatches(message.data)', fg),
      greaterThan(-1),
    );
  });

  test('tap and open handlers resolve the flavor from context', () {
    // A cold-start tap can arrive before initialize() sets _activeFlavor,
    // so the tap/open handlers must not trust the customer default.
    expect(pushSrc.contains('AppFlavor _resolveFlavor()'), isTrue);
    final tap = pushSrc.indexOf('void _handleNotificationTap');
    expect(
      pushSrc.indexOf('_audienceMatches(data, flavor: _resolveFlavor())', tap),
      greaterThan(-1),
    );
    final bg = pushSrc.indexOf('void _handleBackgroundMessage');
    expect(
      pushSrc.indexOf(
        '_audienceMatches(message.data, flavor: _resolveFlavor())',
        bg,
      ),
      greaterThan(-1),
    );
  });

  test('notification ids are stable, never bare title hash', () {
    expect(pushSrc.contains('id: (title ?? body).hashCode'), isFalse);
    expect(pushSrc.contains("stableId"), isTrue);
  });

  test('audience check precedes mark-read on tap and on open', () {
    final tap = pushSrc.indexOf('void _handleNotificationTap');
    // The handlers resolve the flavor from the navigator context
    // (cold-start tap/open), so the call carries `flavor:` — match the
    // flavored form, not the bare `_audienceMatches(data)` that the
    // pre-flavor code used.
    final tapAudience = pushSrc.indexOf(
      '_audienceMatches(data, flavor: _resolveFlavor())',
      tap,
    );
    final tapMark = pushSrc.indexOf('_markNotificationRead(tapId)', tap);
    expect(tapAudience, greaterThan(-1));
    expect(tapAudience, lessThan(tapMark));

    final bg = pushSrc.indexOf('void _handleBackgroundMessage');
    final bgAudience = pushSrc.indexOf(
      '_audienceMatches(message.data, flavor: _resolveFlavor())',
      bg,
    );
    final bgMark = pushSrc.indexOf('_markNotificationRead(openedId)', bg);
    expect(bgAudience, greaterThan(-1));
    expect(bgAudience, lessThan(bgMark));
  });

  test('watchRide errors on a missing ride instead of an empty stream', () {
    expect(trackSrc.contains("throw StateError('ride_not_found')"), isTrue);
    expect(trackSrc.contains('.maybeSingle()'), isTrue);
  });
}
