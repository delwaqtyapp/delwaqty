import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/admin/presentation/widgets/shop_type_label.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  testWidgets('every 1387 registry key has a non-raw label', (tester) async {
    final migration = File('supabase/migrations/1387_shop_types_registry.sql')
        .readAsStringSync();
    final seed = migration
        .split('-- ─── 2. seed:')
        .last
        .split("-- 446's cafe")
        .first;
    final keys = RegExp(r"\('([^']+)'\s*,\s*'(?:cashier|simple_service)'")
        .allMatches(seed)
        .map((match) => match.group(1)!)
        .toList();

    expect(keys, hasLength(46));
    expect(keys.toSet(), hasLength(46));

    final labels = <String, String>{};
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) {
            final l10n = AppLocalizations.of(context);
            for (final key in keys) {
              expect(
                registeredShopTypeLabel(l10n, key),
                isNotNull,
                reason: 'no registered label for $key',
              );
              labels[key] = shopTypeLabel(l10n, key);
            }
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(labels, hasLength(46));
    for (final key in keys) {
      final label = labels[key]!;
      expect(label.trim(), isNotEmpty, reason: 'empty label for $key');
      expect(label, isNot(key), reason: 'raw registry key leaked for $key');
    }
    expect(labels['home_services'], 'Home services');
    expect(labels['plumbing'], 'Plumbing');
  });

  testWidgets('unknown future codes are humanized', (tester) async {
    late String label;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) {
            label = shopTypeLabel(
              AppLocalizations.of(context),
              'rapidDeliveryService',
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(label, 'Rapid Delivery Service');
  });
}
