import 'package:delwaqty/features/admin/domain/entities/ramadan_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RamadanSettings', () {
    test('defaults to off with no dates or times', () {
      const settings = RamadanSettings();
      expect(settings.enabled, isFalse);
      expect(settings.startDate, isNull);
      expect(settings.endDate, isNull);
      expect(settings.iftarTime, isNull);
      expect(settings.suhoorTime, isNull);
      expect(settings.hasValidRange, isTrue);
    });

    test('a settings row without ramadan keys reads as off', () {
      final settings = RamadanSettings.fromSettingsMap(const {
        'app_name': 'Delwaqty',
        'maintenance_mode': false,
      });
      expect(settings.enabled, isFalse);
      expect(settings.startDate, isNull);
      expect(settings.iftarTime, isNull);
    });

    test('parses the stored row shape', () {
      final settings = RamadanSettings.fromSettingsMap(const {
        'ramadan_mode_enabled': true,
        'ramadan_start_date': '2027-02-18',
        'ramadan_end_date': '2027-03-19',
        'ramadan_iftar_time': '17:58:00',
        'ramadan_suhoor_time': '04:12:00',
      });
      expect(settings.enabled, isTrue);
      expect(settings.startDate, DateTime(2027, 2, 18));
      expect(settings.endDate, DateTime(2027, 3, 19));
      expect(settings.iftarTime, const RamadanTime(hour: 17, minute: 58));
      expect(settings.suhoorTime, const RamadanTime(hour: 4, minute: 12));
      expect(settings.hasValidRange, isTrue);
    });

    test('accepts HH:MM times and full ISO dates', () {
      final settings = RamadanSettings.fromSettingsMap(const {
        'ramadan_mode_enabled': false,
        'ramadan_start_date': '2027-02-18T00:00:00.000',
        'ramadan_iftar_time': '17:58',
      });
      expect(settings.startDate, DateTime(2027, 2, 18));
      expect(settings.iftarTime, const RamadanTime(hour: 17, minute: 58));
    });

    test('malformed stored values read as unset, never as on', () {
      final settings = RamadanSettings.fromSettingsMap(const {
        'ramadan_mode_enabled': 'yes',
        'ramadan_start_date': 'not-a-date',
        'ramadan_iftar_time': '25:99:00',
      });
      expect(settings.enabled, isFalse);
      expect(settings.startDate, isNull);
      expect(settings.iftarTime, isNull);
    });

    test('payload round-trips through the settings row shape', () {
      const settings = RamadanSettings(
        enabled: true,
        startDate: null,
      );
      final withDates = settings.copyWith(
        startDate: DateTime(2027, 2, 18),
        endDate: DateTime(2027, 3, 19),
        iftarTime: const RamadanTime(hour: 17, minute: 58),
        suhoorTime: const RamadanTime(hour: 4, minute: 12),
      );
      expect(withDates.toPayload(), {
        'ramadan_mode_enabled': true,
        'ramadan_start_date': '2027-02-18',
        'ramadan_end_date': '2027-03-19',
        'ramadan_iftar_time': '17:58:00',
        'ramadan_suhoor_time': '04:12:00',
      });
      expect(
        RamadanSettings.fromSettingsMap(withDates.toPayload()),
        withDates,
      );
    });

    test('unset values are sent as null so clearing works', () {
      const settings = RamadanSettings();
      expect(settings.toPayload(), {
        'ramadan_mode_enabled': false,
        'ramadan_start_date': null,
        'ramadan_end_date': null,
        'ramadan_iftar_time': null,
        'ramadan_suhoor_time': null,
      });
    });

    test('an end date before the start date is an invalid range', () {
      final settings = const RamadanSettings().copyWith(
        startDate: DateTime(2027, 3, 19),
        endDate: DateTime(2027, 2, 18),
      );
      expect(settings.hasValidRange, isFalse);
    });

    test('copyWith can clear a set value back to unset', () {
      final settings = const RamadanSettings()
          .copyWith(startDate: DateTime(2027, 2, 18))
          .copyWith(clearStartDate: true);
      expect(settings.startDate, isNull);
    });
  });
}
