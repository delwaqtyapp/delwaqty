import 'dart:math' as math;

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
const String kCelebrationGenieAsset = 'assets/egypt/delwaqty_genie_flex.webp';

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
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      // The card is always light: force the light tone (dark ink).
      child: AuthTone(
        dark: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(32),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFFFFFF), Color(0xFFF1EBFF)],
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
          child: Stack(
            children: [
              SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 8),
                    const _CelebrationHero(),
                    const SizedBox(height: 6),
                    _Ribbon(text: l.workApprovedRibbon),
                    const SizedBox(height: 14),
                    Text(
                      l.workApprovedLine,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AuthKit.ink,
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      rt.role.isEmpty
                          ? l.workApprovedBody
                          : l.workApprovedAs(rt.role),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AuthKit.hint,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 18),
                    KeyedSubtree(
                      key: const ValueKey('work_approved_download'),
                      child: AuthGradientButton(
                        label: rt.button,
                        icon: Icons.download_rounded,
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          router?.push('/profile/app-invitations');
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    AuthLink(
                      l.workApprovedLater,
                      onTap: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
              ),
              PositionedDirectional(
                top: 0,
                start: 0,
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

class _CelebrationHero extends StatefulWidget {
  const _CelebrationHero();

  @override
  State<_CelebrationHero> createState() => _CelebrationHeroState();
}

class _CelebrationHeroState extends State<_CelebrationHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // #431: no confetti when the system asks for reduced motion.
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 190,
      width: double.infinity,
      child: ExcludeSemantics(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _c,
                builder: (_, _) =>
                    CustomPaint(painter: _ConfettiPainter(_c.value)),
              ),
            ),
            Image.asset(
              kCelebrationGenieAsset,
              height: 150,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const SizedBox(height: 150),
            ),
            const PositionedDirectional(
              bottom: 0,
              child: CircleAvatar(
                radius: 18,
                backgroundColor: Color(0xFF1B9E5A),
                child: Icon(Icons.check_rounded, color: Colors.white, size: 24),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Ribbon extends StatelessWidget {
  const _Ribbon({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: const LinearGradient(
          colors: [Color(0xFF5B2BC0), Color(0xFF8B3DF0)],
        ),
        border: Border.all(color: const Color(0xFFE8B84A), width: 2),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          maxLines: 1,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t);
  final double t;

  static const _colors = [
    Color(0xFFE8B84A),
    Color(0xFF14B8A6),
    Color(0xFF8B3DF0),
    Color(0xFFEC4899),
    Color(0xFF3B82F6),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.Random(11);
    final fade = t < 0.8 ? 1.0 : (1 - t) / 0.2;
    for (var i = 0; i < 38; i++) {
      final x0 = r.nextDouble() * size.width;
      final delay = r.nextDouble() * 0.3;
      final speed = 0.5 + r.nextDouble() * 0.5;
      final local = ((t - delay) / (1 - delay)).clamp(0.0, 1.0);
      final y = -10 + local * speed * (size.height + 20);
      final sway = math.sin((local * 6) + i) * 10;
      final paint = Paint()
        ..color = _colors[i % _colors.length].withValues(alpha: fade);
      canvas.save();
      canvas.translate(x0 + sway, y);
      canvas.rotate(local * 8 + i);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-4, -2, 8, 4),
          const Radius.circular(1),
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}
