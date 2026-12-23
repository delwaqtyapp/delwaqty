import 'package:flutter/material.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// A section of a page that failed to load, drawn where the section would
/// have been.
///
/// The page around it loaded, so a full-page [ErrorState] would overstate the
/// failure. But a section that disappears with no word leaves the customer
/// unable to tell a slow store from a broken one and with nothing to press,
/// which is the defect the founder reported on 19 Dec: a store page whose
/// branches, hours and offers failed simply showed a shorter page.
///
/// That is the rule this widget exists to keep, and it holds on its own: any
/// section that can fail gets this notice instead of shrinking the page in
/// silence, whether or not it is one he happened to see.
///
/// One line, the app's own retry verb, and no colour of its own: the text
/// reads from the shared theme like every other secondary line, so this adds
/// no new surface for the design system to approve.
class InlineRetryNotice extends StatelessWidget {
  const InlineRetryNotice({
    required this.message,
    required this.onRetry,
    super.key,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);

    return Row(
      children: [
        Icon(
          Icons.cloud_off_rounded,
          size: AppSpacing.d16,
          color: colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: AppSpacing.d8),
        Expanded(
          child: Text(
            message,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ),
        TextButton(onPressed: onRetry, child: Text(l10n.retry)),
      ],
    );
  }
}
