import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Owner decision 2026-12-09: referrals are closed and removed from the
/// client entirely — removal, not a flag. These absence tests are red while
/// any referral surface remains and green only after the full removal
/// (register field, profile card, referral_api.dart and the l10n keys).
void main() {
  test('register page has no referral invite-code surface', () {
    final src = File(
      'lib/features/_shared/auth/presentation/pages/register_page.dart',
    ).readAsStringSync();
    expect(src.toLowerCase().contains('referral'), isFalse);
    expect(src.contains('referralInviteCodeHint'), isFalse);
  });

  test('profile page has no referral invite card', () {
    final src = File(
      'lib/features/customer/profile/presentation/pages/profile_page.dart',
    ).readAsStringSync();
    expect(src.toLowerCase().contains('referral'), isFalse);
    expect(src.contains('_InviteCodeCard'), isFalse);
  });

  test('no referral source remains anywhere under lib/', () {
    expect(
      File('lib/features/customer/commerce/data/referral_api.dart')
          .existsSync(),
      isFalse,
      reason: 'referral_api.dart must be deleted, not left as dead code',
    );
    final offenders = <String>[];
    for (final e in Directory('lib').listSync(recursive: true)) {
      if (e is! File) continue;
      if (!(e.path.endsWith('.dart') || e.path.endsWith('.arb'))) continue;
      if (e.readAsStringSync().toLowerCase().contains('referral')) {
        offenders.add(e.path.replaceAll(r'\', '/'));
      }
    }
    expect(offenders, isEmpty, reason: 'referral remains in: $offenders');
  });
}
