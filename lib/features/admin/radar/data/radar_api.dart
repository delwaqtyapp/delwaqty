import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Level of one radar signal, computed on the server (migration 527).
enum RadarLevel { green, amber, red }

RadarLevel radarLevelFrom(Object? v) => switch (v) {
  'red' => RadarLevel.red,
  'amber' => RadarLevel.amber,
  _ => RadarLevel.green,
};

/// What kind of fix an alert needs: a bug, an operations call, or a design fix.
enum RadarClass { code, ops, ux }

RadarClass radarClassFrom(Object? v) => switch (v) {
  'code' => RadarClass.code,
  'ux' => RadarClass.ux,
  _ => RadarClass.ops,
};

String radarClassKey(RadarClass c) => switch (c) {
  RadarClass.code => 'code',
  RadarClass.ux => 'ux',
  RadarClass.ops => 'ops',
};

num _num(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;

class RadarSignal {
  const RadarSignal({
    required this.key,
    required this.value,
    required this.unit,
    required this.level,
    required this.amber,
    required this.red,
    required this.trend,
    required this.radarClass,
    required this.where,
    required this.actionEn,
    required this.actionAr,
  });

  factory RadarSignal.fromJson(Map<String, dynamic> j) => RadarSignal(
    key: '${j['key']}',
    value: _num(j['value']),
    unit: '${j['unit'] ?? ''}',
    level: radarLevelFrom(j['level']),
    amber: _num(j['threshold_amber']),
    red: _num(j['threshold_red']),
    trend: j['trend_vs_prev_window'] == null
        ? null
        : _num(j['trend_vs_prev_window']),
    radarClass: radarClassFrom(j['class']),
    where: '${j['where'] ?? ''}',
    actionEn: '${j['suggested_action_en'] ?? ''}',
    actionAr: '${j['suggested_action_ar'] ?? ''}',
  );

  final String key;
  final num value;
  final String unit;
  final RadarLevel level;
  final num amber;
  final num red;

  /// Change against the previous period; null for signals that describe the
  /// current state rather than a period.
  final num? trend;
  final RadarClass radarClass;
  final String where;
  final String actionEn;
  final String actionAr;
}

class RadarOverview {
  const RadarOverview({required this.overall, required this.signals});

  factory RadarOverview.fromJson(Map<String, dynamic> j) => RadarOverview(
    overall: radarLevelFrom(j['overall_level']),
    signals: [
      for (final s in (j['signals'] as List? ?? const []))
        RadarSignal.fromJson((s as Map).cast<String, dynamic>()),
    ],
  );

  final RadarLevel overall;
  final List<RadarSignal> signals;
}

/// One row behind a signal. The server sends masked data only.
class RadarRow {
  const RadarRow(this.data);
  final Map<String, dynamic> data;

  String get ref => '${data['ref'] ?? ''}';
  String? get status => data['status'] as String?;
  int get ageMinutes => _num(data['age_minutes']).toInt();
  String? get merchantName => data['merchant_name'] as String?;
  String? get firstName =>
      (data['customer_first_name'] ?? data['driver_first_name']) as String?;
  String? get phoneTail => data['phone_tail'] as String?;
  String? get code => data['code'] as String?;
  String? get orderId => data['order_id'] as String?;
}

/// A signal with its threshold and rule, for the owner's rules page.
class RadarRuleItem {
  const RadarRuleItem({
    required this.key,
    required this.amber,
    required this.red,
    required this.thresholdEnabled,
    required this.radarClass,
    required this.actionEn,
    required this.actionAr,
    required this.where,
    required this.ruleEnabled,
    required this.unit,
  });

  factory RadarRuleItem.fromJson(Map<String, dynamic> j) => RadarRuleItem(
    key: '${j['signal_key']}',
    amber: _num(j['amber']),
    red: _num(j['red']),
    thresholdEnabled: j['threshold_enabled'] != false,
    radarClass: radarClassFrom(j['class']),
    actionEn: '${j['suggested_action_en'] ?? ''}',
    actionAr: '${j['suggested_action_ar'] ?? ''}',
    where: '${j['where'] ?? ''}',
    ruleEnabled: j['rule_enabled'] != false,
    unit: '${j['unit'] ?? ''}',
  );

  final String key;
  final num amber;
  final num red;
  final bool thresholdEnabled;
  final RadarClass radarClass;
  final String actionEn;
  final String actionAr;
  final String where;
  final bool ruleEnabled;
  final String unit;
}

/// Owner-only radar RPCs. Every call is refused by the server for anyone else.
class RadarApi {
  RadarApi(this._client);
  final SupabaseClient _client;

  Future<RadarOverview> overview(int windowMinutes) async {
    final res = await _client.rpc(
      'radar_overview',
      params: {'p_window_minutes': windowMinutes},
    );
    return RadarOverview.fromJson((res as Map).cast<String, dynamic>());
  }

  Future<List<RadarRow>> drilldown(String signal, int windowMinutes) async {
    final res = await _client.rpc(
      'radar_drilldown',
      params: {
        'p_signal': signal,
        'p_limit': 50,
        'p_window_minutes': windowMinutes,
      },
    );
    final rows = (res as Map)['rows'] as List? ?? const [];
    return [for (final r in rows) RadarRow((r as Map).cast<String, dynamic>())];
  }

  Future<List<RadarRuleItem>> listRules() async {
    final res = await _client.rpc('radar_list_rules');
    return [
      for (final r in (res as List? ?? const []))
        RadarRuleItem.fromJson((r as Map).cast<String, dynamic>()),
    ];
  }

  Future<void> setThreshold(
    String signal,
    num amber,
    num red,
    bool enabled,
  ) async {
    await _client.rpc(
      'radar_set_threshold',
      params: {
        'p_signal': signal,
        'p_amber': amber,
        'p_red': red,
        'p_enabled': enabled,
      },
    );
  }

  Future<void> setRule(
    String signal,
    RadarClass radarClass,
    String actionEn,
    String actionAr,
    bool enabled,
  ) async {
    await _client.rpc(
      'radar_set_rule',
      params: {
        'p_signal': signal,
        'p_class': radarClassKey(radarClass),
        'p_action_en': actionEn,
        'p_action_ar': actionAr,
        'p_auto_issue': false,
        'p_enabled': enabled,
      },
    );
  }
}

final radarApiProvider = Provider<RadarApi>(
  (ref) => RadarApi(Supabase.instance.client),
);

/// Window chips: 15 min, 1 h, 24 h.
final radarWindowProvider = StateProvider<int>((ref) => 60);

final radarOverviewProvider = FutureProvider.autoDispose<RadarOverview>((ref) {
  final window = ref.watch(radarWindowProvider);
  return ref.watch(radarApiProvider).overview(window);
});

final radarDrilldownProvider = FutureProvider.autoDispose
    .family<List<RadarRow>, String>((ref, signal) {
      final window = ref.watch(radarWindowProvider);
      return ref.watch(radarApiProvider).drilldown(signal, window);
    });

final radarRulesProvider = FutureProvider.autoDispose<List<RadarRuleItem>>(
  (ref) => ref.watch(radarApiProvider).listRules(),
);
