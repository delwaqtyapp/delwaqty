import 'package:flutter/material.dart';
import 'package:delwaqty/core/auth/admin_permission_catalog.dart';
import 'package:delwaqty/core/auth/admin_permission_labels.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Codes `has_permission` gives every active, in-scope, supervised admin
/// without an explicit grant (migration 361 default matrix). Display mirror
/// only: the server decides. Keep in step with that function.
const Set<String> kDefaultAdminPermissions = {
  'ADMIN_CREATE',
  'ADMIN_ASSIGN',
  'ADMIN_ROLE_ASSIGN',
  'ADMIN_REGION_ASSIGN',
  'ADMIN_SUPERVISOR_ASSIGN',
  'ADMIN_SUSPEND',
  'MEMBER_VIEW',
  'MEMBER_VIEW_LOCATION',
  'MEMBER_VIEW_CHAT_HISTORY',
  'MEMBER_VIEW_COMPLAINTS',
  'MEMBER_VIEW_TIMELINE',
  'MEMBER_MODERATE',
  'MEMBER_WARN',
  'MEMBER_RESTRICT',
  'MEMBER_SUSPEND',
  'EMERGENCY_VIEW',
  'OFFER_CREATE',
  'OFFER_REVIEW',
  'ORDER_VIEW',
  'MERCHANT_VIEW',
  'DRIVER_VIEW',
  'ANALYTICS_VIEW',
  'AUDIT_LOG_VIEW',
};

/// Read-only table: every permission code, who holds it by default, and who
/// may hand it out. Owner holds all; a delegate can only grant the codes
/// that are not owner-only (and since 649, creating admins needs an explicit
/// ADMIN_CREATE grant). Pure display, no server calls.
class AdminRoleMatrixPage extends StatelessWidget {
  const AdminRoleMatrixPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    String t(String en, String arText) => ar ? arText : en;

    Widget cell(String text, {bool strong = false, Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
          color: color,
        ),
      ),
    );

    final rows = <TableRow>[
      TableRow(
        decoration: BoxDecoration(
          color: AppColors.brandPurple.withValues(alpha: 0.08),
        ),
        children: [
          cell(t('Permission', 'الصلاحية'), strong: true),
          cell(t('Owner', 'المالك'), strong: true),
          cell(t('Admin (default)', 'المشرف (افتراضي)'), strong: true),
          cell(t('Who can grant it', 'من يمكنه منحها'), strong: true),
        ],
      ),
    ];
    final children = <Widget>[];
    for (final entry in kAdminPermissionGroups.entries) {
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
          child: Text(
            adminPermissionGroupLabel(l10n, entry.key),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
      );
      children.add(
        Table(
          columnWidths: const {
            0: FlexColumnWidth(3),
            1: FlexColumnWidth(1),
            2: FlexColumnWidth(1.4),
            3: FlexColumnWidth(1.8),
          },
          border: TableBorder.all(color: AppColors.borderSubtle),
          children: [
            rows.first,
            for (final code in entry.value)
              TableRow(
                children: [
                  cell(adminPermissionLabel(l10n, code)),
                  cell(t('Yes', 'نعم'), color: Colors.green.shade700),
                  cell(
                    kDefaultAdminPermissions.contains(code)
                        ? t('Yes', 'نعم')
                        : t('Only if granted', 'عند المنح فقط'),
                  ),
                  cell(
                    isOwnerOnlyPermission(code)
                        ? t('Owner only', 'المالك فقط')
                        : t('Owner or supervisor', 'المالك أو المشرف'),
                  ),
                ],
              ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(t('Roles and permissions', 'الأدوار والصلاحيات')),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            t(
              'The owner holds every permission. Other admins hold the defaults '
                  'below inside their own region and branch, plus whatever the '
                  'owner or their supervisor grants. The server enforces all of '
                  'this; this page only shows it.',
              'المالك يملك كل الصلاحيات. باقي المشرفين لديهم الافتراضي أدناه '
                  'داخل منطقتهم وفرعهم، بالإضافة إلى ما يمنحه لهم المالك أو '
                  'مشرفهم. الخادم هو من يطبّق ذلك، وهذه الصفحة للعرض فقط.',
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}
