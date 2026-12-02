/// Null-tolerant row parsing (Area A finding 25).
///
/// Supabase rows are untrusted input: one bad row (a null id, a malformed
/// date, a wrong-typed number) must never fail a whole list. [parseListSafely]
/// logs the bad row and skips it; single-row reads return null + log.
/// Pure Dart: no Flutter or Supabase imports, so unit tests can use it
/// without the app harness.
List<T> parseListSafely<T>(
  Iterable<dynamic> rows,
  T? Function(Map<String, dynamic> row) parse, {
  void Function(Object error, Map<String, dynamic> row)? onBadRow,
}) {
  final out = <T>[];
  for (final raw in rows) {
    final row = raw is Map<String, dynamic>
        ? raw
        : raw is Map
        ? Map<String, dynamic>.from(raw)
        : null;
    if (row == null) {
      onBadRow?.call(
        const FormatException('row is not a map'),
        const <String, dynamic>{},
      );
      continue;
    }
    try {
      final value = parse(row);
      if (value != null) out.add(value);
    } catch (e) {
      onBadRow?.call(e, row);
    }
  }
  return out;
}

/// Required id: null or blank means the row is unusable — skip it.
String? safeId(Map<String, dynamic> row, String key) {
  final v = row[key];
  if (v == null) return null;
  final s = v.toString();
  return s.isEmpty ? null : s;
}

String safeString(
  Map<String, dynamic> row,
  String key, [
  String fallback = '',
]) {
  final v = row[key];
  return v == null ? fallback : v.toString();
}

double safeDouble(Map<String, dynamic> row, String key, [double fallback = 0]) {
  final v = row[key];
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? fallback;
  return fallback;
}

int safeInt(Map<String, dynamic> row, String key, [int fallback = 0]) {
  final v = row[key];
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

DateTime? safeDateTime(Map<String, dynamic> row, String key) {
  final v = row[key];
  if (v == null) return null;
  if (v is DateTime) return v;
  return DateTime.tryParse(v.toString());
}
