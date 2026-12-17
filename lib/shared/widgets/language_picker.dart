import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:delwaqty/core/localization/dynamic_locale.dart';
import 'package:delwaqty/core/localization/locale_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The shared, data-driven language picker used by the customer,
/// provider, captain and admin apps.
///
/// Every language is named in itself ([kLanguageAutonyms]), so a person
/// who cannot read the current UI language can still find their own.
/// The first row is "Phone language": choosing it clears any manual
/// choice and the app follows the phone again. The row in effect
/// carries a check mark: the manual language, or the phone row while
/// the selection is dynamic.
class LanguagePickerList extends StatelessWidget {
  const LanguagePickerList({
    super.key,
    required this.selection,
    required this.onPickLanguage,
    required this.onPickPhone,
  });

  final LocaleSelection selection;
  final ValueChanged<String> onPickLanguage;
  final VoidCallback onPickPhone;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final supportedCodes = <String>{
      for (final locale in AppLocalizations.supportedLocales)
        normalizeLanguageCode(locale.languageCode),
    };
    final phoneResolution = resolveDynamicLocale(
      savedCode: null,
      deviceLocales: PlatformDispatcher.instance.locales,
      supported: AppLocalizations.supportedLocales,
    );
    final phoneCode = phoneResolution.locale.languageCode;
    final phoneName = kLanguageAutonyms[phoneCode] ?? phoneCode;

    return ListView(
      shrinkWrap: true,
      children: [
        _PickerRow(
          key: const ValueKey<String>('language-picker-phone'),
          title: l10n.languagePhoneOption,
          subtitle: phoneName,
          icon: Icons.phone_iphone_rounded,
          selected: !selection.isManual,
          onTap: onPickPhone,
        ),
        const Divider(height: 1),
        for (final code in kLanguageDisplayOrder)
          if (supportedCodes.contains(code))
            _PickerRow(
              key: ValueKey<String>('language-picker-$code'),
              title: kLanguageAutonyms[code] ?? code,
              subtitle: null,
              icon: Icons.language_rounded,
              selected:
                  selection.isManual &&
                  selection.locale.languageCode == code,
              onTap: () => onPickLanguage(code),
            ),
      ],
    );
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: ListTile(
        leading: Icon(
          icon,
          color: selected ? colorScheme.primary : colorScheme.onSurfaceVariant,
        ),
        title: Text(
          title,
          style: TextStyle(
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? colorScheme.primary : null,
          ),
        ),
        subtitle: subtitle == null ? null : Text(subtitle!),
        trailing: selected
            ? Icon(Icons.check_circle_rounded, color: colorScheme.primary)
            : null,
        onTap: onTap,
      ),
    );
  }
}

/// Shows the shared picker as a bottom sheet. The sheet closes itself
/// after a pick; the callbacks own the saving.
Future<void> showLanguagePickerSheet(
  BuildContext context, {
  required LocaleSelection selection,
  required Future<void> Function(String code) onPickLanguage,
  required Future<void> Function() onPickPhone,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final l10n = AppLocalizations.of(sheetContext);
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                l10n.chooseAppLanguage,
                style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Flexible(
              child: LanguagePickerList(
                selection: selection,
                onPickLanguage: (code) async {
                  await onPickLanguage(code);
                  if (sheetContext.mounted) {
                    Navigator.of(sheetContext).pop();
                  }
                },
                onPickPhone: () async {
                  await onPickPhone();
                  if (sheetContext.mounted) {
                    Navigator.of(sheetContext).pop();
                  }
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// First-run gate: when the phone language matched nothing supported
/// and the picker has not been answered yet, the language choice is
/// asked once, over the app, in every language's own name. Picking a
/// language saves it manually; picking "Phone language" keeps the
/// dynamic behaviour. Either answer closes the gate for good.
class FirstRunLanguageGate extends StatelessWidget {
  const FirstRunLanguageGate({
    super.key,
    required this.selection,
    required this.onPickLanguage,
    required this.onPickPhone,
    required this.child,
  });

  final LocaleSelection selection;
  final Future<void> Function(String code) onPickLanguage;
  final Future<void> Function() onPickPhone;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!selection.needsFirstRunChoice) return child;
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Stack(
      children: [
        child,
        Positioned.fill(
          child: Material(
            color: theme.colorScheme.surface,
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 4),
                    child: Text(
                      l10n.languageFirstRunTitle,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    child: Text(
                      l10n.languageChangeAnytime,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Expanded(
                    child: LanguagePickerList(
                      selection: selection,
                      onPickLanguage: onPickLanguage,
                      onPickPhone: onPickPhone,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
