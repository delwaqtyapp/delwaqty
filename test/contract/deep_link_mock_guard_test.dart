import 'package:flutter_test/flutter_test.dart';

import '../flutter_test_config.dart' show deepLinkMockInstalled;

/// Fails fast when the shared deep-link mock in `test/flutter_test_config.dart`
/// is not installed, instead of letting a file hang.
///
/// The hazard is latent: nothing in the tree pumps an app root today, so a
/// config that stopped working would go unnoticed until the first golden that
/// wakes the deep-link service - and that golden would then hang for its whole
/// budget and report as a timeout in the wrong file.
///
/// Why this asserts a flag rather than calling app_links: `getInitialLink()`
/// and `uriLinkStream` in app_links 7.2.1 wait for a link that never arrives in
/// a test, so probing them measures the wait, not the mock. With the mock
/// installed they still hang (measured: 42s, killed), and a guard that hangs is
/// the failure it exists to prevent. The flag is set by the config's own setUp,
/// which runs before every test in the tree, so a missing or broken config
/// shows up here in under a second with a sentence that names the file.
void main() {
  const sentence =
      'the app_links mock is not installed: test/flutter_test_config.dart must '
      'wrap testMain and install a stream handler for '
      'com.llfbandit.app_links/events plus a method handler for '
      'com.llfbandit.app_links/methods. Without it, a test that wakes the '
      'deep-link service hangs instead of failing.';

  testWidgets('the shared deep-link mock is installed', (tester) async {
    expect(deepLinkMockInstalled, isTrue, reason: sentence);
  });
}
