import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Applies to every test file in the tree, before the file's own `setUpAll`.
///
/// app_links attaches a listener on `com.llfbandit.app_links/events` and calls
/// `com.llfbandit.app_links/methods` whenever a widget under test wakes the
/// deep-link service. There is no host platform in a widget test, so without a
/// mock the listen never completes and the file hangs until the runner kills
/// it - a timeout that names the wrong test and eats the file's budget.
///
/// Installing it here rather than per file is deliberate: 48 files carry
/// `matchesGoldenFile` today and a new one cannot be relied on to remember six
/// lines it never wrote. A file that wants its own behaviour still wins,
/// because its `setUpAll` runs after this.
/// Set once per test by the setUp below, so a guard test can tell whether the
/// shared config actually ran rather than inferring it from behaviour.
bool deepLinkMockInstalled = false;

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  // The stream handler cannot be installed here: setMockStreamHandler
  // registers a tear-down of its own, and addTearDown() is only legal inside a
  // test ("Bad state: addTearDown() may only be called within a test"). So the
  // config registers it once, for every test, through a global setUp.
  setUp(() {
    deepLinkMockInstalled = true;
    messenger.setMockStreamHandler(
      const EventChannel('com.llfbandit.app_links/events'),
      MockStreamHandler.inline(onListen: (arguments, sink) {}),
    );
  });
  for (final channel in const [
    'com.llfbandit.app_links/methods',
    'plugins.flutter.io/url_launcher',
  ]) {
    messenger.setMockMethodCallHandler(MethodChannel(channel), (call) async => null);
  }
  await testMain();
}
