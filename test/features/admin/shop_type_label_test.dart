import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/presentation/widgets/shop_type_label.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

List<String> _literalShopTypeSeedKeys() {
  final migrations =
      Directory('supabase/migrations')
          .listSync(followLinks: false)
          .whereType<File>()
          .where((file) {
            if (!file.path.endsWith('.sql')) return false;
            final version = int.tryParse(
              file.uri.pathSegments.last.split('_').first,
            );
            return version != null && version >= 1387;
          })
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  final insertPattern = RegExp(
    r'INSERT\s+INTO\s+(?:public\.)?shop_types\b[^;]*?\bVALUES\s*([^;]*);',
    caseSensitive: false,
    dotAll: true,
  );
  final rowPattern = RegExp(r"\(\s*'([^']+)'\s*,");
  final keys = <String>{};

  for (final file in migrations) {
    final sql = file.readAsStringSync();
    for (final insert in insertPattern.allMatches(sql)) {
      for (final row in rowPattern.allMatches(insert.group(1)!)) {
        keys.add(row.group(1)!);
      }
    }
  }

  return keys.toList()..sort();
}

Future<void> _loadCairoFonts() async {
  final loader = FontLoader('Cairo');
  for (final weight in const [300, 400, 500, 600, 700, 800, 900]) {
    loader.addFont(rootBundle.load('fonts/Cairo-$weight.ttf'));
  }
  await loader.load();
}

Widget _localizedHost({required Locale locale, required Widget child}) {
  return MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: AppTheme.lightTheme(),
    home: child,
  );
}

void main() {
  setUpAll(_loadCairoFonts);

  testWidgets('every literal shop_types seed has an explicit label', (
    tester,
  ) async {
    final keys = _literalShopTypeSeedKeys();
    expect(keys, isNotEmpty);
    late AppLocalizations l10n;

    await tester.pumpWidget(
      _localizedHost(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) {
            l10n = AppLocalizations.of(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    for (final key in keys) {
      final label = registeredShopTypeLabel(l10n, key);
      expect(
        label,
        isNotNull,
        reason:
            'seeded shop_types key $key has no explicit label; add it to the registry switch',
      );
      expect(label!.trim(), isNotEmpty, reason: 'empty label for $key');
      expect(label, isNot(key), reason: 'raw seed key leaked for $key');
    }
  });

  for (final locale in const [Locale('ar')]) {
    testWidgets(
      'every seeded label fits one line at 2x in 224dp (${locale.languageCode})',
      (tester) async {
        final keys = _literalShopTypeSeedKeys();
        tester.view.physicalSize = const Size(320, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _localizedHost(
            locale: locale,
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 1000),
                textScaler: TextScaler.linear(2.0),
              ),
              child: Directionality(
                textDirection: locale.languageCode == 'ar'
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: Builder(
                  builder: (context) {
                    final l10n = AppLocalizations.of(context);
                    return SingleChildScrollView(
                      child: Align(
                        alignment: AlignmentDirectional.topStart,
                        child: SizedBox(
                          width: 224,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final key in keys)
                                Text(
                                  registeredShopTypeLabel(l10n, key) ?? key,
                                  key: ValueKey(key),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );

        await tester.pump();
        var widest = 0.0;
        var widestKey = '';
        for (final key in keys) {
          final paragraph = tester.renderObject<RenderParagraph>(
            find.byKey(ValueKey(key)),
          );
          final width = paragraph.getMaxIntrinsicWidth(double.infinity);
          if (width > widest) {
            widest = width;
            widestKey = key;
          }
          expect(
            paragraph.didExceedMaxLines,
            isFalse,
            reason:
                '$key label uses ${width.toStringAsFixed(1)}dp, over the 224.0dp one-line box at 2x',
          );
          expect(
            paragraph.constraints.maxWidth,
            224.0,
            reason: '$key did not receive the rendered 224dp label width',
          );
        }
        // Kept in the failure output so a new font/label change reports the
        // measured worst case rather than hiding behind a generic wrap failure.
        expect(
          widest,
          lessThanOrEqualTo(224.0),
          reason: '$widestKey is $widest dp',
        );
      },
    );
  }

  testWidgets('unknown future codes remain humanized', (tester) async {
    late String label;
    await tester.pumpWidget(
      _localizedHost(
        locale: const Locale('en'),
        child: Builder(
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
