import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_states.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Browsable, cascading region picker (governorate -> markaz/district ->
/// village/area) shared by the customer app and the admin tools.
///
/// Shows a breadcrumb trail, a virtualized list at the current depth and two
/// affordances per row:
///   * tapping the row BODY drills into a region's children, or selects it
///     directly when it has none;
///   * the trailing check button always selects the region itself.
/// The widget stays stateless about the outcome: [onSelected] is invoked and
/// the parent decides what to persist (ADRs 057 / 127 pattern).
class RegionBrowser extends ConsumerStatefulWidget {
  const RegionBrowser({
    super.key,
    required this.onSelected,
    this.selectedRegionId,
    this.roots,
    this.allowedIds,
    this.onAllSelected,
  });

  final void Function(Region region) onSelected;
  final String? selectedRegionId;

  /// When set, the top level lists these regions instead of all
  /// governorates (scoped admin pickers start at their assigned regions).
  final List<Region>? roots;

  /// When set, regions outside this set render disabled (not selectable,
  /// not drillable). Applied by scoped admin pickers.
  final Set<String>? allowedIds;

  /// When set, the "All of Egypt" crumb selects the whole country as the
  /// answer instead of only returning to the top level. Callers that can store
  /// "no region" (an owner appointment right covering every area, for one)
  /// pass it; a picker that needs a real region leaves it null.
  final VoidCallback? onAllSelected;

  @override
  ConsumerState<RegionBrowser> createState() => _RegionBrowserState();
}

class _RegionBrowserState extends ConsumerState<RegionBrowser> {
  final List<Region> _crumbs = [];
  String? _openingId;

  String _displayName(Region region) {
    final language = Localizations.localeOf(context).languageCode;
    return region.displayName(language);
  }

  IconData _typeIcon(Region region) {
    switch (region.type) {
      case RegionType.country:
        return Icons.public_rounded;
      case RegionType.governorate:
        return Icons.location_city_rounded;
      case RegionType.markaz:
        return Icons.storefront_rounded;
      case RegionType.district:
        return Icons.domain_rounded;
      case RegionType.city:
      case RegionType.newCity:
        return Icons.apartment_rounded;
      case RegionType.village:
        return Icons.cottage_outlined;
      case RegionType.area:
        return Icons.place_rounded;
      case RegionType.ezba:
        return Icons.home_work_outlined;
      case RegionType.nagaa:
        return Icons.holiday_village_outlined;
    }
  }

  String _typeLabel(Region region, AppLocalizations l10n) =>
      regionTypeLabel(region.type, l10n);

  bool _isAllowed(Region region) =>
      widget.allowedIds == null || widget.allowedIds!.contains(region.id);

  Future<void> _openOrSelect(Region region) async {
    if (_openingId != null) return;
    if (!_isAllowed(region)) return;
    setState(() => _openingId = region.id);
    try {
      final children = await ref.read(regionChildrenProvider(region.id).future);
      if (!mounted) return;
      if (children.isNotEmpty) {
        setState(() => _crumbs.add(region));
      } else {
        widget.onSelected(region);
      }
    } catch (_) {
      if (mounted) widget.onSelected(region);
    } finally {
      if (mounted) setState(() => _openingId = null);
    }
  }

  Widget _buildRow(BuildContext context, WidgetRef ref, Region region) {
    final l10n = AppLocalizations.of(context);
    final isCurrent = region.id == widget.selectedRegionId;
    final opening = _openingId == region.id;
    final allowed = _isAllowed(region);
    return ListTile(
      key: ValueKey('region-row-${region.id}'),
      enabled: allowed,
      leading: Icon(
        _typeIcon(region),
        color: allowed ? _typeColor(region) : Theme.of(context).disabledColor,
      ),
      title: Text(
        _displayName(region),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      // Actions wrap below so the region name keeps the full tile width.
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_typeLabel(region, l10n)),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: l10n.selectPlace,
                  icon: Icon(
                    isCurrent
                        ? Icons.check_circle_rounded
                        : Icons.check_circle_outline,
                    color: isCurrent
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.outline,
                  ),
                  onPressed: opening || !allowed
                      ? null
                      : () => widget.onSelected(region),
                ),
                if (opening)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
        ],
      ),
      onTap: opening || !allowed ? null : () => _openOrSelect(region),
    );
  }

  Color _typeColor(Region region) {
    switch (region.type) {
      case RegionType.governorate:
        return const Color(0xFF6D28D9);
      case RegionType.markaz:
        return const Color(0xFF0D9488);
      case RegionType.village:
      case RegionType.ezba:
      case RegionType.nagaa:
        return const Color(0xFF65A30D);
      case RegionType.area:
        return const Color(0xFFB45309);
      case RegionType.newCity:
      case RegionType.city:
        return const Color(0xFF2563EB);
      default:
        return const Color(0xFF64748B);
    }
  }

  Widget _buildBreadcrumb(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SizedBox(
      height: 46,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            ActionChip(
              avatar: Icon(
                widget.roots == null
                    ? Icons.public_rounded
                    : Icons.home_work_outlined,
                size: 16,
              ),
              label: Text(widget.roots == null ? l10n.allOfEgypt : l10n.back),
              onPressed: _crumbs.isEmpty
                  ? widget.onAllSelected
                  : () => setState(_crumbs.clear),
            ),
            for (var i = 0; i < _crumbs.length; i++) ...[
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 2),
                child: Icon(Icons.chevron_right_rounded, size: 16),
              ),
              ActionChip(
                avatar: Icon(_typeIcon(_crumbs[i]), size: 16),
                label: Text(_displayName(_crumbs[i])),
                onPressed: i == _crumbs.length - 1
                    ? null
                    : () => setState(
                        () => _crumbs.removeRange(i + 1, _crumbs.length),
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final childrenAsync = _crumbs.isEmpty
        ? (widget.roots != null
              ? AsyncData<List<Region>>(widget.roots!)
              : ref.watch(governoratesProvider))
        : ref.watch(regionChildrenProvider(_crumbs.last.id));

    return Column(
      children: [
        _buildBreadcrumb(context),
        const Divider(height: 1),
        Expanded(
          child: childrenAsync.when(
            loading: () => const RegionLoadingView(),
            error: (_, _) => RegionErrorView(
              onRetry: () {
                if (_crumbs.isEmpty && widget.roots == null) {
                  ref.invalidate(governoratesProvider);
                } else if (_crumbs.isEmpty) {
                  setState(() {});
                } else {
                  ref.invalidate(regionChildrenProvider(_crumbs.last.id));
                }
              },
            ),
            data: (regions) {
              if (regions.isEmpty) {
                return RegionEmptyView(
                  title: l10n.subRegionsEmpty,
                  message: l10n.selectPlace,
                );
              }
              return ListView.separated(
                itemCount: regions.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, index) =>
                    _buildRow(context, ref, regions[index]),
              );
            },
          ),
        ),
      ],
    );
  }
}
