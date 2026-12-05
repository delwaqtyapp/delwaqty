import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/presentation/widgets/intelligence_stat_grid.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/admin/financial/data/demo_shop_removal_api.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';

class AdminOwnerDashboardPage extends ConsumerWidget {
  const AdminOwnerDashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final collections = ref.watch(platformCollectionAuditProvider);
    final settlements = ref.watch(platformSettlementAuditProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.globalFinancialAudit),
        // Base the title on the theme's titleLarge, NOT the theme's
        // AppBar titleTextStyle: that slot is a bare AppTextStyles token
        // (no fontFamily) and REPLACES the ambient style, so the title
        // renders as tofu in tests / the wrong font on device (P3
        // lesson). The theme entry is the same token merged over the
        // Cairo base; colour + weight mirror the theme's titleTextStyle.
        titleTextStyle: Theme.of(context).textTheme.titleLarge
            ?.copyWith(color: cs.onSurface, fontWeight: FontWeight.w800),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              ref.invalidate(platformCollectionAuditProvider);
              ref.invalidate(platformSettlementAuditProvider);
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(platformCollectionAuditProvider);
          ref.invalidate(platformSettlementAuditProvider);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // P5 (§3.5): demo-shop removal — owner only, counter updates
              // on every hide / restore / purge. Rendered first, above the
              // money sections.
              const _DemoShopsSection(),
              const SizedBox(height: 24),
              _SectionTitle(l10n.platformCollectionsAllRegions),
              const SizedBox(height: 12),
              collections.when(
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: AppLoaderCircular(),
                  ),
                ),
                error: (e, _) => PremiumCard(
                  child: PremiumEmptyState(
                    art: GenieKind.error,
                    icon: Icons.error_outline_rounded,
                    title: l10n.error,
                    message: appErrorText(context, e),
                  ),
                ),
                data: (data) =>
                    _CollectionsSection(data: data, cs: cs, l10n: l10n),
              ),
              const SizedBox(height: 24),
              _SectionTitle(l10n.platformSettlementsAllRegions),
              const SizedBox(height: 12),
              settlements.when(
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: AppLoaderCircular(),
                  ),
                ),
                error: (e, _) => PremiumCard(
                  child: PremiumEmptyState(
                    art: GenieKind.error,
                    icon: Icons.error_outline_rounded,
                    title: l10n.error,
                    message: appErrorText(context, e),
                  ),
                ),
                data: (data) =>
                    _SettlementsSection(data: data, cs: cs, l10n: l10n),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.titleMedium
        ?.copyWith(fontWeight: FontWeight.bold),
  );
}

class _CollectionsSection extends StatelessWidget {
  const _CollectionsSection({
    required this.data,
    required this.cs,
    required this.l10n,
  });
  final Map<String, dynamic> data;
  final ColorScheme cs;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final summary = (data['summary'] as Map?)?.cast<String, dynamic>() ?? {};
    final byRegion = (data['by_region'] as List?)?.cast<Map>() ?? [];
    final rows = (data['rows'] as List?)?.cast<Map>() ?? [];
    final sym = l10n.currencySymbol;
    String fmt(v) => '$sym ${(v is num ? v : 0).toStringAsFixed(2)}';

    final cards = [
      _Stat(l10n.total, fmt(summary['total']), const Color(0xFF5B3DF0)),
      _Stat(l10n.settled, fmt(summary['settled']), const Color(0xFF34C759)),
      _Stat(
        l10n.outstanding,
        fmt(summary['outstanding']),
        const Color(0xFFFF3B30),
      ),
      _Stat(l10n.today, fmt(summary['today']), const Color(0xFF00C7BE)),
      _Stat(l10n.periodWeek, fmt(summary['week']), const Color(0xFFFF9500)),
      _Stat(l10n.periodMonth, fmt(summary['month']), const Color(0xFFAF52DE)),
    ];

    return Column(
      children: [
        _StatGrid(cards: cards),
        const SizedBox(height: 12),
        if (byRegion.isNotEmpty) ...[
          Text(l10n.byRegion, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          PremiumCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: byRegion.take(10).map((r) {
                final region = r['region_id']?.toString() ?? '—';
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          region.length > 8
                              ? '${region.substring(0, 8)}…'
                              : region,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      Text(
                        fmt(r['total']),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (rows.isNotEmpty) ...[
          Text(
            l10n.recentCollections,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          PremiumCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: rows.take(12).map((r) {
                final amount = r['amount'];
                final status = r['status']?.toString() ?? '';
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          status,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      Text(
                        fmt(amount),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ],
    );
  }
}

class _SettlementsSection extends StatelessWidget {
  const _SettlementsSection({
    required this.data,
    required this.cs,
    required this.l10n,
  });
  final Map<String, dynamic> data;
  final ColorScheme cs;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final summary = (data['summary'] as Map?)?.cast<String, dynamic>() ?? {};
    final byRegion = (data['by_region'] as List?)?.cast<Map>() ?? [];
    final rows = (data['rows'] as List?)?.cast<Map>() ?? [];
    final sym = l10n.currencySymbol;
    String fmt(v) => '$sym ${(v is num ? v : 0).toStringAsFixed(2)}';

    final cards = [
      _Stat(l10n.total, fmt(summary['total']), const Color(0xFF5B3DF0)),
      _Stat(l10n.pending, fmt(summary['pending']), const Color(0xFFFF9500)),
      _Stat(
        l10n.underReview,
        fmt(summary['under_review']),
        const Color(0xFF00C7BE),
      ),
      _Stat(l10n.approved, fmt(summary['approved']), const Color(0xFF34C759)),
      _Stat(l10n.rejected, fmt(summary['rejected']), const Color(0xFFFF3B30)),
      _Stat(
        l10n.outstanding,
        fmt(summary['outstanding']),
        const Color(0xFFAF52DE),
      ),
    ];

    return Column(
      children: [
        _StatGrid(cards: cards),
        const SizedBox(height: 12),
        if (byRegion.isNotEmpty) ...[
          Text(l10n.byRegion, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          PremiumCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: byRegion.take(10).map((r) {
                final region = r['region_id']?.toString() ?? '—';
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          region.length > 8
                              ? '${region.substring(0, 8)}…'
                              : region,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      Text(
                        fmt(r['total']),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (rows.isNotEmpty) ...[
          Text(
            l10n.recentSettlements,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          PremiumCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: rows.take(12).map((r) {
                final amount = r['amount'];
                final status = r['status']?.toString() ?? '';
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          status,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      Text(
                        fmt(amount),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ],
    );
  }
}

class _Stat {
  const _Stat(this.label, this.value, this.color);
  final String label;
  final String value;
  final Color color;
}

class _StatGrid extends StatelessWidget {
  const _StatGrid({required this.cards});
  final List<_Stat> cards;
  @override
  Widget build(BuildContext context) {
    // Shared responsive grid: content-driven tile heights, so the metric
    // tiles never clip at narrow widths or large text scales.
    return IntelligenceStatGrid(
      wideColumns: 6,
      stats: [
        for (final item in cards)
          IntelligenceStat(
            title: item.label,
            value: item.value,
            icon: Icons.account_balance_wallet_rounded,
            color: item.color,
          ),
      ],
    );
  }
}

/// Demo-shop removal (P5, SPEC §3.5 — mockup screen 7).
///
/// Owner-only: anyone else never sees the section (fail closed), and the
/// server re-checks ownership plus the `is_demo` flag on every call
/// (migration 726, PR #571). Removal offers BOTH options (owner decision
/// 2026-12-04 18:30:15 EET, «اعمل الاختيارين»): a reversible HIDE — the
/// row moves to the «المتاجر المخفية» sub-section and can be restored at
/// any time — and a permanent PURGE, which needs an explicit
/// confirmation: the owner types the shop's exact name in the sheet.
/// Hiding never purges; a purged shop can never be restored. Real
/// (non-demo) shops can never appear here: the list keeps only rows
/// flagged `is_demo`. The visible counter updates on every hide,
/// restore, and purge (list reload).
class _DemoShopsSection extends ConsumerStatefulWidget {
  const _DemoShopsSection();

  @override
  ConsumerState<_DemoShopsSection> createState() => _DemoShopsSectionState();
}

class _DemoShopsSectionState extends ConsumerState<_DemoShopsSection> {
  List<Map<String, dynamic>>? _demoShops;
  Object? _error;
  bool _loading = true;
  bool _busy = false;

  DemoShopRemovalApi get _api => ref.read(demoShopRemovalApiProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final shops = await _api.listDemoShops();
      if (mounted) setState(() => _demoShops = shops);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  static bool _isHidden(Map<String, dynamic> shop) =>
      shop['is_demo_hidden'] == true;

  void _showError(Object e) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(appErrorText(context, e))));
  }

  /// Shows a result snackbar, replacing any still-visible one first: a
  /// stale "hidden" message must not queue ahead of the "restored"
  /// result of the action the owner just took.
  void _showResult(String text, {SnackBarAction? action}) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(text), action: action));
  }

  Future<void> _remove(Map<String, dynamic> shop) async {
    final name = (shop['name'] as String?) ?? '';
    final choice = await showModalBottomSheet<_RemovalChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _RemoveDemoShopSheet(shopName: name),
    );
    if (choice == null || !mounted) return;
    switch (choice.action) {
      case _RemovalAction.hide:
        await _hide(shop);
      case _RemovalAction.purge:
        await _purge(shop, choice.typedName);
    }
  }

  Future<void> _hide(Map<String, dynamic> shop) async {
    final l10n = AppLocalizations.of(context);
    final id = (shop['id'] as String?) ?? '';
    if (id.isEmpty) return;
    setState(() => _busy = true);
    try {
      await _api.hideDemoMerchant(merchantId: id);
      if (!mounted) return;
      _showResult(
        l10n.ownerDemoShopHidden,
        action: SnackBarAction(
          label: l10n.ownerDemoShopRestore,
          onPressed: () => _restore(shop),
        ),
      );
      await _load();
    } catch (e) {
      if (mounted) _showError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore(Map<String, dynamic> shop) async {
    final l10n = AppLocalizations.of(context);
    final id = (shop['id'] as String?) ?? '';
    if (id.isEmpty) return;
    setState(() => _busy = true);
    try {
      await _api.restoreDemoMerchant(merchantId: id);
      if (!mounted) return;
      _showResult(l10n.ownerDemoShopRestored);
      await _load();
    } catch (e) {
      if (mounted) _showError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _purge(Map<String, dynamic> shop, String typedName) async {
    final l10n = AppLocalizations.of(context);
    final id = (shop['id'] as String?) ?? '';
    if (id.isEmpty) return;
    setState(() => _busy = true);
    try {
      await _api.purgeDemoMerchant(merchantId: id, confirmName: typedName);
      if (!mounted) return;
      _showResult(l10n.ownerDemoShopRemoved);
      await _load();
    } catch (e) {
      if (mounted) _showError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _shopRow(Map<String, dynamic> shop, {required bool hiddenRow}) {
    final name = (shop['name'] as String?) ?? '—';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              name,
              style: Theme.of(context).textTheme.bodyMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          if (hiddenRow)
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _restore(shop),
              icon: const Icon(Icons.restore_rounded),
              label: Text(AppLocalizations.of(context).ownerDemoShopRestore),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.brandPurple,
              ),
            )
          else
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _remove(shop),
              icon: const Icon(Icons.remove_circle_outline_rounded),
              label: Text(
                AppLocalizations.of(context).ownerDemoShopRemoveAction,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;
    if (!isOwner) return const SizedBox.shrink();
    final shops = _demoShops ?? const <Map<String, dynamic>>[];
    final visible = shops.where((s) => !_isHidden(s)).toList();
    final hidden = shops.where(_isHidden).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: _SectionTitle(l10n.ownerDemoShopsTitle)),
            if (hidden.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.brandPurple),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  l10n.ownerDemoShopsHiddenCount(hidden.length),
                  style: AppTextStyles.labelMedium.copyWith(
                    color: AppColors.brandPurple,
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.brandPurple,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                l10n.ownerDemoShopsCount(visible.length),
                style: AppTextStyles.labelMedium.copyWith(
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
              ),
            ),
            IconButton(
              tooltip: l10n.refresh,
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _loading || _busy ? null : _load,
            ),
          ],
        ),
        const SizedBox(height: 12),
        GlassCard(
          child: _loading
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: AppLoaderCircular(),
                  ),
                )
              : _error != null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(appErrorText(context, _error)),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: _load, child: Text(l10n.retry)),
                  ],
                )
              : visible.isEmpty
              ? Text(l10n.ownerDemoShopsEmpty)
              : Column(
                  children: visible
                      .map((shop) => _shopRow(shop, hiddenRow: false))
                      .toList(),
                ),
        ),
        if (hidden.isNotEmpty) ...[
          const SizedBox(height: 16),
          _SectionTitle(l10n.ownerDemoShopsHiddenTitle),
          const SizedBox(height: 12),
          GlassCard(
            child: Column(
              children: hidden
                  .map((shop) => _shopRow(shop, hiddenRow: true))
                  .toList(),
            ),
          ),
        ],
      ],
    );
  }
}

enum _RemovalAction { hide, purge }

typedef _RemovalChoice = ({_RemovalAction action, String typedName});

/// Removal sheet (P5, SPEC §3.5 — owner decision 2026-12-04 18:30:15
/// EET, BOTH options). Hiding is reversible and needs no extra
/// confirmation — tap «إخفاء» and the shop moves to the hidden list.
/// The permanent purge keeps the type-the-name guard: the confirm button
/// stays disabled until the typed text equals the shop name exactly —
/// no one-tap accidental removal of a shop. Returns null on «إلغاء» or
/// drag-dismiss (no change).
class _RemoveDemoShopSheet extends StatefulWidget {
  const _RemoveDemoShopSheet({required this.shopName});

  final String shopName;

  @override
  State<_RemoveDemoShopSheet> createState() => _RemoveDemoShopSheetState();
}

class _RemoveDemoShopSheetState extends State<_RemoveDemoShopSheet> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final nameMatches = _controller.text.trim() == widget.shopName;
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 12,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: cs.outlineVariant,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            l10n.ownerDemoShopRemoveTitle,
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            widget.shopName,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () =>
                  Navigator.of(context)
                      .pop((action: _RemovalAction.hide, typedName: '')),
              icon: const Icon(Icons.visibility_off_rounded),
              label: Text(l10n.ownerDemoShopHide),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.brandPurple,
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 8),
          Text(
            l10n.ownerDemoShopRemoveConfirm,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: cs.error),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            decoration: InputDecoration(
              labelText: l10n.ownerDemoShopTypeName,
              hintText: widget.shopName,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.cancel),
              ),
              const Spacer(),
              FilledButton(
                onPressed: nameMatches
                    ? () => Navigator.of(context).pop((
                        action: _RemovalAction.purge,
                        typedName: _controller.text.trim(),
                      ))
                    : null,
                style: FilledButton.styleFrom(
                  backgroundColor: cs.error,
                  foregroundColor: cs.onError,
                ),
                child: Text(l10n.ownerDemoShopRemove),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
