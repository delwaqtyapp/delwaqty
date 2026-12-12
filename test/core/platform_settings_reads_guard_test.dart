import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 564: the platform_settings base table is admin-only. Non-admin code reads
/// the narrow platform_public_config view instead. Any direct base-table read
/// outside the admin code would silently return nothing.
void main() {
  test('only admin code reads platform_settings directly', () {
    final allowed = <String>[
      'lib/features/admin/',
      'lib/data/repositories/admin_repository.dart',
      // F11 rollout fallback: tries the 564 view first and reads the base
      // table only when the view does not exist yet (before 564 is applied).
      'lib/core/utils/public_config.dart',
    ];
    final offenders = <String>[];
    for (final e in Directory('lib').listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      final path = e.path.replaceAll(r'\', '/');
      if (allowed.any(path.startsWith)) continue;
      final src = e.readAsStringSync();
      if (RegExp(r'''\.from\(\s*['"]platform_settings['"]''').hasMatch(src)) {
        offenders.add(path);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'use platform_public_config: $offenders',
    );
  });

  test('non-admin reads use the public view', () {
    for (final p in [
      // auth_repository_impl.dart is not listed: signup no longer reads
      // platform config at all (the profile row and its verification
      // status are trigger-owned since 475/797, and the redundant
      // post-signup upsert that read require_provider_documents is gone).
      // The first test above still forbids it reading the base table.
      'lib/features/_shared/auth/presentation/auth_provider.dart',
      'lib/features/customer/home/domain/discovery_distance.dart',
    ]) {
      final src = File(p).readAsStringSync();
      expect(
        src.contains("'platform_public_config'") ||
            src.contains('readPublicConfigValue('),
        isTrue,
        reason: p,
      );
    }
    final helper = File('lib/core/utils/public_config.dart').readAsStringSync();
    expect(
      helper.indexOf("'platform_public_config'"),
      lessThan(helper.indexOf("'platform_settings'")),
      reason: 'the view is tried before the base-table fallback',
    );
  });
}
