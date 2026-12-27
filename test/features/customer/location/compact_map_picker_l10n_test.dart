import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/features/customer/location/presentation/widgets/smart_map_picker_sheet.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _mapKey = Key('compact-map-placeholder');

class _LocaleCopy {
  const _LocaleCopy({
    required this.locale,
    required this.pick,
    required this.acquiring,
    required this.accuracy,
    required this.drag,
  });

  final Locale locale;
  final String pick;
  final String acquiring;
  final String accuracy;
  final String drag;
}

const _locales = <_LocaleCopy>[
  _LocaleCopy(
    locale: Locale('ar'),
    pick: 'اختار موقعك',
    acquiring: 'بنحمّل موقعك',
    accuracy: 'دقة ±12.4 متر',
    drag: 'حرّك الخريطة عشان تحدد المكان',
  ),
  _LocaleCopy(
    locale: Locale('de'),
    pick: 'Ort wählen',
    acquiring: 'Standortsuche läuft',
    accuracy: 'Genauigkeit ±12.4 m',
    drag: 'Ziehen, um Ort zu wählen',
  ),
  _LocaleCopy(
    locale: Locale('it'),
    pick: 'Scegli la posizione',
    acquiring: 'Cerco la posizione…',
    accuracy: 'Precisione ±12.4 m',
    drag: 'Trascina per scegliere',
  ),
  _LocaleCopy(
    locale: Locale('pl'),
    pick: 'Wybierz miejsce',
    acquiring: 'Szukam lokalizacji…',
    accuracy: 'Dokładność ±12.4 m',
    drag: 'Przeciągnij, by wybrać',
  ),
  _LocaleCopy(
    locale: Locale('ru'),
    pick: 'Выберите место',
    acquiring: 'Определяем место…',
    accuracy: 'Точность ±12.4 м',
    drag: 'Перетащите для выбора',
  ),
  _LocaleCopy(
    locale: Locale('uk'),
    pick: 'Виберіть місце',
    acquiring: 'Визначаємо місце…',
    accuracy: 'Точність ±12.4 м',
    drag: 'Перетягніть, щоб вибрати',
  ),
];

class _FixedLocation extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => const UserLocation(
    latitude: 30.0444,
    longitude: 31.2357,
    detailedAddress: 'Cairo',
    accuracyMeters: 12.4,
  );
}

Future<void> _loadCairo() async {
  final loader = FontLoader('Cairo')
    ..addFont(rootBundle.load('fonts/Cairo-400.ttf'))
    ..addFont(rootBundle.load('fonts/Cairo-700.ttf'));
  await loader.load();
}

void _setViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpPicker(WidgetTester tester, Locale locale) async {
  final container = ProviderContainer(
    overrides: [userLocationProvider.overrideWith(_FixedLocation.new)],
  );
  addTearDown(container.dispose);
  await container.read(userLocationProvider.future);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: const Scaffold(body: SmartMapPickerSheet()),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void _useMapPlaceholder() {
  SmartMapPickerSheet.debugMapOverride = (context) =>
      Container(key: _mapKey, color: Colors.green);
  SmartMapPickerSheet.debugSearchHits = null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(_loadCairo);

  tearDown(() {
    SmartMapPickerSheet.debugMapOverride = null;
    SmartMapPickerSheet.debugSearchHits = null;
    SmartMapPickerSheet.debugLockingGps = null;
    SmartMapPickerSheet.debugResolvedAddress = null;
    SmartMapPickerSheet.debugAccuracyMeters = null;
  });

  for (final copy in _locales) {
    testWidgets(
      '${copy.locale.languageCode} compact accuracy fits at 320dp/2x',
      (tester) async {
        _setViewport(tester);
        _useMapPlaceholder();
        SmartMapPickerSheet.debugLockingGps = false;
        SmartMapPickerSheet.debugResolvedAddress = 'Cairo';
        SmartMapPickerSheet.debugAccuracyMeters = 12.4;

        await _pumpPicker(tester, copy.locale);
        expect(tester.takeException(), isNull);
        final sheet = find.byType(SmartMapPickerSheet);
        final l10n = AppLocalizations.of(tester.element(sheet));
        expect(l10n.pickLocationOnMapCompact, copy.pick);
        expect(l10n.gpsAccuracyCompact('12.4'), copy.accuracy);
        expect(l10n.dragMapToRefineLocationCompact, copy.drag);
        expect(find.text(copy.pick), findsOneWidget);
        expect(find.text(copy.accuracy), findsOneWidget);
        expect(find.text(copy.drag), findsOneWidget);
        final status = tester.getRect(
          find.byKey(const Key('map-picker-compact-status')),
        );
        final statusText = tester.getRect(find.text(copy.accuracy));
        expect(statusText.left, greaterThanOrEqualTo(status.left));
        expect(statusText.right, lessThanOrEqualTo(status.right));
      },
    );

    testWidgets(
      '${copy.locale.languageCode} acquiring copy is localized at 320dp/2x',
      (tester) async {
        _setViewport(tester);
        _useMapPlaceholder();
        SmartMapPickerSheet.debugLockingGps = true;
        SmartMapPickerSheet.debugResolvedAddress = null;
        SmartMapPickerSheet.debugAccuracyMeters = null;

        await _pumpPicker(tester, copy.locale);
        expect(tester.takeException(), isNull);
        final sheet = find.byType(SmartMapPickerSheet);
        final l10n = AppLocalizations.of(tester.element(sheet));
        expect(l10n.acquiringLocationCompact, copy.acquiring);
        expect(find.text(copy.acquiring), findsOneWidget);
        expect(l10n.dragMapToRefineLocationCompact, copy.drag);
        expect(find.text(copy.drag), findsOneWidget);
        expect(find.byKey(_mapKey), findsOneWidget);
      },
    );
  }
}
