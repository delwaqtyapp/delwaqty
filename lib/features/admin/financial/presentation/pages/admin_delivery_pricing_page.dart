import 'dart:async';

import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/units/selling_units.dart' show roundEgp;
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';

/// Delivery-fee pricing is set by the platform admin only (1383). The page
/// reads the current mode and automatic rate through
/// `admin_get_delivery_pricing_config`; every write goes through the admin
/// RPCs so the server stays the single source of truth for permission,
/// bounds and the 15 EGP floor.

const String kPricingModeManual = 'manual';
const String kPricingModeGoogleAuto = 'google_auto';

/// The delivery fee never drops below this, in either mode.
const double kDeliveryMinimumFee = 15;
const double kMaxPricingFee = 500;
const double kMaxPricingPerKm = 50;

/// Current pricing configuration as read from the server.
class DeliveryPricingConfig {
  const DeliveryPricingConfig({
    required this.mode,
    required this.manualPrice,
    required this.baseFee,
    required this.perKm,
    required this.minimumFee,
  });

  final String mode;
  final double manualPrice;
  final double baseFee;
  final double perKm;
  final double minimumFee;

  bool get isManual => mode != kPricingModeGoogleAuto;
}

/// One manual pricing rule: a fixed fee for one shop or one region.
class DeliveryPricingRule {
  const DeliveryPricingRule({
    required this.id,
    required this.scopeType,
    required this.amount,
    required this.isActive,
    this.merchantId,
    this.merchantName,
    this.regionId,
    this.regionNameAr,
    this.regionType,
  });

  factory DeliveryPricingRule.fromJson(Map<String, dynamic> json) {
    return DeliveryPricingRule(
      id: '${json['id']}',
      scopeType: '${json['scope_type']}',
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      isActive: json['is_active'] as bool? ?? true,
      merchantId: json['merchant_id'] as String?,
      merchantName: json['merchant_name'] as String?,
      regionId: json['region_id'] as String?,
      regionNameAr: json['region_name_ar'] as String?,
      regionType: json['region_type'] as String?,
    );
  }

  final String id;

  /// 'shop' or 'region'.
  final String scopeType;
  final double amount;
  final bool isActive;
  final String? merchantId;
  final String? merchantName;
  final String? regionId;
  final String? regionNameAr;

  /// Region type code (governorate, markaz, city, village, ...).
  final String? regionType;

  bool get isShop => scopeType == 'shop';

  String get displayName =>
      isShop ? (merchantName ?? '') : (regionNameAr ?? '');
}

/// Display order mirrors server precedence: shop first, then the deepest
/// region units, then the wider ones, then governorate. Lower sorts first.
/// The depth bands follow the geo levels the resolver walks (513: village/
/// area deepest, markaz/district/new_city above them, governorate last);
/// ezba/nagaa rank with village — they are sub-village units and keep the
/// right band if pricing search ever offers them.
int rulePrecedenceRank(DeliveryPricingRule rule) {
  if (rule.isShop) return 0;
  return switch (rule.regionType) {
    'village' || 'area' || 'ezba' || 'nagaa' => 1,
    'city' || 'district' || 'new_city' || 'markaz' => 2,
    'governorate' => 3,
    _ => 4,
  };
}

List<DeliveryPricingRule> sortRulesByPrecedence(
  List<DeliveryPricingRule> rules,
) {
  final sorted = [...rules];
  sorted.sort((a, b) {
    final byRank = rulePrecedenceRank(a).compareTo(rulePrecedenceRank(b));
    if (byRank != 0) return byRank;
    return a.displayName.compareTo(b.displayName);
  });
  return sorted;
}

/// A search hit for the rule form: a shop or a region.
class PricingTargetOption {
  const PricingTargetOption({
    required this.id,
    required this.name,
    this.regionType,
    this.parentNameAr,
  });

  final String id;
  final String name;
  final String? regionType;
  final String? parentNameAr;
}

/// Maps Arabic-Indic and Persian digits to ASCII and resolves the decimal
/// separator. A comma or Arabic comma counts as a decimal point only when it
/// is the single separator with 1-2 digits after it ("1,5"). Anything else
/// ("1,500", "1,5,5", "1.5,5") returns null so a typo never changes the price.
String? normalizePricingNumber(String v) {
  final b = StringBuffer();
  for (final r in v.trim().runes) {
    if (r >= 0x0660 && r <= 0x0669) {
      b.write(r - 0x0660); // Arabic-Indic digits
    } else if (r >= 0x06F0 && r <= 0x06F9) {
      b.write(r - 0x06F0); // Persian digits
    } else if (r == 0x066B) {
      b.write('.'); // Arabic decimal separator
    } else if (r == 0x060C) {
      b.write(','); // Arabic comma
    } else {
      b.writeCharCode(r);
    }
  }
  final t = b.toString();
  final commas = ','.allMatches(t).length;
  if (commas == 0) return t;
  if (commas > 1 || t.contains('.')) return null;
  final trailing = t.length - t.indexOf(',') - 1;
  if (trailing < 1 || trailing > 2) return null;
  return t.replaceFirst(',', '.');
}

double? _parseNumber(String v) {
  final n = normalizePricingNumber(v);
  if (n == null) return null;
  final parsed = double.tryParse(n);
  return (parsed == null || !parsed.isFinite) ? null : parsed;
}

/// A manual fee (default price or rule amount). The 15 EGP floor is a hard
/// minimum, so a lower entry is rejected here instead of being silently
/// raised by the server.
double? parseManualFee(String v) {
  final parsed = _parseNumber(v);
  if (parsed == null || parsed < kDeliveryMinimumFee) return null;
  if (parsed > kMaxPricingFee) return null;
  return parsed;
}

/// The automatic rate for the food_delivery row. Returns null when invalid.
({double baseFee, double perKm})? parseAutoRate({
  required String baseFee,
  required String perKm,
}) {
  final base = _parseNumber(baseFee);
  final km = _parseNumber(perKm);
  if (base == null || km == null) return null;
  if (base < 0 || base > kMaxPricingFee) return null;
  if (km < 0 || km > kMaxPricingPerKm) return null;
  return (baseFee: base, perKm: km);
}

/// Automatic fare for a road distance, same formula as the server:
/// max(15, base + per_km x km).
double autoDeliveryFare({
  required double baseFee,
  required double perKm,
  required double km,
}) {
  final fee = baseFee + perKm * km;
  final floored = fee < kDeliveryMinimumFee ? kDeliveryMinimumFee : fee;
  return roundEgp(floored);
}

/// Writes, as injectable functions so tests can drive the page without a
/// server. Each maps 1:1 to an admin RPC.
class DeliveryPricingActions {
  const DeliveryPricingActions({
    required this.setMode,
    required this.upsertRule,
    required this.deleteRule,
    required this.searchMerchants,
    required this.searchRegions,
    required this.setAutoRate,
  });

  /// admin_set_delivery_pricing(p_mode, p_price).
  final Future<void> Function(String mode, double price) setMode;

  /// admin_upsert_delivery_pricing_rule(p_scope_type, p_merchant_id,
  /// p_region_id, p_amount). Shop scope passes merchantId only, region
  /// scope passes regionId only.
  final Future<void> Function({
    required String scopeType,
    String? merchantId,
    String? regionId,
    required double amount,
  })
  upsertRule;

  /// admin_delete_delivery_pricing_rule(p_id).
  final Future<void> Function(String id) deleteRule;

  /// admin_search_pricing_merchants(p_query), at most 20 rows.
  final Future<List<PricingTargetOption>> Function(String query)
  searchMerchants;

  /// admin_search_pricing_regions(p_query), at most 20 rows.
  final Future<List<PricingTargetOption>> Function(String query) searchRegions;

  /// admin_set_delivery_auto_rate(p_base_fee, p_per_km).
  final Future<void> Function(double baseFee, double perKm) setAutoRate;
}

final deliveryPricingActionsProvider = Provider<DeliveryPricingActions>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return DeliveryPricingActions(
    setMode: (mode, price) async {
      await client.rpc(
        'admin_set_delivery_pricing',
        params: {'p_mode': mode, 'p_price': price},
      );
    },
    upsertRule:
        ({required scopeType, merchantId, regionId, required amount}) async {
          await client.rpc(
            'admin_upsert_delivery_pricing_rule',
            params: {
              'p_scope_type': scopeType,
              'p_merchant_id': merchantId,
              'p_region_id': regionId,
              'p_amount': amount,
            },
          );
        },
    deleteRule: (id) async {
      await client.rpc(
        'admin_delete_delivery_pricing_rule',
        params: {'p_id': id},
      );
    },
    searchMerchants: (query) async {
      final res = await client.rpc(
        'admin_search_pricing_merchants',
        params: {'p_query': query},
      );
      return [
        for (final row in (res as List? ?? const []))
          PricingTargetOption(
            id: '${(row as Map)['id']}',
            name: '${row['name'] ?? ''}',
          ),
      ];
    },
    searchRegions: (query) async {
      final res = await client.rpc(
        'admin_search_pricing_regions',
        params: {'p_query': query},
      );
      return [
        for (final row in (res as List? ?? const []))
          PricingTargetOption(
            id: '${(row as Map)['id']}',
            name: '${row['name_ar'] ?? ''}',
            regionType: row['type'] as String?,
            parentNameAr: row['parent_name_ar'] as String?,
          ),
      ];
    },
    setAutoRate: (baseFee, perKm) async {
      await client.rpc(
        'admin_set_delivery_auto_rate',
        params: {'p_base_fee': baseFee, 'p_per_km': perKm},
      );
    },
  );
});

final adminDeliveryPricingConfigProvider =
    FutureProvider.autoDispose<DeliveryPricingConfig>((ref) async {
      final client = ref.watch(supabaseClientProvider);
      // Read through the RPC: the delivery_pricing table policy admits
      // only country admins, so a direct select silently fell back to
      // defaults for other admins. The RPC returns the real config to
      // any admin; writes stay behind the server gate.
      final res = await client.rpc('admin_get_delivery_pricing_config');
      final row = res is Map ? Map<String, dynamic>.from(res) : null;
      double numOf(String key, double fallback) =>
          (row?[key] as num?)?.toDouble() ?? fallback;
      return DeliveryPricingConfig(
        mode: row?['mode'] as String? ?? kPricingModeManual,
        manualPrice: numOf('manual_price', kDeliveryMinimumFee),
        baseFee: numOf('base_fee', 0),
        perKm: numOf('per_km', 0),
        minimumFee: numOf('minimum_fee', kDeliveryMinimumFee),
      );
    });

final adminDeliveryPricingRulesProvider =
    FutureProvider.autoDispose<List<DeliveryPricingRule>>((ref) async {
      final res = await ref
          .watch(supabaseClientProvider)
          .rpc('admin_list_delivery_pricing_rules');
      final rules = [
        for (final row in (res as List? ?? const []))
          DeliveryPricingRule.fromJson(Map<String, dynamic>.from(row as Map)),
      ];
      return sortRulesByPrecedence(rules);
    });

/// True exactly when the server gate (SETTINGS_EDIT at platform scope)
/// lets this admin write pricing. The predicate lives on the server
/// (admin_can_edit_delivery_pricing) so the page and the RPCs can never
/// disagree about who may edit.
final adminCanEditDeliveryPricingProvider = FutureProvider.autoDispose<bool>((
  ref,
) async {
  final client = ref.watch(supabaseClientProvider);
  if (client.auth.currentUser == null) return false;
  try {
    final res = await client.rpc('admin_can_edit_delivery_pricing');
    return res == true;
  } catch (_) {
    return false;
  }
});

String regionTypeLabel(AppLocalizations l10n, String? code) => switch (code) {
  'country' => l10n.regionCountry,
  'governorate' => l10n.regionGovernorate,
  'markaz' => l10n.regionCenter,
  'district' => l10n.regionDistrict,
  'city' => l10n.regionCity,
  'new_city' => l10n.regionNewCity,
  'village' => l10n.regionVillage,
  'area' => l10n.regionArea,
  'ezba' => l10n.regionEzba,
  'nagaa' => l10n.regionNagaa,
  _ => code ?? '',
};

class AdminDeliveryPricingPage extends ConsumerWidget {
  const AdminDeliveryPricingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final config = ref.watch(adminDeliveryPricingConfigProvider);
    final canEdit =
        ref.watch(adminCanEditDeliveryPricingProvider).value ?? false;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.adminDeliveryPricing),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              ref.invalidate(adminDeliveryPricingConfigProvider);
              ref.invalidate(adminDeliveryPricingRulesProvider);
            },
          ),
        ],
      ),
      body: config.when(
        loading: () => const Center(child: AppLoaderCircular()),
        error: (e, _) => PremiumEmptyState(
          art: GenieKind.error,
          icon: Icons.error_outline,
          title: l10n.error,
          message: appErrorText(context, e),
        ),
        data: (cfg) => ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Text(
                l10n.adminDeliveryPricingNote,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (!canEdit)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Text(
                  l10n.adminPricingReadOnly,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.error),
                ),
              ),
            _ModeCard(config: cfg, canEdit: canEdit),
            const SizedBox(height: 12),
            _ManualRulesCard(isActiveMode: cfg.isManual, canEdit: canEdit),
            const SizedBox(height: 12),
            _AutoRateCard(config: cfg, canEdit: canEdit),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.isActiveMode = false});

  final String title;
  final bool isActiveMode;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
        if (isActiveMode)
          Chip(
            avatar: const Icon(Icons.check_circle_rounded, size: 16),
            label: Text(l10n.adminPricingActiveSection),
            visualDensity: VisualDensity.compact,
          ),
      ],
    );
  }
}

class _ModeCard extends ConsumerStatefulWidget {
  const _ModeCard({required this.config, required this.canEdit});

  final DeliveryPricingConfig config;
  final bool canEdit;

  @override
  ConsumerState<_ModeCard> createState() => _ModeCardState();
}

class _ModeCardState extends ConsumerState<_ModeCard> {
  late String _mode;
  late final TextEditingController _price;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _mode = widget.config.mode;
    _price = TextEditingController(
      text: _formatAmount(widget.config.manualPrice),
    );
  }

  @override
  void didUpdateWidget(_ModeCard old) {
    super.didUpdateWidget(old);
    if (!_saving) {
      _mode = widget.config.mode;
      _price.text = _formatAmount(widget.config.manualPrice);
    }
  }

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  void _revertToSaved() {
    setState(() {
      _mode = widget.config.mode;
      _price.text = _formatAmount(widget.config.manualPrice);
    });
  }

  Future<void> _apply(String mode) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final price = parseManualFee(_price.text);
    if (price == null) {
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.adminPricingAmountInvalid)),
      );
      _revertToSaved();
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.adminPricingConfirmModeTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              mode == kPricingModeGoogleAuto
                  ? l10n.adminPricingConfirmModeAuto
                  : l10n.adminPricingConfirmModeManual,
            ),
            const SizedBox(height: 8),
            Text(l10n.adminPricingConfirmNewOnly),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) {
      _revertToSaved();
      return;
    }
    setState(() {
      _mode = mode;
      _saving = true;
    });
    try {
      await ref.read(deliveryPricingActionsProvider).setMode(mode, price);
      ref.invalidate(adminDeliveryPricingConfigProvider);
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.adminPricingSaved)),
      );
    } catch (e) {
      _revertToSaved();
      if (mounted) {
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final editable = widget.canEdit && !_saving;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(title: l10n.adminPricingModeTitle),
          const SizedBox(height: 8),
          Text(
            l10n.adminPricingModeCurrent(
              _mode == kPricingModeGoogleAuto
                  ? l10n.adminPricingModeAuto
                  : l10n.adminPricingModeManual,
            ),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: kPricingModeManual,
                  icon: const Icon(Icons.tune_rounded),
                  label: Text(l10n.adminPricingModeManual),
                ),
                ButtonSegment(
                  value: kPricingModeGoogleAuto,
                  icon: const Icon(Icons.route_rounded),
                  label: Text(l10n.adminPricingModeAuto),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: editable
                  ? (selection) => _apply(selection.first)
                  : null,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _mode == kPricingModeGoogleAuto
                ? l10n.adminPricingModeAutoHint
                : l10n.adminPricingModeManualHint,
            style: theme.textTheme.bodySmall,
          ),
          if (_mode == kPricingModeManual) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _price,
              enabled: editable,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: l10n.adminPricingDefaultPrice,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: editable ? () => _apply(_mode) : null,
                child: _saving
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l10n.save),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ManualRulesCard extends ConsumerStatefulWidget {
  const _ManualRulesCard({required this.isActiveMode, required this.canEdit});

  final bool isActiveMode;
  final bool canEdit;

  @override
  ConsumerState<_ManualRulesCard> createState() => _ManualRulesCardState();
}

class _ManualRulesCardState extends ConsumerState<_ManualRulesCard> {
  String _scope = 'shop';
  final _search = TextEditingController();
  final _amount = TextEditingController();
  PricingTargetOption? _selected;
  List<PricingTargetOption> _results = const [];

  /// The hits the current selection was picked from. Deleting the chip
  /// restores them at once and re-runs the same query, so the admin lands
  /// back on their search instead of a false "no results".
  List<PricingTargetOption> _resultsBeforeSelect = const [];
  bool _searching = false;
  bool _saving = false;
  Timer? _debounce;
  int _searchToken = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _onQueryChanged(String query) {
    _debounce?.cancel();
    final token = ++_searchToken;
    if (query.trim().length < 2) {
      setState(() => _results = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      setState(() => _searching = true);
      try {
        final actions = ref.read(deliveryPricingActionsProvider);
        final results = _scope == 'shop'
            ? await actions.searchMerchants(query.trim())
            : await actions.searchRegions(query.trim());
        if (mounted && token == _searchToken) {
          setState(() => _results = results);
        }
      } catch (_) {
        if (mounted && token == _searchToken) {
          setState(() => _results = const []);
        }
      } finally {
        if (mounted && token == _searchToken) {
          setState(() => _searching = false);
        }
      }
    });
  }

  Future<void> _addRule() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final selected = _selected;
    if (selected == null) {
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.adminPricingSelectTarget)),
      );
      return;
    }
    final amount = parseManualFee(_amount.text);
    if (amount == null) {
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.adminPricingAmountInvalid)),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(deliveryPricingActionsProvider)
          .upsertRule(
            scopeType: _scope,
            merchantId: _scope == 'shop' ? selected.id : null,
            regionId: _scope == 'region' ? selected.id : null,
            amount: amount,
          );
      ref.invalidate(adminDeliveryPricingRulesProvider);
      if (mounted) {
        setState(() {
          _selected = null;
          _results = const [];
          _resultsBeforeSelect = const [];
          _search.clear();
          _amount.clear();
        });
      }
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.adminPricingRuleSaved)),
      );
    } catch (e) {
      if (mounted) {
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteRule(DeliveryPricingRule rule) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.adminPricingDeleteRuleTitle),
        content: Text(l10n.adminPricingDeleteRuleBody(rule.displayName)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(deliveryPricingActionsProvider).deleteRule(rule.id);
      ref.invalidate(adminDeliveryPricingRulesProvider);
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.adminPricingRuleDeleted)),
      );
    } catch (e) {
      if (mounted) {
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final rules = ref.watch(adminDeliveryPricingRulesProvider);
    final editable = widget.canEdit && !_saving;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(
            title: l10n.adminPricingRulesTitle,
            isActiveMode: widget.isActiveMode,
          ),
          const SizedBox(height: 8),
          Text(l10n.adminPricingPrecedence, style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          rules.when(
            loading: () => const Center(child: AppLoaderCircular()),
            error: (e, _) => Text(
              appErrorText(context, e),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
            data: (list) => list.isEmpty
                ? Text(
                    l10n.adminPricingNoRules,
                    style: theme.textTheme.bodyMedium,
                  )
                : Column(
                    children: [
                      for (final rule in list)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            rule.isShop
                                ? Icons.storefront_rounded
                                : Icons.place_rounded,
                          ),
                          title: Text(rule.displayName),
                          subtitle: Text(
                            [
                              if (rule.isShop)
                                l10n.adminPricingScopeShop
                              else
                                regionTypeLabel(l10n, rule.regionType),
                              if (!rule.isActive) l10n.adminPricingRuleInactive,
                            ].join(' · '),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                l10n.adminPricingAmountEgp(
                                  _formatAmount(rule.amount),
                                ),
                                style: theme.textTheme.titleSmall,
                              ),
                              if (widget.canEdit)
                                IconButton(
                                  tooltip: l10n.delete,
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: _saving
                                      ? null
                                      : () => _deleteRule(rule),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          if (widget.canEdit) ...[
            const Divider(height: 24),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: 'shop',
                  icon: const Icon(Icons.storefront_rounded),
                  label: Text(l10n.adminPricingScopeShop),
                ),
                ButtonSegment(
                  value: 'region',
                  icon: const Icon(Icons.place_rounded),
                  label: Text(l10n.adminPricingScopeRegion),
                ),
              ],
              selected: {_scope},
              onSelectionChanged: editable
                  ? (selection) => setState(() {
                      _scope = selection.first;
                      _selected = null;
                      _results = const [];
                      _resultsBeforeSelect = const [];
                      _search.clear();
                    })
                  : null,
            ),
            const SizedBox(height: 12),
            if (_selected == null) ...[
              TextField(
                controller: _search,
                enabled: editable,
                onChanged: _onQueryChanged,
                decoration: InputDecoration(
                  labelText: _scope == 'shop'
                      ? l10n.adminPricingSearchShopHint
                      : l10n.adminPricingSearchRegionHint,
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: _searching
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.search_rounded),
                ),
              ),
              if (_results.isNotEmpty)
                for (final option in _results)
                  Material(
                    type: MaterialType.transparency,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        _scope == 'shop'
                            ? Icons.storefront_rounded
                            : Icons.place_rounded,
                      ),
                      title: Text(option.name),
                      subtitle: _scope == 'region'
                          ? Text(
                              [
                                regionTypeLabel(l10n, option.regionType),
                                if ((option.parentNameAr ?? '').isNotEmpty)
                                  option.parentNameAr!,
                              ].join(' · '),
                            )
                          : null,
                      onTap: () => setState(() {
                        _resultsBeforeSelect = _results;
                        _selected = option;
                        _results = const [];
                      }),
                    ),
                  )
              else if (!_searching && _search.text.trim().length >= 2)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    l10n.adminPricingSearchEmpty,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            ] else
              InputChip(
                avatar: Icon(
                  _scope == 'shop'
                      ? Icons.storefront_rounded
                      : Icons.place_rounded,
                  size: 18,
                ),
                label: Text(
                  _scope == 'region'
                      ? '${_selected!.name} · ${regionTypeLabel(l10n, _selected!.regionType)}'
                      : _selected!.name,
                ),
                onDeleted: editable
                    ? () {
                        setState(() {
                          _selected = null;
                          _results = _resultsBeforeSelect;
                        });
                        // Refresh the restored hits with the same query;
                        // the debounce leaves them on screen meanwhile.
                        _onQueryChanged(_search.text);
                      }
                    : null,
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              enabled: editable,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: l10n.adminPricingRuleAmount,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: editable ? _addRule : null,
                child: _saving
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l10n.adminPricingAddRule),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AutoRateCard extends ConsumerStatefulWidget {
  const _AutoRateCard({required this.config, required this.canEdit});

  final DeliveryPricingConfig config;
  final bool canEdit;

  @override
  ConsumerState<_AutoRateCard> createState() => _AutoRateCardState();
}

class _AutoRateCardState extends ConsumerState<_AutoRateCard> {
  late final TextEditingController _base;
  late final TextEditingController _perKm;
  final _exampleKm = TextEditingController(text: '5');
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _base = TextEditingController(text: _formatAmount(widget.config.baseFee));
    _perKm = TextEditingController(text: _formatAmount(widget.config.perKm));
    for (final c in [_base, _perKm, _exampleKm]) {
      c.addListener(_refreshPreview);
    }
  }

  @override
  void didUpdateWidget(_AutoRateCard old) {
    super.didUpdateWidget(old);
    if (!_saving) {
      _base.text = _formatAmount(widget.config.baseFee);
      _perKm.text = _formatAmount(widget.config.perKm);
    }
  }

  @override
  void dispose() {
    for (final c in [_base, _perKm, _exampleKm]) {
      c.removeListener(_refreshPreview);
      c.dispose();
    }
    super.dispose();
  }

  void _refreshPreview() => setState(() {});

  void _revertToSaved() {
    setState(() {
      _base.text = _formatAmount(widget.config.baseFee);
      _perKm.text = _formatAmount(widget.config.perKm);
    });
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final rate = parseAutoRate(baseFee: _base.text, perKm: _perKm.text);
    if (rate == null) {
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.adminPricingAutoInvalid)),
      );
      _revertToSaved();
      return;
    }
    final fare = autoDeliveryFare(
      baseFee: rate.baseFee,
      perKm: rate.perKm,
      km: 5,
    ).toStringAsFixed(2);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.adminPricingConfirmTitle('food_delivery')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.adminPricingPreviewFare('5', fare)),
            const SizedBox(height: 8),
            Text(l10n.adminPricingConfirmNewOnly),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(deliveryPricingActionsProvider)
          .setAutoRate(rate.baseFee, rate.perKm);
      ref.invalidate(adminDeliveryPricingConfigProvider);
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.adminPricingSaved)),
      );
    } catch (e) {
      _revertToSaved();
      if (mounted) {
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final editable = widget.canEdit && !_saving;
    final rate = parseAutoRate(baseFee: _base.text, perKm: _perKm.text);
    final km = _parseNumber(_exampleKm.text);
    final preview = (rate != null && km != null && km >= 0)
        ? autoDeliveryFare(baseFee: rate.baseFee, perKm: rate.perKm, km: km)
        : null;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(
            title: l10n.adminPricingAutoTitle,
            isActiveMode: !widget.config.isManual,
          ),
          const SizedBox(height: 8),
          Text(l10n.adminPricingAutoFormula, style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          TextField(
            controller: _base,
            enabled: editable,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: l10n.adminPricingBaseFee,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _perKm,
            enabled: editable,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: l10n.adminPricingPerKm,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _exampleKm,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: l10n.adminPricingExampleDistance,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            preview == null
                ? l10n.adminPricingAutoInvalid
                : l10n.adminPricingPreviewFare(
                    _exampleKm.text.trim(),
                    preview.toStringAsFixed(2),
                  ),
            style: theme.textTheme.titleSmall?.copyWith(
              color: preview == null ? theme.colorScheme.error : null,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: editable ? _save : null,
              child: _saving
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.save),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatAmount(double v) =>
    v == v.roundToDouble() ? '${v.toInt()}' : '$v';
