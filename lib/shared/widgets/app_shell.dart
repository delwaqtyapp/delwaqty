import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/core/module/feature_registry.dart';
import 'package:delwaqty/core/module/shell_customization.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/nav_pill_button.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';
import 'package:delwaqty/shared/widgets/founder_bottom_nav.dart';
import 'package:delwaqty/shared/widgets/founder_glass_nav.dart';
import 'package:delwaqty/shared/widgets/glass_side_menu.dart';

/// Vertical space (in logical pixels) reserved below the shell's body so pages
/// scrolled to their end never hide their last item behind the floating bottom
/// navigation pill (edge bottom margin 12 + pill vertical padding 8 + the
/// icon-over-label NavPillButton height + a comfortable breathing gap).
/// Callers add their own system bottom inset on top.
const double kFloatingNavClearance = 100;

class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _onTap(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  /// Nav modules visible for this app/account, as (branch index, module).
  /// Branch indices follow the registry's priority order, so hiding a tab
  /// never shifts which branch another tab opens.
  static List<MapEntry<int, FeatureModule>> visibleNav(
    List<FeatureModule> navModules,
    ShellNavConfig? config,
  ) {
    final all = [
      for (var i = 0; i < navModules.length; i++) MapEntry(i, navModules[i]),
    ];
    if (config == null) return all;
    final byId = {for (final e in all) e.value.id: e};
    final visible = [
      for (final id in config.visibleModuleIds)
        if (byId[id] != null) byId[id]!,
    ];
    return visible.isEmpty ? all : visible;
  }

  void _handlePop(BuildContext context, WidgetRef ref) {
    if (GoRouter.of(context).canPop()) {
      GoRouter.of(context).pop();
      return;
    }
    if (navigationShell.currentIndex != 0) {
      navigationShell.goBranch(0);
      return;
    }
    showDialog<void>(
      context: context,
      barrierColor: kGlassBarrierColor,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(horizontal: 32),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppSpacing.d32),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 280),
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.black.withValues(alpha: 0.55)
                      : Colors.white.withValues(alpha: 0.78),
                  borderRadius: BorderRadius.circular(AppSpacing.d32),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.14)
                        : Colors.black.withValues(alpha: 0.06),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.5 : 0.14,
                      ),
                      blurRadius: 32,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHighest.withValues(
                          alpha: 0.55,
                        ),
                        shape: BoxShape.circle,
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusServiceCard,
                        ),
                        child: Image(
                          image: const AssetImage(
                            'assets/branding/logo_icon.webp',
                          ),
                          width: 52,
                          height: 52,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      AppLocalizations.of(ctx).exitAppTitle,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      AppLocalizations.of(ctx).exitAppConfirm,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 14),
                    LayoutBuilder(
                      builder: (_, constraints) {
                        // The confirm button carries an action word, never the
                        // dialog's own title: the title is a sentence, and a
                        // button half the dialog's width cannot hold it. The
                        // row also reflows - an action whose label cannot fit
                        // in half the row takes a line of its own instead of
                        // wrapping inside a half-width button and growing it.
                        // A button's height is written by the layout, not by
                        // its label, so a label that grows the button still
                        // looks like a correct label in a correct button.
                        final share = (constraints.maxWidth - 10) / 2;
                        const buttonPadding = EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 12,
                        );
                        const minButton = Size(0, AppSpacing.d48);
                        final buttonShape = RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppSpacing.radiusServiceCard,
                          ),
                        );
                        return Wrap(
                          alignment: WrapAlignment.start,
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            ConstrainedBox(
                              constraints: BoxConstraints(minWidth: share),
                              child: OutlinedButton(
                                onPressed: () => Navigator.of(ctx).pop(false),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: minButton,
                                  padding: buttonPadding,
                                  shape: buttonShape,
                                ),
                                child: Text(AppLocalizations.of(ctx).cancel),
                              ),
                            ),
                            ConstrainedBox(
                              constraints: BoxConstraints(minWidth: share),
                              child: FilledButton(
                                onPressed: () {
                                  Navigator.of(ctx).pop(true);
                                  SystemNavigator.pop();
                                },
                                style: FilledButton.styleFrom(
                                  backgroundColor: cs.error,
                                  minimumSize: minButton,
                                  padding: buttonPadding,
                                  shape: buttonShape,
                                ),
                                child: Text(AppLocalizations.of(ctx).exitApp),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final registry = FeatureRegistry.instance;
    final navModules = registry.navModules;
    final config = ref.watch(shellNavConfigProvider);
    final visible = visibleNav(navModules, config);
    final l10n = AppLocalizations.of(context);

    // A branch that is open but has no tab (the owner opening My services
    // from the dashboard) shows no selected pill. Access to hidden surfaces
    // is decided by the router guard, not here.
    final currentVisible = visible.indexWhere(
      (e) => e.key == navigationShell.currentIndex,
    );

    final body = TweenAnimationBuilder<double>(
      key: ValueKey<int>(navigationShell.currentIndex),
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        final scale = 0.985 + (0.015 * value);
        final dy = (1.0 - value) * 8.0;
        return Opacity(
          opacity: value.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      },
      child: navigationShell,
    );

    final style = ref.watch(shellBottomNavStyleProvider);
    final Widget scaffold;
    if (style == ShellBottomNavStyle.founder) {
      final currentModuleId = navigationShell.currentIndex < navModules.length
          ? navModules[navigationShell.currentIndex].id
          : null;
      scaffold = _FounderChrome(
        body: body,
        selectedModuleId: currentModuleId,
        onBranchSelected: (moduleId) {
          final branch = navModules.indexWhere((m) => m.id == moduleId);
          if (branch >= 0) _onTap(branch);
        },
        onMenuTap: (rect) =>
            GlassSideMenuController.open(context, ref, anchor: rect),
        onChatTap: () {
          final guest = ref.read(authStateProvider) is AuthGuest;
          context.push(guest ? '/login' : '/support');
        },
        floatingPill: ref.watch(shellFloatingPillProvider),
      );
    } else {
      scaffold = Scaffold(
        extendBody: true,
        body: body,
        bottomNavigationBar: _TransparentBottomNav(
          selectedIndex: currentVisible,
          onDestinationSelected: (i) => _onTap(visible[i].key),
          navModules: [for (final e in visible) e.value],
          labelOverride: (m) => config?.labelFor?.call(m.id, l10n),
          colorScheme: cs,
        ),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handlePop(context, ref);
      },
      child: scaffold,
    );
  }
}

/// Customer shell chrome for the Founder bottom bar: owns the scroll
/// glow (fed by scroll notifications from the shell body, decayed by a
/// ticker), the frame-time monitor behind the bar's adaptive light
/// mode, and the floating pill slot above the bar.
class _FounderChrome extends StatefulWidget {
  const _FounderChrome({
    required this.body,
    required this.selectedModuleId,
    required this.onBranchSelected,
    required this.onMenuTap,
    required this.onChatTap,
    required this.floatingPill,
  });

  final Widget body;
  final String? selectedModuleId;
  final ValueChanged<String> onBranchSelected;
  final ValueChanged<Rect> onMenuTap;
  final VoidCallback onChatTap;
  final Widget? floatingPill;

  @override
  State<_FounderChrome> createState() => _FounderChromeState();
}

class _FounderChromeState extends State<_FounderChrome>
    with SingleTickerProviderStateMixin {
  final ScrollGlowTracker _tracker = ScrollGlowTracker();
  final ValueNotifier<double> _glow = ValueNotifier<double>(0);
  final ValueNotifier<bool> _lightMode = ValueNotifier<bool>(false);
  final List<Duration> _frameSpans = [];
  late final Ticker _ticker;
  DateTime _lastScrollAt = DateTime.now();
  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _ticker.dispose();
    _glow.dispose();
    _lightMode.dispose();
    super.dispose();
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final timing in timings) {
      _frameSpans.add(timing.totalSpan);
    }
    if (_frameSpans.length > 60) {
      _frameSpans.removeRange(0, _frameSpans.length - 60);
    }
    final next = founderNavLightModeNext(
      current: _lightMode.value,
      totalSpans: _frameSpans,
    );
    if (next != _lightMode.value) _lightMode.value = next;
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification &&
        notification.depth == 0 &&
        notification.scrollDelta != null) {
      final now = DateTime.now();
      var elapsed = now.difference(_lastScrollAt);
      _lastScrollAt = now;
      if (elapsed <= Duration.zero) {
        elapsed = const Duration(milliseconds: 16);
      }
      _tracker.addScrollDelta(notification.scrollDelta!, elapsed);
      _glow.value = _tracker.glow;
      if (_tracker.glow > 0 && !_ticker.isActive) {
        _lastTick = Duration.zero;
        _ticker.start();
      }
    }
    return false;
  }

  void _onTick(Duration elapsed) {
    final dt = elapsed - _lastTick;
    _lastTick = elapsed;
    _tracker.decay(dt);
    _glow.value = _tracker.glow;
    if (_tracker.glow == 0) _ticker.stop();
  }

  @override
  Widget build(BuildContext context) {
    final pill = widget.floatingPill;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: widget.body,
          ),
          if (pill != null)
            PositionedDirectional(
              end: AppSpacing.d16,
              bottom: HomeGlass.founderNavHeight + bottomInset + AppSpacing.d12,
              child: pill,
            ),
        ],
      ),
      // The black bar he cancelled on 17 Dec is gone from the shell; this is
      // the glass bar he asked for. Four destinations, in the order the
      // approved render shows: home and profile are shell branches, cart and
      // orders are pushed routes.
      bottomNavigationBar: FounderGlassNav(
        destinations: [
          FounderNavDestination(
            icon: Icons.home_outlined,
            selectedIcon: Icons.home_rounded,
            label: AppLocalizations.of(context).home,
            selected: widget.selectedModuleId == 'home',
            onTap: () => widget.onBranchSelected('home'),
          ),
          FounderNavDestination(
            icon: Icons.shopping_cart_outlined,
            label: AppLocalizations.of(context).cart,
            onTap: () => context.push('/market/cart'),
          ),
          FounderNavDestination(
            icon: Icons.receipt_long_outlined,
            label: AppLocalizations.of(context).myOrders,
            onTap: () => context.push('/orders'),
          ),
          FounderNavDestination(
            icon: Icons.person_outline_rounded,
            selectedIcon: Icons.person_rounded,
            label: AppLocalizations.of(context).profile,
            selected: widget.selectedModuleId == 'profile',
            onTap: () => widget.onBranchSelected('profile'),
          ),
        ],
      ),
    );
  }
}

class _TransparentBottomNav extends StatelessWidget {
  const _TransparentBottomNav({
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.navModules,
    required this.colorScheme,
    this.labelOverride,
  });

  final String? Function(FeatureModule module)? labelOverride;

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<FeatureModule> navModules;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Desktop: keep the pill compact and centered instead of stretching the
    // mobile bar edge to edge (UI review batch 8, item 3).
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final bar = Container(
      margin: EdgeInsets.fromLTRB(wide ? 0 : 16, 0, wide ? 0 : 16, 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppSpacing.radiusDialog),
        child: BackdropFilter(
          // Transparent glass (Founder direction 2026-12-11 17:01
          // EET): blur 18 with a translucent lavender tint by day and
          // translucent deep purple by night (HomeGlass nav tokens,
          // contrast computed from the token alphas in home_glass).
          filter: ImageFilter.blur(
            sigmaX: HomeGlass.blur,
            sigmaY: HomeGlass.blur,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: HomeGlass.navTint(isDark),
              borderRadius: BorderRadius.circular(AppSpacing.radiusDialog),
              border: Border.all(color: HomeGlass.navBorder(isDark)),
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: List.generate(navModules.length, (index) {
                    final module = navModules[index];
                    final isSelected = index == selectedIndex;
                    final pill = NavPillButton(
                      icon: module.icon!,
                      label:
                          labelOverride?.call(module) ?? module.name(context),
                      isSelected: isSelected,
                      labelVisible: true,
                      vertical: true,
                      onTap: () => onDestinationSelected(index),
                      colorScheme: colorScheme,
                    );
                    // Equal width per tab: every icon-over-label pill
                    // gets the same share so labels never squeeze the
                    // selected tab into an ellipsis.
                    return Expanded(child: pill);
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return wide
        ? Align(
            widthFactor: 1,
            heightFactor: 1,
            child: SizedBox(width: 520, child: bar),
          )
        : bar;
  }
}

class GlassMenuPanel extends StatelessWidget {
  const GlassMenuPanel({
    super.key,
    required this.authState,
    required this.l10n,
    required this.ref,
    required this.drawerEntries,
    this.width = 264,
    this.maxHeight = 620,
    this.onRequestClose,
  });

  final AuthState authState;
  final AppLocalizations l10n;
  final WidgetRef ref;
  final List drawerEntries;
  final double width;
  final double maxHeight;
  final VoidCallback? onRequestClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final user = authState is AuthAuthenticated
        ? (authState as AuthAuthenticated).user
        : null;

    final bodyEntries = drawerEntries
        .where((e) => e.position == DrawerPosition.body)
        .toList();
    final footerEntries = drawerEntries
        .where((e) => e.position == DrawerPosition.footer)
        .toList();

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppSpacing.radiusDialog),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
        child: Container(
          width: width,
          constraints: BoxConstraints(maxHeight: maxHeight),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withValues(alpha: 0.34)
                : Colors.white.withValues(alpha: 0.58),
            borderRadius: BorderRadius.circular(AppSpacing.radiusDialog),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.black.withValues(alpha: 0.05),
              width: 0.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.14),
                blurRadius: 44,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildHeader(context, cs, user, l10n),
                const SizedBox(height: 6),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ...bodyEntries.map(
                          (entry) => GlassMenuItemTile(
                            icon: entry.icon,
                            label: entry.label(context),
                            onTap: () => _onEntryTap(context, ref, entry),
                            colorScheme: cs,
                          ),
                        ),
                        if (footerEntries.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          ...footerEntries.map(
                            (entry) => GlassMenuItemTile(
                              icon: entry.icon,
                              label: entry.label(context),
                              onTap: () => _onEntryTap(context, ref, entry),
                              colorScheme: cs,
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        GlassMenuItemTile(
                          icon: Icons.logout_rounded,
                          label: l10n.logout,
                          colorScheme: cs,
                          isDestructive: true,
                          onTap: () {
                            onRequestClose?.call();
                            showDialog<void>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text(l10n.logout),
                                content: Text(l10n.areYouSureYouWantToLogout),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.d20,
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.of(ctx).pop(),
                                    child: Text(l10n.cancel),
                                  ),
                                  TextButton(
                                    onPressed: () {
                                      Navigator.of(ctx).pop();
                                      ref
                                          .read(authStateProvider.notifier)
                                          .signOut();
                                    },
                                    child: Text(
                                      l10n.logout,
                                      style: TextStyle(color: cs.error),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _onEntryTap(BuildContext context, WidgetRef ref, DrawerEntry entry) {
    onRequestClose?.call();
    entry.onTap(context, ref);
  }

  Widget _buildHeader(
    BuildContext context,
    ColorScheme cs,
    User? user,
    AppLocalizations l10n,
  ) {
    final name = (user?.fullName?.isNotEmpty ?? false)
        ? user!.fullName!
        : (user?.username?.isNotEmpty ?? false)
        ? user!.username!
        : l10n.user;
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'U';
    final roleLabel = user == null ? null : _roleLabel(user.role, l10n);
    final badge = user == null ? null : _verificationBadge(user, l10n, cs);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _buildAvatarRing(context, cs, user, initial, size: 58),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 17,
                              color: cs.onSurface,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (user?.verifiedBadge == true) ...[
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.verified_rounded,
                            size: 18,
                            color: AppColors.brandPurple,
                          ),
                        ],
                      ],
                    ),
                    if (user?.username?.isNotEmpty == true) ...[
                      const SizedBox(height: 2),
                      Text(
                        '@${user!.username}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.brandPurple,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    if (roleLabel != null || badge != null) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (roleLabel != null)
                            _buildChip(
                              cs,
                              label: roleLabel,
                              icon: _roleIcon(user!.role),
                              color: _roleColor(user.role, cs),
                            ),
                          if (badge != null)
                            _buildChip(
                              cs,
                              label: badge.$1,
                              icon: badge.$2,
                              color: badge.$3,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Divider(
            height: 1,
            thickness: 0.5,
            color: cs.outlineVariant.withValues(alpha: 0.4),
          ),
        ],
      ),
    );
  }

  Widget _buildAvatarRing(
    BuildContext context,
    ColorScheme cs,
    User? user,
    String initial, {
    double size = 50,
  }) {
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(2.5),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [AppColors.brandPurple, AppColors.brandViolet],
        ),
      ),
      child: ClipOval(
        child: SizedBox(
          width: double.infinity,
          height: double.infinity,
          child: (user?.avatarUrl?.isNotEmpty ?? false)
              ? Image.network(
                  user!.avatarUrl!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      _buildAvatarFallback(context, cs, initial),
                )
              : _buildAvatarFallback(context, cs, initial),
        ),
      ),
    );
  }

  Widget _buildAvatarFallback(
    BuildContext context,
    ColorScheme cs,
    String initial,
  ) {
    return Container(
      color: cs.primary,
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          color: cs.onPrimary,
          fontSize: 20,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildChip(
    ColorScheme cs, {
    required String label,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
        border: Border.all(color: color.withValues(alpha: 0.4), width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  String? _roleLabel(String role, AppLocalizations l10n) {
    switch (role) {
      case 'admin':
        return l10n.admin;
      case 'owner':
        return l10n.owner;
      case 'merchant':
        return l10n.merchant;
      case 'provider':
        return l10n.provider;
      case 'driver':
        return l10n.driver;
      case 'delivery':
        return l10n.delivery;
      case 'customer':
        return l10n.customer;
      default:
        return null;
    }
  }

  IconData _roleIcon(String role) {
    switch (role) {
      case 'admin':
      case 'owner':
        return Icons.shield_rounded;
      case 'merchant':
        return Icons.storefront_rounded;
      case 'provider':
        return Icons.handyman_rounded;
      case 'driver':
      case 'delivery':
        return Icons.delivery_dining_rounded;
      default:
        return Icons.person_rounded;
    }
  }

  Color _roleColor(String role, ColorScheme cs) {
    switch (role) {
      case 'admin':
      case 'owner':
        return AppColors.brandPurple;
      case 'merchant':
        return const Color(0xFF0D9488);
      case 'provider':
        return const Color(0xFF06B6D4);
      case 'driver':
      case 'delivery':
        return const Color(0xFFEA580C);
      default:
        return cs.onSurfaceVariant;
    }
  }

  (String, IconData, Color)? _verificationBadge(
    User user,
    AppLocalizations l10n,
    ColorScheme cs,
  ) {
    final status = user.verificationStatus;
    if (status.isApproved) {
      // Approved to operate is not the same as verified: the badge needs the
      // owner's grant (documents complete and review complete).
      return user.verifiedBadge
          ? (l10n.verified, Icons.verified_rounded, const Color(0xFF16A34A))
          : null;
    }
    if (status.isRejected) {
      return (
        l10n.verificationRejectedTitle,
        Icons.error_outline_rounded,
        cs.error,
      );
    }
    if (user.userType.requiresVerification) {
      return (
        l10n.verificationPending,
        Icons.hourglass_top_rounded,
        const Color(0xFFD97706),
      );
    }
    return null;
  }
}

class GlassMenuItemTile extends StatelessWidget {
  const GlassMenuItemTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    required this.colorScheme,
    this.subtitle,
    this.trailing,
    this.isDestructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final ColorScheme colorScheme;
  final String? subtitle;
  final Widget? trailing;
  final bool isDestructive;

  @override
  Widget build(BuildContext context) {
    final color = isDestructive ? colorScheme.error : colorScheme.onSurface;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppSpacing.radiusServiceCard),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppSpacing.radiusServiceCard),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(icon, size: 22, color: color),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: color,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 1),
                        Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: 11,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
