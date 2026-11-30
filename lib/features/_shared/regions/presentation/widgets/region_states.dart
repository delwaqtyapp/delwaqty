import 'package:flutter/material.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';

/// Localized name of a region level (never the raw enum code).
String regionTypeLabel(RegionType type, AppLocalizations l10n) {
  switch (type) {
    case RegionType.country:
      return l10n.regionCountry;
    case RegionType.governorate:
      return l10n.regionGovernorate;
    case RegionType.markaz:
      return l10n.regionCenter;
    case RegionType.district:
      return l10n.regionDistrict;
    case RegionType.city:
      return l10n.regionCity;
    case RegionType.newCity:
      return l10n.regionNewCity;
    case RegionType.village:
      return l10n.regionVillage;
    case RegionType.area:
      return l10n.regionArea;
    case RegionType.ezba:
      return l10n.regionEzba;
    case RegionType.nagaa:
      return l10n.regionNagaa;
  }
}

/// Branded loading state shared by every region list (customer page, sheet,
/// admin pickers): the loader genie instead of a bare spinner.
class RegionLoadingView extends StatelessWidget {
  const RegionLoadingView({super.key});

  @override
  Widget build(BuildContext context) => const Center(child: GenieLoader());
}

/// Load failure with a visible retry (error genie, scrolls at large text).
class RegionErrorView extends StatelessWidget {
  const RegionErrorView({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AppEmptyState(
      icon: Icons.error_outline_rounded,
      art: GenieKind.error,
      title: l10n.somethingWentWrong,
      message: l10n.networkError,
      actionLabel: l10n.retry,
      onAction: onRetry,
    );
  }
}

/// Empty list or no search match (address genie, scrolls at large text).
class RegionEmptyView extends StatelessWidget {
  const RegionEmptyView({
    super.key,
    required this.title,
    required this.message,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => AppEmptyState(
    icon: Icons.location_off_outlined,
    art: GenieKind.emptyAddresses,
    title: title,
    message: message,
  );
}
