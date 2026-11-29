import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_browser.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_states.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Customer region picker backed by the cascading [RegionBrowser].
///
/// Surfaced levels: governorates, then markaz / district / city and below
/// (village / area / hamlet-style places). A full-text search box also runs
/// against every region in Egypt, so a place can be reached directly by name.
class RegionSelectionPage extends ConsumerStatefulWidget {
  const RegionSelectionPage({
    super.key,
    this.source = RegionPreferenceSource.manual,
  });

  final RegionPreferenceSource source;

  @override
  ConsumerState<RegionSelectionPage> createState() =>
      _RegionSelectionPageState();
}

class _RegionSelectionPageState extends ConsumerState<RegionSelectionPage> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _displayName(Region region) {
    final language = Localizations.localeOf(context).languageCode;
    return region.displayName(language);
  }

  Future<void> _select(Region region) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(selectRegionProvider)(
        region: region,
        source: widget.source,
      );
      if (mounted) {
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).regionSaved)),
        );
        Navigator.of(context).pop(region);
      }
    } catch (e) {
      if (mounted) {
        messenger.showTrackedSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).regionSelectionFailed),
          ),
        );
      }
    }
  }

  Widget _buildSearchResults(AppLocalizations l10n) {
    final resultsAsync = ref.watch(regionSearchProvider(_query));
    final current = ref.watch(currentUserRegionProvider);
    return resultsAsync.when(
      loading: () => const RegionLoadingView(),
      error: (_, _) => RegionErrorView(
        onRetry: () => ref.invalidate(regionSearchProvider(_query)),
      ),
      data: (regions) {
        if (regions.isEmpty) {
          return RegionEmptyView(
            title: l10n.noResults,
            message: l10n.regionSearchHint,
          );
        }
        final currentRegionId = current.value?.regionId;
        return ListView.separated(
          itemCount: regions.length,
          separatorBuilder: (context, index) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final region = regions[index];
            final isCurrent = region.id == currentRegionId;
            return ListTile(
              leading: const Icon(Icons.location_on_outlined),
              title: Text(_displayName(region)),
              trailing: isCurrent
                  ? Icon(
                      Icons.check_circle_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    )
                  : null,
              onTap: () => _select(region),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final current = ref.watch(currentUserRegionProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.selectRegion)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _searchController,
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                hintText: l10n.regionSearchHint,
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: l10n.close,
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                ),
              ),
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                Offstage(
                  offstage: _query.trim().isNotEmpty,
                  child: RegionBrowser(
                    selectedRegionId: current.value?.regionId,
                    onSelected: _select,
                  ),
                ),
                Offstage(
                  offstage: _query.trim().isEmpty,
                  child: _buildSearchResults(l10n),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
