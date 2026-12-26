import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/customer/home_services/domain/repositories/service_booking_repository.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_booking_repository_impl.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_directory_repository.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_directory_entry.dart';
import 'package:delwaqty/features/customer/home_services/presentation/pages/home_services_page.dart';

import 'helpers/service_samples.dart';

class _MockRepo extends Mock implements ServiceBookingRepository {}

class _MockDirectory extends Mock implements ServiceDirectoryRepository {}

/// Rows long enough to be the ones that break: a pharmacy with a number and a
/// New Cairo address, and a workshop whose name is the one the design lane
/// measured. An empty directory would leave the cards out of the tree, and a
/// no-overflow assertion that never meets a card is not coverage.
final List<ServiceDirectoryEntry> _directorySamples = [
  const ServiceDirectoryEntry(
    kind: ServiceDirectoryKind.pharmacy,
    id: 'ph-1',
    name: 'صيدلية العزبي',
    address: 'شارع التسعين الشمالي، التجمع الخامس، القاهرة الجديدة',
    phone: '01001234567',
    latitude: 30.0074,
    longitude: 31.4913,
    isOpen: true,
  ),
  const ServiceDirectoryEntry(
    kind: ServiceDirectoryKind.service,
    id: 'sv-1',
    name: 'ورشة صيانة تكييف وتبريد المحروسة',
    address: 'شارع التسعين الشمالي، التجمع الخامس، القاهرة الجديدة',
    isOpen: true,
  ),
];

const _phonePhysicalWidth = 1280.0;
const _phonePhysicalHeight = 2800.0;
const _phoneDpr = 2.975;
const _cutoutTop = 47.4;

Widget _buildTestApp(
  _MockRepo repo,
  _MockDirectory directory, {
  Locale locale = const Locale('en'),
  EdgeInsets padding = EdgeInsets.zero,
}) {
  return ProviderScope(
    overrides: [
      serviceBookingRepositoryProvider.overrideWithValue(repo),
      serviceDirectoryRepositoryProvider.overrideWithValue(directory),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: MediaQuery(
        data: MediaQueryData(padding: padding),
        child: const HomeServicesPage(),
      ),
    ),
  );
}

Future<void> _pumpAndAssert(
  WidgetTester tester, {
  required _MockRepo repo,
  required _MockDirectory directory,
  Size size = const Size(_phonePhysicalWidth, _phonePhysicalHeight),
  double dpr = _phoneDpr,
  double textScale = 1.0,
  Locale locale = const Locale('en'),
  EdgeInsets padding = EdgeInsets.zero,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = dpr;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  when(() => repo.getCategories()).thenAnswer((_) async => serviceSamples);
  when(
    () => directory.load(
      latitude: any(named: 'latitude'),
      longitude: any(named: 'longitude'),
    ),
  ).thenAnswer((_) async => _directorySamples);

  final trapped = <FlutterErrorDetails>[];
  final prevHandler = FlutterError.onError;
  FlutterError.onError = (details) => trapped.add(details);

  await tester.pumpWidget(
    _buildTestApp(repo, directory, locale: locale, padding: padding),
  );
  await tester.pump(const Duration(milliseconds: 500));

  FlutterError.onError = prevHandler;

  for (final details in trapped) {
    debugPrint(
      '=====DETAILS-START=====\n${details.toString()}\n=====DETAILS-END=====',
    );
  }

  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
  expect(trapped, isEmpty);
}

void main() {
  group('HomeServicesPage at real device geometry '
      '(1280x2800 @ dpr $_phoneDpr = 430x941 logical)', () {
    for (final locale in [const Locale('en'), const Locale('ar')]) {
      testWidgets('no overflow, textScale 1.0, ${locale.languageCode}', (
        tester,
      ) async {
        await _pumpAndAssert(
          tester,
          repo: _MockRepo(),
          directory: _MockDirectory(),
          locale: locale,
          padding: const EdgeInsets.only(top: _cutoutTop),
        );
      });

      testWidgets('no overflow, textScale 1.3, ${locale.languageCode}', (
        tester,
      ) async {
        await _pumpAndAssert(
          tester,
          repo: _MockRepo(),
          directory: _MockDirectory(),
          textScale: 1.3,
          locale: locale,
          padding: const EdgeInsets.only(top: _cutoutTop),
        );
      });
    }
  });

  group('HomeServicesPage common form factors (dpr 1.0)', () {
    const sizes = <(double, double)>[
      // 320dp is the width the pharmacy card was redesigned for. The page pads
      // 20dp a side, so the card here is 280dp, not 296 - 296 is 320 minus 24,
      // which is not this page's padding.
      (320, 640),
      (360, 640),
      (360, 800),
      (412, 915),
      (430, 932),
      (800, 1280),
    ];

    for (final (width, height) in sizes) {
      testWidgets('no overflow at ${width.round()}x${height.round()}', (
        tester,
      ) async {
        await _pumpAndAssert(
          tester,
          repo: _MockRepo(),
          directory: _MockDirectory(),
          size: Size(width, height),
          dpr: 1.0,
        );
      });
    }
  });
}
