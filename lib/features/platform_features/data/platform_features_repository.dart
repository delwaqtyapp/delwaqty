import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// One switchable platform feature, as the server describes it.
class PlatformFeature {
  const PlatformFeature({
    required this.key,
    required this.enabled,
    required this.title,
    required this.summary,
    required this.onEffect,
    required this.offEffect,
    required this.isMoney,
    this.holdings,
    this.lastChange,
  });

  factory PlatformFeature.fromJson(Map<String, dynamic> row) => PlatformFeature(
    key: row['key'] as String,
    enabled: row['enabled'] == true,
    title: row['title'] as String? ?? '',
    summary: row['summary'] as String? ?? '',
    onEffect: row['on_effect'] as String? ?? '',
    offEffect: row['off_effect'] as String? ?? '',
    isMoney: row['is_money'] == true,
    holdings: row['holdings'] is Map
        ? Map<String, dynamic>.from(row['holdings'] as Map)
        : null,
    lastChange: row['last_change'] is Map
        ? Map<String, dynamic>.from(row['last_change'] as Map)
        : null,
  );

  final String key, title, summary, onEffect, offEffect;
  final bool enabled, isMoney;

  /// Balances the feature holds for other people (owner reads only).
  final Map<String, dynamic>? holdings;

  /// Who flipped it last, when and why (owner reads only).
  final Map<String, dynamic>? lastChange;
}

/// The server asked for a confirmation before turning a feature off, because
/// it holds balances. [holdings] names them.
class FeatureHoldingsConfirmation implements Exception {
  const FeatureHoldingsConfirmation(this.holdings);
  final Map<String, dynamic> holdings;
}

class PlatformFeatureException implements Exception {
  const PlatformFeatureException(this.code);
  final String code;
  @override
  String toString() => 'PlatformFeatureException($code)';
}

typedef FeatureRpc = Future<Object?> Function(
  String name,
  Map<String, dynamic> params,
);

class PlatformFeaturesRepository {
  PlatformFeaturesRepository({FeatureRpc? call})
    : _call =
          call ??
          ((name, params) =>
              Supabase.instance.client.rpc(name, params: params));

  final FeatureRpc _call;

  Future<List<PlatformFeature>> list() async {
    final raw = await _call('get_platform_features', const {});
    if (raw is! Map || raw['ok'] != true) {
      throw PlatformFeatureException(
        raw is Map ? (raw['code'] as String? ?? 'UNKNOWN') : 'INVALID_RESPONSE',
      );
    }
    return (raw['features'] as List)
        .map(
          (e) => PlatformFeature.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList(growable: false);
  }

  /// Flips a feature. Turning off while the feature holds balances throws
  /// [FeatureHoldingsConfirmation] first; call again with
  /// `confirmHoldings: true` once the owner has read it.
  Future<void> set(
    String key,
    bool enabled, {
    required String reason,
    bool confirmHoldings = false,
  }) async {
    final raw = await _call('set_platform_feature', {
      'p_key': key,
      'p_enabled': enabled,
      'p_reason': reason,
      'p_confirm_holdings': confirmHoldings,
    });
    if (raw is! Map) throw const PlatformFeatureException('INVALID_RESPONSE');
    if (raw['ok'] == true) return;
    final code = raw['code'] as String? ?? 'UNKNOWN';
    if (code == 'CONFIRM_HOLDINGS') {
      throw FeatureHoldingsConfirmation(
        raw['holdings'] is Map
            ? Map<String, dynamic>.from(raw['holdings'] as Map)
            : const {},
      );
    }
    throw PlatformFeatureException(code);
  }
}

final platformFeaturesRepositoryProvider = Provider<PlatformFeaturesRepository>(
  (ref) => PlatformFeaturesRepository(),
);

/// Every feature and its state. Refreshed by `ref.invalidate`.
final platformFeaturesProvider =
    FutureProvider.autoDispose<List<PlatformFeature>>(
      (ref) => ref.watch(platformFeaturesRepositoryProvider).list(),
    );

/// True when the feature is on. A feature that cannot be read is off: a screen
/// that cannot prove its feature is on must not show it.
final platformFeatureEnabledProvider = Provider.autoDispose
    .family<bool, String>((ref, key) {
      final all = ref.watch(platformFeaturesProvider).asData?.value;
      if (all == null) return false;
      for (final f in all) {
        if (f.key == key) return f.enabled;
      }
      return false;
    });
