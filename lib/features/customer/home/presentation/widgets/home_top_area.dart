import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/core/module/feature_registry.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_elevation.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/notifications/notifications_module.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/price_tag.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/features/customer/home/domain/entities/platform_category.dart';
import 'package:delwaqty/features/customer/home/domain/home_domain.dart';
import 'package:delwaqty/features/customer/home/presentation/providers/home_area_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/category_visuals.dart';
import 'package:delwaqty/features/customer/location/presentation/widgets/smart_map_picker_sheet.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/floating_glass_buttons.dart';

/// Height of the panorama band, status bar included (about 15% of a phone).
/// A minimum: the header content (bell/search column plus the location chip)
/// grows the band past this when it needs the room.
const double kHomeHeroHeight = 124;

/// Minimum height of a row in the popups and of the location pill.
const double _controlHeight = 44;

/// The search and location circles in the hero are 44dp (tap target).
const double _iconButtonSize = 44;

/// Width of the speech-bubble popups under the hero (the approved mockup).
const double _bubbleWidth = 288;

/// Padding between the screen edge and the hero circles.
const double _heroEdge = AppSpacing.d12;

/// Where the bubble pointer sits, measured from the end edge of the bubble
/// column (screen padding d16): above the end of the location chip.
const double _pointerEndChip = 10;

/// The location chip folds back by itself after this long without a touch.
const Duration _chipAutoCollapse = Duration(seconds: 7);

const double _confirmCardHeight = 64;

enum _Open { none, search, location }

/// Top of the customer home: the logo lockup, the menu at the start edge,
/// the bell with the search button stacked under it at the end edge, and
/// the location chip along the bottom of the hero band. The band shows
/// the approved seamless hero full-bleed from the very top
/// edge, melting into the page background (Founder approval
/// 2026-12-11, correction 15:00 EET: not a cropped strip) over the blurred glass background of the whole
/// home screen. Tapping search opens a full-width search, tapping
/// the chip opens the location bubble below the hero; opening one closes
/// the other. A one-line confirm card appears under the row only when the
/// location match is doubtful (APPROX). Chat lives inside the side menu,
/// not in the header.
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
    setState(() {
      _open = next;
      // Opening search collapses the location chip: one thing open at a
      // time, and the next chip tap expands instead of needing two.
      // Opening the location panel keeps the chip expanded — the pill is
      // the panel's anchor.
      if (next == _Open.search) _chipExpanded = false;
    });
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

  void _expandChip({bool closeSearch = true}) {
    // The chip and the search panel never stay open together (D-1206-08):
    // opening the chip closes search, mirroring _set(). Auto-detection
    // is the exception: it must not close a search the user is typing
    // in and discard the query, so it expands underneath and the pill
    // appears when search closes.
    setState(() {
      _chipExpanded = true;
      if (closeSearch && _open == _Open.search) _open = _Open.none;
    });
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
      _expandChip(closeSearch: false);
    });
  }

  Future<void> _yes(HomeArea area) async {
    final result = await confirmHomeArea(ref, area);
    if (!mounted) return;
    if (result != HomeAreaConfirmResult.saved) {
      // The card stays, so the member can pick again. REGION_INVALID means the
      // area itself is gone or inactive and only they can fix it; anything else
      // is a failure on our side and gets the generic line.
      final l10n = AppLocalizations.of(context);
      // Through the app's tracked snackbar, like every other one: a raw
      // showSnackBar skips the route guard and there is a test that fails on it.
      context.showAppSnackBar(
        result == HomeAreaConfirmResult.invalidRegion
            ? l10n.regionUnavailable
            : l10n.regionSelectionFailed,
        isError: true,
      );
      return;
    }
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
    // The chip grows with the text scale: at 2x its labelLarge line
    // alone needs 39.2dp, plus 16dp of vertical padding = 55.2dp, so a
    // fixed 44dp clips the address (a customer seeing half an address).
    // The hero sizes around the grown chip.
    final labelLine =
        (AppTextStyles.labelLarge.fontSize ?? 14) *
        (AppTextStyles.labelLarge.height ?? 1.0);
    // Above 1.3x the branch name wraps to a second line instead of
    // cutting the word that tells two branches apart: at 320dp/2x
    // 'Manshiyat El-Sheikh' truncates
    // mid-word (acceptance gate, #1764). The hero grows with it.
    final chipTwoLines = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final controlHeight = math.max(
      _controlHeight,
      AppSpacing.d16 +
          MediaQuery.textScalerOf(context)
              .scale(labelLine * (chipTwoLines ? 2 : 1)),
    );
    // Top row (4 + 44 hit area around the 36 circle), gap 4, search
    // circle 44, gap 8, location chip, bottom gap 12.
    final heroH = math.max(
      kHomeHeroHeight,
      topInset +
          AppSpacing.d4 +
          _iconButtonSize +
          AppSpacing.d4 +
          _iconButtonSize +
          AppSpacing.d8 +
          controlHeight +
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
        // Full-bleed hero anchored at the very top edge: full width,
        // natural aspect, feathered into the page background on every
        // edge -- no band, no border, no crop (Founder correction
        // 2026-12-11 15:00 EET). It paints behind the header, the
        // location chip and the content below, and never takes taps.
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: IgnorePointer(child: _HeroImage()),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: heroH,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _HeaderRow(
                topInset: topInset,
                l10n: l10n,
                onSearchTap: () =>
                    _set(_open == _Open.search ? _Open.none : _Open.search),
              ),
              // Compact glass chip riding the skyline (visual defect 4,
              // 2026-12-16): anchored at start only and capped at 72%
              // of the screen width so it hugs its content instead of
              // stretching edge to edge. Above 1.3x text scale the cap
              // lifts to the full inset width: at 320dp/2x the 72% cap
              // ellipsized the branch-distinguishing word on line two,
              // which the two-line rule (#1764) exists to prevent --
              // the chip still hugs, it just may grow to fit the name.
              // Height stays controlHeight (>= 44dp touch target).
              PositionedDirectional(
                start: _heroEdge,
                bottom: AppSpacing.d12,
                height: controlHeight,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: chipTwoLines
                        ? MediaQuery.sizeOf(context).width - 2 * _heroEdge
                        : MediaQuery.sizeOf(context).width * 0.72,
                  ),
                  child: _LocationChip(
                    area: area,
                    loading: areaAsync.isLoading,
                    expanded: _chipExpanded,
                    nameMaxLines: chipTwoLines ? 2 : 1,
                    onTap: _chipExpanded ? _collapseChip : _expandChip,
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
                        _SearchPanel(
                          key: const ValueKey('home-search-panel'),
                          onClose: () => _set(_Open.none),
                        )
                      else if (_chipExpanded)
                        _Bubble(
                          pointerEnd: _pointerEndChip,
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

/// The seamless hero: the approved feathered scene (Cairo Tower and
/// felucca left, pyramids right; light and dark variants, Founder
/// approval 2026-12-11 14:47 EET, correction 15:00 EET) full-bleed
/// from the very top edge at natural aspect -- not a cropped strip,
/// no band and no border. The asset is alpha-feathered on every
/// edge, so it melts into the page background at the top, the sides
/// and the bottom. If the asset is missing, the blurred page
/// background shows through instead of a broken image.
class _HeroImage extends StatelessWidget {
  const _HeroImage();

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Image.asset(
      HomeGlass.heroAsset(brightness),
      fit: BoxFit.fitWidth,
      alignment: HomeGlass.heroAlignment(brightness),
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
  }
}

// ---------------------------------------------------------------------------
// Header: menu at the start, logo lockup centred, bell at the end — then
// the search button stacked under the bell. The Row follows the ambient
// Directionality, so Arabic (RTL) puts the menu on the right and the
// bell/search column on the left, and English mirrors it automatically.
// Chat is not here: it lives inside the side menu (see _homeDrawerEntries).
// ---------------------------------------------------------------------------

/// The side-menu entries for the home header: every registered drawer entry,
/// plus the support chat with its unread badge. The chat module registers no
/// drawer entry of its own, so the entry is added here to keep the move
/// inside the home files; its lasting home is
/// SupportChatModule.drawerEntries. Note the menu panel does not render
/// [DrawerEntry.badgeStream] yet (the notifications entry has the same gap),
/// so the badge shows once the panel learns to render it.
List<DrawerEntry> _homeDrawerEntries() {
  final entries = [...FeatureRegistry.instance.allDrawerEntries];
  if (entries.any((entry) => entry.id == 'support_chat')) return entries;
  return [
    ...entries,
    DrawerEntry(
      id: 'support_chat',
      label: (ctx) => AppLocalizations.of(ctx).supportChat,
      icon: Icons.chat_bubble_outline_rounded,
      badgeStream: (ref) => ref
          .watch(unreadSupportCountProvider)
          .whenOrNull(data: (count) => Stream.value(count)),
      onTap: (ctx, ref) {
        final guest = ref.read(authStateProvider) is AuthGuest;
        ctx.push(guest ? '/login' : '/support');
      },
    ),
  ];
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.topInset,
    required this.l10n,
    required this.onSearchTap,
  });

  final double topInset;
  final AppLocalizations l10n;
  final VoidCallback onSearchTap;

  @override
  Widget build(BuildContext context) {
    const button = AppSpacing.d36;
    // glass-bg-v2: the buttons sit on the landmark photo, so they use
    // the theme-aware frosted glass (dark icons by day, white by night)
    // instead of the white-on-dark-hero treatment.
    // The row is 44 tall so the menu/bell hit areas are a full 44x44
    // around their 36 circles; the top padding and the gap below give
    // back 4 each, so the circles, lockup and search stay exactly where
    // they were drawn.
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        AppSpacing.d12,
        topInset + AppSpacing.d4,
        AppSpacing.d12,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: _iconButtonSize,
            child: Row(
              children: [
                FloatingMenuCircleButton(
                  size: button,
                  iconSize: AppSpacing.d16,
                  overDarkHero: false,
                  drawerEntries: _homeDrawerEntries(),
                ),
                Expanded(
                  child: Center(child: _Lockup(l10n: l10n)),
                ),
                const FloatingNotificationCircleButton(
                  size: button,
                  iconSize: AppSpacing.d16,
                  overDarkHero: false,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.d4),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FloatingGlassCircleButton(
              overDarkHero: false,
              size: _iconButtonSize,
              iconSize: AppSpacing.d24,
              tooltip: l10n.homeSearchPill,
              onTap: onSearchTap,
              child: const Icon(Icons.search_rounded),
            ),
          ),
        ],
      ),
    );
  }
}

/// The horizontal logo (genie + «دلوقتي»), re-derived 2026-12-16 from
/// the founder-approved ChatGPT scene art after the V2 art was found to
/// carry an alpha hole in the genie's face; same 480x173 canvas and
/// content boxes, so the header layout is unchanged. The light variant
/// rides the dark night photo; the regular
/// one rides the light day photo. Height stays at the 36dp header row,
/// above the 32px minimum the wordmark needs to stay readable.
class _Lockup extends StatelessWidget {
  const _Lockup({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final ar = Directionality.of(context) == TextDirection.rtl;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Image.asset(
      dark
          ? 'assets/branding/logo_horizontal_light.webp'
          : 'assets/branding/logo_horizontal.webp',
      height: AppSpacing.d36,
      fit: BoxFit.contain,
      semanticLabel: ar ? l10n.appNameAr : l10n.appName,
      errorBuilder: (_, _, _) => Text(
        ar ? l10n.appNameAr : l10n.appName,
        maxLines: 1,
        style: AppTextStyles.titleLarge.copyWith(
          color: HomeGlass.lockupText(dark),
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Control row
// ---------------------------------------------------------------------------

/// A speech bubble under the hero: a small pointer toward a hero circle, then
/// the card. Aligned to the end edge, at most [_bubbleWidth] wide.
class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.pointerEnd,
    required this.child,
    this.pointerColor,
    this.fitContent = false,
    this.maxWidth = _bubbleWidth,
  });

  final double pointerEnd;
  final Widget child;
  final Color? pointerColor;
  final bool fitContent;
  final double maxWidth;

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
        constraints: BoxConstraints(maxWidth: maxWidth),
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

/// The location chip along the bottom of the skyline: pin + area name in
/// calm lavender glass (never black), always showing the name so the
/// customer can see where they are at a glance, in sunlight and at night.
/// Tapping it opens the location bubble below the hero; tapping again folds
/// it back. Light lavender glass over either panorama keeps the deep-purple
/// text readable in both light and dark mode.
class _LocationChip extends StatelessWidget {
  const _LocationChip({
    required this.area,
    required this.loading,
    required this.expanded,
    this.nameMaxLines = 1,
    required this.onTap,
  });

  final HomeArea? area;
  final bool loading;
  final bool expanded;

  /// Lines the branch name may wrap to: 2 above 1.3x text so the
  /// distinguishing word is never cut (acceptance gate, #1764).
  final int nameMaxLines;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final ar = Directionality.of(context) == TextDirection.rtl;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final name = area?.name(ar: ar);
    final label =
        name ??
        (loading ? l10n.searchingForLocation : l10n.locationUnavailable);
    return Semantics(
      button: true,
      expanded: expanded,
      label: label,
      child: Tooltip(
        message: expanded ? l10n.homeLocationCollapse : l10n.homeLocationShow,
        // glass-bg-v2: the chip is real glass (tint + blur 18) over the
        // landmark photo, not a nearly-opaque lavender pill.
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(
              sigmaX: HomeGlass.blur,
              sigmaY: HomeGlass.blur,
            ),
            child: Material(
              color: HomeGlass.chipTint(dark),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
                side: BorderSide(
                  color: HomeGlass.locationChipBorder(dark),
                  width: 1.5,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: AppSpacing.d12,
                    end: AppSpacing.d8,
                    top: AppSpacing.d8,
                    bottom: AppSpacing.d8,
                  ),
                  // Hugs its content (visual defect 4): the row takes
                  // only the width the label needs, and the label
                  // ellipsizes (or wraps to two lines above 1.3x text
                  // scale, #1764) when the 72% cap binds.
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.location_on_rounded,
                        size: AppSpacing.d20,
                        color: HomeGlass.chipText(dark),
                      ),
                      const SizedBox(width: AppSpacing.d8),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: nameMaxLines,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.labelLarge.copyWith(
                            color: HomeGlass.chipText(dark),
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.d8),
                      Icon(
                        expanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: AppSpacing.d20,
                        color: HomeGlass.chipText(dark),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    final village = area.name(ar: ar) ?? '';
    // From about 1.3x the question gets the full width (it wraps freely) and
    // the answers move to their own row, so the place name is always readable
    // right where the user must tap Yes.
    final large = MediaQuery.textScalerOf(context).scale(14) > 18;

    final logo = Image.asset(
      'assets/branding/logo_icon.webp',
      width: AppSpacing.d32,
      height: AppSpacing.d32,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) =>
          const SizedBox(width: AppSpacing.d32, height: AppSpacing.d32),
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
      // glass-bg-v2: the card is real glass (tint + blur 18) over the
      // landmark photo, not a solid surface.
      child: GlassCard(
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpacing.d12,
          AppSpacing.d8,
          AppSpacing.d8,
          AppSpacing.d8,
        ),
        blurAmount: HomeGlass.blur,
        backgroundColor: HomeGlass.cardTint(dark),
        borderColor: HomeGlass.cardBorder(dark),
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    final name = area.name(ar: ar) ?? l10n.locationUnavailable;
    final subtitle = area.subtitle(ar: ar);
    final canAsk = area.doubtful;

    // glass-bg-v2: the panel is real glass (tint + blur 18) over the
    // landmark photo, not a solid surface.
    return GlassCard(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.d16,
        AppSpacing.d12,
        AppSpacing.d8,
        AppSpacing.d12,
      ),
      blurAmount: HomeGlass.blur,
      backgroundColor: HomeGlass.cardTint(dark),
      borderColor: HomeGlass.cardBorder(dark),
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
  /// Recents are stored per person: the signed-in user id, or 'guest'.
  static const _recentsKeyPrefix = 'home_search_recents_v1_';
  static const _maxRecents = 5;

  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  String _query = '';
  List<String> _recents = const [];
  String _activeRecentsKey = '';
  Timer? _debounce;
  String _productQuery = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _loadRecents() async {
    final key = _activeRecentsKey;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || key != _activeRecentsKey) return;
      final saved = prefs.getStringList(key);
      if (saved != null) {
        setState(() => _recents = saved);
      }
    } catch (_) {}
  }

  Future<void> _writeRecents() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_activeRecentsKey, _recents);
    } catch (_) {}
  }

  /// A term the user acted on (submitted or picked) leads the recents.
  /// Terms are stored in one consistent (lower) case.
  void _remember(String term) {
    final t = term.trim().toLowerCase();
    if (t.isEmpty) return;
    setState(() {
      _recents = [
        t,
        for (final r in _recents)
          if (r != t) r,
      ].take(_maxRecents).toList();
    });
    unawaited(_writeRecents());
  }

  void _removeRecent(String term) {
    setState(() {
      _recents = [
        for (final r in _recents)
          if (r != term) r,
      ];
    });
    unawaited(_writeRecents());
  }

  void _clearRecents() {
    setState(() => _recents = const []);
    unawaited(_writeRecents());
  }

  void _setQuery(String v) {
    setState(() => _query = v);
    // The product RPC is debounced; local filtering stays instant.
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() => _productQuery = v.trim().toLowerCase());
    });
  }

  void _run(String term) {
    _controller.text = term;
    _controller.selection = TextSelection.collapsed(offset: term.length);
    _setQuery(term);
  }

  void _go(String route, {Object? extra, String? remember}) {
    if (remember != null) _remember(remember);
    widget.onClose();
    unawaited(context.push(route, extra: extra));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final ar = Directionality.of(context) == TextDirection.rtl;
    final q = _query.trim().toLowerCase();
    // Recents follow the signed-in account; a switch reloads them.
    final auth = ref.watch(authStateProvider);
    final uid = auth is AuthAuthenticated ? auth.user.id : 'guest';
    final recentsKey = '$_recentsKeyPrefix$uid';
    if (recentsKey != _activeRecentsKey) {
      _activeRecentsKey = recentsKey;
      _recents = const [];
      unawaited(_loadRecents());
    }
    final media = MediaQuery.of(context);
    // Screen minus the keyboard, capped: the list scrolls, the field stays.
    final maxHeight = math.min(
      (media.size.height - media.viewInsets.bottom) * 0.62,
      520.0,
    );

    final suggestions = [
      l10n.homeSuggestRestaurants,
      l10n.homeSuggestSupermarkets,
      l10n.homeSuggestFruitVeg,
    ];

    final isDark = cs.brightness == Brightness.dark;
    // Floating glass, same treatment as the notifications menu.
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.14),
            blurRadius: 44,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: GlassCard(
        padding: const EdgeInsets.all(AppSpacing.d12),
        borderRadius: 26,
        blurAmount: 40,
        // No card shadow here: the outer DecoratedBox above already carries
        // this panel's shadow; the GlassCard default would double it and
        // tint the glass through the backdrop blur.
        boxShadow: AppElevation.shadowNone,
        // Dark panel: deep purple at 0.85, not white. Raising the white
        // tint would lighten the panel (simulated #C4B5FD 1.09-1.44:1);
        // the dark tint at 0.85 simulates worst #C4B5FD 4.64:1 (EN) /
        // 4.65:1 (AR) on the glass frames. No scrim (support team, #1764).
        backgroundColor: isDark
            ? AppColors.brandPurpleDeep.withValues(alpha: 0.85)
            : Colors.white.withValues(alpha: 0.62),
        borderColor: isDark
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.black.withValues(alpha: 0.06),
        borderWidth: 0.5,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 520, maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 44,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.d8,
                      ),
                      child: Icon(
                        Icons.search_rounded,
                        size: AppSpacing.d24,
                        // Dark panel: brandViolet (cs.primary) is 1.55:1
                        // on #4A4A4C; the violet-300 variant is 4.79:1
                        // (acceptance gate, #1764).
                        color: isDark ? AppColors.brandVioletDark : cs.primary,
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        focusNode: _focus,
                        autofocus: true,
                        maxLines: 1,
                        textAlignVertical: TextAlignVertical.center,
                        textInputAction: TextInputAction.search,
                        cursorColor: isDark
                            ? AppColors.brandVioletDark
                            : cs.primary,
                        style: AppTextStyles.labelSmall.copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0,
                        ),
                        decoration: InputDecoration(
                          hintText: l10n.homeSearchHint,
                          hintMaxLines: 1,
                          // Hint in onSurface, not onSurfaceVariant: the
                          // variant is 2.57-2.66:1 in light (support, #1764).
                          hintStyle: AppTextStyles.labelSmall.copyWith(
                            color: cs.onSurface,
                            letterSpacing: 0,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          isDense: true,
                        ),
                        onChanged: _setQuery,
                        onSubmitted: (_) =>
                            _go('/search', remember: _query.trim()),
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
              Divider(
                height: 1,
                thickness: 0.5,
                color: isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.08),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: [
                    if (q.isEmpty) ...[
                      if (_recents.isNotEmpty) ...[
                        _SectionHeader(
                          title: l10n.homeSearchRecentTitle,
                          trailing: TextButton(
                            onPressed: _clearRecents,
                            // Dark panel: the default primary text is
                            // brandViolet at 1.55:1 on #4A4A4C; the
                            // violet-300 variant is 4.79:1 (gate, #1764).
                            style: TextButton.styleFrom(
                              foregroundColor: isDark
                                  ? AppColors.brandVioletDark
                                  : cs.primary,
                            ),
                            child: Text(l10n.homeSearchRecentClear),
                          ),
                        ),
                        for (final r in _recents)
                          _SearchRow(
                            leading: const _IconSquare(Icons.history_rounded),
                            title: r,
                            onTap: () => _run(r),
                            trailingButton: IconButton(
                              onPressed: () => _removeRecent(r),
                              tooltip: l10n.homeSearchRemoveRecent,
                              icon: Icon(
                                Icons.close_rounded,
                                size: AppSpacing.d20,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                      _SectionHeader(title: l10n.homeSearchSuggestTitle),
                      for (final s in suggestions)
                        _SearchRow(
                          leading: const _IconSquare(Icons.search_rounded),
                          title: s,
                          onTap: () => _run(s),
                        ),
                    ] else
                      _Results(
                        query: q,
                        productQuery: _productQuery,
                        ar: ar,
                        go: _go,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A 36dp rounded-square tinted icon, used for category and action rows.
class _IconSquare extends StatelessWidget {
  const _IconSquare(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Dark panel: the glyph is brandViolet (cs.primary) at 1.55:1 on
    // #4A4A4C; the violet-300 variant is 4.79:1 (acceptance gate, #1764).
    // The 12% tint behind it is a fill, not the failing element.
    final accent = cs.brightness == Brightness.dark
        ? AppColors.brandVioletDark
        : cs.primary;
    return Container(
      width: AppSpacing.d36,
      height: AppSpacing.d36,
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppSpacing.d12),
      ),
      child: Icon(icon, size: AppSpacing.d20, color: accent),
    );
  }
}

/// A 36dp rounded thumbnail from an image URL; falls back to the
/// merchant_card gradient + type icon placeholder.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.imageUrl, required this.icon});

  final String? imageUrl;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Same dark-panel violet as _IconSquare: the placeholder glyph is
    // brandViolet at 1.55:1 on #4A4A4C; violet-300 is 4.79:1 (#1764).
    final accent = cs.brightness == Brightness.dark
        ? AppColors.brandVioletDark
        : cs.primary;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            cs.primaryContainer.withValues(alpha: 0.55),
            cs.primaryContainer.withValues(alpha: 0.15),
          ],
        ),
      ),
      child: Icon(icon, size: AppSpacing.d20, color: accent),
    );
    final url = imageUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppSpacing.d12),
      child: SizedBox(
        width: AppSpacing.d36,
        height: AppSpacing.d36,
        child: url == null || url.isEmpty
            ? placeholder
            : Image.network(
                url,
                fit: BoxFit.cover,
                cacheWidth: (MediaQuery.devicePixelRatioOf(context) * 36)
                    .round(),
                errorBuilder: (_, _, _) => placeholder,
                loadingBuilder: (context, child, progress) =>
                    progress == null ? child : placeholder,
              ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: AppSpacing.d8,
        top: AppSpacing.d8,
        bottom: AppSpacing.d4,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              // Header in onSurface, not onSurfaceVariant: the variant is
              // 3.28-3.80:1 in light (support, #1764).
              style: AppTextStyles.labelXSmall.copyWith(
                color: cs.onSurface,
                fontWeight: FontWeight.w700,
                letterSpacing: 0,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// One result row: 36dp leading, bold title with an optional subtitle, and
/// an optional rating / price / action at the end. Minimum height 44dp.
class _SearchRow extends StatelessWidget {
  const _SearchRow({
    required this.leading,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.belowTitle,
    this.rating,
    this.trailing,
    this.trailingButton,
  });

  final Widget leading;
  final String title;
  final String? subtitle;

  /// Extra line under the title (the compact price on product rows).
  final Widget? belowTitle;
  final double? rating;
  final Widget? trailing;
  final Widget? trailingButton;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: AppSpacing.borderRadiusLg,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.d8,
            vertical: AppSpacing.d4,
          ),
          child: Row(
            children: [
              leading,
              const SizedBox(width: AppSpacing.d8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.labelSmall.copyWith(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w700,
                        height: 1.45,
                      ),
                    ),
                    if (belowTitle != null) belowTitle!,
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        // Sub-label in onSurface, not onSurfaceVariant:
                        // the variant is 2.85-3.15:1 in light (support,
                        // #1764); onSurface passes both surfaces. Bold
                        // (w700, like the section header): at labelXSmall
                        // w400 the glyphs have zero solid-core pixels, so
                        // no colour can measure 4.5 — even onSurface
                        // (23,22,28) measures 2.84 median. w700 gives a
                        // solid core like the title/header.
                        style: AppTextStyles.labelXSmall.copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w700,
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
                  style: AppTextStyles.labelXSmall.copyWith(
                    color: cs.onSurface,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                  ),
                ),
              ],
              if (trailing != null) trailing!,
              if (trailingButton != null) trailingButton!,
            ],
          ),
        ),
      ),
    );
  }
}

/// Static grey rows shown while the first results load (no shimmer: the only
/// motion in the panel is the open/close AnimatedSize).
class _SkeletonRows extends StatelessWidget {
  const _SkeletonRows();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget bar(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(4),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 4; i++)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.d8,
              vertical: AppSpacing.d8,
            ),
            child: Row(
              children: [
                Container(
                  width: AppSpacing.d36,
                  height: AppSpacing.d36,
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(AppSpacing.d12),
                  ),
                ),
                const SizedBox(width: AppSpacing.d8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      bar(160, 12),
                      const SizedBox(height: AppSpacing.d8),
                      bar(96, 10),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Products matching the query. autoDispose with errors propagated as
/// AsyncError (never a cached empty list), so a retry really refetches.
final _productSearchProvider = FutureProvider.autoDispose
    .family<List<Product>, String>((ref, query) async {
      final q = query.trim();
      if (q.length < 2) return const <Product>[];
      return ref
          .watch(productRepositoryProvider)
          .searchProducts(q)
          .timeout(const Duration(seconds: 6));
    });

/// Live results for the typed query: matching service categories first, then
/// merchants, providers and products. Same matching rules the home search
/// always used.
class _Results extends ConsumerWidget {
  const _Results({
    required this.query,
    required this.productQuery,
    required this.ar,
    required this.go,
  });

  final String query;

  /// The debounced query driving the product RPC. While it lags behind
  /// [query] the product search has not settled and "no results" must wait.
  final String productQuery;
  final bool ar;
  final void Function(String route, {Object? extra, String? remember}) go;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final q = query;

    final categoriesAsync = ref.watch(activeCategoriesProvider);
    final entriesAsync = ref.watch(discoveryEntriesProvider);
    final nearbyAsync = ref.watch(nearbyMerchantsProvider);
    final productsAsync = ref.watch(_productSearchProvider(productQuery));

    final categories =
        categoriesAsync.asData?.value ?? const <PlatformCategory>[];
    final entries = entriesAsync.asData?.value ?? const <DiscoveryEntry>[];
    final nearby = nearbyAsync.asData?.value ?? const <Merchant>[];
    final products = productsAsync.asData?.value ?? const <Product>[];
    // The product search is unsettled while the debounce lags or the RPC is
    // in flight; an AsyncError counts as settled (it adds no rows).
    final productsPending =
        q.length >= 2 && (q != productQuery || productsAsync.isLoading);

    // First load: nothing back yet from anywhere. Static skeleton rows.
    if (categoriesAsync.isLoading &&
        entriesAsync.isLoading &&
        nearbyAsync.isLoading) {
      return const _SkeletonRows();
    }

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

    final categoryRows = <Widget>[];
    for (final c in cats.take(3)) {
      categoryRows.add(
        _SearchRow(
          leading: _IconSquare(
            merchantCategoryIcon('${c.name} ${c.nameAr ?? ''}'),
          ),
          title: c.displayName(ar),
          onTap: () {
            final combined = '${c.name} ${c.nameAr ?? ''} ${c.nameEn ?? ''}';
            final sType = categoryNameToServiceType(combined);
            final mType = categoryNameToMerchantType(combined);
            final name = c.displayName(ar);
            if (sType != null) {
              go('/home-services/providers/${sType.name}', remember: name);
            } else if (mType?.name == 'home' ||
                combined.toLowerCase().contains('home service')) {
              go('/home-services', remember: name);
            } else {
              go('/market?type=${mType?.name ?? 'other'}', remember: name);
            }
          },
        ),
      );
    }
    for (final s in services.take(3)) {
      categoryRows.add(
        _SearchRow(
          leading: _IconSquare(serviceCategoryIcon(s)),
          title: serviceTypeLabel(s, l10n),
          onTap: () => go(
            '/home-services/providers/${s.name}',
            remember: serviceTypeLabel(s, l10n),
          ),
        ),
      );
    }

    final storeRows = <Widget>[];
    for (final e in matched) {
      if (e is MerchantDiscoveryEntry) {
        final m = e.merchant;
        storeRows.add(
          _SearchRow(
            leading: _Thumb(
              imageUrl: m.imageUrl,
              icon: merchantCategoryIcon(m.type.name),
            ),
            title: m.name,
            subtitle: merchantTypeLabel(m.type, l10n),
            rating: m.rating,
            onTap: () => go('/market/merchant/${m.id}', remember: m.name),
          ),
        );
      } else if (e is ProviderDiscoveryEntry) {
        final p = e.provider;
        storeRows.add(
          _SearchRow(
            leading: _IconSquare(serviceCategoryIcon(p.categoryType)),
            title: p.name,
            subtitle: serviceTypeLabel(p.categoryType, l10n),
            rating: p.rating,
            onTap: () => go(
              '/home-services/category/${p.categoryType.name}',
              extra: p,
              remember: p.name,
            ),
          ),
        );
      }
    }
    // Above 1.3x text the price moves under the product title so the name
    // stays readable.
    final compactPrice = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    // The product price is primary-coloured; on the dark panel primary
    // (brandViolet) is 1.55:1 on #4A4A4C, the violet-300 variant 4.79:1
    // (acceptance gate, #1764).
    final priceColor = cs.brightness == Brightness.dark
        ? AppColors.brandVioletDark
        : null;
    for (final p in products.take(4)) {
      final price = PriceTag(price: p.price, size: 'small', color: priceColor);
      storeRows.add(
        _SearchRow(
          leading: _Thumb(imageUrl: p.imageUrl, icon: Icons.fastfood_rounded),
          title: p.name,
          belowTitle: compactPrice ? price : null,
          trailing: compactPrice ? null : price,
          onTap: () => go('/market/merchant/${p.merchantId}', remember: p.name),
        ),
      );
    }

    if (categoryRows.isEmpty && storeRows.isEmpty) {
      // Nothing local matched: wait for the product search before declaring
      // no results.
      if (productsPending) return const _SkeletonRows();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.d16),
            child: Column(
              children: [
                Icon(
                  Icons.search_off_rounded,
                  size: AppSpacing.d24,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(height: AppSpacing.d8),
                Text(
                  l10n.searchNoResults,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: cs.onSurface,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                  ),
                ),
                Text(
                  l10n.searchNoResultsMessage,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.labelXSmall.copyWith(
                    color: cs.onSurfaceVariant,
                    letterSpacing: 0,
                  ),
                ),
              ],
            ),
          ),
          _SearchRow(
            leading: const _IconSquare(Icons.manage_search_rounded),
            title: l10n.homeSearchSeeAll,
            onTap: () => go('/search', remember: q),
          ),
        ],
      );
    }

    // Section headers only when both groups are present.
    final headers = categoryRows.isNotEmpty && storeRows.isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (headers) _SectionHeader(title: l10n.homeSearchSectionCategories),
        ...categoryRows,
        if (headers) _SectionHeader(title: l10n.homeSearchSectionMerchants),
        ...storeRows,
        _SearchRow(
          leading: const _IconSquare(Icons.manage_search_rounded),
          title: l10n.homeSearchSeeAll,
          onTap: () => go('/search', remember: q),
        ),
      ],
    );
  }
}
