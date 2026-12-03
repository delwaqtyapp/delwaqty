import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The store's deep link, on the app's own scheme. The resolver allowlists
/// the `store` host (see deep_link_resolver.dart).
String storeShareLink(String merchantId) => 'io.delwaqty://store/$merchantId';

/// Share modal for a store: a translucent glass card floating over the page
/// (blurred backdrop), with the store genie, a QR code of the deep link, a
/// copyable link and the system share sheet.
Future<void> showMerchantShareSheet(BuildContext context, Merchant merchant) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.28),
    builder: (_) => Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.d24,
        vertical: AppSpacing.d16,
      ),
      child: MerchantShareSheet(merchant: merchant),
    ),
  );
}

class MerchantShareSheet extends StatelessWidget {
  const MerchantShareSheet({super.key, required this.merchant});

  final Merchant merchant;

  static const double _genieHeight = 84;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final link = storeShareLink(merchant.id);
    final address = [
      if (merchant.address != null && merchant.address!.isNotEmpty)
        merchant.address!,
      if (merchant.city != null && merchant.city!.isNotEmpty) merchant.city!,
    ].join(', ');

    return SingleChildScrollView(
      child: Stack(
        alignment: AlignmentDirectional.topCenter,
        clipBehavior: Clip.none,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(
              top: _genieHeight - AppSpacing.d16,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    AppSpacing.d20,
                    AppSpacing.d24,
                    AppSpacing.d20,
                    AppSpacing.d20,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.black.withValues(alpha: 0.55)
                        : Colors.white.withValues(alpha: 0.78),
                    borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.14)
                          : Colors.black.withValues(alpha: 0.06),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: cs.primary.withValues(
                          alpha: isDark ? 0.45 : 0.22,
                        ),
                        blurRadius: 40,
                        offset: const Offset(0, 16),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: AppSpacing.d16),
                      Text(
                        l10n.storeShareTitle,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.d4),
                      Text(
                        merchant.name,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.d16),
                      Center(
                        child: Container(
                          padding: const EdgeInsetsDirectional.all(
                            AppSpacing.d16,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: AppSpacing.borderRadiusCard,
                            border: Border.all(color: cs.outlineVariant),
                          ),
                          child: QrImageView(
                            data: link,
                            size: 160,
                            eyeStyle: QrEyeStyle(
                              eyeShape: QrEyeShape.square,
                              color: cs.primary,
                            ),
                            dataModuleStyle: QrDataModuleStyle(
                              dataModuleShape: QrDataModuleShape.circle,
                              color: cs.primary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.d8),
                      Text(
                        l10n.storeShareScan,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.d12),
                      Container(
                        padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: AppSpacing.d12,
                          vertical: AppSpacing.d8,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest.withValues(
                            alpha: 0.4,
                          ),
                          borderRadius: AppSpacing.borderRadiusSm,
                        ),
                        child: Text(
                          link,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textDirection: TextDirection.ltr,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.d16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                await Clipboard.setData(
                                  ClipboardData(text: link),
                                );
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(l10n.storeShareCopied),
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              label: Text(l10n.storeShareCopyLink),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.d12),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                final text = StringBuffer(
                                  '${merchant.name} - ${l10n.appName}',
                                );
                                if (address.isNotEmpty) {
                                  text.write('\n$address');
                                }
                                text.write('\n$link');
                                SharePlus.instance.share(
                                  ShareParams(text: text.toString()),
                                );
                              },
                              icon: const Icon(Icons.share_outlined, size: 18),
                              label: Text(l10n.share),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Image.asset(
            'assets/egypt/genie/merchant_store.webp',
            height: _genieHeight,
            semanticLabel: merchant.name,
          ),
          PositionedDirectional(
            top: _genieHeight - AppSpacing.d8,
            start: AppSpacing.d8,
            child: IconButton(
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              style: IconButton.styleFrom(
                backgroundColor: isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.06),
              ),
              icon: const Icon(Icons.close_rounded, size: 20),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }
}
