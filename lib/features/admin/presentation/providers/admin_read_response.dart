import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The list decoder and retry policy for admin reads share one boundary.
/// A refused/malformed response must reach its error UI immediately. A
/// FormatException can mean either the server intentionally refused a read or
/// returned data that violates the expected shape; neither can be fixed by
/// repeating the exact same read, so both are terminal until user retry.
Duration? retryUnlessRefused(int retryCount, Object error) {
  if (error is FormatException) return null;
  if (error is PostgrestException &&
      (error.code == '42501' || error.code == 'PGRST301')) {
    return null;
  }
  return ProviderContainer.defaultRetry(retryCount, error);
}

/// Validates the row-list contract for admin RPCs before a refused or
/// malformed response can be mistaken for a successful empty result.
List<Map<String, dynamic>> decodeAdminRpcRows(Object? response) {
  if (response is! List) {
    throw const FormatException(
      'The server returned an invalid list response.',
    );
  }

  final rows = <Map<String, dynamic>>[];
  for (final value in response) {
    if (value is! Map || value['ok'] == false) {
      throw const FormatException(
        'The server returned an invalid list response.',
      );
    }
    rows.add(Map<String, dynamic>.from(value));
  }
  return rows;
}
