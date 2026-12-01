import 'package:supabase_flutter/supabase_flutter.dart';

/// Reads one non-sensitive platform setting for a non-admin client.
///
/// Migration 564 moves these values to the narrow `platform_public_config`
/// view and removes non-admin reads of `platform_settings`. Until 564 is
/// applied the view does not exist, so fall back to the base table (which the
/// pre-564 policy still allows). After 564 the view answers and the fallback
/// never runs. Returns null when neither source can be read; callers keep
/// their own default.
Future<Object?> readPublicConfigValue(
  SupabaseClient client,
  String column,
) async {
  try {
    final row = await client
        .from('platform_public_config')
        .select(column)
        .eq('id', 'default')
        .maybeSingle();
    return row?[column];
  } catch (_) {
    try {
      final row = await client
          .from('platform_settings')
          .select(column)
          .eq('id', 'default')
          .maybeSingle();
      return row?[column];
    } catch (_) {
      return null;
    }
  }
}
