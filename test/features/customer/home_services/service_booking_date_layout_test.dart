import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_booking_repository_impl.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_provider.dart';
import 'package:delwaqty/features/customer/home_services/domain/repositories/service_booking_repository.dart';
import 'package:delwaqty/features/customer/home_services/presentation/pages/service_booking_page.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/golden_harness.dart';

class _BookingRepository extends Mock implements ServiceBookingRepository {}

class _NoLocation extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => null;
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700],
      materialIcons: true,
    );
  });

  for (final textScale in [1.0, 2.0]) {
    testWidgets(
      'Arabic booking date and time fit at 320dp, text scale $textScale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 2400);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final repository = _BookingRepository();
        final provider = ServiceProvider(
          id: 'provider-1',
          name: 'أحمد السباك',
          categoryType: ServiceCategoryType.plumbing,
          rating: 4.6,
          isAvailable: true,
          createdAt: DateTime(2026, 1, 1),
        );
        when(
          () => repository.getProviders(
            categoryType: ServiceCategoryType.plumbing,
            city: any(named: 'city'),
          ),
        ).thenAnswer((_) async => [provider]);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              serviceBookingRepositoryProvider.overrideWithValue(repository),
              userLocationProvider.overrideWith(_NoLocation.new),
            ],
            child: MaterialApp(
              locale: const Locale('ar'),
              theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ServiceBookingPage(
                categoryType: ServiceCategoryType.plumbing,
              ),
            ),
          ),
        );
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }

        final tomorrow = DateTime.now().add(const Duration(days: 1));
        final dateLabel = '${tomorrow.day}/${tomorrow.month}/${tomorrow.year}';
        final dateFinder = find.text(dateLabel);
        expect(dateFinder, findsOneWidget);
        final dateParagraph = tester.renderObject<RenderParagraph>(dateFinder);
        expect(dateParagraph.text.toPlainText(), dateLabel);
        expect(
          dateParagraph.size.height,
          lessThanOrEqualTo(dateParagraph.preferredLineHeight + 1),
          reason: 'The complete date must remain on one line.',
        );

        final timeFinder = find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              (widget.data?.contains('10:00') ?? false) &&
              (widget.data?.contains('ص') ?? false),
        );
        expect(timeFinder, findsOneWidget);
        final timeParagraph = tester.renderObject<RenderParagraph>(timeFinder);
        final timeText = timeParagraph.text.toPlainText();
        expect(timeText, contains('10:00'));
        expect(timeText, contains('ص'));
        expect(
          timeParagraph.size.height,
          lessThanOrEqualTo(timeParagraph.preferredLineHeight + 1),
          reason: 'The Arabic AM marker must stay with the time.',
        );

        final scaler = TextScaler.linear(textScale);
        final widestDate = TextPainter(
          text: TextSpan(
            text: '27/12/2026',
            style: (dateParagraph.text as TextSpan).style,
          ),
          textDirection: TextDirection.rtl,
          textScaler: scaler,
        )..layout();
        expect(
          widestDate.width,
          lessThanOrEqualTo(dateParagraph.constraints.maxWidth),
          reason: '27/12/2026 must fully fit, without clipping or ellipsis.',
        );

        final completeTime = TextPainter(
          text: TextSpan(
            text: timeText,
            style: (timeParagraph.text as TextSpan).style,
          ),
          textDirection: TextDirection.rtl,
          textScaler: scaler,
        )..layout();
        expect(
          completeTime.width,
          lessThanOrEqualTo(timeParagraph.constraints.maxWidth),
          reason: '10:00 ص must fully fit, without clipping or ellipsis.',
        );
        expect(tester.takeException(), isNull);
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'تأكيد الحجز'),
              )
              .onPressed,
          isNull,
        );
      },
    );
  }
}
