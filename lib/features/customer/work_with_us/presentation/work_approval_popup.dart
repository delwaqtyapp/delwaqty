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

Future<void> showWorkApprovedDialog(BuildContext context, WorkRequest req) {
  final l = AppLocalizations.of(context);
  final router = GoRouter.maybeOf(context);
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      // The card is always light: force the light tone (dark logo, dark ink).
      child: AuthTone(
        dark: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AuthLogo(height: 120),
              Text(
                l.workApprovedTitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AuthKit.ink,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                l.workApprovedBody,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AuthKit.hint,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 20),
              KeyedSubtree(
                key: const ValueKey('work_approved_download'),
                child: AuthGradientButton(
                  label: l.workApprovedDownload,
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
    ),
  );
}
