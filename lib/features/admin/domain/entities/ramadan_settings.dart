/// 1431: Ramadan mode platform settings (admin-entered, default off).
///
/// The owner sets the Ramadan window and the daily iftar/suhoor times by
/// hand in the admin settings page; there is no astronomical calculation
/// and no prayer-times API. Nothing in the apps reads these values yet:
/// this is the settings foundation only, so with the switch off (the
/// default) platform behaviour is exactly as before. Behaviour that
/// depends on the pending Ramadan decisions (pre-order cutoff, merchant
/// capacity, captain pause, cash-settlement extension) lands separately
/// and reads these settings when it does.
library;

/// A wall-clock time of day, stored as a Postgres `time` value.
class RamadanTime {
  const RamadanTime({required this.hour, required this.minute});

  final int hour;
  final int minute;

  /// Parses `HH:MM` or `HH:MM:SS`; anything else reads as unset.
  static RamadanTime? tryParse(Object? value) {
    if (value is! String) return null;
    final parts = value.split(':');
    if (parts.length < 2 || parts.length > 3) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    return RamadanTime(hour: hour, minute: minute);
  }

  String toPayload() =>
      '${hour.toString().padLeft(2, '0')}:'
      '${minute.toString().padLeft(2, '0')}:00';

  @override
  bool operator ==(Object other) =>
      other is RamadanTime && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);
}

/// The five `platform_settings` Ramadan columns as one value.
class RamadanSettings {
  const RamadanSettings({
    this.enabled = false,
    this.startDate,
    this.endDate,
    this.iftarTime,
    this.suhoorTime,
  });

  final bool enabled;

  /// First day of Ramadan (date only), or null when not set yet.
  final DateTime? startDate;

  /// Last day of Ramadan (date only), or null when not set yet.
  final DateTime? endDate;

  final RamadanTime? iftarTime;
  final RamadanTime? suhoorTime;

  /// Reads the settings row. A row without the Ramadan keys (a database
  /// where 1431 has not applied yet) reads as off with nothing set, and a
  /// malformed stored value reads as unset rather than switching the
  /// mode on by accident.
  factory RamadanSettings.fromSettingsMap(Map<String, dynamic> data) {
    return RamadanSettings(
      enabled: data['ramadan_mode_enabled'] == true,
      startDate: _tryParseDate(data['ramadan_start_date']),
      endDate: _tryParseDate(data['ramadan_end_date']),
      iftarTime: RamadanTime.tryParse(data['ramadan_iftar_time']),
      suhoorTime: RamadanTime.tryParse(data['ramadan_suhoor_time']),
    );
  }

  static DateTime? _tryParseDate(Object? value) {
    if (value is! String) return null;
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  /// True when the window is usable: either date may be unset, but a set
  /// end date may not fall before a set start date. The database carries
  /// the same rule as a check constraint (1431); this copy exists so the
  /// admin page can name the field instead of surfacing a raw error.
  bool get hasValidRange {
    final start = startDate;
    final end = endDate;
    if (start == null || end == null) return true;
    return !end.isBefore(start);
  }

  /// The `platform_settings` columns for the settings upsert. Unset
  /// values go as null so clearing a field in the page clears the row.
  Map<String, dynamic> toPayload() {
    return {
      'ramadan_mode_enabled': enabled,
      'ramadan_start_date': _formatDate(startDate),
      'ramadan_end_date': _formatDate(endDate),
      'ramadan_iftar_time': iftarTime?.toPayload(),
      'ramadan_suhoor_time': suhoorTime?.toPayload(),
    };
  }

  static String? _formatDate(DateTime? date) {
    if (date == null) return null;
    return '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  RamadanSettings copyWith({
    bool? enabled,
    DateTime? startDate,
    bool clearStartDate = false,
    DateTime? endDate,
    bool clearEndDate = false,
    RamadanTime? iftarTime,
    bool clearIftarTime = false,
    RamadanTime? suhoorTime,
    bool clearSuhoorTime = false,
  }) {
    return RamadanSettings(
      enabled: enabled ?? this.enabled,
      startDate: clearStartDate ? null : (startDate ?? this.startDate),
      endDate: clearEndDate ? null : (endDate ?? this.endDate),
      iftarTime: clearIftarTime ? null : (iftarTime ?? this.iftarTime),
      suhoorTime: clearSuhoorTime ? null : (suhoorTime ?? this.suhoorTime),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RamadanSettings &&
      other.enabled == enabled &&
      other.startDate == startDate &&
      other.endDate == endDate &&
      other.iftarTime == iftarTime &&
      other.suhoorTime == suhoorTime;

  @override
  int get hashCode =>
      Object.hash(enabled, startDate, endDate, iftarTime, suhoorTime);
}
