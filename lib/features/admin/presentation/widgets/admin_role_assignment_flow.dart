import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/domain/repositories/region_repository.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_picker_sheet.dart';
import 'package:delwaqty/features/admin/presentation/widgets/scoped_region_picker.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';

/// A role as a person reads it.
///
/// One mapping for every screen that has to name a role inside a sentence, so
/// the confirm step and the roster cannot disagree about what a role is called.
String adminRoleInWords(String dbRole, AppLocalizations l10n) => switch (dbRole) {
  'owner' => l10n.ownerFullAccess,
  'super_admin' => l10n.superAdmin,
  'country_admin' => l10n.countryAdmin,
  'governorate_admin' => l10n.governorateAdmin,
  'center_admin' => l10n.centerAdmin,
  'village_admin' => l10n.villageAdmin,
  'admin' => l10n.roleAdmin,
  'driver' => l10n.driver,
  'merchant' => l10n.merchant,
  'provider' => l10n.chatOriginProvider,
  _ => l10n.customer,
};

/// One flow for changing an admin's role: the person and the role are already
/// settled when this opens, so it asks for the branch the admin will run and
/// then for a confirmation that names the person, the role and the branch in
/// words. Returns true once the change was saved.
///
/// Why the branch is not optional. Migration 1303 makes `assign_admin_role`
/// refuse a promotion that carries no region (`REGION_REQUIRED`): an admin with
/// no assignment runs nothing, and before 1303 such a row was read as global.
/// The branch is never guessed - a promotion starts with nothing selected, and
/// an admin who already has one starts on that branch, which is their recorded
/// assignment rather than an assumption.
///
/// [assignRole] performs the server call so the caller keeps its own identifier
/// and its own post-success bookkeeping; the flow owns the steps, the wording
/// and the refusal sentence. When the branch of an existing admin changes, the
/// branch moves first: if the server refuses the move, the role has not changed
/// either.
Future<bool> showAdminRoleAssignmentFlow(
  BuildContext context, {
  required WidgetRef ref,
  required String memberLabel,
  required String roleDb,
  required bool isPromotion,
  required Future<void> Function(String roleDb, String? regionId) assignRole,
  String? currentRegionId,
  Future<void> Function(String regionId)? assignRegion,
  Future<Region?> Function(BuildContext context)? pickRegion,
}) async {
  final l10n = AppLocalizations.of(context);
  final controller = _RoleAssignmentFlowController(
    l10n: l10n,
    memberLabel: memberLabel,
    roleDb: roleDb,
    isPromotion: isPromotion,
    currentRegionId: currentRegionId,
    assignRole: assignRole,
    assignRegion: assignRegion,
    pickRegion: pickRegion,
  );
  try {
    final saved = await GlassDialog.show<bool>(
      context,
      title: Text(l10n.adminRoleFlowTitle),
      content: _RoleAssignmentFlowBody(controller: controller),
      // The buttons sit in the dialog's pinned action row, outside the
      // scrolling body: at 2x text on a small phone the body scrolls and the
      // person can still see what they are about to confirm.
      actions: [_RoleAssignmentFlowActions(controller: controller)],
    );
    return saved ?? false;
  } finally {
    controller.dispose();
  }
}

/// The state of one role change, held outside the dialog body so the pinned
/// action row and the scrolling body read the same thing.
class _RoleAssignmentFlowController extends ChangeNotifier {
  _RoleAssignmentFlowController({
    required this.l10n,
    required this.memberLabel,
    required this.roleDb,
    required this.isPromotion,
    required this.assignRole,
    this.currentRegionId,
    this.assignRegion,
    this.pickRegion,
  });

  final AppLocalizations l10n;
  final String memberLabel;
  final String roleDb;
  final bool isPromotion;
  final String? currentRegionId;
  final Future<void> Function(String roleDb, String? regionId) assignRole;
  final Future<void> Function(String regionId)? assignRegion;
  final Future<Region?> Function(BuildContext context)? pickRegion;

  Region? region;
  bool loadingCurrentRegion = false;
  bool busy = false;
  bool confirming = false;
  String? error;

  /// The branch the admin already runs, named rather than guessed. A branch we
  /// cannot name is left unselected: the confirm sentence has to be true, so an
  /// unresolved id is never printed as if it were a region.
  Future<void> loadCurrentRegion(RegionRepository repository) async {
    final id = currentRegionId;
    if (id == null || id.isEmpty) return;
    loadingCurrentRegion = true;
    notifyListeners();
    Region? found;
    try {
      found = await repository.getRegion(id);
    } catch (_) {
      found = null;
    }
    region = found;
    loadingCurrentRegion = false;
    notifyListeners();
  }

  Future<void> chooseBranch(BuildContext context, WidgetRef ref) async {
    final picked = pickRegion != null
        ? await pickRegion!(context)
        : await showScopedRegionPicker(
            context,
            ref,
            selectedRegionId: region?.id,
          );
    if (picked == null) return;
    region = picked;
    error = null;
    notifyListeners();
  }

  void goToConfirm() {
    confirming = true;
    notifyListeners();
  }

  void goBack() {
    confirming = false;
    notifyListeners();
  }

  /// Returns true when the change reached the server.
  Future<bool> submit() async {
    final branch = region;
    if (branch == null || busy) return false;
    busy = true;
    error = null;
    notifyListeners();
    try {
      // Moving an existing admin's branch is its own server call, and it goes
      // first: if it is refused, the role has not changed either.
      final movingBranch =
          !isPromotion &&
          assignRegion != null &&
          branch.id != currentRegionId;
      if (movingBranch) {
        await assignRegion!(branch.id);
      }
      // A promotion carries the branch in the same call, so the admin is never
      // created without one. A re-role does not: 1303 ignores the region on
      // that path, and the branch was already dealt with above.
      await assignRole(roleDb, isPromotion ? branch.id : null);
      busy = false;
      notifyListeners();
      return true;
    } catch (e) {
      error = adminActionErrorMessage(l10n, e);
      busy = false;
      notifyListeners();
      return false;
    }
  }
}

class _RoleAssignmentFlowBody extends ConsumerStatefulWidget {
  const _RoleAssignmentFlowBody({required this.controller});

  final _RoleAssignmentFlowController controller;

  @override
  ConsumerState<_RoleAssignmentFlowBody> createState() =>
      _RoleAssignmentFlowBodyState();
}

class _RoleAssignmentFlowBodyState
    extends ConsumerState<_RoleAssignmentFlowBody> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    unawaited(
      widget.controller.loadCurrentRegion(ref.read(regionRepositoryProvider)),
    );
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final l10n = c.l10n;
    final cs = Theme.of(context).colorScheme;
    final lang = Localizations.localeOf(context).languageCode;
    final regionName = c.region?.displayName(lang);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // On the confirm step the sentence below already names the person, the
        // role and the branch, so repeating them above it would push the
        // sentence itself out of view at 2x text on a small phone.
        if (!c.confirming) ...[
          _fact(l10n.adminRoleFlowPerson, c.memberLabel, cs),
          _fact(l10n.adminRoleFlowRole, adminRoleInWords(c.roleDb, l10n), cs),
          const SizedBox(height: AppSpacing.d16),
        ],
        // The refusal sits at the top of the body, not under the buttons: at
        // 2x text the body scrolls, and an error the person has to scroll to
        // find is an error they will not read.
        if (c.error != null) ...[
          const SizedBox(height: AppSpacing.d12),
          Container(
            padding: const EdgeInsets.all(AppSpacing.d12),
            decoration: BoxDecoration(
              color: cs.error.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
              border: Border.all(color: cs.error.withValues(alpha: 0.35)),
            ),
            child: Text(
              c.error!,
              key: const Key('admin-role-flow-error'),
              style: TextStyle(color: cs.error, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: AppSpacing.d16),
        ],
        if (c.confirming)
          ..._confirmStep(context, l10n, cs, regionName)
        else
          ..._branchStep(context, l10n, cs, regionName),
      ],
    );
  }

  Widget _fact(String label, String value, ColorScheme cs) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.d4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$label: ', style: TextStyle(color: cs.onSurfaceVariant)),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );

  List<Widget> _branchStep(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme cs,
    String? regionName,
  ) {
    final c = widget.controller;
    final hasBranch = c.currentRegionId != null && c.currentRegionId!.isNotEmpty;
    return [
      Text(
        l10n.adminRoleFlowBranchStep,
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: AppSpacing.d8),
      RegionSelectorButton(
        key: const Key('admin-role-flow-branch'),
        label: l10n.adminMgmtSelectRegion,
        selectedName: regionName,
        onTap: c.busy
            ? () {}
            : () => unawaited(c.chooseBranch(context, ref)),
      ),
      if (c.loadingCurrentRegion)
        const Padding(
          padding: EdgeInsets.only(top: AppSpacing.d8),
          child: LinearProgressIndicator(),
        ),
      const SizedBox(height: AppSpacing.d8),
      Text(
        hasBranch
            ? l10n.adminRoleFlowBranchHintExisting
            : l10n.adminRoleFlowBranchHintNew,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ];
  }

  List<Widget> _confirmStep(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme cs,
    String? regionName,
  ) => [
    Text(
      l10n.adminRoleFlowConfirmStep,
      style: Theme.of(
        context,
      ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
    ),
    const SizedBox(height: AppSpacing.d8),
    Container(
      padding: const EdgeInsets.all(AppSpacing.d12),
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        border: Border.all(color: cs.primary.withValues(alpha: 0.18)),
      ),
      child: Text(
        l10n.adminRoleConfirmSentence(
          widget.controller.memberLabel,
          adminRoleInWords(widget.controller.roleDb, l10n),
          regionName ?? '',
        ),
        key: const Key('admin-role-flow-confirm-sentence'),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    const SizedBox(height: AppSpacing.d8),
    Text(
      l10n.adminRoleConfirmNote,
      style: Theme.of(context).textTheme.bodySmall,
    ),
  ];
}

class _RoleAssignmentFlowActions extends ConsumerWidget {
  const _RoleAssignmentFlowActions({required this.controller});

  final _RoleAssignmentFlowController controller;

  Future<void> _confirm(BuildContext context) async {
    final saved = await controller.submit();
    if (!saved || !context.mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The action row is built once by the dialog, so it has to listen to the
    // controller itself: otherwise "Next" stays disabled after a branch is
    // picked and the person has no way forward.
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => _row(context),
    );
  }

  Widget _row(BuildContext context) {
    final l10n = controller.l10n;
    if (controller.confirming) {
      return GlassDialogActions(
        actions: [
          TextButton(
            onPressed: controller.busy ? null : controller.goBack,
            child: Text(l10n.back),
          ),
          FilledButton(
            onPressed: controller.busy
                ? null
                : () => unawaited(_confirm(context)),
            child: controller.busy
                ? const SizedBox(
                    width: AppSpacing.d16,
                    height: AppSpacing.d16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.confirm),
          ),
        ],
      );
    }
    return GlassDialogActions(
      actions: [
        TextButton(
          onPressed: controller.busy ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: controller.region == null
              ? null
              : controller.goToConfirm,
          child: Text(l10n.next),
        ),
      ],
    );
  }
}
