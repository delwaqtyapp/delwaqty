import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/home/domain/entities/platform_category.dart';
import 'package:delwaqty/features/customer/home/domain/home_domain.dart';
import 'package:delwaqty/features/customer/home/presentation/providers/home_area_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/category_visuals.dart';
import 'package:delwaqty/features/customer/location/presentation/widgets/smart_map_picker_sheet.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/floating_glass_buttons.dart';
import 'package:delwaqty/shared/widgets/home_hero.dart';

/// Height of the panorama band, status bar included (about 15% of a phone).
const double kHomeHeroHeight = 124;

/// Minimum height of a row in the popups and of the location pill.
const double _controlHeight = 44;

/// The search and location circles in the hero are 44dp (tap target).
const double _iconButtonSize = 44;

/// Width of the speech-bubble popups under the hero (the approved mockup).
const double _bubbleWidth = 288;

/// Padding between the screen edge and the hero circles.
const double _heroEdge = AppSpacing.d12;

/// Where the bubble pointers sit, measured from the end edge of the bubble
/// column (screen padding d16): pin circle center and search circle center.
const double _pointerEndPin = 10;
const double _pointerEndSearch = 62;

/// The location chip folds back by itself after this long without a touch.
const Duration _chipAutoCollapse = Duration(seconds: 7);

/// How often the search placeholder rotates to the next example.
const Duration _placeholderEvery = Duration(milliseconds: 2600);
const double _confirmCardHeight = 64;

enum _Open { none, search, location }

/// Top of the customer home: panorama with the logo and the three header
/// buttons, then a 44dp row holding a small search pill and the location chip.
/// Tapping the pill opens a full-width search, tapping the chip opens the
/// location panel; opening one closes the other. A one-line confirm card
/// appears under the row only when the location match is doubtful (APPROX).
class HomeTopArea extends ConsumerStatefulWidget {
  const HomeTopArea({super.key});

  @override
  ConsumerState<HomeTopArea> createState() => _HomeTopAreaState();
}

class _HomeTopAreaState extends ConsumerState<HomeTopArea> {
  _Open _open = _Open.none;
  bool _savedStrip = false;
  Timer? _savedTimer;

  /// The location chip shows the area name only while expanded. It starts
  /// collapsed, opens by itself once for the first auto-detected fix, and
  /// folds back after [_chipAutoCollapse] of no interaction.
  bool _chipExpanded = false;
  bool _cardUp = false;
  bool _autoOpenQueued = false;
  Timer? _collapseTimer;

  @override
  void dispose() {
    _savedTimer?.cancel();
    _collapseTimer?.cancel();
    super.dispose();
  }

  void _set(_Open next) {
    setState(() => _open = next);
    _armCollapse();
  }

  /// No auto-collapse while a panel or the "are you here?" card is up.
  bool get _collapsePaused => _open != _Open.none || _cardUp;

  void _armCollapse() {
    _collapseTimer?.cancel();
    if (!_chipExpanded) return;
    _collapseTimer = Timer(_chipAutoCollapse, () {
      if (!mounted || !_chipExpanded) return;
      if (_collapsePaused) {
        _armCollapse();
        return;
      }
      setState(() => _chipExpanded = false);
    });
  }

  void _expandChip() {
    setState(() => _chipExpanded = true);
    _armCollapse();
  }

  void _collapseChip() {
    _collapseTimer?.cancel();
    setState(() {
      _chipExpanded = false;
      if (_open == _Open.location) _open = _Open.none;
    });
  }

  /// First auto-detected fix of the session: show the area once, then stay
  /// collapsed.
  void _maybeAutoOpen(HomeArea? area, bool ar) {
    if (area == null || !area.autoDetected || area.name(ar: ar) == null) return;
    if (_autoOpenQueued || ref.read(homeLocationAutoOpenedProvider)) return;
    _autoOpenQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(homeLocationAutoOpenedProvider.notifier).markDone();
      _expandChip();
    });
  }

  Future<void> _yes(HomeArea area) async {
    final ok = await confirmHomeArea(ref, area);
    if (!mounted || !ok) return;
    _savedTimer?.cancel();
    setState(() {
      _savedStrip = true;
      if (_open == _Open.location) _open = _Open.none;
    });
    _savedTimer = Timer(const Duration(milliseconds: 2400), () {
      if (mounted) setState(() => _savedStrip = false);
    });
  }

  /// Opens the map picker. A point picked there is session-only (that is what
  /// the picker saves, for guests and signed-in users alike), so it wins over
  /// the stored area for this session and the top area follows it.
  Future<void> _pickOnMap() async {
    final picked = await SmartMapPickerSheet.show(context);
    if (picked != null && mounted) {
      ref.read(homeMapPickProvider.notifier).picked();
    }
  }

  Future<void> _dismiss() =>
      ref.read(homeConfirmDoneProvider.notifier).markDone();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    // Button row (8 + 36), gap 8, circles row 44, bottom gap 12.
    final heroH = math.max(
      kHomeHeroHeight,
      topInset +
          AppSpacing.d8 +
          AppSpacing.d36 +
          AppSpacing.d8 +
          _iconButtonSize +
          AppSpacing.d12,
    );
    final areaAsync = ref.watch(homeAreaProvider);
    final area = areaAsync.asData?.value;
    final done = ref.watch(homeConfirmDoneProvider).asData?.value ?? true;
    final showCard =
        area != null &&
        area.doubtful &&
        !done &&
        area.name(ar: true) != null &&
        _open != _Open.location;
    _cardUp = showCard;
    _maybeAutoOpen(area, Directionality.of(context) == TextDirection.rtl);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: heroH,
          child: Stack(
            fit: StackFit.expand,
            children: [
              HomeHeroBackdrop(height: heroH),
              _HeaderRow(topInset: topInset, l10n: l10n),
              PositionedDirectional(
                start: _heroEdge,
                end: _heroEdge,
                bottom: AppSpacing.d12,
                height: _iconButtonSize,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FloatingGlassCircleButton(
                        overDarkHero: true,
                        size: _iconButtonSize,
                        iconSize: AppSpacing.d24,
                        tooltip: l10n.homeSearchPill,
                        onTap: () => _set(
                          _open == _Open.search ? _Open.none : _Open.search,
                        ),
                        child: const Icon(Icons.search_rounded),
                      ),
                      const SizedBox(width: AppSpacing.d8),
                      FloatingGlassCircleButton(
                        overDarkHero: true,
                        size: _iconButtonSize,
                        iconSize: AppSpacing.d24,
                        tooltip: _chipExpanded
                            ? l10n.homeLocationCollapse
                            : l10n.homeLocationShow,
                        onTap: _chipExpanded ? _collapseChip : _expandChip,
                        child: const Icon(Icons.location_on_rounded),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Column(
          children: [
            SizedBox(height: heroH + AppSpacing.d4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.d16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_open == _Open.search)
                        _Bubble(
                          pointerEnd: _pointerEndSearch,
                          child: _SearchPanel(
                            key: const ValueKey('home-search-panel'),
                            onClose: () => _set(_Open.none),
                          ),
                        )
                      else if (_chipExpanded)
                        _Bubble(
                          pointerEnd: _pointerEndPin,
                          pointerColor: Theme.of(context).colorScheme.primary,
                          fitContent: true,
                          child: _LocationPill(
                            area: area,
                            loading: areaAsync.isLoading,
                            locationOpen: _open == _Open.location,
                            onCollapse: _collapseChip,
                            onLocation: () => _set(
                              _open == _Open.location
                                  ? _Open.none
                                  : _Open.location,
                            ),
                          ),
                        ),
                      if (_open == _Open.location && area != null) ...[
                        const SizedBox(height: AppSpacing.d8),
                        _LocationPanel(
                          area: area,
                          onClose: () => _set(_Open.none),
                          onYes: () => _yes(area),
                          onPickOnMap: _pickOnMap,
                        ),
                      ],
                      if (showCard) ...[
                        const SizedBox(height: AppSpacing.d8),
                        _ConfirmCard(
                          area: area,
                          onYes: () => _yes(area),
                          onDismiss: _dismiss,
                        ),
                      ] else if (_savedStrip) ...[
                        const SizedBox(height: AppSpacing.d8),
                        const _SavedStrip(),
                      ],
                      const SizedBox(height: AppSpacing.d8),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Header: three buttons + logo lockup over the panorama
// ---------------------------------------------------------------------------

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({required this.topInset, required this.l10n});

  final double topInset;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    const button = AppSpacing.d36;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        AppSpacing.d12,
        topInset + AppSpacing.d8,
        AppSpacing.d12,
        0,
      ),
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          height: button,
          // The button row keeps one physical order in both languages (bell
          // and messages on the left, menu on the right), as it was before
          // the top-area rebuild dropped this wrapper.
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              children: [
                const FloatingNotificationCircleButton(
                  size: button,
                  iconSize: AppSpacing.d16,
                  overDarkHero: true,
                ),
                const SizedBox(width: AppSpacing.d8),
                const FloatingMessagesCircleButton(
                  size: button,
                  iconSize: AppSpacing.d16,
                  overDarkHero: true,
                ),
                Expanded(
                  child: Center(child: _Lockup(l10n: l10n)),
                ),
                const SizedBox(width: button + AppSpacing.d8),
                const FloatingMenuCircleButton(
                  size: button,
                  iconSize: AppSpacing.d16,
                  overDarkHero: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Genie mark beside the wordmark. White with a soft shadow so it reads on
/// both the daylight and the dusk panorama.
class _Lockup extends StatelessWidget {
  const _Lockup({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final ar = Directionality.of(context) == TextDirection.rtl;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipOval(
          child: Image.asset(
            'assets/egypt/delwaqty_logo_mark.webp',
            width: AppSpacing.d32,
            height: AppSpacing.d32,
            fit: BoxFit.cover,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.brandPurpleDeep,
              ),
              child: SizedBox(width: AppSpacing.d32, height: AppSpacing.d32),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.d4),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              ar ? l10n.appNameAr : l10n.appName,
              maxLines: 1,
              style: AppTextStyles.titleLarge.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                letterSpacing: 0,
                shadows: const [
                  Shadow(color: Colors.black54, blurRadius: 6),
                  Shadow(color: Colors.black26, blurRadius: 14),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Control row
// ---------------------------------------------------------------------------

BoxDecoration _surfaceDecoration(BuildContext context, {double radius = 14}) {
  final cs = Theme.of(context).colorScheme;
  return BoxDecoration(
    color: cs.surface,
    borderRadius: BorderRadius.all(Radius.circular(radius)),
    border: Border.all(color: cs.outlineVariant),
    boxShadow: const [
      BoxShadow(
        color: AppColors.shadowBrand,
        blurRadius: AppSpacing.d12,
        offset: Offset(0, 4),
      ),
    ],
  );
}

/// A speech bubble under the hero: a small pointer toward a hero circle, then
/// the card. Aligned to the end edge, at most [_bubbleWidth] wide.
class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.pointerEnd,
    required this.child,
    this.pointerColor,
    this.fitContent = false,
  });

  final double pointerEnd;
  final Widget child;
  final Color? pointerColor;
  final bool fitContent;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pointer = Padding(
      padding: EdgeInsetsDirectional.only(end: pointerEnd),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: CustomPaint(
          size: const Size(AppSpacing.d16, AppSpacing.d8),
          painter: _PointerPainter(
            fill: pointerColor ?? cs.surface,
            stroke: pointerColor == null ? cs.outlineVariant : null,
          ),
        ),
      ),
    );
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [pointer, child],
    );
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _bubbleWidth),
        child: fitContent ? IntrinsicWidth(child: body) : body,
      ),
    );
  }
}

class _PointerPainter extends CustomPainter {
  const _PointerPainter({required this.fill, this.stroke});

  final Color fill;
  final Color? stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(0, h + 1)
      ..lineTo(0, h)
      ..lineTo(w / 2, 0)
      ..lineTo(w, h)
      ..lineTo(w, h + 1)
      ..close();
    canvas.drawPath(path, Paint()..color = fill);
    final line = stroke;
    if (line != null) {
      canvas.drawPath(
        Path()
          ..moveTo(0, h)
          ..lineTo(w / 2, 0)
          ..lineTo(w, h),
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(_PointerPainter old) =>
      old.fill != fill || old.stroke != stroke;
}

/// The expanded location: a filled pill with the area name and a white
/// circle that folds it back.
class _LocationPill extends StatelessWidget {
  const _LocationPill({
    required this.area,
    required this.loading,
    required this.locationOpen,
    required this.onCollapse,
    required this.onLocation,
  });

  final HomeArea? area;
  final bool loading;
  final bool locationOpen;
  final VoidCallback onCollapse;
  final VoidCallback onLocation;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final ar = Directionality.of(context) == TextDirection.rtl;
    final name = area?.name(ar: ar);
    final label =
        name ??
        (loading ? l10n.searchingForLocation : l10n.locationUnavailable);

    return Material(
      color: cs.primary,
      borderRadius: BorderRadius.circular(AppSpacing.d24),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _controlHeight),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                expanded: locationOpen,
                label: label,
                excludeSemantics: true,
                child: InkWell(
                  onTap: onLocation,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: _controlHeight,
                    ),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: AppSpacing.d12,
                        end: AppSpacing.d8,
                        top: AppSpacing.d8,
                        bottom: AppSpacing.d8,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.location_on_rounded,
                            size: AppSpacing.d20,
                            color: cs.onPrimary,
                          ),
                          const SizedBox(width: AppSpacing.d8),
                          Expanded(
                            child: Text(
                              label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.labelLarge.copyWith(
                                color: cs.onPrimary,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Semantics(
              button: true,
              label: l10n.homeLocationCollapse,
              child: InkWell(
                onTap: onCollapse,
                child: SizedBox(
                  width: _iconButtonSize,
                  height: _iconButtonSize,
                  child: Center(
                    child: Container(
                      width: AppSpacing.d32,
                      height: AppSpacing.d32,
                      decoration: BoxDecoration(
                        color: cs.onPrimary,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.expand_less_rounded,
                        size: AppSpacing.d20,
                        color: cs.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Confirm card (APPROX only) and saved strip
// ---------------------------------------------------------------------------

class _ConfirmCard extends StatelessWidget {
  const _ConfirmCard({
    required this.area,
    required this.onYes,
    required this.onDismiss,
  });

  final HomeArea area;
  final VoidCallback onYes;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final ar = Directionality.of(context) == TextDirection.rtl;
    final village = area.name(ar: ar) ?? '';
    // From about 1.3x the question gets the full width (it wraps freely) and
    // the answers move to their own row, so the place name is always readable
    // right where the user must tap Yes.
    final large = MediaQuery.textScalerOf(context).scale(14) > 18;

    final logo = ClipOval(
      child: Image.asset(
        'assets/egypt/delwaqty_logo_mark.webp',
        width: AppSpacing.d32,
        height: AppSpacing.d32,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) =>
            const SizedBox(width: AppSpacing.d32, height: AppSpacing.d32),
      ),
    );
    final question = Text(
      l10n.homeAreYouIn(village),
      style: AppTextStyles.labelLarge.copyWith(
        color: cs.onSurface,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
      ),
    );
    final yes = SizedBox(
      height: AppSpacing.d36,
      child: FilledButton(
        onPressed: onYes,
        style: FilledButton.styleFrom(
          minimumSize: const Size(AppSpacing.d48, AppSpacing.d36),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.d8),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
        child: Text(
          l10n.yes,
          maxLines: 1,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: cs.onPrimary,
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
          ),
        ),
      ),
    );
    final close = IconButton(
      onPressed: onDismiss,
      tooltip: l10n.homeDismiss,
      constraints: const BoxConstraints(
        minWidth: AppSpacing.d44,
        minHeight: AppSpacing.d44,
      ),
      icon: Icon(
        Icons.close_rounded,
        size: AppSpacing.d20,
        color: cs.onSurfaceVariant,
      ),
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _confirmCardHeight),
      child: Ink(
        decoration: _surfaceDecoration(context, radius: AppSpacing.d16),
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpacing.d12,
          AppSpacing.d8,
          AppSpacing.d8,
          AppSpacing.d8,
        ),
        child: large
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      logo,
                      const SizedBox(width: AppSpacing.d8),
                      Expanded(child: question),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.d4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      yes,
                      const SizedBox(width: AppSpacing.d8),
                      close,
                    ],
                  ),
                ],
              )
            : Row(
                children: [
                  logo,
                  const SizedBox(width: AppSpacing.d8),
                  Expanded(child: question),
                  const SizedBox(width: AppSpacing.d8),
                  yes,
                  close,
                ],
              ),
      ),
    );
  }
}

class _SavedStrip extends StatelessWidget {
  const _SavedStrip();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tone = dark ? AppColors.successDark : AppColors.successLight;
    return Semantics(
      liveRegion: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: _controlHeight),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.d16),
        decoration: BoxDecoration(
          color: tone.withValues(alpha: 0.12),
          borderRadius: AppSpacing.borderRadiusLg,
          border: Border.all(color: tone.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                l10n.homeAreaSaved,
                style: AppTextStyles.labelLarge.copyWith(
                  color: tone,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0,
                ),
              ),
            ),
            Icon(Icons.check_rounded, size: AppSpacing.d20, color: tone),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Location panel
// ---------------------------------------------------------------------------

class _LocationPanel extends StatelessWidget {
  const _LocationPanel({
    required this.area,
    required this.onClose,
    required this.onYes,
    required this.onPickOnMap,
  });

  final HomeArea area;
  final VoidCallback onClose;
  final VoidCallback onYes;
  final Future<void> Function() onPickOnMap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final ar = Directionality.of(context) == TextDirection.rtl;
    final name = area.name(ar: ar) ?? l10n.locationUnavailable;
    final subtitle = area.subtitle(ar: ar);
    final canAsk = area.doubtful;

    return Ink(
      decoration: _surfaceDecoration(context, radius: AppSpacing.d16),
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.d16,
        AppSpacing.d12,
        AppSpacing.d8,
        AppSpacing.d12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.location_on_rounded,
                size: AppSpacing.d24,
                color: cs.primary,
              ),
              const SizedBox(width: AppSpacing.d8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.titleMedium.copyWith(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0,
                      ),
                    ),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.d4),
                        child: Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.labelMedium.copyWith(
                            color: cs.onSurfaceVariant,
                            letterSpacing: 0,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onClose,
                tooltip: l10n.homeCloseSearch,
                constraints: const BoxConstraints(
                  minWidth: AppSpacing.d44,
                  minHeight: AppSpacing.d44,
                ),
                icon: Icon(
                  Icons.close_rounded,
                  size: AppSpacing.d20,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
          if (canAsk) ...[
            const SizedBox(height: AppSpacing.d12),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpacing.d8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.homeAreYouIn(name),
                    style: AppTextStyles.labelLarge.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.d8),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: AppSpacing.d8,
                    runSpacing: AppSpacing.d4,
                    children: [
                      OutlinedButton(
                        onPressed: () => context.push('/region-selection'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(
                            AppSpacing.d48,
                            AppSpacing.d44,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.d12,
                          ),
                        ),
                        child: Text(
                          l10n.homeChange,
                          maxLines: 1,
                          style: AppTextStyles.labelLarge.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0,
                          ),
                        ),
                      ),
                      FilledButton(
                        onPressed: onYes,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(
                            AppSpacing.d48,
                            AppSpacing.d44,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.d16,
                          ),
                        ),
                        child: Text(
                          l10n.yes,
                          maxLines: 1,
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                color: cs.onPrimary,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0,
                              ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.d12),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: AppSpacing.d8),
            child: OutlinedButton(
              onPressed: () {
                onClose();
                unawaited(onPickOnMap());
              },
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(AppSpacing.d44),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.d12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.homeChooseAnotherArea,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.labelLarge.copyWith(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
                  Icon(
                    ar
                        ? Icons.chevron_left_rounded
                        : Icons.chevron_right_rounded,
                    size: AppSpacing.d20,
                    color: cs.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Search panel
// ---------------------------------------------------------------------------

class _SearchPanel extends ConsumerStatefulWidget {
  const _SearchPanel({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  ConsumerState<_SearchPanel> createState() => _SearchPanelState();
}

class _SearchPanelState extends ConsumerState<_SearchPanel> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  String _query = '';
  int _example = 0;
  Timer? _rotate;
  bool _still = false;

  /// The examples rotate only while the field is empty and motion is allowed.
  void _syncRotation() {
    final should = !_still && _query.isEmpty;
    if (!should) {
      _rotate?.cancel();
      _rotate = null;
    } else {
      _rotate ??= Timer.periodic(_placeholderEvery, (_) {
        if (mounted) setState(() => _example = (_example + 1) % 3);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _syncRotation();
  }

  @override
  void dispose() {
    _rotate?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _setQuery(String v) {
    setState(() => _query = v);
    _syncRotation();
  }

  void _go(String route, {Object? extra}) {
    widget.onClose();
    unawaited(context.push(route, extra: extra));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final ar = Directionality.of(context) == TextDirection.rtl;
    final q = _query.trim().toLowerCase();

    final examples = [
      l10n.homeSearchExamplePizza,
      l10n.homeSearchExampleBurger,
      l10n.homeSearchExampleKoshari,
    ];
    final suggestions = [
      l10n.homeSuggestRestaurants,
      l10n.homeSuggestSupermarkets,
      l10n.homeSuggestFruitVeg,
    ];

    return Ink(
      decoration: _surfaceDecoration(context, radius: AppSpacing.d16),
      padding: const EdgeInsets.all(AppSpacing.d8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _controlHeight),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.d8,
                  ),
                  child: Icon(
                    Icons.search_rounded,
                    size: AppSpacing.d24,
                    color: cs.primary,
                  ),
                ),
                Expanded(
                  child: Stack(
                    alignment: AlignmentDirectional.centerStart,
                    children: [
                      if (q.isEmpty)
                        IgnorePointer(
                          child: Semantics(
                            label: l10n.homeSearchHint,
                            excludeSemantics: true,
                            child: _ExampleWheel(
                              examples: examples,
                              index: _example,
                              still: _still,
                            ),
                          ),
                        )
                      else
                        const SizedBox(height: _controlHeight),
                      Positioned.fill(
                        child: TextField(
                          controller: _controller,
                          focusNode: _focus,
                          autofocus: true,
                          expands: true,
                          maxLines: null,
                          textAlignVertical: TextAlignVertical.center,
                          textInputAction: TextInputAction.search,
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: cs.onSurface,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0,
                          ),
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            isDense: true,
                          ),
                          onChanged: _setQuery,
                          onSubmitted: (_) => _go('/search'),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: widget.onClose,
                  tooltip: l10n.homeCloseSearch,
                  icon: Icon(
                    Icons.close_rounded,
                    size: AppSpacing.d20,
                    color: cs.onSurface,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: cs.outlineVariant),
          if (q.isEmpty)
            for (final s in suggestions)
              _SuggestionRow(
                label: s,
                onTap: () {
                  _controller.text = s;
                  _controller.selection = TextSelection.collapsed(
                    offset: s.length,
                  );
                  _setQuery(s);
                },
              )
          else
            _Results(query: q, ar: ar, go: _go),
        ],
      ),
    );
  }
}

/// The rotating placeholder: previous example faded above, the current one
/// bold with a blinking caret, the next one faded below. Static under
/// reduce-motion.
class _ExampleWheel extends StatelessWidget {
  const _ExampleWheel({
    required this.examples,
    required this.index,
    required this.still,
  });

  final List<String> examples;
  final int index;
  final bool still;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final n = examples.length;
    final faded = AppTextStyles.labelLarge.copyWith(
      color: cs.onSurfaceVariant.withValues(alpha: 0.6),
      letterSpacing: 0,
    );
    return AnimatedSwitcher(
      duration: still ? Duration.zero : const Duration(milliseconds: 350),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.25),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: Column(
        key: ValueKey(index),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            examples[(index + n - 1) % n],
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: faded,
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  examples[index],
                  key: const ValueKey('home-search-current'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.titleMedium.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.d4),
              _Caret(color: cs.primary, still: still),
            ],
          ),
          Text(
            examples[(index + 1) % n],
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: faded,
          ),
        ],
      ),
    );
  }
}

class _Caret extends StatefulWidget {
  const _Caret({required this.color, required this.still});

  final Color color;
  final bool still;

  @override
  State<_Caret> createState() => _CaretState();
}

class _CaretState extends State<_Caret> {
  Timer? _blink;
  bool _on = true;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_Caret old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.still) {
      _blink?.cancel();
      _blink = null;
      _on = true;
    } else {
      _blink ??= Timer.periodic(const Duration(milliseconds: 530), (_) {
        if (mounted) setState(() => _on = !_on);
      });
    }
  }

  @override
  void dispose() {
    _blink?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: _on ? 1 : 0,
      child: Container(width: 2, height: AppSpacing.d20, color: widget.color),
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: AppSpacing.borderRadiusLg,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _controlHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.d8),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.d8),
                child: Icon(
                  Icons.search_rounded,
                  size: AppSpacing.d20,
                  color: cs.onSurfaceVariant,
                ),
              ),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: cs.onSurface,
                    letterSpacing: 0,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Live results for the typed query: matching service categories first, then
/// merchants and providers. Same matching rules the home search always used.
class _Results extends ConsumerWidget {
  const _Results({required this.query, required this.ar, required this.go});

  final String query;
  final bool ar;
  final void Function(String route, {Object? extra}) go;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final q = query;

    final categories =
        ref.watch(activeCategoriesProvider).asData?.value ??
        const <PlatformCategory>[];
    final entries =
        ref.watch(discoveryEntriesProvider).asData?.value ??
        const <DiscoveryEntry>[];
    final nearby =
        ref.watch(nearbyMerchantsProvider).asData?.value ?? const <Merchant>[];

    final matchedServiceType = categoryNameToServiceType(q);
    final services = [
      for (final s in serviceCategoryPriority)
        if (serviceTypeLabel(s, l10n).toLowerCase().contains(q) ||
            s.name.toLowerCase().contains(q) ||
            matchedServiceType == s)
          s,
    ];
    final cats = categories.where((c) {
      final combined = '${c.name} ${c.nameAr ?? ''} ${c.nameEn ?? ''}'
          .toLowerCase();
      return combined.contains(q);
    }).toList();

    final all = <DiscoveryEntry>[...entries];
    final seen = <String>{
      for (final e in entries)
        if (e is MerchantDiscoveryEntry) e.merchant.id,
    };
    for (final m in nearby) {
      if (!seen.contains(m.id)) all.add(MerchantDiscoveryEntry(m));
    }
    final matched = all
        .where((entry) {
          if (entry is MerchantDiscoveryEntry) {
            final m = entry.merchant;
            return m.name.toLowerCase().contains(q) ||
                merchantTypeLabel(m.type, l10n).toLowerCase().contains(q) ||
                (m.description?.toLowerCase().contains(q) ?? false);
          }
          if (entry is ProviderDiscoveryEntry) {
            final p = entry.provider;
            return p.name.toLowerCase().contains(q) ||
                serviceTypeLabel(
                  p.categoryType,
                  l10n,
                ).toLowerCase().contains(q) ||
                (p.description?.toLowerCase().contains(q) ?? false);
          }
          return false;
        })
        .take(6)
        .toList();

    final rows = <Widget>[];
    for (final c in cats.take(3)) {
      rows.add(
        _ResultRow(
          icon: merchantCategoryIcon('${c.name} ${c.nameAr ?? ''}'),
          title: c.displayName(ar),
          onTap: () {
            final combined = '${c.name} ${c.nameAr ?? ''} ${c.nameEn ?? ''}';
            final sType = categoryNameToServiceType(combined);
            final mType = categoryNameToMerchantType(combined);
            if (sType != null) {
              go('/home-services/providers/${sType.name}');
            } else if (mType?.name == 'home' ||
                combined.toLowerCase().contains('home service')) {
              go('/home-services');
            } else {
              go('/market?type=${mType?.name ?? 'other'}');
            }
          },
        ),
      );
    }
    for (final s in services.take(3)) {
      rows.add(
        _ResultRow(
          icon: serviceCategoryIcon(s),
          title: serviceTypeLabel(s, l10n),
          onTap: () => go('/home-services/providers/${s.name}'),
        ),
      );
    }
    for (final e in matched) {
      if (e is MerchantDiscoveryEntry) {
        final m = e.merchant;
        rows.add(
          _ResultRow(
            icon: merchantCategoryIcon(m.type.name),
            title: m.name,
            subtitle: merchantTypeLabel(m.type, l10n),
            rating: m.rating,
            onTap: () => go('/market/merchant/${m.id}'),
          ),
        );
      } else if (e is ProviderDiscoveryEntry) {
        final p = e.provider;
        rows.add(
          _ResultRow(
            icon: serviceCategoryIcon(p.categoryType),
            title: p.name,
            subtitle: serviceTypeLabel(p.categoryType, l10n),
            rating: p.rating,
            onTap: () =>
                go('/home-services/category/${p.categoryType.name}', extra: p),
          ),
        );
      }
    }

    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.d16),
        child: Text(
          l10n.searchNoResults,
          textAlign: TextAlign.center,
          style: AppTextStyles.bodyMedium.copyWith(
            color: cs.onSurfaceVariant,
            letterSpacing: 0,
          ),
        ),
      );
    }
    rows.add(
      _ResultRow(
        icon: Icons.manage_search_rounded,
        title: l10n.homeSearchSeeAll,
        onTap: () => go('/search'),
      ),
    );
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.rating,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final double? rating;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: AppSpacing.borderRadiusLg,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _controlHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.d8,
            vertical: AppSpacing.d4,
          ),
          child: Row(
            children: [
              Container(
                width: AppSpacing.d36,
                height: AppSpacing.d36,
                margin: const EdgeInsets.symmetric(horizontal: AppSpacing.d4),
                decoration: BoxDecoration(
                  color: cs.primary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: AppSpacing.d20, color: cs.primary),
              ),
              const SizedBox(width: AppSpacing.d8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.labelSmall.copyWith(
                          color: cs.onSurfaceVariant,
                          letterSpacing: 0,
                        ),
                      ),
                  ],
                ),
              ),
              if (rating != null && rating! > 0) ...[
                const Icon(
                  Icons.star_rounded,
                  size: AppSpacing.d16,
                  color: AppColors.rating,
                ),
                const SizedBox(width: AppSpacing.d4),
                Text(
                  rating!.toStringAsFixed(1),
                  style: AppTextStyles.labelSmall.copyWith(
                    color: cs.onSurface,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
