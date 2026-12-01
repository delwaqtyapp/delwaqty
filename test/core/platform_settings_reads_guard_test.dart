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
      'lib/data/repositories/auth_repository_impl.dart',
      'lib/features/_shared/auth/presentation/auth_provider.dart',
      'lib/features/customer/home/domain/discovery_distance.dart',
    ]) {
      expect(
        File(p).readAsStringSync(),
        contains("'platform_public_config'"),
        reason: p,
      );
    }
  });
}
