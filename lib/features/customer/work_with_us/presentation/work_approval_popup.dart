import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/features/customer/work_with_us/data/work_request_repository.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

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
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      icon: const Icon(
        Icons.celebration_rounded,
        color: AppColors.brandPurple,
        size: 56,
      ),
      title: Center(child: Text(l.workApprovedTitle)),
      content: Text(l.workApprovedBody, textAlign: TextAlign.center),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(l.workApprovedLater),
        ),
        FilledButton(
          key: const ValueKey('work_approved_download'),
          onPressed: () {
            Navigator.of(ctx).pop();
            router?.push('/profile/app-invitations');
          },
          child: Text(l.workApprovedDownload),
        ),
      ],
    ),
  );
}
