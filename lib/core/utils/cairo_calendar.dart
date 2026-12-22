import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// The calendar every money screen in this app means when it says "today".
///
/// The server's money reads filter on Cairo days (`Africa/Cairo`), and the
/// client sends the calendar day it is given without converting it, so a
/// screen that decided "today" from the device clock would ask for a different
/// day than the server answers for the hour or two around midnight - and the
/// merchant would read another day's takings under today's label.
const cairoTimeZoneName = 'Africa/Cairo';

bool _timeZonesLoaded = false;

/// Africa/Cairo, with the tz database loaded on first use.
///
/// Loaded lazily because this is also reached from plain unit tests, which
/// never run the app's `initializeTimeZones()`; `getLocation` throws when the
/// database is empty, and a money screen that throws is worse than one that
/// pays for a load once.
tz.Location get cairoLocation {
  if (!_timeZonesLoaded) {
    tzdata.initializeTimeZones();
    _timeZonesLoaded = true;
  }
  return tz.getLocation(cairoTimeZoneName);
}

/// The Cairo wall clock at [at], or now when [at] is null.
tz.TZDateTime cairoTime([DateTime? at]) => at == null
    ? tz.TZDateTime.now(cairoLocation)
    : tz.TZDateTime.from(at, cairoLocation);

/// The Cairo month [at] falls in, at Cairo midnight on the first.
tz.TZDateTime cairoMonthStart([DateTime? at]) {
  final t = cairoTime(at);
  return tz.TZDateTime(cairoLocation, t.year, t.month);
}
