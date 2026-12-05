import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/provider/merchant/data/shop_discount_api.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Merchant discount % (P5, SPEC §3.4 — mockup screen 6).
///
/// The merchant sets one % for his whole shop. It is a REAL discount:
/// the % is stored on the shop (migration TBD, see `migration-proposal/`),
/// the customer sees the discounted price, and the bill reflects it.
/// The banner % and the applied % always match — both read the shop's
/// set % ([Merchant.discountPercent]); setting the % here never creates
/// or publishes an offer banner (SPEC §8.4: a banner still needs admin
/// approval through the offers flow).
///
/// Slider range is 0–50% (quick buttons 5/10/15/20/25/50); the server
/// accepts 0–100, so raising the cap later needs no migration. The
/// preview uses a 100 EGP sample price so the merchant sees the
/// discounted price and the saving live, before saving.
class MerchantDiscountSettingsPage extends ConsumerStatefulWidget {
  const MerchantDiscountSettingsPage({super.key});

  @override
  ConsumerState<MerchantDiscountSettingsPage> createState() =>
      _MerchantDiscountSettingsPageState();
}

class _MerchantDiscountSettingsPageState
    extends ConsumerState<MerchantDiscountSettingsPage> {
  static const double _maxPercent = 50;
  static const double _samplePrice = 100;
  static const List<double> _quickValues = [5, 10, 15, 20, 25, 50];

  double? _savedPercent;
  double _draftPercent = 0;
  Object? _error;
  bool _loading = true;
  bool _busy = false;

  ShopDiscountApi get _api => ref.read(shopDiscountApiProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final value = await _api.currentDiscountPercent();
      if (mounted) {
        setState(() {
          _savedPercent = value;
          _draftPercent = (value ?? 0).clamp(0, _maxPercent);
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  double get _discountedSample => _samplePrice * (1 - _draftPercent / 100);

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (_draftPercent <= 0) {
        await _api.clearDiscount();
        if (mounted) {
          setState(() => _savedPercent = null);
          ScaffoldMessenger.of(context).showTrackedSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context).shopDiscountCleared),
            ),
          );
        }
      } else {
        final saved = await _api.setDiscountPercent(_draftPercent);
        if (mounted) {
          setState(() => _savedPercent = saved);
          ScaffoldMessenger.of(context).showTrackedSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context).shopDiscountSaved),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clear() async {
    if (_busy) return;
    setState(() {
      _draftPercent = 0;
    });
    await _save();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      // Title style based on the theme entry, NOT the theme's AppBar
      // titleTextStyle (bare AppTextStyles token, no fontFamily —
      // replaces the ambient style, renders tofu in tests; P3 lesson).
      appBar: AppBar(
        title: Text(l10n.shopDiscount),
        titleTextStyle: Theme.of(context).textTheme.titleLarge?.copyWith(
          color: Theme.of(context).colorScheme.onSurface,
          fontWeight: FontWeight.w800,
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? ErrorState(message: appErrorText(context, _error), onRetry: _load)
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
                children: [
                  Text(l10n.shopDiscountExplain),
                  const SizedBox(height: AppSpacing.lg),
                  GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                l10n.shopDiscountPercentLabel,
                                style: AppTextStyles.titleSmall,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.brandPurple,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                _draftPercent <= 0
                                    ? l10n.shopDiscountNoDiscount
                                    : l10n.discountPercent(
                                        formatDiscountPercent(_draftPercent),
                                      ),
                                style: AppTextStyles.labelMedium.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Slider(
                          value: _draftPercent,
                          min: 0,
                          max: _maxPercent,
                          divisions: _maxPercent.toInt(),
                          label: '${formatDiscountPercent(_draftPercent)}%',
                          activeColor: AppColors.brandPurple,
                          onChanged: _busy
                              ? null
                              : (value) =>
                                    setState(() => _draftPercent = value),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: _quickValues.map((value) {
                            final selected = _draftPercent == value;
                            return OutlinedButton(
                              onPressed: _busy
                                  ? null
                                  : () => setState(() => _draftPercent = value),
                              style: selected
                                  ? OutlinedButton.styleFrom(
                                      backgroundColor: AppColors.brandPurple,
                                      foregroundColor: Theme.of(context)
                                          .colorScheme
                                          .onPrimary,
                                    )
                                  : null,
                              child: Text('${formatDiscountPercent(value)}%'),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.shopDiscountPreview,
                          style: AppTextStyles.titleSmall,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          l10n.shopDiscountExample(
                            '${_samplePrice.toStringAsFixed(0)} ${l10n.currencySymbol}',
                            '${_discountedSample.toStringAsFixed(0)} ${l10n.currencySymbol}',
                          ),
                          style: AppTextStyles.bodyMedium,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Row(
                          children: [
                            const Icon(
                              Icons.local_offer_rounded,
                              color: AppColors.brandPurple,
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Text(
                                _draftPercent <= 0
                                    ? l10n.shopDiscountNoDiscount
                                    : l10n.discountPercent(
                                        formatDiscountPercent(_draftPercent),
                                      ),
                                style: AppTextStyles.labelMedium,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        color: AppColors.brandPurple,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          l10n.shopDiscountApprovalNote,
                          style: AppTextStyles.bodySmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: _busy ? null : _save,
                          child: Text(l10n.saveChanges),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      if (_savedPercent != null && _savedPercent! > 0)
                        OutlinedButton(
                          onPressed: _busy ? null : _clear,
                          child: Text(l10n.shopDiscountClear),
                        ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }
}
