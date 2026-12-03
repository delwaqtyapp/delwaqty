import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// One plan as the server publishes it through `cashier_plan_catalog()`.
///
/// [priceEgp] is null when the price is not set yet: the catalog carries a
/// null for a plan the platform has not priced (six and twelve months today),
/// and the screens say the price is coming instead of inventing a number.
class CashierPlan {
  const CashierPlan({
    required this.plan,
    required this.labelAr,
    this.months,
    this.priceEgp,
  });

  factory CashierPlan.fromJson(Map<String, dynamic> json) {
    final plan = json['plan'] as String? ?? '';
    return CashierPlan(
      plan: plan,
      labelAr: json['label_ar'] as String? ?? plan,
      months: (json['months'] as num?)?.toInt(),
      // A price that is not a whole number is not a price this client can
      // show: truncating 99.5 to 99 would display money the platform never
      // set. It reads as "no price yet" instead.
      priceEgp: switch (json['price_egp']) {
        final num n when n == n.roundToDouble() => n.toInt(),
        _ => null,
      },
    );
  }

  final String plan;
  final String labelAr;
  final int? months;
  final int? priceEgp;

  bool get hasPrice => priceEgp != null;
}

/// The whole catalog: every active plan plus the public config keys.
///
/// The server owns the prices. Nothing here is a fallback price: an unknown
/// plan and an unpriced plan both answer null, so a screen can never show a
/// number the platform did not set.
class CashierPlanCatalog {
  const CashierPlanCatalog({required this.plans, required this.config});

  factory CashierPlanCatalog.fromJson(Map<String, dynamic> json) {
    final rawPlans = json['plans'];
    final rawConfig = json['config'];
    return CashierPlanCatalog(
      plans: rawPlans is List
          ? rawPlans
                .whereType<Map>()
                .map((p) => CashierPlan.fromJson(Map<String, dynamic>.from(p)))
                .toList(growable: false)
          : const [],
      config: rawConfig is Map
          ? {
              for (final e in rawConfig.entries)
                if (e.value != null) e.key.toString(): e.value.toString(),
            }
          : const {},
    );
  }

  static const empty = CashierPlanCatalog(plans: [], config: {});

  final List<CashierPlan> plans;
  final Map<String, String> config;

  CashierPlan? planFor(String plan) {
    for (final p in plans) {
      if (p.plan == plan) return p;
    }
    return null;
  }

  /// Price in EGP, or null when the plan is unknown or not priced yet.
  int? priceEgpFor(String plan) => planFor(plan)?.priceEgp;

  /// Every plan an admin may issue: everything the server publishes except the
  /// free trial. Built from the catalog so a plan added or retired server-side
  /// shows up (or disappears) without a client change.
  List<String> get issuablePlans => [
    for (final p in plans)
      if (p.plan.isNotEmpty && p.plan != 'trial') p.plan,
  ];
}

/// Reads `cashier_plan_catalog()` for the screens that show a price.
final cashierPlanCatalogProvider =
    FutureProvider.autoDispose<CashierPlanCatalog>((ref) async {
      final data = await Supabase.instance.client.rpc('cashier_plan_catalog');
      if (data is Map) {
        return CashierPlanCatalog.fromJson(Map<String, dynamic>.from(data));
      }
      return CashierPlanCatalog.empty;
    });
