import 'dart:io';

import 'package:delwaqty/features/driver/presentation/pages/driver_delivery_detail_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

({String source, List<String> statuses}) _deliveriesViewStatuses() {
  final files =
      Directory('supabase/migrations').listSync().whereType<File>().toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  final viewPattern = RegExp(
    r'^\s*CREATE\s+(?:OR\s+REPLACE\s+)?VIEW\s+public\.deliveries\b',
    caseSensitive: false,
    multiLine: true,
  );

  String? source;
  String? latestViewSql;
  for (final file in files) {
    final sql = file.readAsStringSync();
    final definitions = viewPattern.allMatches(sql).toList();
    if (definitions.isEmpty) continue;
    source = file.path;
    latestViewSql = sql.substring(definitions.last.start);
  }
  if (source == null || latestViewSql == null) {
    throw StateError('No deliveries view definition found in migrations.');
  }

  final statusCase = RegExp(
    r'CASE\s+r\.status([\s\S]*?)END\s+AS\s+status',
    caseSensitive: false,
  ).firstMatch(latestViewSql);
  if (statusCase == null) {
    throw StateError('No rides.status projection found in $source.');
  }

  final statuses =
      RegExp(
            r"\bTHEN\s+'((?:''|[^'])*)'(?:\s*::\s*[\w.]+)?",
            caseSensitive: false,
          )
          .allMatches(statusCase.group(1)!)
          .map((match) => match.group(1)!.replaceAll("''", "'"))
          .toSet()
          .toList();
  return (source: source, statuses: statuses);
}

void main() {
  test('every status emitted by the latest deliveries view has an explicit localized label', () {
    final view = _deliveriesViewStatuses();
    expect(view.statuses, isNotEmpty, reason: 'Parsed from ${view.source}.');
    final l10n = lookupAppLocalizations(const Locale('ar'));

    for (final status in view.statuses) {
      final label = captainDeliveryStatusLabel(l10n, status);
      expect(
        label,
        isNot(status),
        reason:
            'Status "$status" from ${view.source} leaked raw to the captain.',
      );
      expect(
        label,
        isNot(l10n.unknown),
        reason: 'Status "$status" from ${view.source} has no explicit label.',
      );
    }
  });

  test('unknown future delivery status uses a localized neutral fallback', () {
    final l10n = lookupAppLocalizations(const Locale('ar'));
    expect(captainDeliveryStatusLabel(l10n, 'future_status'), l10n.unknown);
  });
}
