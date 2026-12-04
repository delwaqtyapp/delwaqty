import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show FileOptions, PostgrestException;
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/utils/upload_content_type.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/features/customer/location/presentation/widgets/smart_map_picker_sheet.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/schedule_window_note.dart';
import 'package:delwaqty/features/provider/capability/presentation/widgets/provider_category_picker.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_shell.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

class StorefrontData {
  const StorefrontData({
    this.id = '',
    this.name = '',
    this.type = 'restaurant',
    this.description,
    this.logoUrl,
    this.coverUrl,
    this.phone,
    this.address,
    this.latitude,
    this.longitude,
    this.deliveryFee,
    this.minOrder,
    this.deliveryTimeMin,
  });

  factory StorefrontData.fromRow(Map<String, dynamic> row) => StorefrontData(
    id: row['id'] as String? ?? '',
    name: row['name'] as String? ?? '',
    type: (row['type'] as String?)?.isNotEmpty == true
        ? row['type'] as String
        : 'restaurant',
    description: row['description'] as String?,
    logoUrl: row['logo_url'] as String?,
    coverUrl: row['cover_url'] as String?,
    phone: row['phone'] as String?,
    address: row['address'] as String?,
    latitude: (row['latitude'] as num?)?.toDouble(),
    longitude: (row['longitude'] as num?)?.toDouble(),
    deliveryFee: (row['delivery_fee'] as num?)?.toDouble(),
    minOrder: (row['min_order'] as num?)?.toDouble(),
    deliveryTimeMin: (row['delivery_time_min'] as num?)?.toInt(),
  );

  final String id;
  final String name;
  final String type;
  final String? description;
  final String? logoUrl;
  final String? coverUrl;
  final String? phone;
  final String? address;
  final double? latitude;
  final double? longitude;
  final double? deliveryFee;
  final double? minOrder;
  final int? deliveryTimeMin;
}

/// One row of the weekly schedule.
class WorkingHoursDay {
  const WorkingHoursDay({
    required this.day,
    this.open = '09:00',
    this.close = '23:00',
    this.closed = true,
  });

  final int day;
  final String open;
  final String close;
  final bool closed;

  WorkingHoursDay copyWith({String? open, String? close, bool? closed}) =>
      WorkingHoursDay(
        day: day,
        open: open ?? this.open,
        close: close ?? this.close,
        closed: closed ?? this.closed,
      );

  Map<String, dynamic> toJson() => {
    'day': day,
    'open': open,
    'close': close,
    'closed': closed,
  };
}

/// Merchants saved without a location arrive as 0,0 (in the ocean), which
/// would open the map preview and picker there. Treat null and 0,0 alike:
/// both mean "no coordinates", so the picker falls back to its default.
(double?, double?) normalizedStorefrontCoordinates(double? lat, double? lng) {
  if (lat == null || lng == null) return (null, null);
  if (lat == 0 && lng == 0) return (null, null);
  return (lat, lng);
}

final storefrontProvider = FutureProvider<StorefrontData>((ref) async {
  final client = ref.watch(supabaseClientProvider);
  final merchantId = await ref.watch(providerMerchantIdProvider.future);
  if (merchantId.isEmpty) return const StorefrontData();
  // 449/451 app switch: the owner reads their own full row through the
  // definer RPC (base-table SELECT is 450 territory); the resolved id pins
  // the ACTIVE store for multi-business owners (451 overload).
  final row = await client.rpc(
    'get_my_merchant_profile',
    params: {'p_merchant_id': merchantId},
  );
  if (row == null) return const StorefrontData();
  return StorefrontData.fromRow(Map<String, dynamic>.from(row as Map));
});

final workingHoursProvider = FutureProvider<List<WorkingHoursDay>>((ref) async {
  final client = ref.watch(supabaseClientProvider);
  final res = await client.rpc('provider_get_availability');
  final schedule = (res as Map<String, dynamic>?)?['schedule'];
  if (schedule is! List) {
    return List.generate(7, (i) => WorkingHoursDay(day: i));
  }
  final byDay = <int, WorkingHoursDay>{};
  for (final raw in schedule) {
    final e = raw as Map<String, dynamic>;
    final day = (e['day_of_week'] as num?)?.toInt();
    if (day == null || day < 0 || day > 6) continue;
    byDay[day] = WorkingHoursDay(
      day: day,
      open: _hhmm(e['open_time']),
      close: _hhmm(e['close_time']),
      closed: (e['is_closed'] as bool?) ?? true,
    );
  }
  return List.generate(7, (i) => byDay[i] ?? WorkingHoursDay(day: i));
});

String _hhmm(Object? value) {
  if (value is String && value.length >= 5) return value.substring(0, 5);
  return '09:00';
}

class StorefrontNotifier {
  StorefrontNotifier(this._ref);

  final Ref _ref;

  Future<void> save(StorefrontData data) async {
    final client = _ref.read(supabaseClientProvider);
    await client.rpc(
      'update_my_storefront',
      params: {
        'p_name': data.name,
        'p_type': data.type,
        'p_description': data.description,
        'p_logo_url': data.logoUrl,
        'p_cover_url': data.coverUrl,
        'p_phone': data.phone,
        'p_address': data.address,
        'p_latitude': data.latitude,
        'p_longitude': data.longitude,
        'p_delivery_fee': data.deliveryFee,
        'p_min_order': data.minOrder,
        'p_delivery_time_min': data.deliveryTimeMin,
      },
    );
    _ref.invalidate(storefrontProvider);
  }

  /// Removes the logo or cover (R4-M05): update_my_storefront can only keep
  /// or replace the image, never clear it (NULL means "keep"), so clearing
  /// goes through the dedicated RPC.
  Future<void> clearImage(String kind) async {
    final client = _ref.read(supabaseClientProvider);
    await client.rpc('clear_my_storefront_image', params: {'p_kind': kind});
    _ref.invalidate(storefrontProvider);
  }

  Future<void> saveHours(List<WorkingHoursDay> days) async {
    final client = _ref.read(supabaseClientProvider);
    await client.rpc(
      'provider_set_working_hours',
      params: {'p_schedule': days.map((d) => d.toJson()).toList()},
    );
    _ref.invalidate(workingHoursProvider);
  }
}

final storefrontNotifierProvider = Provider<StorefrontNotifier>(
  StorefrontNotifier.new,
);

/// Storefront editor: identity, contact, delivery policy and the weekly
/// opening hours.
///
/// `merchants_update_own` and the `working_hours` table both existed with
/// no writer, so the merchant could open/close the store but could never
/// change its name, fees or hours.
class MerchantStorefrontPage extends ConsumerStatefulWidget {
  const MerchantStorefrontPage({super.key});

  @override
  ConsumerState<MerchantStorefrontPage> createState() =>
      _MerchantStorefrontPageState();
}

class _MerchantStorefrontPageState
    extends ConsumerState<MerchantStorefrontPage> {
  /// Shop types plus every service category (generic for the provider
  /// role): a doctor, nurse, teacher or barber storefront keeps its real
  /// type. DB keys unchanged.
  static const _storeCategories = kStorefrontProviderCategories;

  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _logoUrl = TextEditingController();
  final _deliveryFee = TextEditingController();
  final _minOrder = TextEditingController();
  final _deliveryTime = TextEditingController();

  String _storeType = 'restaurant';
  String? _coverUrl;
  double? _latitude;
  double? _longitude;
  GoogleMapController? _mapController;

  List<WorkingHoursDay> _hours = List.generate(
    7,
    (i) => WorkingHoursDay(day: i),
  );
  bool _hydrated = false;
  bool _hoursHydrated = false;
  bool _saving = false;
  bool _hoursDirty = false;
  bool _gettingGps = false;
  bool _uploadingLogo = false;
  bool _uploadingCover = false;

  @override
  void dispose() {
    _mapController?.dispose();
    _name.dispose();
    _description.dispose();
    _phone.dispose();
    _address.dispose();
    _logoUrl.dispose();
    _deliveryFee.dispose();
    _minOrder.dispose();
    _deliveryTime.dispose();
    super.dispose();
  }

  void _hydrate(StorefrontData data) {
    if (_hydrated) return;
    _hydrated = true;
    _name.text = data.name;
    // Preserve the account's real type even when it is outside the known
    // list: coercing it to a shop type silently re-labelled professionals.
    _storeType = data.type.trim().isNotEmpty ? data.type : 'restaurant';
    _description.text = data.description ?? '';
    _phone.text = data.phone ?? '';
    _address.text = data.address ?? '';
    _logoUrl.text = data.logoUrl ?? '';
    _coverUrl = data.coverUrl;
    final coords = normalizedStorefrontCoordinates(
      data.latitude,
      data.longitude,
    );
    _latitude = coords.$1;
    _longitude = coords.$2;
    _deliveryFee.text = data.deliveryFee == null ? '' : '${data.deliveryFee}';
    _minOrder.text = data.minOrder == null ? '' : '${data.minOrder}';
    _deliveryTime.text = data.deliveryTimeMin == null
        ? ''
        : '${data.deliveryTimeMin}';
  }

  String _categoryLabel(AppLocalizations l10n, String category) =>
      providerCategoryLabel(l10n, category);

  Future<void> _pickAndUploadPhoto({required bool isLogo}) async {
    if (_uploadingLogo || _uploadingCover) return;
    final l10n = AppLocalizations.of(context);
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );
      if (picked == null) return;
      setState(() {
        if (isLogo) {
          _uploadingLogo = true;
        } else {
          _uploadingCover = true;
        }
      });
      final bytes = await picked.readAsBytes();
      final name = picked.name.isEmpty ? 'photo.jpg' : picked.name;
      final contentType = uploadContentType(name);
      if (!mounted) return;
      if (contentType == null) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(l10n.unsupportedImageType)),
        );
        return;
      }
      if (bytes.length > maxUploadImageBytes) {
        ScaffoldMessenger.of(context)
            .showTrackedSnackBar(SnackBar(content: Text(l10n.imageTooLarge)));
        return;
      }
      final client = ref.read(supabaseClientProvider);
      final uid = client.auth.currentUser?.id ?? 'anon';
      final path =
          '$uid/storefront/${DateTime.now().millisecondsSinceEpoch}_$name';
      await client.storage
          .from('profile-photos')
          .uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(contentType: contentType),
          );
      final publicUrl = client.storage
          .from('profile-photos')
          .getPublicUrl(path);
      if (!mounted) return;
      setState(() {
        if (isLogo) {
          _logoUrl.text = publicUrl;
        } else {
          _coverUrl = publicUrl;
        }
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showTrackedSnackBar(SnackBar(content: Text(appErrorText(context, e))));
    } finally {
      if (mounted) {
        setState(() {
          _uploadingLogo = false;
          _uploadingCover = false;
        });
      }
    }
  }

  Future<void> _useCurrentGps() async {
    if (_gettingGps) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _gettingGps = true);
    try {
      final loc = await ref
          .read(userLocationProvider.notifier)
          .refreshDeepLocked();
      if (!mounted) return;
      if (loc == null) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(l10n.locationUnavailable)),
        );
        return;
      }
      setState(() {
        _latitude = loc.latitude;
        _longitude = loc.longitude;
        if (loc.detailedAddress.isNotEmpty) {
          _address.text = loc.detailedAddress;
        }
      });
      await _mapController?.animateCamera(
        CameraUpdate.newLatLngZoom(LatLng(loc.latitude, loc.longitude), 17),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(l10n.storeCoordinatesSaved)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showTrackedSnackBar(SnackBar(content: Text(appErrorText(context, e))));
    } finally {
      if (mounted) setState(() => _gettingGps = false);
    }
  }

  Future<void> _openMapSearchPicker() async {
    final l10n = AppLocalizations.of(context);
    final picked = await SmartMapPickerSheet.show(
      context,
      initialLat: _latitude,
      initialLng: _longitude,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _latitude = picked.latitude;
      _longitude = picked.longitude;
      if (picked.detailedAddress.isNotEmpty) {
        _address.text = picked.detailedAddress;
      }
    });
    await _mapController?.animateCamera(
      CameraUpdate.newLatLngZoom(LatLng(picked.latitude, picked.longitude), 17),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showTrackedSnackBar(SnackBar(content: Text(l10n.storeCoordinatesSaved)));
  }

  void _copyDayZeroHoursToAll() {
    if (_hours.isEmpty) return;
    final first = _hours.first;
    setState(() {
      _hours = [
        for (final d in _hours)
          d.copyWith(
            open: first.open,
            close: first.close,
            closed: first.closed,
          ),
      ];
      _hoursDirty = true;
    });
  }

  Future<void> _removeImage({required bool isLogo}) async {
    final l10n = AppLocalizations.of(context);
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(storefrontNotifierProvider)
          .clearImage(isLogo ? 'logo' : 'cover');
      if (!mounted) return;
      setState(() {
        if (isLogo) {
          _logoUrl.clear();
        } else {
          _coverUrl = null;
        }
      });
      ScaffoldMessenger.of(
        context,
      ).showTrackedSnackBar(SnackBar(content: Text(l10n.updatedSuccessfully)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showTrackedSnackBar(SnackBar(content: Text(appErrorText(context, e))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    if (!(_formKey.currentState?.validate() ?? false)) return;
    // L4a: a store without coordinates is invisible to nearby customers
    // (it arrives as 0,0). First save must pin the location on the map.
    final hasLocation =
        _latitude != null &&
        _longitude != null &&
        (_latitude != 0 || _longitude != 0);
    if (!hasLocation) {
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(l10n.storefrontLocationRequired)),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(storefrontNotifierProvider)
          .save(
            StorefrontData(
              id: _hydrated ? '' : '',
              name: _name.text.trim(),
              type: _storeType,
              description: _description.text.trim().isEmpty
                  ? null
                  : _description.text.trim(),
              logoUrl: _logoUrl.text.trim().isEmpty
                  ? null
                  : _logoUrl.text.trim(),
              coverUrl: _coverUrl,
              phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
              address: _address.text.trim().isEmpty
                  ? null
                  : _address.text.trim(),
              latitude: _latitude,
              longitude: _longitude,
              deliveryFee: double.tryParse(_deliveryFee.text.trim()),
              minOrder: double.tryParse(_minOrder.text.trim()),
              deliveryTimeMin: int.tryParse(_deliveryTime.text.trim()),
            ),
          );
      if (_hoursDirty) {
        await ref.read(storefrontNotifierProvider).saveHours(_hours);
        if (mounted) setState(() => _hoursDirty = false);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showTrackedSnackBar(SnackBar(content: Text(l10n.updatedSuccessfully)));
    } catch (e) {
      if (!mounted) return;
      final locked = e is PostgrestException && e.code == '42501';
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(
          content: Text(
            locked ? l10n.storefrontAdminManaged : appErrorText(context, e),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final storefrontAsync = ref.watch(storefrontProvider);
    final hoursAsync = ref.watch(workingHoursProvider);

    storefrontAsync.whenData(_hydrate);
    hoursAsync.whenData((days) {
      if (!_hoursHydrated) {
        _hoursHydrated = true;
        _hours = List<WorkingHoursDay>.from(days);
      }
    });

    final mapTarget = LatLng(_latitude ?? 30.0444, _longitude ?? 31.2357);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.storefront)),
      body: storefrontAsync.when(
        loading: () =>
            const Center(child: GenieLoader(kind: GenieKind.loaderLamp)),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(appErrorText(context, e), textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: () {
                    ref.invalidate(storefrontProvider);
                    ref.invalidate(workingHoursProvider);
                  },
                  child: Text(l10n.retry),
                ),
              ],
            ),
          ),
        ),
        data: (data) {
          if (data.id.isEmpty) {
            return Center(child: Text(l10n.noMerchantAccount));
          }
          return Form(
            key: _formKey,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                32 +
                    kFloatingNavClearance +
                    MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                _SectionTitle(title: l10n.storeIdentity),
                _field(_name, l10n.storeName, required: true),
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: DropdownButtonFormField<String>(
                    initialValue: _storeType,
                    decoration: InputDecoration(
                      labelText: l10n.storeCategoryLabel,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    items:
                        [
                              ..._storeCategories,
                              // A preserved out-of-list type must also be an item,
                              // or the dropdown assertion fires.
                              if (!_storeCategories.contains(_storeType))
                                _storeType,
                            ]
                            .map(
                              (cat) => DropdownMenuItem<String>(
                                value: cat,
                                child: Text(_categoryLabel(l10n, cat)),
                              ),
                            )
                            .toList(),
                    // The store category is set by the admin (server rule 479).
                    onChanged: null,
                  ),
                ),
                _field(_description, l10n.description, maxLines: 3),
                _field(_logoUrl, l10n.logoUrl, keyboard: TextInputType.url),
                if (_logoUrl.text.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.network(
                        _logoUrl.text.trim(),
                        height: 96,
                        width: 96,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                if (_logoUrl.text.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TextButton.icon(
                      onPressed: _saving
                          ? null
                          : () => _removeImage(isLogo: true),
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: Text(l10n.storefrontRemoveLogo),
                    ),
                  ),
                if (_coverUrl != null && _coverUrl!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.network(
                        _coverUrl!,
                        height: 120,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                if (_coverUrl != null && _coverUrl!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TextButton.icon(
                      onPressed: _saving
                          ? null
                          : () => _removeImage(isLogo: false),
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: Text(l10n.storefrontRemoveCover),
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: (_uploadingLogo || _uploadingCover)
                            ? null
                            : () => _pickAndUploadPhoto(isLogo: true),
                        icon: _uploadingLogo
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.add_photo_alternate_outlined),
                        label: Text(l10n.uploadStoreLogo),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: (_uploadingLogo || _uploadingCover)
                            ? null
                            : () => _pickAndUploadPhoto(isLogo: false),
                        icon: _uploadingCover
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.wallpaper_outlined),
                        label: Text(l10n.uploadStoreCover),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _SectionTitle(title: l10n.contact),
                _field(_phone, l10n.phone, keyboard: TextInputType.phone),
                _field(_address, l10n.address, maxLines: 2),
                const SizedBox(height: 12),
                _SectionTitle(title: l10n.pickStoreLocationOnMap),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    height: 200,
                    child: GoogleMap(
                      initialCameraPosition: CameraPosition(
                        target: mapTarget,
                        zoom: 14,
                      ),
                      onMapCreated: (controller) {
                        _mapController = controller;
                      },
                      gestureRecognizers:
                          <Factory<OneSequenceGestureRecognizer>>{
                            const Factory<OneSequenceGestureRecognizer>(
                              EagerGestureRecognizer.new,
                            ),
                          },
                      markers: {
                        Marker(
                          markerId: const MarkerId('store_location'),
                          position: mapTarget,
                        ),
                      },
                      onTap: (pos) {
                        final lat = pos.latitude;
                        final lng = pos.longitude;
                        setState(() {
                          _latitude = lat;
                          _longitude = lng;
                        });
                        _mapController?.animateCamera(
                          CameraUpdate.newLatLng(LatLng(lat, lng)),
                        );
                      },
                      myLocationButtonEnabled: false,
                      zoomControlsEnabled: false,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _gettingGps ? null : _useCurrentGps,
                        icon: _gettingGps
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.my_location_rounded),
                        label: Text(l10n.useCurrentStoreGps),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: _openMapSearchPicker,
                        icon: const Icon(Icons.search_rounded),
                        label: Text(l10n.pickLocationOnMap),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _SectionTitle(title: l10n.deliveryPolicy),
                Row(
                  children: [
                    Expanded(
                      child: _field(
                        _deliveryFee,
                        l10n.deliveryFee,
                        helper: l10n.merchantDeliveryFeeHelper,
                        readOnly: true,
                        keyboard: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _field(
                        _minOrder,
                        l10n.minimumOrder,
                        helper: l10n.merchantMinOrderHelper,
                        readOnly: true,
                        keyboard: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                    ),
                  ],
                ),
                _field(
                  _deliveryTime,
                  l10n.deliveryTimeMinutes,
                  helper: l10n.merchantDeliveryTimeHelper,
                  readOnly: true,
                  keyboard: TextInputType.number,
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    l10n.merchantDeliveryPolicyNote,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(child: _SectionTitle(title: l10n.workingHours)),
                    TextButton.icon(
                      onPressed: _copyDayZeroHoursToAll,
                      icon: const Icon(Icons.copy_all_rounded, size: 18),
                      label: Text(l10n.copyHoursToAllDays),
                    ),
                  ],
                ),
                if (hoursAsync.isLoading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else
                  ..._buildHours(l10n),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_rounded),
                  label: Text(l10n.save),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  List<Widget> _buildHours(AppLocalizations l10n) {
    final dayNames = [
      l10n.sunday,
      l10n.monday,
      l10n.tuesday,
      l10n.wednesday,
      l10n.thursday,
      l10n.friday,
      l10n.saturday,
    ];
    return [
      for (var i = 0; i < _hours.length; i++)
        WorkingHoursDayCard(
          dayName: dayNames[_hours[i].day],
          day: _hours[i],
          onToggle: (open) => setState(() {
            _hours[i] = _hours[i].copyWith(closed: !open);
            _hoursDirty = true;
          }),
          onOpenChanged: (v) => setState(() {
            _hours[i] = _hours[i].copyWith(open: v, closed: false);
            _hoursDirty = true;
          }),
          onCloseChanged: (v) => setState(() {
            _hours[i] = _hours[i].copyWith(close: v, closed: false);
            _hoursDirty = true;
          }),
        ),
    ];
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool required = false,
    int maxLines = 1,
    TextInputType? keyboard,
    bool readOnly = false,
    String? helper,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        maxLines: maxLines,
        keyboardType: keyboard,
        readOnly: readOnly,
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 6,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
        validator: required
            ? (v) => (v == null || v.trim().isEmpty)
                  ? AppLocalizations.of(context).fieldRequired
                  : null
            : null,
      ),
    );
  }
}

/// One day of the weekly schedule: the day name and its toggle on the
/// first line, the open/close fields on a full-width row below it, so
/// the values stay visible at narrow widths and large text scales.
class WorkingHoursDayCard extends StatelessWidget {
  const WorkingHoursDayCard({
    super.key,
    required this.dayName,
    required this.day,
    required this.onToggle,
    required this.onOpenChanged,
    required this.onCloseChanged,
  });

  final String dayName;
  final WorkingHoursDay day;
  final ValueChanged<bool> onToggle;
  final ValueChanged<String> onOpenChanged;
  final ValueChanged<String> onCloseChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    dayName,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ),
                Switch(value: !day.closed, onChanged: onToggle),
              ],
            ),
            if (!day.closed) ...[
              const SizedBox(height: 4),
              LayoutBuilder(
                builder: (context, constraints) {
                  // At narrow widths / large text scales the two fields
                  // stack so the full HH:MM is never cut off.
                  final open = _HoursTimeField(
                    value: day.open,
                    onChanged: onOpenChanged,
                  );
                  final close = _HoursTimeField(
                    value: day.close,
                    onChanged: onCloseChanged,
                  );
                  if (constraints.maxWidth < 360) {
                    return Column(
                      children: [open, const SizedBox(height: 8), close],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: open),
                      const SizedBox(width: 12),
                      Expanded(child: close),
                    ],
                  );
                },
              ),
              // close <= open is valid: equal times mean open 24
              // hours, a close before the open is an overnight
              // window that ends on the next calendar day.
              ScheduleWindowNote(
                open: day.open,
                close: day.close,
                closed: day.closed,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HoursTimeField extends StatelessWidget {
  const _HoursTimeField({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  static TimeOfDay _parse(String hhmm) {
    final parts = hhmm.split(':');
    final h = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 9) : 9;
    final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    return TimeOfDay(hour: h.clamp(0, 23), minute: m.clamp(0, 59));
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      key: ValueKey(value),
      readOnly: true,
      initialValue: value,
      keyboardType: TextInputType.datetime,
      decoration: InputDecoration(
        isDense: true,
        suffixIcon: const Icon(Icons.access_time_rounded, size: 16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 12,
        ),
      ),
      onTap: () async {
        final picked = await showTimePicker(
          context: context,
          initialTime: _parse(value),
        );
        if (picked != null && context.mounted) {
          final formatted =
              '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
          onChanged(formatted);
        }
      },
      onChanged: onChanged,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: AppColors.brandPurple,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
