import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/customer/delivery/data/datasources/remote/supabase_delivery_data_source.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';

void main() {
  setUpAll(() async {
    await (FontLoader(
      'Cairo',
    )..addFont(rootBundle.load('fonts/Cairo-400.ttf'))).load();
  });

  for (final locale in [const Locale('ar'), const Locale('en')]) {
    testWidgets(
      'driver_not_operational maps to a plain sentence (${locale.languageCode})',
      (tester) async {
        // 320dp logical width at 2x, the narrowest supported phone.
        tester.view.physicalSize = const Size(640, 1280);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('capture'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              theme: ThemeData(fontFamily: 'Cairo'),
              home: Scaffold(
                body: Builder(
                  builder: (context) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        appErrorText(
                          context,
                          DeliveryException('driver_not_operational'),
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = lookupAppLocalizations(locale);
        expect(find.text(l10n.driverNotOperational), findsOneWidget);
        if (locale.languageCode == 'ar') {
          await expectGoldenMatches(
            tester,
            find.byKey(const ValueKey('capture')),
            'goldens/driver_not_operational_ar.png',
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}
