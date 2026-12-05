import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Scope values the server accepts for an admin's region assignment.
const kAdminScopeSelf = 'self';
const kAdminScopeDescendants = 'descendants';

/// A region with no parent is a root. 'descendants' on a root is country
/// level on the server (`_is_country_admin_uid`): the admin sees every region.
bool regionIsRoot(Region region) => region.parentRegionId == null;

/// Asks the admin who is granting access how far it reaches over [region].
///
/// There is no default: neither choice is selected when the dialog opens and
/// Confirm stays disabled until one is picked. When the region is a root and
/// the choice is 'descendants', the dialog says plainly that the admin will
/// see every region, and the confirm button says what it grants.
///
/// Returns 'self' or 'descendants', or null when the admin backs out.
Future<String?> askAdminScope(BuildContext context, {required Region region}) {
  return showDialog<String>(
    context: context,
    builder: (_) => AdminScopeDialog(region: region),
  );
}

/// Same, for a region known only by id. Fails closed: when the region cannot
/// be read, nothing is granted, because the dialog could not say truthfully
/// how wide the grant is.
Future<String?> askAdminScopeForRegionId(
  BuildContext context,
  WidgetRef ref, {
  required String regionId,
}) async {
  Region? region;
  try {
    region = await ref.read(regionByIdProvider(regionId).future);
  } catch (_) {
    region = null;
  }
  if (region == null || !context.mounted) return null;
  return askAdminScope(context, region: region);
}

class AdminScopeDialog extends StatefulWidget {
  const AdminScopeDialog({super.key, required this.region});

  final Region region;

  @override
  State<AdminScopeDialog> createState() => _AdminScopeDialogState();
}

class _AdminScopeDialogState extends State<AdminScopeDialog> {
  String? _scope;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final everyRegion =
        _scope == kAdminScopeDescendants && regionIsRoot(widget.region);
    return AlertDialog(
      title: Text(loc.adminScopeTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.region.displayName(lang),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(loc.adminScopeHint),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            emptySelectionAllowed: true,
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: kAdminScopeSelf,
                label: Text(loc.adminMgmtScopeSelf),
              ),
              ButtonSegment(
                value: kAdminScopeDescendants,
                label: Text(loc.adminMgmtScopeDescendants),
              ),
            ],
            selected: _scope == null ? <String>{} : {_scope!},
            onSelectionChanged: (v) =>
                setState(() => _scope = v.isEmpty ? null : v.first),
          ),
          if (everyRegion) ...[
            const SizedBox(height: 12),
            Text(
              loc.adminScopeRootWarning,
              key: const Key('adminScopeRootWarning'),
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(loc.adminMgmtCancel),
        ),
        FilledButton(
          key: const Key('adminScopeConfirm'),
          onPressed: _scope == null
              ? null
              : () => Navigator.of(context).pop(_scope),
          child: Text(
            everyRegion ? loc.adminScopeRootConfirm : loc.adminMgmtConfirm,
          ),
        ),
      ],
    );
  }
}
