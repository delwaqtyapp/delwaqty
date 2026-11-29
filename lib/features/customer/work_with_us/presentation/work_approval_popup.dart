import 'dart:math' as math;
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
                      const SizedBox(height: 132),
                      _Ribbon(text: l.workApprovedRibbon),
                      const SizedBox(height: 16),
                      Text(
                        l.workApprovedLine,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AuthKit.ink,
                          fontSize: 20,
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

/// Genie over the card edge with light rays, confetti burst and check badge.
class _CelebrationHero extends StatefulWidget {
  const _CelebrationHero();

  @override
  State<_CelebrationHero> createState() => _CelebrationHeroState();
}

class _CelebrationHeroState extends State<_CelebrationHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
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
      height: 236,
      width: double.infinity,
      child: ExcludeSemantics(
        child: Stack(
          alignment: Alignment.topCenter,
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: CustomPaint(painter: _RaysPainter(center: 118)),
            ),
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _c,
                builder: (_, _) => CustomPaint(
                  painter: _ConfettiPainter(_c.value, originY: 110),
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
            const Positioned(
              top: 198,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFFFE08A), Color(0xFFC98A1B)],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 10,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
                child: Padding(
                  padding: EdgeInsets.all(3.5),
                  child: CircleAvatar(
                    radius: 24,
                    backgroundColor: Color(0xFF1B9E5A),
                    child: Icon(
                      Icons.check_rounded,
                      color: Colors.white,
                      size: 34,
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

/// Banner: violet band with gold edges and folded tails.
class _Ribbon extends StatelessWidget {
  const _Ribbon({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _BannerPainter(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(44, 26, 44, 10),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '\u{1F389} $text',
            maxLines: 1,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w900,
              shadows: [Shadow(color: Color(0x66000000), blurRadius: 4)],
            ),
          ),
        ),
      ),
    );
  }
}

class _BannerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const gold = Color(0xFFE8B84A);
    final w = size.width;
    final h = size.height;
    const tail = 22.0;
    const notch = 14.0;
    // Tails (behind), slightly lower and darker.
    final tails = Path()
      ..moveTo(0, 6)
      ..lineTo(tail + 8, 6)
      ..lineTo(tail + 8, h - 2)
      ..lineTo(0, h - 2)
      ..lineTo(notch, (h + 4) / 2)
      ..close()
      ..moveTo(w, 6)
      ..lineTo(w - tail - 8, 6)
      ..lineTo(w - tail - 8, h - 2)
      ..lineTo(w, h - 2)
      ..lineTo(w - notch, (h + 4) / 2)
      ..close();
    canvas.drawPath(tails, Paint()..color = const Color(0xFF3F1C94));
    canvas.drawPath(
      tails,
      Paint()
        ..color = gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final band = RRect.fromRectAndRadius(
      Rect.fromLTWH(tail, 0, w - 2 * tail, h - 6),
      const Radius.circular(8),
    );
    canvas.drawRRect(
      band,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF5A27C2), Color(0xFF34148A)],
        ).createShader(band.outerRect),
    );
    canvas.drawRRect(
      band,
      Paint()
        ..color = gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_BannerPainter old) => false;
}

class _RaysPainter extends CustomPainter {
  const _RaysPainter({required this.center});
  final double center;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, center);
    // Soft white-to-gold radial light.
    canvas.drawCircle(
      c,
      150,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xE6FFFFFF), Color(0x66FFE9A8), Color(0x00FFE9A8)],
          stops: [0.0, 0.45, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: 150)),
    );
    // Very faint thin rays that fade out with distance.
    for (var i = 0; i < 36; i++) {
      final a = i * math.pi / 18;
      final tip = Offset(c.dx + 175 * math.cos(a), c.dy + 175 * math.sin(a));
      final path = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(
          c.dx + 175 * math.cos(a - 0.018),
          c.dy + 175 * math.sin(a - 0.018),
        )
        ..lineTo(
          c.dx + 175 * math.cos(a + 0.018),
          c.dy + 175 * math.sin(a + 0.018),
        )
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            colors: const [Color(0x30FFD36B), Color(0x00FFD36B)],
          ).createShader(Rect.fromPoints(c, tip)),
      );
    }
  }

  @override
  bool shouldRepaint(_RaysPainter old) => false;
}

/// Confetti: pieces burst up and out from behind the genie, then fall and
/// fade. Rectangles and curly streamers in brand and gold colours.
class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t, {required this.originY});
  final double t;
  final double originY;

  static const _colors = [
    Color(0xFFE8B84A),
    Color(0xFF14B8A6),
    Color(0xFF8B3DF0),
    Color(0xFFFFD36B),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.Random(11);
    final fade = t < 0.75 ? 1.0 : (1 - t) / 0.25;
    final ox = size.width / 2;
    for (var i = 0; i < 38; i++) {
      final angle = -math.pi * (0.05 + 0.9 * r.nextDouble());
      final power = 70 + r.nextDouble() * 120;
      final delay = r.nextDouble() * 0.15;
      final local = ((t - delay) / (1 - delay)).clamp(0.0, 1.0);
      final burst = Curves.easeOut.transform((local * 2.2).clamp(0.0, 1.0));
      final dx = math.cos(angle) * power * burst * 1.4;
      final dy = math.sin(angle) * power * burst + 200 * local * local;
      final pos = Offset(ox + dx, originY + dy);
      final paint = Paint()
        ..color = _colors[i % _colors.length].withValues(alpha: fade);
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(local * 10 + i);
      if (i % 9 == 0) {
        final p = Path()
          ..moveTo(-8, 0)
          ..quadraticBezierTo(-4, -6, 0, 0)
          ..quadraticBezierTo(4, 6, 8, 0);
        canvas.drawPath(
          p,
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4,
        );
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(-3.5, -2, 7, 4),
            const Radius.circular(1),
          ),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}
