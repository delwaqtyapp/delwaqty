import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/features/customer/work_with_us/data/work_request_repository.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

String _shownKey(String id) => 'work_approval_shown_$id';

/// Zero-size gate: when the member's latest "اعمل معنا" request was approved
/// and the invitation was not shown yet, show the congratulations pop-up once.
class WorkApprovalPopupGate extends ConsumerStatefulWidget {
  const WorkApprovalPopupGate({super.key});

  @override
  ConsumerState<WorkApprovalPopupGate> createState() =>
      _WorkApprovalPopupGateState();
}

class _WorkApprovalPopupGateState extends ConsumerState<WorkApprovalPopupGate> {
  String? _handled;

  Future<void> _maybeShow(WorkRequest req) async {
    if (_handled == req.id) return;
    _handled = req.id;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_shownKey(req.id)) ?? false) return;
    await prefs.setBool(_shownKey(req.id), true);
    if (!mounted) return;
    showWorkApprovedDialog(context, req);
  }

  @override
  Widget build(BuildContext context) {
    final req = ref.watch(latestWorkRequestProvider).value;
    if (req != null && req.isApproved) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _maybeShow(req);
      });
    }
    return const SizedBox.shrink();
  }
}

/// Genie asset for the celebration card. Transparent, no background.
const String kCelebrationGenieAsset =
    'assets/egypt/genie/scene_order_success.webp';

class _RoleText {
  const _RoleText(this.role, this.button);
  final String role;
  final String button;
}

_RoleText _roleText(AppLocalizations l, String accountType) {
  switch (accountType) {
    case 'driver':
      return _RoleText(l.workRoleDriver, l.workApprovedDownloadDriver);
    case 'merchant':
      return _RoleText(l.workRoleMerchant, l.workApprovedDownloadMerchant);
    case 'provider':
      return _RoleText(l.workRoleProvider, l.workApprovedDownloadProvider);
  }
  return _RoleText('', l.workApprovedDownload);
}

Future<void> showWorkApprovedDialog(BuildContext context, WorkRequest req) {
  final l = AppLocalizations.of(context);
  final router = GoRouter.maybeOf(context);
  final rt = _roleText(l, req.accountType);
  return _showCelebration(
    context,
    ribbon: l.workApprovedRibbon,
    line: l.workApprovedLine,
    body: rt.role.isEmpty ? l.workApprovedBody : l.workApprovedAs(rt.role),
    buttonLabel: rt.button,
    buttonIcon: Icons.download_rounded,
    primaryKey: const ValueKey('work_approved_download'),
    onPrimary: () => router?.push('/profile/app-invitations'),
    laterLabel: l.workApprovedLater,
  );
}

/// Same celebration for a verified account: no download button, one "Great".
Future<void> showVerifiedCelebration(BuildContext context, String role) {
  final l = AppLocalizations.of(context);
  final rt = _roleText(l, role);
  return _showCelebration(
    context,
    ribbon: l.workApprovedRibbon,
    line: l.verifiedCelebrationLine,
    body: rt.role.isEmpty
        ? l.verifiedCelebrationBodyGeneric
        : l.verifiedCelebrationAs(rt.role),
    buttonLabel: l.verifiedCelebrationGreat,
    primaryKey: const ValueKey('verified_celebration_great'),
  );
}

/// Same celebration for a freshly activated (email confirmed) account.
Future<void> showActivatedCelebration(BuildContext context) {
  final l = AppLocalizations.of(context);
  return _showCelebration(
    context,
    ribbon: l.workApprovedRibbon,
    line: l.activatedCelebrationLine,
    body: l.activatedCelebrationBody,
    buttonLabel: l.activatedCelebrationContinue,
    primaryKey: const ValueKey('activated_celebration_continue'),
  );
}

Future<void> _showCelebration(
  BuildContext context, {
  required String ribbon,
  required String line,
  required String body,
  required String buttonLabel,
  required Key primaryKey,
  IconData? buttonIcon,
  VoidCallback? onPrimary,
  String? laterLabel,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      // The card is always light: force the light tone (dark ink).
      child: AuthTone(
        dark: false,
        child: SingleChildScrollView(
          child: Stack(
            alignment: AlignmentDirectional.topCenter,
            children: [
              // Card, pushed down so the genie can stand over its top edge.
              Padding(
                padding: const EdgeInsets.only(top: 96),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(32),
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFFFFFFFF), Color(0xFFEFE7FF)],
                    ),
                    border: Border.all(color: Colors.white, width: 1.5),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x665B3DF0),
                        blurRadius: 40,
                        offset: Offset(0, 16),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Room under the genie and the check badge.
                      const SizedBox(height: 120),
                      _Ribbon(text: ribbon),
                      const SizedBox(height: 16),
                      Text(
                        line,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AuthKit.ink,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        body,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AuthKit.hint,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 18),
                      KeyedSubtree(
                        key: primaryKey,
                        child: AuthGradientButton(
                          label: buttonLabel,
                          icon: buttonIcon,
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            onPrimary?.call();
                          },
                        ),
                      ),
                      if (laterLabel != null) ...[
                        const SizedBox(height: 10),
                        AuthLink(
                          laterLabel,
                          onTap: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const _CelebrationHero(),
              PositionedDirectional(
                top: 110,
                start: 10,
                child: IconButton(
                  key: const ValueKey('work_approved_close'),
                  tooltip: MaterialLocalizations.of(ctx).closeButtonTooltip,
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFFE9E1FF),
                  ),
                  icon: const Icon(Icons.close_rounded, color: AuthKit.ink),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Ready-made transparent art (design agent). Placed and animated here.
const String kCelebrationGlowAsset = 'assets/celebration/glow.webp';
const String kCelebrationConfettiAsset = 'assets/celebration/confetti.webp';
const String kCelebrationBadgeAsset = 'assets/celebration/check_badge.webp';
const String kCelebrationRibbonAsset = 'assets/celebration/ribbon.webp';

/// Genie over the card edge with glow, confetti image and check badge.
class _CelebrationHero extends StatefulWidget {
  const _CelebrationHero();

  @override
  State<_CelebrationHero> createState() => _CelebrationHeroState();
}

class _CelebrationHeroState extends State<_CelebrationHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  bool _started = false;
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // #431: no confetti when the system asks for reduced motion.
    _still = MediaQuery.disableAnimationsOf(context);
    if (!_still) _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    return SizedBox(
      height: 236,
      width: double.infinity,
      child: ExcludeSemantics(
        child: Stack(
          alignment: Alignment.topCenter,
          clipBehavior: Clip.none,
          children: [
            Positioned(
              top: 108 - 150,
              child: Image.asset(
                kCelebrationGlowAsset,
                width: 300,
                height: 300,
                errorBuilder: (_, _, _) => const SizedBox(width: 300),
              ),
            ),
            if (!_still)
              Positioned(
                top: 20,
                child: FadeTransition(
                  opacity: curve,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.8, end: 1).animate(curve),
                    child: Image.asset(
                      kCelebrationConfettiAsset,
                      width: 340,
                      errorBuilder: (_, _, _) => const SizedBox(width: 340),
                    ),
                  ),
                ),
              ),
            Positioned(
              top: 0,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Transform.translate(
                    offset: const Offset(0, 8),
                    child: ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(sigmaX: 7, sigmaY: 7),
                      child: Image.asset(
                        kCelebrationGenieAsset,
                        height: 196,
                        fit: BoxFit.contain,
                        color: const Color(0x4D2A1060),
                        colorBlendMode: BlendMode.srcIn,
                        errorBuilder: (_, _, _) => const SizedBox(height: 196),
                      ),
                    ),
                  ),
                  Image.asset(
                    kCelebrationGenieAsset,
                    height: 196,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const SizedBox(height: 196),
                  ),
                ],
              ),
            ),
            const Positioned(top: 186, child: _CheckBadge()),
          ],
        ),
      ),
    );
  }
}

/// Green check in a gold ring (transparent image from the design agent).
class _CheckBadge extends StatelessWidget {
  const _CheckBadge();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Color(0x55000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Image.asset(
        kCelebrationBadgeAsset,
        width: 54,
        height: 54,
        errorBuilder: (_, _, _) => const SizedBox(width: 54, height: 54),
      ),
    );
  }
}

/// Ribbon image with the text drawn on its band (band is x 130-710,
/// y 42-192 of the 840x250 image). The lower part of the band carries the
/// text so the check badge can overlap the band's top edge.
class _Ribbon extends StatelessWidget {
  const _Ribbon({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: AspectRatio(
          aspectRatio: 840 / 250,
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final h = box.maxHeight;
              return Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(
                    kCelebrationRibbonAsset,
                    fit: BoxFit.fill,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                  // Band interior measured on the art: x 132-708 (centre 420),
                  // y 44-183 (centre 113.5) of 840x250. The emoji is mirrored
                  // by an invisible twin so the visible word is centred.
                  Positioned(
                    left: w * 132 / 840 + 6,
                    width: w * 576 / 840 - 12,
                    top: h * (113.5 / 250) - h * 0.2,
                    height: h * 0.4,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          const Text('\u{1F389}', style: _ribbonStyle),
                          const SizedBox(width: 6),
                          Text(text, maxLines: 1, style: _ribbonStyle),
                          const SizedBox(width: 6),
                          const Opacity(
                            opacity: 0,
                            child: Text('\u{1F389}', style: _ribbonStyle),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

const TextStyle _ribbonStyle = TextStyle(
  color: Colors.white,
  fontSize: 30,
  height: 1.1,
  fontWeight: FontWeight.w900,
  shadows: [Shadow(color: Color(0x66000000), blurRadius: 4)],
);
