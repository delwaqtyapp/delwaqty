import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart'
    as commerce;
import 'package:delwaqty/features/customer/commerce/domain/entities/coupon.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/location/presentation/widgets/smart_map_picker_sheet.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/utils/egypt_phone.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/animated_slide_in.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/summary_row.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;
import 'package:delwaqty/core/utils/money_format.dart';

class CheckoutPage extends ConsumerStatefulWidget {
  const CheckoutPage({super.key});

  @override
  ConsumerState<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends ConsumerState<CheckoutPage> {
  String _paymentMethod = 'cash';
  // 788: the person the captain calls at the door. Captured only when the
  // server reports that the account has nothing usable, and kept for the
  // retry and for the other stores of one multi-store checkout.
  String? _recipientName;
  String? _recipientPhone;
  UserLocation? _deliveryLocation;
  final _addressController = TextEditingController();

  // One coupon field per store (672): each store's order redeems its own
  // coupon. Keyed by merchant id; single-store checkout uses the one entry.
  final _couponControllers = <String, TextEditingController>{};

  TextEditingController _couponControllerFor(String merchantId) {
    return _couponControllers.putIfAbsent(
      merchantId,
      TextEditingController.new,
    );
  }

  bool _isPlacing = false;
  bool _addressPrefilled = false;
  // Idempotency key is 'checkout-<cart id>-<sha256 of the order content>':
  // the cart is persisted in SharedPreferences and its id survives a
  // page/app-process death, so a retry after a lost response replays the
  // first order instead of creating a second one (second stock decrement,
  // second coupon redemption). A per-attempt key kept only in page state
  // died with the page and broke exactly that replay — do not reintroduce
  // it here.
  // The content hash covers items, delivery address and coupon (see
  // _idempotencyKeyFor): if the cart changed after a lost response, the
  // key changes too, so the retry places a NEW order for the new content
  // instead of replaying the first order — or, once 617's
  // _assert_idempotency_match lands, hanging on IDEMPOTENCY_MISMATCH
  // under the old cart-only key. Correction to the earlier comment: 617
  // contains no Dart content-hash key, and 617 lands BEFORE 609 in merge
  // order — it only adds the server-side replay comparison. This key is
  // the client-side half of that fix.
  final _noteController = TextEditingController();
  // Saved-address label shown as a "Label - address" prefix in the field;
  // kept so the order carries the plain address only.
  String _addressLabel = '';
  // The pin was set while the field read [_pinText]; a big edit drops it.
  UserLocation? _pinSeen;
  String _pinText = '';

  @override
  void initState() {
    super.initState();
    // A snackbar queued on an earlier page (e.g. add-to-cart) must never
    // overlay Place Order; drop it as checkout opens.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    });
    final loc = ref.read(userLocationProvider).value;
    if (loc != null && loc.detailedAddress.isNotEmpty) {
      _addressController.text = loc.detailedAddress;
      _deliveryLocation = loc;
      _addressPrefilled = true;
    }
  }

  @override
  void dispose() {
    _addressController.dispose();
    for (final c in _couponControllers.values) {
      c.dispose();
    }
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickAddressOnMap() async {
    final picked = await SmartMapPickerSheet.show(context);
    if (picked != null && mounted) {
      setState(() {
        _addressLabel = '';
        _addressController.text = picked.detailedAddress;
        _deliveryLocation = picked;
        _addressPrefilled = true;
      });
    }
  }

  Future<void> _addNewAddress() async {
    // Batch 20 #2: this used to just edit the current checkout address text.
    // Now it is a real add-address form: label + address + exact location,
    // saved to user_addresses and selected for this checkout.
    final l10n = AppLocalizations.of(context);
    final labelController = TextEditingController();
    final addressController = TextEditingController();
    // Batch 23 #2: do NOT prefill the address with the reverse-geocoded
    // name - the user types their own address text; the geocoded string is
    // the fallback only when they leave the field empty.
    UserLocation? loc = _deliveryLocation;
    try {
      final saved = await showDialog<bool>(
        context: context,
        barrierColor: kGlassBarrierColor,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setLocal) => GlassDialog(
            title: Text(l10n.addNewAddress),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: labelController,
                  decoration: InputDecoration(
                    hintText: l10n.addressLabel,
                    prefixIcon: const Icon(Icons.label_outline_rounded),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addressController,
                  maxLines: 3,
                  minLines: 1,
                  decoration: InputDecoration(
                    hintText: l10n.selectDeliveryAddress,
                    prefixIcon: const Icon(Icons.location_on_outlined),
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.edit_location_alt_rounded, size: 18),
                  label: Text(l10n.pickLocationOnMap),
                  onPressed: () async {
                    final picked = await SmartMapPickerSheet.show(context);
                    if (picked != null) {
                      setLocal(() {
                        loc = picked;
                        addressController.text = picked.detailedAddress;
                      });
                    }
                  },
                ),
                if (loc == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      l10n.addressLocationRequired,
                      style: context.textTheme.bodySmall?.copyWith(
                        color: context.colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: loc == null
                    ? null
                    : () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.save),
              ),
            ],
          ),
        ),
      );
      if (saved != true || !mounted || loc == null) return;
      final client = Supabase.instance.client;
      final uid = client.auth.currentUser?.id;
      if (uid == null) return;
      final addressText = addressController.text.trim().isNotEmpty
          ? addressController.text.trim()
          : loc!.detailedAddress;
      await client.from('user_addresses').insert({
        'user_id': uid,
        'label': labelController.text.trim(),
        'address': addressText,
        'latitude': loc!.latitude,
        'longitude': loc!.longitude,
        'is_default': false,
      });
      if (!mounted) return;
      ref.invalidate(_savedAddressesProvider);
      final labelText = labelController.text.trim();
      setState(() {
        _addressLabel = labelText;
        _addressController.text = labelText.isNotEmpty
            ? '$labelText - $addressText'
            : addressText;
        _deliveryLocation = loc;
        _addressPrefilled = true;
      });
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(l10n.addressSaved)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(l10n.locationConfirmFailed)),
        );
      }
    } finally {
      labelController.dispose();
      addressController.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!identical(_pinSeen, _deliveryLocation)) {
      _pinSeen = _deliveryLocation;
      _pinText = _addressController.text;
    }
    final l10n = AppLocalizations.of(context);
    final colorScheme = context.colorScheme;
    final textTheme = context.textTheme;
    final cartAsync = ref.watch(_cartFutureProvider);
    final userLoc = ref.watch(userLocationProvider).value;
    final savedAddresses = ref.watch(_savedAddressesProvider).value;
    if (!_addressPrefilled &&
        _addressController.text.isEmpty &&
        savedAddresses != null &&
        savedAddresses.isNotEmpty) {
      final def = savedAddresses.firstWhere(
        (a) => a['is_default'] == true,
        orElse: () => savedAddresses.first,
      );
      final lat = (def['latitude'] as num?)?.toDouble();
      final lng = (def['longitude'] as num?)?.toDouble();
      final addr = (def['address'] as String?) ?? '';
      final lbl = (def['label'] as String?)?.trim() ?? '';
      if (lat != null && lng != null && addr.isNotEmpty) {
        _addressController.text = lbl.isNotEmpty ? '$lbl - $addr' : addr;
        _addressLabel = lbl;
        _deliveryLocation = UserLocation(
          latitude: lat,
          longitude: lng,
          detailedAddress: addr,
        );
        _addressPrefilled = true;
      }
    }
    if (!_addressPrefilled &&
        _addressController.text.isEmpty &&
        userLoc != null &&
        userLoc.detailedAddress.isNotEmpty) {
      _addressController.text = userLoc.detailedAddress;
      _deliveryLocation = userLoc;
      _addressPrefilled = true;
    }

    // Totals are computed here, not inside the cart branch, because the
    // sticky action bar below needs them and it lives outside the branch.
    // The state is one cart per store (672); a single-store checkout is a
    // one-element list and every figure below reduces to today's values.
    final cartsNow = (cartAsync.value ?? const <commerce.Cart>[])
        .where((c) => c.items.isNotEmpty)
        .toList();
    // 672: with the flag on, every store after the first carries a flat
    // +5 EGP on its delivery fee, computed by the SERVER at create_order.
    // The client mirrors it for display only, in cart order, the same
    // order the checkout loop places the orders in.
    final flagOn = ref.watch(multiStoreCartEnabledProvider).value ?? false;
    // Reviewer #1560: a persisted group means an earlier attempt already
    // placed at least one store under it, so every remaining store pays
    // the +5 and the summary must show exactly that.
    final persistedGroup = ref.watch(persistedCheckoutGroupIdProvider).value;
    final grouped = flagOn && (cartsNow.length > 1 || persistedGroup != null);
    var deliveryFee = 0.0;
    for (var i = 0; i < cartsNow.length; i++) {
      final cart = cartsNow[i];
      final fee =
          ref.watch(_merchantFeeProvider(cart.merchantId)).value ??
          cart.deliveryFee;
      deliveryFee +=
          fee + (grouped && (i > 0 || persistedGroup != null) ? 5 : 0);
    }
    final subtotalSum = cartsNow.fold<double>(0, (sum, c) => sum + c.subtotal);
    final discountSum = cartsNow.fold<double>(0, (sum, c) => sum + c.discount);
    // Migration 395: the delay-apology gift shows here as an
    // automatic platform-credit discount. The server is authoritative
    // at create_order; the provider mirrors min(available, amount due)
    // for display only.
    final dueBeforeCredit = cartsNow.isEmpty
        ? 0.0
        : subtotalSum + deliveryFee - discountSum;
    final platformCredit = cartsNow.isEmpty
        ? 0.0
        : (ref.watch(_platformCreditProvider(dueBeforeCredit)).value ?? 0.0);
    final creditApplied = dueBeforeCredit <= 0
        ? 0.0
        : platformCredit.clamp(0.0, dueBeforeCredit).toDouble();
    final orderTotal = dueBeforeCredit - creditApplied;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset('assets/logo app/logo.webp', height: 24),
            const SizedBox(width: 8),
            // Flexible, not a bare Text: at 320dp with a 2x text scale the
            // title is wider than the bar and used to push the mark out.
            Flexible(
              child: Text(
                l10n.checkout,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: cartsNow.isEmpty
          ? null
          : _CheckoutActionBar(
              total: orderTotal,
              deliveryFee: deliveryFee,
              isPlacing: _isPlacing,
              onPlace: () => _placeOrder(cartsNow, orderTotal),
            ),
      body: cartAsync.when(
        data: (carts) {
          final active = carts.where((c) => c.items.isNotEmpty).toList();
          if (active.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const GenieArt(
                    kind: GenieKind.emptyCart,
                    size: 64,
                    artSize: 88,
                  ),
                  const SizedBox(height: 16),
                  Text(l10n.emptyCart, style: textTheme.titleMedium),
                  const SizedBox(height: 8),
                  FilledButton.tonal(
                    onPressed: () => context.push('/market'),
                    child: Text(l10n.browseMerchants),
                  ),
                ],
              ),
            );
          }

          // The merchant's real delivery time (merchants.delivery_time_min),
          // from the single store's merchant; 30-40 stays the fallback when
          // the merchant sets none (null or zero). The row shows only when
          // active.length == 1, so active.first is that store's merchant.
          final deliveryMinutes = ref
              .watch(
                cartMerchantDeliveryMinutesProvider(active.first.merchantId),
              )
              .asData
              ?.value;
          final deliveryTimeValue =
              deliveryMinutes != null && deliveryMinutes > 0
              ? l10n.estimatedDeliveryTime('$deliveryMinutes')
              : l10n.estimatedDeliveryTime('30-40');

          // 395: pull to refresh re-reads the gift balance (and the fee),
          // so credit granted or spent elsewhere never stays stale here.
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(_platformCreditProvider);
              for (final cart in active) {
                ref.invalidate(_merchantFeeProvider(cart.merchantId));
              }
              // Keep the spinner up until the fresh reads actually come
              // back; a failure surfaces through the provider error state.
              try {
                await ref.read(_platformCreditProvider(dueBeforeCredit).future);
                for (final cart in active) {
                  await ref.read(_merchantFeeProvider(cart.merchantId).future);
                }
              } catch (_) {}
            },
            child: ListView(
              // Always scrollable so pull-to-refresh works even when the
              // checkout content fits on screen.
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                AnimatedFadeIn(
                  child: _SectionTitle(title: l10n.deliveryAddress),
                ),
                const SizedBox(height: 8),
                AnimatedFadeIn(
                  delay: const Duration(milliseconds: 100),
                  // A single-line field scrolls to keep its caret in view,
                  // and an unfocused one shows the end of text wider than
                  // itself: at 320dp with 2x text the customer read the city
                  // and none of the street, and the same happens at 1x with a
                  // long address. A captain drives to the street, so the
                  // field opens two lines tall and grows when the address
                  // needs more. It is a taller field, and the content below
                  // it moves down to make room.
                  child: _AddressField(
                    controller: _addressController,
                    hintText: l10n.selectDeliveryAddress,
                    mapTooltip: l10n.pickLocationOnMap,
                    onPickOnMap: _pickAddressOnMap,
                    onChanged: (v) {
                      if (_deliveryLocation != null &&
                          addressEditDropsPin(_pinText, v)) {
                        setState(() => _deliveryLocation = null);
                      }
                    },
                  ),
                ),
                if (_deliveryLocation != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(top: 6),
                    child: Text(
                      l10n.checkoutPinHint,
                      style: context.textTheme.bodySmall?.copyWith(
                        color: context.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                if (savedAddresses != null && savedAddresses.isNotEmpty)
                  SavedAddressChipStrip(
                    addresses: savedAddresses,
                    isSelected: (a) {
                      final lat = (a['latitude'] as num?)?.toDouble();
                      final lng = (a['longitude'] as num?)?.toDouble();
                      return lat != null &&
                          _deliveryLocation?.latitude == lat &&
                          _deliveryLocation?.longitude == lng;
                    },
                    onSelect: (a) => setState(() {
                      final lat = (a['latitude'] as num?)?.toDouble();
                      final lng = (a['longitude'] as num?)?.toDouble();
                      final addr = (a['address'] as String?) ?? '';
                      final lbl = (a['label'] as String?)?.trim() ?? '';
                      _addressController.text = lbl.isNotEmpty
                          ? '$lbl - $addr'
                          : addr;
                      _addressLabel = lbl;
                      _deliveryLocation = UserLocation(
                        latitude: lat!,
                        longitude: lng!,
                        detailedAddress: addr,
                      );
                      _addressPrefilled = true;
                    }),
                  ),
                Wrap(
                  alignment: WrapAlignment.end,
                  children: [
                    TextButton.icon(
                      onPressed: _pickAddressOnMap,
                      icon: const Icon(
                        Icons.edit_location_alt_rounded,
                        size: 18,
                      ),
                      label: Text(l10n.pickLocationOnMap),
                    ),
                    TextButton(
                      onPressed: _addNewAddress,
                      child: Text(l10n.addNewAddress),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _noteController,
                  maxLength: 200,
                  maxLines: 2,
                  minLines: 1,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: l10n.specialInstructions,
                    hintText: l10n.specialInstructionsHint,
                    prefixIcon: const Icon(Icons.sticky_note_2_outlined),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                AnimatedFadeIn(
                  delay: const Duration(milliseconds: 200),
                  child: _SectionTitle(title: l10n.paymentMethod),
                ),
                const SizedBox(height: 8),
                AnimatedSlideIn(
                  delay: const Duration(milliseconds: 300),
                  beginOffset: const Offset(0, 0.15),
                  // Full-width option tiles: a horizontal segmented control
                  // fragments the Arabic labels at large text scales.
                  // Launch rail is cash collected by the courier, nothing
                  // else: the trial is cash-only. The wallet tile returns
                  // with the wallet-accounting follow-up, once the wallet
                  // debit and its error messages have landed (owner word).
                  child: Column(
                    children: [
                      _PaymentOptionTile(
                        value: 'cash',
                        label: l10n.cashOnDelivery,
                        subtitle: l10n.cashOnDeliveryHint,
                        icon: Icons.payments_outlined,
                        selected: _paymentMethod == 'cash',
                        onSelected: (v) => setState(() => _paymentMethod = v),
                      ),
                    ],
                  ),
                ),
                // Multi-store: coupons move into each store's block of the
                // order summary (one coupon per store's order, 672).
                if (active.length == 1) ...[
                  const SizedBox(height: 24),
                  AnimatedFadeIn(
                    delay: const Duration(milliseconds: 400),
                    child: _SectionTitle(title: l10n.couponCode),
                  ),
                  const SizedBox(height: 8),
                  AnimatedFadeIn(
                    delay: const Duration(milliseconds: 500),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _couponControllerFor(
                              active.first.merchantId,
                            ),
                            decoration: InputDecoration(
                              hintText: l10n.enterCouponCode,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: () =>
                              _applyCoupon(active.first, deliveryFee),
                          child: Text(l10n.apply),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                AnimatedFadeIn(
                  delay: const Duration(milliseconds: 600),
                  child: _SectionTitle(title: l10n.orderSummary),
                ),
                const SizedBox(height: 8),
                AnimatedFadeIn(
                  delay: const Duration(milliseconds: 700),
                  child: Card(
                    elevation: 0,
                    color: colorScheme.brightness == Brightness.dark
                        ? AppColors.surfaceDark
                        : AppColors.surfaceLight,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
                      side: BorderSide(
                        color: AppColors.borderSubtle.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          // One block per store (672). A single-store
                          // checkout renders the same rows as before.
                          for (var i = 0; i < active.length; i++) ...[
                            if (active.length > 1) ...[
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  active[i].merchantName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                            ],
                            _SummaryRow(
                              label: l10n.subtotal,
                              value:
                                  '${formatMoney(active[i].subtotal)} ${l10n.egp}',
                            ),
                            if (_storeFee(ref, active[i]) > 0)
                              _SummaryRow(
                                label: l10n.deliveryFee,
                                // Stores after the first show the
                                // server-computed +5 (672) in their fee.
                                value:
                                    '${formatMoney(_storeFee(ref, active[i]) + (grouped && (i > 0 || persistedGroup != null) ? 5 : 0))} ${l10n.egp}',
                              ),
                            if (active[i].discount > 0)
                              _SummaryRow(
                                label: l10n.discount,
                                value:
                                    '-${formatMoney(active[i].discount)} ${l10n.egp}',
                                color: colorScheme.primary,
                              ),
                            if (active.length > 1) ...[
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _couponControllerFor(
                                        active[i].merchantId,
                                      ),
                                      decoration: InputDecoration(
                                        hintText: l10n.enterCouponCode,
                                        isDense: true,
                                        border: const OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  FilledButton.tonal(
                                    onPressed: () => _applyCoupon(
                                      active[i],
                                      _storeFee(ref, active[i]),
                                    ),
                                    child: Text(l10n.apply),
                                  ),
                                ],
                              ),
                              if (i < active.length - 1)
                                Divider(color: colorScheme.outlineVariant),
                            ],
                          ],
                          if (creditApplied > 0)
                            _SummaryRow(
                              label: l10n.platformCredit,
                              value:
                                  '-${formatMoney(creditApplied)} ${l10n.egp}',
                              color: colorScheme.primary,
                            ),
                          if (active.length == 1)
                            // One delivery time everywhere: the merchant's real
                            // time, 30-40 only when the merchant sets none.
                            _SummaryRow(
                              label: l10n.estimatedDelivery,
                              value: deliveryTimeValue,
                            ),
                          if (checkoutContactPhone(ref.watch(authStateProvider))
                              case final phone?)
                            _SummaryRow(
                              label: l10n.phoneNumber,
                              value: '\u2066$phone\u2069',
                            ),
                          Divider(color: colorScheme.outlineVariant),
                          _SummaryRow(
                            label: l10n.total,
                            value: '${formatMoney(orderTotal)} ${l10n.egp}',
                            isBold: true,
                          ),
                          if (grouped) ...[
                            const SizedBox(height: 4),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                l10n.cartMultiStoreFeeNote,
                                style: textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
        loading: () => Center(child: AppLoader.circular()),
        error: (e, _) => Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const GenieArt(kind: GenieKind.error, size: 48, artSize: 72),
              const SizedBox(height: 16),
              Text(l10n.error, style: textTheme.titleMedium),
              const SizedBox(height: 8),
              FilledButton.tonal(
                onPressed: () => ref.invalidate(cartProvider),
                child: Text(l10n.retry),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The store's current delivery fee: the merchant row when readable, the
  /// cart's cached value otherwise (the server charges the row's value).
  double _storeFee(WidgetRef ref, commerce.Cart cart) {
    return ref.watch(_merchantFeeProvider(cart.merchantId)).value ??
        cart.deliveryFee;
  }

  /// Content-hash idempotency key for this checkout attempt: the cart id
  /// plus the sha256 of the order content (items, delivery address,
  /// payment method, note, coupon). The cart id alone makes a retry after
  /// a lost response replay the first order; the hash makes a CHANGED
  /// checkout a new key, so it places a new order instead of replaying
  /// (or mismatching) the first. Item lines are sorted so the key does
  /// not depend on cart order.
  String _idempotencyKeyFor(commerce.Cart cart, String address) {
    final lines = cart.items.map((item) {
      final modifiers = [...item.modifierOptionIds]..sort();
      return [
        item.productId,
        item.quantity,
        item.unitPrice,
        item.variantName ?? '',
        modifiers.join(','),
        item.specialInstructions ?? '',
      ].join('|');
    }).toList()..sort();
    final content = [
      ...lines,
      'address:$address',
      'lat:${_deliveryLocation?.latitude}',
      'lng:${_deliveryLocation?.longitude}',
      'payment:$_paymentMethod',
      'note:${orderNoteOrNull(_noteController.text) ?? ''}',
      'coupon:${cart.couponCode ?? ''}',
    ].join('\n');
    final hash = sha256.convert(utf8.encode(content)).toString();
    return 'checkout-${cart.id}-$hash';
  }

  /// A random v4 UUID for one multi-store checkout (672). A small local
  /// generator keeps a uuid dependency out of the client for one id per
  /// checkout.
  String _newCheckoutGroupId() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String hex(int i) => b[i].toRadixString(16).padLeft(2, '0');
    return '${hex(0)}${hex(1)}${hex(2)}${hex(3)}-'
        '${hex(4)}${hex(5)}-${hex(6)}${hex(7)}-'
        '${hex(8)}${hex(9)}-${hex(10)}${hex(11)}'
        '${hex(12)}${hex(13)}${hex(14)}${hex(15)}';
  }

  /// True when a create_order failure carries the given server code
  /// (reviewer #1556): the RPC raises P0001 with the code in the message.
  bool _createOrderErrorHasCode(Object error, String code) =>
      error.toString().contains(code);

  /// Validates and applies a coupon to ONE store's cart. The server
  /// reprices the order (create_order -> redeem_coupon) and is
  /// authoritative for the discount; the value here is a display estimate.
  Future<void> _applyCoupon(commerce.Cart cart, double storeFee) async {
    final l10n = AppLocalizations.of(context);
    final colorScheme = context.colorScheme;
    final controller = _couponControllers[cart.merchantId]!;
    final code = controller.text.trim();
    if (code.isEmpty) return;
    try {
      final repo = ref.read(couponRepositoryProvider);
      final coupon = await repo.validateCoupon(code, cart.subtotal);
      if (!mounted) return;
      if (coupon != null) {
        double discount = 0;
        switch (coupon.type) {
          case CouponType.percentage:
            discount = cart.subtotal * (coupon.value / 100);
            if (coupon.maximumDiscount != null &&
                discount > coupon.maximumDiscount!) {
              discount = coupon.maximumDiscount!;
            }
            break;
          case CouponType.fixed:
            discount = coupon.value;
            break;
          case CouponType.freeDelivery:
            discount = storeFee;
            break;
        }
        final maxDiscount = cart.subtotal + storeFee;
        discount = discount.clamp(0.0, maxDiscount);
        await ref
            .read(cartProvider.notifier)
            .applyCoupon(cart.merchantId, coupon.code, discount: discount);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showTrackedSnackBar(
            SnackBar(
              content: Text(
                '${l10n.couponApplied} -${formatMoney(discount)} ${l10n.egp}',
              ),
              backgroundColor: colorScheme.primary,
            ),
          );
        }
      } else {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showTrackedSnackBar(
            SnackBar(
              content: Text(l10n.couponInvalid),
              backgroundColor: colorScheme.error,
            ),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(appErrorText(context, e)),
            backgroundColor: colorScheme.error,
          ),
        );
      }
    }
  }

  /// Places one order per store (672). A single-store checkout is a
  /// one-element list and takes exactly the pre-multi-store path (no group
  /// id). With the flag on, the stores share one server-side checkout
  /// group: the server links the orders and computes the +5 EGP surcharge
  /// on every store after the first.
  /// 788: asks for the delivery's recipient when the server reports that the
  /// account has no number the captain can call. Returns true when the
  /// customer saved a usable pair, which the caller then retries with.
  Future<bool> _askRecipientContact(Object error) async {
    final l10n = AppLocalizations.of(context);
    final formKey = GlobalKey<FormState>();
    final nameController = TextEditingController(text: _recipientName ?? '');
    final phoneController = TextEditingController(text: _recipientPhone ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(checkoutErrorText(context, error)),
              const SizedBox(height: 16),
              TextFormField(
                controller: nameController,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(labelText: l10n.fullName),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? l10n.fieldRequired : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: phoneController,
                keyboardType: TextInputType.phone,
                autofillHints: const [AutofillHints.telephoneNumber],
                decoration: InputDecoration(labelText: l10n.phone),
                validator: (v) =>
                    isEgyptMobilePhone(v ?? '') ? null : l10n.phoneInvalid,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() != true) return;
              Navigator.of(dialogContext).pop(true);
            },
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    if (saved == true) {
      _recipientName = nameController.text.trim();
      _recipientPhone = normalizeEgyptPhone(phoneController.text);
    }
    nameController.dispose();
    phoneController.dispose();
    return saved == true;
  }

  Future<void> _placeOrder(List<commerce.Cart> carts, double totalDue) async {
    final l10n = AppLocalizations.of(context);
    final cs = context.colorScheme;
    final address = _addressController.text.trim();
    if (address.isEmpty) {
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(
          content: Text(l10n.addressRequired),
          backgroundColor: cs.error,
        ),
      );
      return;
    }
    if (_deliveryLocation == null) {
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(l10n.pickLocationOnMap)));
      return;
    }
    setState(() => _isPlacing = true);

    try {
      final orderRepo = ref.read(orderRepositoryProvider);
      final cartNotifier = ref.read(cartProvider.notifier);
      final flagOn = await ref.read(multiStoreCartEnabledProvider.future);
      // The checkout group survives the attempt that created it (reviewer
      // #1556): persisted with the carts, reused on retries, so a store
      // already ordered in it counts as the first and the remaining
      // stores still pay the server-computed +5 - the surcharge cannot be
      // dodged by retrying after a partial failure. A single remaining
      // cart keeps the group too: it was part of this checkout.
      final persistedGroup = flagOn
          ? await cartNotifier.getCheckoutGroupId()
          : null;
      final grouped = flagOn && (carts.length > 1 || persistedGroup != null);
      var groupId = grouped ? (persistedGroup ?? _newCheckoutGroupId()) : null;
      // The group is persisted only once the first store is actually
      // placed under it (below), never optimistically: a persisted group
      // means "an earlier attempt placed at least one store here", which
      // is exactly what the +5 display mirror (reviewer #1560) relies on.
      var groupPersisted = persistedGroup != null;

      final placedOrderIds = <String>[];
      var freshGroupRetried = false;
      while (true) {
        try {
          for (final cart in carts) {
            try {
              final order = await orderRepo.createOrder(
                merchantId: cart.merchantId,
                merchantName: cart.merchantName,
                items: cart.items,
                subtotal: cart.subtotal,
                deliveryFee: cart.deliveryFee,
                discount: cart.discount,
                total: cart.total,
                deliveryAddress: plainDeliveryAddress(address, _addressLabel),
                specialInstructions: orderNoteOrNull(_noteController.text),
                deliveryLatitude: _deliveryLocation!.latitude,
                deliveryLongitude: _deliveryLocation!.longitude,
                paymentMethod: _paymentMethod,
                couponCode: cart.couponCode,
                idempotencyKey: _idempotencyKeyFor(
                  cart,
                  plainDeliveryAddress(address, _addressLabel),
                ),
                checkoutGroupId: groupId,
                recipientName: _recipientName,
                recipientPhone: _recipientPhone,
              );
              placedOrderIds.add(order.id);
              if (!groupPersisted && groupId != null) {
                groupPersisted = true;
                await cartNotifier.setCheckoutGroupId(groupId);
                ref.invalidate(persistedCheckoutGroupIdProvider);
              }
              // The store's order exists; its cart must not survive a retry.
              await cartNotifier.clear(merchantId: cart.merchantId);
            } catch (e) {
              if (_createOrderErrorHasCode(e, 'MERCHANT_ALREADY_IN_GROUP')) {
                // The earlier attempt actually placed this store but died
                // before clearing its cart: the order exists, so count it
                // as placed and move on (reviewer #1556).
                await cartNotifier.clear(merchantId: cart.merchantId);
                continue;
              }
              if (placedOrderIds.isEmpty) rethrow;
              if (!mounted) return;
              // Zero silent failures: some stores are already ordered, so say
              // exactly that and leave the remaining carts to retry.
              ScaffoldMessenger.of(context).showTrackedSnackBar(
                SnackBar(
                  content: Text(
                    l10n.checkoutOrdersPartialFailure(placedOrderIds.length),
                  ),
                  backgroundColor: cs.error,
                ),
              );
              ref.invalidate(_platformCreditProvider);
              return;
            }
          }
          break;
        } catch (e) {
          if (!freshGroupRetried &&
              placedOrderIds.isEmpty &&
              _createOrderErrorHasCode(e, 'CHECKOUT_GROUP_EXPIRED')) {
            // The persisted group outlived its 30-minute server window
            // (nothing was placed under it on this attempt): one fresh
            // group, once (reviewer #1556). The old id is dead to the
            // server, so drop it now - the summary stops mirroring it -
            // and let the first placement under the fresh group persist
            // the new id (reviewer #1565).
            freshGroupRetried = true;
            groupPersisted = false;
            await cartNotifier.setCheckoutGroupId(null);
            ref.invalidate(persistedCheckoutGroupIdProvider);
            groupId = _newCheckoutGroupId();
            continue;
          }
          rethrow;
        }
      }
      // Every store placed: the checkout is over and the group dies with
      // it (the carts are already gone).
      await cartNotifier.setCheckoutGroupId(null);
      ref.invalidate(persistedCheckoutGroupIdProvider);

      if (!mounted) return;
      // The gift was spent server-side; drop the cached balance.
      ref.invalidate(_platformCreditProvider);
      if (placedOrderIds.isEmpty) {
        // Every store was already placed by an earlier attempt (each hit
        // MERCHANT_ALREADY_IN_GROUP): nothing new to show, so a neutral
        // note and the orders list (reviewer #1561).
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(l10n.checkoutOrdersAlreadyPlaced)),
        );
        context.go('/market/orders');
        return;
      }
      context.go('/market/order-completed/${placedOrderIds.first}');
    } catch (e) {
      if (!mounted) return;
      // 788: a delivery needs a phone the captain can call and a real name.
      // The server says which one is missing; ask for it here and retry the
      // same checkout instead of sending the customer to their profile.
      if (_createOrderErrorHasCode(e, 'RECIPIENT_PHONE_REQUIRED') ||
          _createOrderErrorHasCode(e, 'RECIPIENT_NAME_REQUIRED')) {
        final captured = await _askRecipientContact(e);
        if (captured && mounted) {
          await _placeOrder(carts, totalDue);
          return;
        }
        if (!mounted) return;
      }
      // The server debits the wallet at create_order (migration 623), so
      // a balance that dropped after the pre-send check surfaces here as
      // INSUFFICIENT_WALLET_BALANCE: show the top-up message + action,
      // never the generic error. The same code is mapped to this message
      // in app_error_text.dart (checkoutErrorMessage), so any caller
      // rendering checkoutErrorText gets it too; this branch only adds
      // the Top Up action, which a string cannot carry.
      if (_createOrderErrorHasCode(e, 'INSUFFICIENT_WALLET_BALANCE')) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(l10n.walletPaymentFailed),
            backgroundColor: cs.error,
            action: SnackBarAction(
              label: l10n.topUp,
              textColor: AppColors.surfaceLight,
              onPressed: () => context.push('/wallet/topup'),
            ),
          ),
        );
        return;
      }
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(
          content: Text(checkoutErrorText(context, e)),
          backgroundColor: cs.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isPlacing = false);
      }
    }
  }
}

final _cartFutureProvider = Provider<AsyncValue<List<commerce.Cart>>>((ref) {
  return ref.watch(cartProvider);
});

/// Saved delivery addresses (user_addresses) for the checkout picker.
final _savedAddressesProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  final client = Supabase.instance.client;
  final uid = client.auth.currentUser?.id;
  if (uid == null) return const <Map<String, dynamic>>[];
  final rows = await client
      .from('user_addresses')
      .select('id,label,address,latitude,longitude,is_default')
      .eq('user_id', uid)
      .order('is_default', ascending: false)
      .order('created_at');
  return (rows as List<dynamic>).cast<Map<String, dynamic>>();
});

/// Spendable platform credit (migration 395): the delay-apology gift the
/// server auto-applies as a discount inside create_order. Display-only
/// mirror; a missing pre-395 backend must not break checkout. autoDispose
/// keeps no stale balance after leaving checkout, ref.watch(authStateProvider)
/// re-fetches when the signed-in user changes, and the family key is the
/// amount due, so the server-side min(balance, due) is what renders.
final _platformCreditProvider = FutureProvider.autoDispose
    .family<double, double>((ref, amountDue) async {
      final auth = ref.watch(authStateProvider);
      if (auth is! AuthAuthenticated) return 0;
      final client = Supabase.instance.client;
      try {
        final res = await client.rpc(
          'my_platform_credit',
          params: {'p_amount_due': amountDue},
        );
        final map = Map<String, dynamic>.from(res as Map);
        if (map['ok'] != true) return 0;
        return (map['applies'] as num?)?.toDouble() ?? 0;
      } catch (_) {
        return 0;
      }
    });

/// The local cart never stores the merchant's delivery fee, so the summary
/// must read it from the merchant row (the server charges the same value).
final _merchantFeeProvider = FutureProvider.family<double, String>((
  ref,
  merchantId,
) async {
  if (merchantId.isEmpty) return 0;
  final row = await Supabase.instance.client
      // 449 app switch: public view (450 revokes base-table SELECT).
      .from('merchants_public')
      .select('delivery_fee')
      .eq('id', merchantId)
      .maybeSingle();
  return (row?['delivery_fee'] as num?)?.toDouble() ?? 0;
});

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: AppTextStyles.titleMedium.copyWith(
        color: Theme.of(context).colorScheme.onSurface,
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    this.color,
    this.isBold = false,
  });

  final String label;
  final String value;
  final Color? color;
  final bool isBold;

  @override
  Widget build(BuildContext context) {
    final textTheme = context.textTheme;
    // The label wraps instead of ending in "...": at 320dp with 2x text an
    // ellipsised Arabic label reads as a truncated word and looks
    // deliberate, which is worse than the overflow it replaced.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: SummaryRow(
        label: label,
        value: value,
        labelStyle: textTheme.bodyMedium?.copyWith(
          fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
        ),
        valueStyle: textTheme.bodyMedium?.copyWith(
          color: color,
          fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
        ),
      ),
    );
  }
}

/// Full-width radio-style payment option used instead of a horizontal
/// segmented control so long Arabic labels never fragment.
class _PaymentOptionTile extends StatelessWidget {
  const _PaymentOptionTile({
    required this.value,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onSelected,
    this.subtitle,
  });

  final String value;
  final String label;
  final String? subtitle;
  final IconData icon;
  final bool selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    // Calm brand tokens only: lavender glass when selected, a soft warm
    // plum tint in dark mode — never black, never a dark button fill.
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.brandViolet : AppColors.brandPurple;
    final fill = selected
        ? (isDark
              ? AppColors.brandViolet.withValues(alpha: 0.16)
              : AppColors.brandLavender)
        : (isDark
              ? AppColors.brandPurpleDeep.withValues(alpha: 0.12)
              : AppColors.surfaceLight);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: subtitle == null ? label : '$label, $subtitle',
      child: Material(
        color: fill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
          side: BorderSide(
            color: selected ? accent : AppColors.borderSubtle,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          onTap: () => onSelected(value),
          borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
          canRequestFocus: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.d16,
              vertical: AppSpacing.d12,
            ),
            child: Row(
              children: [
                Icon(icon, color: selected ? accent : AppColors.textMuted),
                const SizedBox(width: AppSpacing.d12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: AppTextStyles.bodyLarge.copyWith(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                      if (subtitle case final sub?) ...[
                        const SizedBox(height: AppSpacing.d4),
                        Text(
                          sub,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: isDark
                                ? AppColors.brandLavenderSoft
                                : AppColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  transitionBuilder: (child, animation) => ScaleTransition(
                    scale: animation,
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded,
                    key: ValueKey<bool>(selected),
                    color: selected ? accent : AppColors.textMuted,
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

/// Horizontal strip of saved-address chips shown on the checkout page.
/// Public so widget tests can render the strip in isolation at extreme text
/// scales: its height grows with the text scale (clamped at 1.6x) so
/// large-text chips are never clipped.
class SavedAddressChipStrip extends StatelessWidget {
  const SavedAddressChipStrip({
    super.key,
    required this.addresses,
    required this.isSelected,
    required this.onSelect,
  });

  final List<Map<String, dynamic>> addresses;
  final bool Function(Map<String, dynamic> address) isSelected;

  /// Called only for addresses that carry coordinates.
  final void Function(Map<String, dynamic> address) onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height:
          44 *
          MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6).toDouble(),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(top: 8),
        itemCount: addresses.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final a = addresses[i];
          final lat = (a['latitude'] as num?)?.toDouble();
          final lng = (a['longitude'] as num?)?.toDouble();
          final label = (a['label'] as String?)?.trim().isNotEmpty == true
              ? a['label'] as String
              : (a['address'] as String? ?? '');
          return ChoiceChip(
            label: Text(label),
            selected: isSelected(a),
            onSelected: lat == null || lng == null ? null : (_) => onSelect(a),
          );
        },
      ),
    );
  }
}

/// The address field shows "Label - address" for saved addresses. The order
/// carries the plain address (what the courier reads); a customer's own
/// edits after the prefix are kept.
String plainDeliveryAddress(String fieldText, String label) {
  final text = fieldText.trim();
  final prefix = '${label.trim()} - ';
  if (label.trim().isNotEmpty && text.startsWith(prefix)) {
    final rest = text.substring(prefix.length).trim();
    if (rest.isNotEmpty) return rest;
  }
  return text;
}

/// Edit distance above which the typed address no longer matches the map
/// pin, so the pin is dropped and the customer must pick the point again.
const int kPinDropEditDistance = 12;

/// True when [current] differs from the text the pin was set with by more
/// than [kPinDropEditDistance] characters (Levenshtein).
bool addressEditDropsPin(String pinText, String current) {
  final a = pinText.trim();
  final b = current.trim();
  if ((a.length - b.length).abs() > kPinDropEditDistance) return true;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      final best = [
        prev[j] + 1,
        cur[j - 1] + 1,
        prev[j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
      cur[j] = best;
    }
    prev = cur;
  }
  return prev[b.length] > kPinDropEditDistance;
}

/// The order note as sent: trimmed, or null when empty.
String? orderNoteOrNull(String text) {
  final t = text.trim();
  return t.isEmpty ? null : t;
}

/// The number the courier will call: account phone, else contact phone.
String? checkoutContactPhone(AuthState auth) {
  if (auth is! AuthAuthenticated) return null;
  final u = auth.user;
  if (u.phone?.isNotEmpty ?? false) return u.phone;
  if (u.contactPhone?.isNotEmpty ?? false) return u.contactPhone;
  return null;
}

/// Sticky checkout action bar, matched to the approved mock: a warm gold
/// wash carries the running total and the delivery fee, with the confirm
/// button full width underneath. The total counts up and the whole bar lifts
/// a few pixels whenever it changes, so a coupon or a fee change is noticed
/// without scrolling back to the summary card.
class _CheckoutActionBar extends StatelessWidget {
  const _CheckoutActionBar({
    required this.total,
    required this.deliveryFee,
    required this.isPlacing,
    required this.onPlace,
  });

  final double total;
  final double deliveryFee;
  final bool isPlacing;
  final VoidCallback onPlace;

  /// Below 360dp, or above 1.3x text, the two blocks cannot share a line: the
  /// total's label alone needs the full width at 2x, and side by side it
  /// wrapped to three lines beside a fee column it was fighting for space
  /// with ("الإجمالي شامل رسوم التوصيل" and "رسوم التوصيل" both ending in the
  /// same word, one over the other). Stacked, each block gets the whole width
  /// and the label reads as one sentence. On a normal phone the row is
  /// unchanged.
  bool _stacks(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 360 ||
      MediaQuery.textScalerOf(context).scale(1) > 1.3;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tt = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: AlignmentDirectional.centerStart,
            end: AlignmentDirectional.centerEnd,
            colors: [AppColors.goldSurfaceStart, AppColors.goldSurfaceEnd],
          ),
          border: Border(
            top: BorderSide(color: AppColors.brandGold.withValues(alpha: 0.4)),
          ),
        ),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpacing.d16,
            AppSpacing.d8,
            AppSpacing.d16,
            AppSpacing.d12,
          ),
          child: TweenAnimationBuilder<double>(
            key: ValueKey<double>(total),
            tween: Tween<double>(begin: 1, end: 0),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            builder: (context, lift, child) =>
                Transform.translate(offset: Offset(0, -6 * lift), child: child),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_stacks(context)) ...[
                  // Full width so both blocks read from the same edge, and a
                  // fee that is context rather than a second charge.
                  SizedBox(
                    width: double.infinity,
                    child: _totalBlock(tt, l10n),
                  ),
                  const SizedBox(height: AppSpacing.d4),
                  SizedBox(
                    width: double.infinity,
                    child: _feeBlock(tt, l10n, stacked: true),
                  ),
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(flex: 3, child: _totalBlock(tt, l10n)),
                      Container(
                        width: 1,
                        height: 34,
                        color: AppColors.brandGold.withValues(alpha: 0.5),
                      ),
                      const SizedBox(width: AppSpacing.d12),
                      Flexible(flex: 2, child: _feeBlock(tt, l10n)),
                    ],
                  ),
                const SizedBox(height: AppSpacing.d8),
                // Primary action: calm purple gradient (violet -> purple
                // -> deep), never black and never a dark fill.
                SizedBox(
                  width: double.infinity,
                  height: AppSpacing.d48,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          AppColors.brandViolet,
                          AppColors.brandPurple,
                          AppColors.brandPurpleDeep,
                        ],
                      ),
                      borderRadius: AppSpacing.borderRadiusButton,
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      // Button role for screen readers: the gradient
                      // DecoratedBox + InkWell alone exposes no button.
                      child: Semantics(
                        button: true,
                        enabled: !isPlacing,
                        child: InkWell(
                          onTap: isPlacing ? null : onPlace,
                          borderRadius: AppSpacing.borderRadiusButton,
                          child: Center(
                            child: isPlacing
                                ? AppLoader.circular(
                                    size: 20,
                                    strokeWidth: 2,
                                    color: AppColors.surfaceLight,
                                  )
                                : Text(
                                    l10n.placeOrder,
                                    style: AppTextStyles.labelLarge.copyWith(
                                      color: AppColors.surfaceLight,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The amount the customer pays, under the words that say the fee is
  /// already inside it.
  Widget _totalBlock(TextTheme tt, AppLocalizations l10n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          // The fee is already inside this figure; saying so stops the fee
          // line reading as additive.
          l10n.totalIncludesDelivery,
          style: tt.bodySmall?.copyWith(color: AppColors.textPrimary),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: total),
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => Text(
              '${formatMoney(value)} ${l10n.egp}',
              style: tt.headlineSmall?.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The delivery fee on its own, so the total above it never has to be
  /// read as "plus this".
  Widget _feeBlock(
    TextTheme tt,
    AppLocalizations l10n, {
    bool stacked = false,
  }) {
    if (stacked) {
      // One line at the label's size: under a stacked total a second amount
      // at body size reads as another charge ("311, plus 20"), and the total
      // above already says delivery is inside it. Side by side the two
      // columns are a breakdown, and there the larger figure is right.
      // One line, at the label's size, saying what the figure is part of
      // rather than naming a charge: under a stacked total "delivery fee 20"
      // reads as 311 plus 20, contradicting the total's own label above it.
      // "منها" / "Includes" cannot be read as additive. Side by side the two
      // columns are a breakdown and the bare label is right there.
      return Text(
        l10n.deliveryFeeIncluded('${formatMoney(deliveryFee)} ${l10n.egp}'),
        style: tt.bodySmall?.copyWith(color: AppColors.textPrimary),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          l10n.deliveryFee,
          style: tt.bodySmall?.copyWith(color: AppColors.textPrimary),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerEnd,
          child: Text(
            '${formatMoney(deliveryFee)} ${l10n.egp}',
            style: tt.bodyLarge?.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

/// The delivery address field: two lines tall and growing, with its icons on
/// the first line rather than centred in the field.
///
/// A single-line field showed the end of an address wider than itself - the
/// city, never the street - at 1x and 2x, focused or not, because that is
/// what a single-line field does with text that does not fit. The field
/// therefore opens two lines tall and grows to hold the whole address.
///
/// Growing it put the decoration's icons in the middle of the text: the pin
/// ended up beside the third line of five, pointing at the middle of the
/// address instead of at its first line. [InputDecoration] centres its icons
/// and offers no way to align them (see `_RenderDecoration.centerLayout`), so
/// the icons are drawn on top of the field at the first line instead, at the
/// same x, over empty slots of the same size that keep the text's inset and
/// the field's height exactly as they were.
class _AddressField extends StatelessWidget {
  const _AddressField({
    required this.controller,
    required this.hintText,
    required this.mapTooltip,
    required this.onPickOnMap,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String hintText;
  final String mapTooltip;
  final VoidCallback onPickOnMap;
  final ValueChanged<String> onChanged;

  /// The space the field leaves above its first line: measured at 320dp with
  /// 2x text and at 360dp with 1x text, and the same at both because it is
  /// padding, not text. It does not move when the text scale does.
  static const double _contentTop = 14;

  @override
  Widget build(BuildContext context) {
    final TextStyle style =
        Theme.of(context).textTheme.bodyLarge ??
        DefaultTextStyle.of(context).style;
    // One line of the field's own text, at the phone's text scale.
    final TextPainter painter = TextPainter(
      text: TextSpan(text: 'ا', style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final double top = _contentTop + painter.height / 2 - _iconBox / 2;

    return Stack(
      children: <Widget>[
        TextField(
          controller: controller,
          style: style,
          minLines: 2,
          maxLines: null,
          textInputAction: TextInputAction.done,
          onChanged: onChanged,
          decoration: InputDecoration(
            hintText: hintText,
            // Empty slots: the same size as the icons, so the text keeps its
            // inset and the field keeps its height, and nothing is drawn.
            prefixIcon: const SizedBox.square(dimension: _iconBox),
            suffixIcon: const SizedBox.square(dimension: _iconBox),
            border: const OutlineInputBorder(),
          ),
        ),
        PositionedDirectional(
          top: top,
          start: 0,
          child: const IgnorePointer(
            child: SizedBox.square(
              dimension: _iconBox,
              child: Icon(Icons.location_on_outlined),
            ),
          ),
        ),
        PositionedDirectional(
          top: top,
          end: 0,
          child: SizedBox.square(
            dimension: _iconBox,
            child: IconButton(
              tooltip: mapTooltip,
              icon: const Icon(Icons.map_rounded),
              onPressed: onPickOnMap,
            ),
          ),
        ),
      ],
    );
  }
}

/// The square box a field icon sits in, the same one the decoration reserves.
const double _iconBox = 48;
