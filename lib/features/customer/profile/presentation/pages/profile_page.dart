import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_service.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/roles/my_roles.dart';
import 'package:delwaqty/domain/usecases/profile/profile_usecases.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/data/referral_api.dart';
import 'package:delwaqty/features/customer/id_verification/presentation/id_verification_sheet.dart';
import 'package:delwaqty/features/customer/profile/presentation/pages/edit_profile_page.dart';
import 'package:delwaqty/features/customer/profile/presentation/widgets/avatar_picker.dart';
import 'package:delwaqty/shared/widgets/cairo_hero.dart';
import 'package:delwaqty/features/customer/profile/presentation/widgets/my_roles_card.dart';
import 'package:delwaqty/features/customer/profile/presentation/widgets/profile_sections.dart';
import 'package:delwaqty/gen/assets.gen.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_shell.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';
import 'package:delwaqty/shared/widgets/floating_glass_buttons.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/shared/widgets/gradient_background.dart';

const double _heroOverlap = 44;

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  bool _isUploadingAvatar = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final authState = ref.watch(authStateProvider);
    final isGuest = authState is AuthGuest;

    if (isGuest) {
      return _buildGuestProfile(context, l10n);
    }

    final flavor = ref.watch(appFlavorProvider);
    final isProvider = flavor == AppFlavor.provider;
    final isDriver = flavor == AppFlavor.driver;

    final authUser = authState is AuthAuthenticated ? authState.user : null;
    final profileAsync = authUser != null
        ? ref.watch(watchProfileUseCaseProvider(authUser.id))
        : null;
    final user = profileAsync?.value ?? authUser;

    final page = Scaffold(
      body: ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: CustomScrollView(
          physics: const ClampingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            if (user == null)
              // Header skeleton: the same hero backdrop at the header height,
              // so the tab never shows a blank page while the profile loads.
              SliverToBoxAdapter(
                child: SizedBox(
                  height: MediaQuery.paddingOf(context).top + 340,
                  child: Stack(children: const [CairoHeroBackdrop()]),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.only(
                bottom:
                    kFloatingNavClearance +
                    MediaQuery.paddingOf(context).bottom,
              ),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  // The header is in the same list as the content so the
                  // content paints over the faded lower edge of the hero.
                  if (user != null) _buildHeader(context, user, l10n),
                  Transform.translate(
                    offset: const Offset(0, -_heroOverlap),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildQuickActions(
                            context,
                            isProvider,
                            isDriver,
                            l10n,
                          ),
                          const SizedBox(height: 18),
                          _buildAccountSection(
                            context,
                            isProvider,
                            isDriver,
                            l10n,
                          ),
                          const SizedBox(height: 18),
                          if (user != null)
                            MyRolesCard(account: accountLoginLabel(user)),
                          if (user != null) const _InviteCodeCard(),
                          const SizedBox(height: 4),
                          _buildLogoutButton(context, l10n),
                        ],
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
    if (user == null) return page;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      ),
      child: page,
    );
  }

  Future<void> _openEditProfile(BuildContext context, User user) async {
    final l10n = AppLocalizations.of(context);
    final saved = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(builder: (_) => EditProfilePage(user: user)),
    );
    if (saved == true && context.mounted) {
      context.showAppSnackBar(l10n.success);
    }
  }

  Widget _buildHeader(BuildContext context, User user, AppLocalizations l10n) {
    final cs = context.colorScheme;
    final top = MediaQuery.paddingOf(context).top;
    final initial = (user.fullName?.isNotEmpty ?? false)
        ? user.fullName![0].toUpperCase()
        : (user.username?.isNotEmpty ?? false)
        ? user.username![0].toUpperCase()
        : 'U';
    final roleLabel = _roleLabel(user.role, l10n);
    final contact = (user.phone?.isNotEmpty ?? false)
        ? user.phone!
        : (user.contactPhone?.isNotEmpty ?? false)
        ? user.contactPhone!
        : (user.email.isNotEmpty ? user.email : null);

    final brightness = Theme.of(context).brightness;
    final ink = CairoHeroBackdrop.ink(brightness);
    final inkShadows = CairoHeroBackdrop.inkShadows(brightness);
    final overDark = brightness == Brightness.dark;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: top + 340),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const CairoHeroBackdrop(),
          Padding(
            padding: EdgeInsets.fromLTRB(14, top + 8, 14, 24),
            child: Column(
              children: [
                SizedBox(
                  height: 44,
                  child: Row(
                    children: [
                      FloatingMenuCircleButton(
                        size: 40,
                        overDarkHero: overDark,
                      ),
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Image.asset(
                              Assets.egypt.delwaqtyLogoMark.path,
                              width: 30,
                              height: 30,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                l10n.appName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: ink,
                                  shadows: inkShadows,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      FloatingNotificationCircleButton(
                        size: 40,
                        overDarkHero: overDark,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: 240,
                  height: 128,
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      _AvatarRing(
                        child: GestureDetector(
                          onTap: () => _openEditProfile(context, user),
                          child: CircleAvatar(
                            radius: 54,
                            backgroundColor: cs.primary,
                            foregroundImage: user.avatarUrl?.isNotEmpty == true
                                ? NetworkImage(user.avatarUrl!)
                                : null,
                            child: Text(
                              initial,
                              style: context.textTheme.headlineMedium?.copyWith(
                                color: cs.onPrimary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ),
                      PositionedDirectional(
                        bottom: 4,
                        start: 44,
                        child: _RoundBadge(
                          icon: Icons.camera_alt_rounded,
                          busy: _isUploadingAvatar,
                          semantic: l10n.takePhoto,
                          onTap: _isUploadingAvatar
                              ? null
                              : () => pickAndUploadAvatar(
                                  context: context,
                                  ref: ref,
                                  userId: user.id,
                                  l10n: l10n,
                                  onBusy: (b) {
                                    if (mounted) {
                                      setState(() => _isUploadingAvatar = b);
                                    }
                                  },
                                ),
                        ),
                      ),
                      PositionedDirectional(
                        end: 0,
                        bottom: 22,
                        child: _RoundBadge(
                          icon: Icons.settings_rounded,
                          semantic: l10n.settings,
                          onTap: () => context.push('/settings'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _openEditProfile(context, user),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          user.fullName ?? user.username ?? l10n.user,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: ink,
                            shadows: inkShadows,
                          ),
                        ),
                      ),
                      if (user.verifiedBadge) ...[
                        const SizedBox(width: 6),
                        Icon(Icons.verified_rounded, size: 20, color: ink),
                      ],
                    ],
                  ),
                ),
                if (user.username?.isNotEmpty == true)
                  Text(
                    '@${user.username}',
                    textDirection: TextDirection.ltr,
                    style: context.textTheme.bodySmall?.copyWith(
                      color: ink.withValues(alpha: 0.92),
                      fontWeight: FontWeight.w600,
                      shadows: inkShadows,
                    ),
                  ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    if (contact != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerLowest,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: cs.outlineVariant.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              (user.phone?.isNotEmpty ?? false)
                                  ? Icons.phone_rounded
                                  : Icons.mail_outline_rounded,
                              size: 16,
                              color: cs.primary,
                            ),
                            const SizedBox(width: 6),
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(
                                contact,
                                style: context.textTheme.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (roleLabel != null) _RoleChip(label: roleLabel),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActions(
    BuildContext context,
    bool isProvider,
    bool isDriver,
    AppLocalizations l10n,
  ) {
    final items = isDriver
        ? [
            _BentoActionItem(
              icon: Icons.account_balance_wallet_rounded,
              label: l10n.financialCenter,
              onTap: () => context.push('/driver/financial-center'),
            ),
            _BentoActionItem(
              icon: Icons.two_wheeler_rounded,
              label: l10n.vehicleManagement,
              onTap: () => context.push('/driver/vehicles'),
            ),
          ]
        : isProvider
        ? [
            _BentoActionItem(
              icon: Icons.account_balance_wallet_rounded,
              label: l10n.financialCenter,
              onTap: () => context.push('/provider-financial-center'),
            ),
            _BentoActionItem(
              icon: Icons.receipt_long_rounded,
              label: l10n.viewOrders,
              onTap: () => context.push('/merchant-dashboard/orders'),
            ),
            _BentoActionItem(
              icon: Icons.storefront_rounded,
              label: l10n.storefront,
              onTap: () => context.push('/merchant-dashboard/storefront'),
            ),
          ]
        : [
            _BentoActionItem(
              icon: Icons.account_balance_wallet_rounded,
              label: l10n.wallet,
              onTap: () => context.push('/wallet'),
            ),
            _BentoActionItem(
              icon: Icons.stars_rounded,
              label: l10n.rewards,
              onTap: () => context.push('/rewards'),
            ),
            _BentoActionItem(
              icon: Icons.receipt_long_rounded,
              label: l10n.previousOrders,
              onTap: () => context.push('/market/orders'),
            ),
            _BentoActionItem(
              icon: Icons.event_seat_rounded,
              label: l10n.myReservations,
              onTap: () => context.push('/my-reservations'),
            ),
            _BentoActionItem(
              icon: Icons.location_on_rounded,
              label: l10n.myAddresses,
              onTap: () => context.push('/profile/addresses'),
            ),
            _BentoActionItem(
              icon: Icons.support_agent_rounded,
              label: l10n.support,
              onTap: () => context.push('/support'),
            ),
            _BentoActionItem(
              icon: Icons.work_outline_rounded,
              label: l10n.workWithUsTitle,
              onTap: () => context.push('/profile/work-with-us'),
            ),
          ];

    // AdaptiveTileWrap: column count adapts to width AND text scale, and a
    // short last row stretches to full width instead of dangling an orphan.
    return _QuickActionGrid(items: items);
  }

  Widget _buildAccountSection(
    BuildContext context,
    bool isProvider,
    bool isDriver,
    AppLocalizations l10n,
  ) {
    final primary = context.colorScheme.primary;
    return ProfileSectionCard(
      children: [
        // 578 client half: optional account verification by national ID
        // photo. Customers only; providers and drivers verify through the
        // work-with-us applications instead.
        if (!isProvider && !isDriver) const IdVerificationStatusTile(),
        ProfileSectionTile(
          icon: Icons.lock_outline_rounded,
          color: primary,
          title: l10n.privacySecurity,
          // Direction-aware chevron: ProfileSectionTile's built-in chevron
          // always points right, which reads as "back" in RTL.
          trailing: const _ForwardChevron(),
          onTap: () => context.push('/settings/privacy-security'),
        ),
        if (!isProvider && !isDriver)
          ProfileSectionTile(
            icon: Icons.favorite_border_rounded,
            color: primary,
            title: l10n.favorites,
            trailing: const _ForwardChevron(),
            onTap: () => context.push('/market/favorites'),
          ),
        if (!isProvider && !isDriver)
          ProfileSectionTile(
            icon: Icons.event_note_outlined,
            color: primary,
            title: l10n.myBookings,
            trailing: const _ForwardChevron(),
            onTap: () => context.push('/home-services/my-bookings'),
          ),
        if (!isProvider && !isDriver)
          ProfileSectionTile(
            icon: Icons.notifications_outlined,
            color: primary,
            title: l10n.notifications,
            trailing: const _ForwardChevron(),
            onTap: () => context.push('/notifications'),
          ),
      ],
    );
  }

  String? _roleLabel(String role, AppLocalizations l10n) {
    switch (role) {
      case 'admin':
        return l10n.admin;
      case 'driver':
        return l10n.driver;
      case 'merchant':
        return l10n.merchant;
      case 'provider':
        return l10n.provider;
      case 'owner':
        return l10n.owner;
      default:
        return null;
    }
  }

  Widget _buildGuestProfile(BuildContext context, AppLocalizations l10n) {
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.profile),
        leading: const Padding(
          padding: EdgeInsetsDirectional.only(start: 12),
          child: Center(child: FloatingMenuCircleButton(size: 40)),
        ),
        actions: const [
          Padding(
            padding: EdgeInsetsDirectional.only(end: 12),
            child: Center(child: FloatingNotificationCircleButton(size: 40)),
          ),
        ],
      ),
      body: GradientBackground(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              24,
              24,
              24,
              kFloatingNavClearance + MediaQuery.paddingOf(context).bottom,
            ),
            child: PremiumCard(
              padding: const EdgeInsets.all(28),
              gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [
                  AppColors.brandPurple.withValues(alpha: 0.14),
                  context.colorScheme.surfaceContainerLowest,
                ],
              ),
              borderColor: AppColors.brandPurple.withValues(alpha: 0.2),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _GuestAvatar(),
                  const SizedBox(height: 24),
                  Text(
                    l10n.guestMode,
                    style: context.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    l10n.guestModeHint,
                    style: context.textTheme.bodyMedium?.copyWith(
                      color: context.colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => context.pushNamed('login'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppSpacing.radiusButton,
                          ),
                        ),
                      ),
                      child: Text(l10n.login),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () => context.pushNamed('register'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppSpacing.radiusButton,
                          ),
                        ),
                      ),
                      child: Text(l10n.register),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLogoutButton(BuildContext context, AppLocalizations l10n) {
    final errorColor = context.colorScheme.error;
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: () {
          showDialog<void>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusDialog),
              ),
              title: Text(l10n.logout),
              content: FutureBuilder<bool>(
                future: () async {
                  final id = ref
                      .read(savedSessionServiceProvider)
                      .currentUserId;
                  if (id == null) return false;
                  try {
                    return await ref
                        .read(savedSessionStoreProvider)
                        .isSaved(id);
                  } catch (_) {
                    return false;
                  }
                }(),
                builder: (_, snap) => Text(
                  snap.data == true
                      ? '${l10n.areYouSureYouWantToLogout}\n\n${l10n.savedAccountStaysSignedIn}'
                      : l10n.areYouSureYouWantToLogout,
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(l10n.cancel),
                ),
                TextButton(
                  onPressed: () {
                    Navigator.of(dialogContext).pop();
                    ref.read(authStateProvider.notifier).signOut();
                  },
                  child: Text(l10n.logout, style: TextStyle(color: errorColor)),
                ),
              ],
            ),
          );
        },
        icon: Icon(Icons.logout_rounded, size: 20, color: errorColor),
        label: Text(
          l10n.logout,
          style: context.textTheme.labelLarge?.copyWith(
            color: errorColor,
            fontWeight: FontWeight.w700,
          ),
        ),
        style: OutlinedButton.styleFrom(
          backgroundColor: errorColor.withValues(alpha: 0.06),
          side: BorderSide(
            color: errorColor.withValues(alpha: 0.35),
            width: 1.2,
          ),
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 18),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }
}

class _BentoActionItem {
  const _BentoActionItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// Uniform tile grid: every tile has the same width (equal columns, one gap
/// on all sides) and the same height (icon + a reserved two-line label slot
/// that scales with the text scale). A short last row keeps the same tile
/// width and starts at the leading edge, so it is symmetric in LTR and RTL.
class _QuickActionGrid extends StatelessWidget {
  const _QuickActionGrid({required this.items});

  final List<_BentoActionItem> items;

  static const double _gap = 10;
  static const double _padding = 14;
  static const double _icon = 28;
  static const double _iconGap = 8;
  static const double _labelFont = 12;
  static const double _labelHeight = 1.2;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final scaler = MediaQuery.textScalerOf(context);
    final lineHeight = scaler.scale(_labelFont) * _labelHeight;
    final tileHeight = _padding * 2 + 2 + _icon + _iconGap + lineHeight * 2;
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = scaler.scale(1).clamp(1.0, 1.6).toDouble();
        var columns = items.length < 3 ? items.length : 3;
        while (columns > 1 &&
            (constraints.maxWidth - _gap * (columns - 1)) / columns <
                100 * scale) {
          columns--;
        }
        final rows = <Widget>[];
        for (var i = 0; i < items.length; i += columns) {
          final end = math.min(i + columns, items.length);
          rows.add(
            Row(
              children: [
                for (var c = 0; c < columns; c++) ...[
                  if (c > 0) const SizedBox(width: _gap),
                  Expanded(
                    child: i + c < end
                        ? SizedBox(
                            height: tileHeight,
                            child: _BentoActionTile(
                              item: items[i + c],
                              lineHeight: lineHeight,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          );
          if (end < items.length) rows.add(const SizedBox(height: _gap));
        }
        return Column(children: rows);
      },
    );
  }
}

class _BentoActionTile extends StatelessWidget {
  const _BentoActionTile({required this.item, required this.lineHeight});

  final _BentoActionItem item;
  final double lineHeight;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return PremiumCard(
      onTap: item.onTap,
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: _QuickActionGrid._padding,
      ),
      radius: 20,
      color: cs.surfaceContainerLowest,
      borderColor: cs.outlineVariant.withValues(alpha: 0.28),
      child: Column(
        children: [
          Icon(item.icon, size: _QuickActionGrid._icon, color: cs.primary),
          const SizedBox(height: _QuickActionGrid._iconGap),
          SizedBox(
            height: lineHeight * 2,
            child: Center(
              child: Text(
                item.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AppTextStyles.labelMedium.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w700,
                  height: _QuickActionGrid._labelHeight,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AvatarRing extends StatelessWidget {
  const _AvatarRing({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: context.colorScheme.surface,
        border: Border.all(
          color: context.colorScheme.primary.withValues(alpha: 0.55),
          width: 3,
        ),
        boxShadow: [
          BoxShadow(
            color: context.colorScheme.primary.withValues(alpha: 0.22),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _RoundBadge extends StatelessWidget {
  const _RoundBadge({
    required this.icon,
    required this.semantic,
    required this.onTap,
    this.busy = false,
  });

  final IconData icon;
  final String semantic;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Semantics(
      button: true,
      label: semantic,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: cs.primary,
            border: Border.all(color: cs.surface, width: 2.5),
          ),
          child: busy
              ? Padding(
                  padding: const EdgeInsets.all(9),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: cs.onPrimary,
                  ),
                )
              : Icon(icon, size: 18, color: cs.onPrimary),
        ),
      ),
    );
  }
}

class _RoleChip extends StatelessWidget {
  const _RoleChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.brandGold.withValues(alpha: 0.18),
        borderRadius: AppSpacing.borderRadiusFull,
        border: Border.all(color: AppColors.brandGold.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.workspace_premium_rounded,
            size: 14,
            color: AppColors.brandGold,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: context.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _GuestAvatar extends StatelessWidget {
  const _GuestAvatar();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 116,
      height: 116,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            AppColors.brandPurple.withValues(alpha: 0.25),
            AppColors.brandViolet.withValues(alpha: 0.12),
          ],
        ),
        border: Border.all(
          color: AppColors.brandPurple.withValues(alpha: 0.35),
          width: 2,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.brandPurple.withValues(alpha: 0.2),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      // Guest mode is the empty / signed-out state of this page, so it
      // shows the real login-required genie instead of a generic icon.
      child: const GenieArt(kind: GenieKind.loginRequired, size: 96),
    );
  }
}

/// Forward chevron that points the way the user reads: right in LTR,
/// left in RTL. [Icons.chevron_right_rounded] mirrors itself in RTL
/// (matchTextDirection: true in the SDK), so one icon serves both
/// directions — no [Directionality] switch is needed. The previous
/// switch picked chevron_left in RTL, which mirrors to point right:
/// backwards.
/// Same size and muted colour as the chevron it replaces, so rows look
/// unchanged apart from the direction.
class _ForwardChevron extends StatelessWidget {
  const _ForwardChevron();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Icon(
        Icons.chevron_right_rounded,
        size: 20,
        color: context.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
      ),
    );
  }
}

/// Invite code (727): the user's code plus whether free weekly delivery is
/// active right now. Silent by design: when the benefit is off the card
/// shows no reason and no expiry — just the code. Hidden while loading, on
/// error, and when the status has no code yet.
class _InviteCodeCard extends ConsumerWidget {
  const _InviteCodeCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(referralStatusProvider).asData?.value;
    if (status == null || status.code.isEmpty) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final cs = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: ProfileSectionCard(
        title: l10n.referralTitle,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Row(
              children: [
                Expanded(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      status.code,
                      style: context.textTheme.bodyMedium?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: status.code));
                    context.showAppSnackBar(l10n.referralCodeCopied);
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: Text(l10n.referralCopyCode),
                ),
              ],
            ),
          ),
          if (status.eligible)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
              child: Text(
                l10n.referralFreeDeliveryActive,
                style: context.textTheme.bodyMedium?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
