import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/localization/locale_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/gradient_background.dart';
import 'package:delwaqty/shared/widgets/language_picker.dart';

/// Dedicated language picker. The list is the shared data-driven
/// picker: "Phone language" first, then every supported language named
/// in itself. A tap applies at once and closes the page; the check
/// mark shows the selection in effect.
class LanguagePage extends ConsumerWidget {
  const LanguagePage({super.key});

  void _close(BuildContext context) {
    // canPop asserts when no GoRouter is in context (e.g. the page is
    // hosted outside the router); fall back to the Navigator then.
    var popped = false;
    try {
      if (context.canPop()) {
        context.pop();
        popped = true;
      }
    } catch (_) {
      popped = false;
    }
    if (!popped) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final selection = ref.watch(localeSelectionProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.language)),
      body: GradientBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
                Text(
                  l10n.chooseAppLanguage,
                  style: context.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),
                Text(
                  l10n.languageChangeAnytime,
                  style: context.textTheme.bodyMedium?.copyWith(
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                Expanded(
                  child: LanguagePickerList(
                    selection: selection,
                    onPickLanguage: (code) async {
                      await ref
                          .read(localeSelectionProvider.notifier)
                          .setLocale(Locale(code));
                      if (context.mounted) _close(context);
                    },
                    onPickPhone: () async {
                      await ref
                          .read(localeSelectionProvider.notifier)
                          .usePhoneLanguage();
                      if (context.mounted) _close(context);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
