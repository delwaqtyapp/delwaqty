import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show FileObject, FileOptions;
import 'package:delwaqty/core/utils/upload_content_type.dart';
import 'package:delwaqty/data/datasources/remote/supabase_product_images_data_source.dart';
import 'package:delwaqty/features/provider/merchant/domain/product_images_logic.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/product_images_editor.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/my_commission_rate_provider.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/provider/merchant/domain/pos_product_lookup.dart';
import 'package:delwaqty/features/provider/merchant/merchant_module.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/barcode_scanner_page.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

final _merchantIdProvider = providerMerchantIdProvider;

final _productProvider = FutureProvider.family<Map<String, dynamic>?, String>((
  ref,
  productId,
) async {
  if (productId == 'new') return null;
  final repo = ref.watch(merchantDashboardRepositoryProvider);
  final merchantId = await ref.watch(_merchantIdProvider.future);
  final products = await repo.getMerchantProducts(merchantId);
  try {
    return products.firstWhere((p) => p['id'] == productId);
  } catch (_) {
    return null;
  }
});

class MerchantProductFormPage extends ConsumerStatefulWidget {
  const MerchantProductFormPage({super.key, this.productId});

  final String? productId;

  @override
  ConsumerState<MerchantProductFormPage> createState() =>
      _MerchantProductFormPageState();
}

class _MerchantProductFormPageState
    extends ConsumerState<MerchantProductFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _priceController = TextEditingController();
  final _barcodeController = TextEditingController();
  final _categoryController = TextEditingController();
  // V1-002: a new product used to save with no stock_quantity, i.e. the
  // column default 0, so its first orders failed. The form now carries the
  // stock and defaults it to 50 — the same fallback the stock providers use
  // when a row has no stock (merchant_stock_providers.dart). The merchant
  // can lower it to 0 deliberately for an out-of-stock product.
  final _stockController = TextEditingController(text: '50');
  // Ordered gallery; first image is the main one (products.image_url).
  List<String> _images = [];
  // Storage path of every image uploaded in this session, to clean up when the
  // merchant removes it before saving.
  final Map<String, String> _uploadedPaths = {};
  bool _galleryDirty = false;
  // False when the saved gallery could not be read: the form then shows the
  // main image only, and must not write the gallery back unless the merchant
  // edits it (see shouldWriteGallery).
  bool _galleryLoaded = false;
  // Id the product is (or will be) saved under, so a retry after a partial
  // failure updates instead of inserting twice.
  String? _persistedId;
  String? _draftId;
  bool _isAvailable = true;
  bool _isSaving = false;
  bool _isUploadingPhoto = false;
  bool _isLoadingInitial = false;

  bool get _isEditing => widget.productId != null && widget.productId != 'new';

  @override
  void initState() {
    super.initState();
    if (_isEditing) {
      _persistedId = widget.productId;
      _isLoadingInitial = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadProduct());
    }
  }

  Future<void> _loadProduct() async {
    try {
      final product = await ref.read(
        _productProvider(widget.productId!).future,
      );
      if (!mounted || product == null) return;
      _nameController.text = product['name'] as String? ?? '';
      _descriptionController.text = product['description'] as String? ?? '';
      _priceController.text = (product['price'] as num?)?.toString() ?? '';
      _barcodeController.text = product['barcode'] as String? ?? '';
      _categoryController.text = product['category'] as String? ?? '';
      // An old product saved before the stock field existed has no stock:
      // editing it defaults the stock to 50 on save (same as a new product),
      // so the product becomes orderable instead of staying stuck at 0.
      _stockController.text =
          (product['stock_quantity'] as num?)?.toInt().toString() ?? '50';
      final mainImage = (product['image_url'] as String? ?? '').trim();
      var gallery = <String>[];
      var galleryLoaded = false;
      try {
        gallery = await ref
            .read(supabaseProductImagesDataSourceProvider)
            .fetchMine(widget.productId!);
        galleryLoaded = true;
      } catch (_) {
        // Gallery unreadable. Keep the form usable with the main image, but
        // never write the gallery back from this state: that would replace a
        // saved gallery with the single image_url.
        gallery = mainImage.isEmpty ? <String>[] : [mainImage];
        if (mounted) {
          context.showAppSnackBar(
            AppLocalizations.of(context).somethingWentWrong,
            isError: true,
          );
        }
      }
      if (galleryLoaded && gallery.isEmpty && mainImage.isNotEmpty) {
        gallery = [mainImage];
      }
      if (!mounted) return;
      setState(() {
        _images = gallery;
        _galleryLoaded = galleryLoaded;
        _isAvailable = product['is_available'] as bool? ?? true;
      });
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(appErrorText(context, e), isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingInitial = false);
      }
    }
  }

  Future<void> _pickAndUploadPhotos() async {
    if (_isUploadingPhoto) return;
    final l10n = AppLocalizations.of(context);
    final room = maxProductImages - _images.length;
    if (room <= 0) {
      context.showAppSnackBar(l10n.productImagesLimit('$maxProductImages'));
      return;
    }
    // URLs uploaded by this attempt, so a failure halfway through can remove
    // the files already sent to storage instead of orphaning them.
    final uploaded = <String>[];
    try {
      // Resized on pick (max 1280 px, JPEG ~80%) so each photo is a few
      // hundred KB at most: cheap to upload and to show on older phones.
      final picked = await ImagePicker().pickMultiImage(
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 80,
      );
      if (picked.isEmpty) return;
      if (!mounted) return;
      setState(() => _isUploadingPhoto = true);
      final client = ref.read(supabaseClientProvider);
      final uid = client.auth.currentUser?.id ?? 'anon';
      final stamp = DateTime.now().millisecondsSinceEpoch;
      var skipped = 0;
      for (var i = 0; i < picked.length; i++) {
        if (uploaded.length >= room) {
          skipped++;
          continue;
        }
        final file = picked[i];
        final name = file.name.isEmpty ? 'photo.jpg' : file.name;
        final contentType = uploadContentType(name);
        if (contentType == null) {
          if (mounted) {
            context.showAppSnackBar(l10n.unsupportedImageType, isError: true);
          }
          continue;
        }
        final bytes = await file.readAsBytes();
        if (bytes.length > maxUploadImageBytes) {
          if (mounted) {
            context.showAppSnackBar(l10n.imageTooLarge, isError: true);
          }
          continue;
        }
        final ext = name.substring(name.lastIndexOf('.')).toLowerCase();
        final path = '$uid/products/${stamp}_$i$ext';
        await client.storage
            .from('profile-photos')
            .uploadBinary(
              path,
              bytes,
              fileOptions: FileOptions(contentType: contentType),
            );
        final url = client.storage.from('profile-photos').getPublicUrl(path);
        _uploadedPaths[url] = path;
        uploaded.add(url);
      }
      if (!mounted) return;
      if (uploaded.isNotEmpty) {
        setState(() {
          _images = appendImages(_images, uploaded, maxProductImages);
          _galleryDirty = true;
        });
      }
      if (skipped > 0) {
        context.showAppSnackBar(l10n.productImagesLimit('$maxProductImages'));
      }
    } catch (_) {
      // A failed upload leaves the files already sent to storage behind: drop
      // them, so a retry does not pile up orphans under the merchant's folder.
      await _dropUploaded(uploaded);
      if (mounted) {
        context.showAppSnackBar(l10n.somethingWentWrong, isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isUploadingPhoto = false);
      }
    }
  }

  /// Editing the gallery is only safe when the saved one was read: otherwise
  /// the form is showing a placeholder, and any edit would replace the real
  /// gallery with what is on screen.
  bool get _galleryEditable =>
      galleryEditable(editing: _isEditing, loaded: _galleryLoaded);

  /// Shown when the saved gallery could not be read: says so, and offers the
  /// read again. Null when there is nothing to report.
  Widget? _galleryRetryNotice(AppLocalizations l10n) {
    if (!_isEditing || _galleryLoaded) return null;
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(AppSpacing.d16),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 8, 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                l10n.productImagesLoadFailed,
                key: const ValueKey('product-images-load-failed'),
                style: TextStyle(
                  color: scheme.onErrorContainer,
                  fontSize: AppTextStyles.bodySmall.fontSize,
                ),
              ),
            ),
            TextButton(
              key: const ValueKey('product-images-retry'),
              onPressed: () => _loadProduct(),
              child: Text(l10n.retry),
            ),
          ],
        ),
      ),
    );
  }

  /// Deletes files this attempt uploaded and forgets their paths. Best effort:
  /// a failed delete must not turn into a second error on top of the first.
  Future<void> _dropUploaded(List<String> urls) async {
    if (urls.isEmpty) return;
    final client = ref.read(supabaseClientProvider);
    final paths = <String>[];
    for (final url in urls) {
      final path = _uploadedPaths.remove(url);
      if (path != null) paths.add(path);
    }
    if (paths.isEmpty) return;
    try {
      await client.storage.from('profile-photos').remove(paths);
    } catch (_) {
      // Orphan cleanup is a known follow-up (see 641's header), not a blocker.
    }
  }

  void _removeImage(int index) {
    if (index < 0 || index >= _images.length) return;
    final url = _images[index];
    setState(() {
      _images = removeImageAt(_images, index);
      _galleryDirty = true;
    });
    // A photo uploaded in this session and dropped before saving is garbage:
    // delete it. Photos that were already saved stay in storage until the
    // product is saved without them (cleanup of those is out of scope).
    final path = _uploadedPaths.remove(url);
    if (path != null) {
      ref
          .read(supabaseClientProvider)
          .storage
          .from('profile-photos')
          .remove([path])
          .catchError((Object _) => <FileObject>[]);
    }
  }

  void _reorderImage(int from, int to) {
    setState(() {
      _images = reorderImages(_images, from, to);
      _galleryDirty = true;
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _priceController.dispose();
    _barcodeController.dispose();
    _categoryController.dispose();
    _stockController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final title = _isEditing ? l10n.editProduct : l10n.addProduct;

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (_isEditing)
            IconButton(
              tooltip: l10n.modifiersManage,
              icon: const Icon(Icons.tune),
              onPressed: () => context.push(
                '/merchant-dashboard/products/${widget.productId}/modifiers',
              ),
            ),
          if (_isSaving) const AppLoaderCircular(size: 20, strokeWidth: 2),
        ],
      ),
      body: _isLoadingInitial
          ? const Center(child: AppLoaderCircular())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AnimatedFadeIn(
                      child:
                          _galleryRetryNotice(l10n) ?? const SizedBox.shrink(),
                    ),
                    if (_galleryRetryNotice(l10n) != null)
                      const SizedBox(height: 8),
                    AnimatedFadeIn(
                      delay: const Duration(milliseconds: 60),
                      child: ProductImagesEditor(
                        urls: _images,
                        isUploading: _isUploadingPhoto,
                        // A failed read leaves the list half-known: adding,
                        // removing or reordering from it would write a gallery
                        // nobody saw. The retry above is the way out.
                        onAdd: _galleryEditable ? _pickAndUploadPhotos : null,
                        onRemove: _galleryEditable ? _removeImage : null,
                        onReorder: _galleryEditable ? _reorderImage : null,
                      ),
                    ),
                    const SizedBox(height: 16),
                    AnimatedFadeIn(
                      delay: const Duration(milliseconds: 100),
                      child: _buildBasicFields(l10n),
                    ),
                    const SizedBox(height: 16),
                    AnimatedFadeIn(
                      delay: const Duration(milliseconds: 200),
                      child: _buildToggles(l10n),
                    ),
                    const SizedBox(height: 24),
                    AnimatedFadeIn(
                      delay: const Duration(milliseconds: 300),
                      child: FilledButton(
                        onPressed: _isSaving ? null : () => _save(l10n),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          _isEditing ? l10n.saveChanges : l10n.create,
                        ),
                      ),
                    ),
                    // Keep the primary action clear of the shell's floating
                    // bottom navigation bar.
                    const SizedBox(height: 110),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildBasicFields(AppLocalizations l10n) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: context.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextFormField(
              controller: _nameController,
              decoration: InputDecoration(
                labelText: l10n.productName,
                hintText: l10n.enterProductName,
                border: const OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return l10n.fieldRequired;
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _descriptionController,
              decoration: InputDecoration(
                labelText: l10n.description,
                hintText: l10n.enterDescription,
                border: const OutlineInputBorder(),
              ),
              maxLines: 3,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _priceController,
              decoration: InputDecoration(
                labelText: l10n.price,
                helperText: () {
                  final rate = ref
                      .watch(myCommissionRateProvider('merchant'))
                      .asData
                      ?.value;
                  if (rate == null) return l10n.merchantPriceHelper;
                  return l10n.merchantPriceHelperLive(
                    formatRatePercent(rate),
                    '${netAfterCommission(100, rate).toStringAsFixed(netAfterCommission(100, rate) % 1 == 0 ? 0 : 2)} ${l10n.currencySymbol}',
                  );
                }(),
                helperMaxLines: 3,
                hintText: '0.00',
                prefixText: '${l10n.currencySymbol} ',
                border: const OutlineInputBorder(),
              ),
              keyboardType: TextInputType.number,
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return l10n.fieldRequired;
                }
                final parsed = double.tryParse(value.trim());
                if (parsed == null || parsed <= 0) {
                  return l10n.invalidPrice;
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _stockController,
              decoration: InputDecoration(
                labelText: l10n.stockQuantity,
                hintText: '50',
                border: const OutlineInputBorder(),
              ),
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return l10n.fieldRequired;
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            _buildBarcodeField(l10n),
            const SizedBox(height: 16),
            TextFormField(
              controller: _categoryController,
              decoration: InputDecoration(
                labelText: l10n.category,
                hintText: l10n.enterCategory,
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_drop_down),
                  tooltip: l10n.category,
                  onPressed: _openCategoryPicker,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Opens the camera scanner and fills the barcode field with the result.
  Future<void> _scanBarcodeIntoField() async {
    final code = await BarcodeScannerPage.show(context);
    if (!mounted || code == null) return;
    setState(() => _barcodeController.text = normalizeBarcode(code));
  }

  Widget _buildBarcodeField(AppLocalizations l10n) {
    return TextFormField(
      controller: _barcodeController,
      decoration: InputDecoration(
        labelText: l10n.barcodeFieldLabel,
        hintText: l10n.barcodeFieldHint,
        helperText: l10n.barcodeUniqueHint,
        border: const OutlineInputBorder(),
        prefixIcon: const Icon(Icons.barcode_reader),
        suffixIcon: IconButton(
          tooltip: l10n.barcodeScanToFill,
          icon: const Icon(Icons.qr_code_scanner_rounded),
          onPressed: _scanBarcodeIntoField,
        ),
      ),
      keyboardType: TextInputType.text,
    );
  }

  Widget _buildToggles(AppLocalizations l10n) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: context.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      // SwitchListTile paints on the nearest Material; without one the
      // DecoratedBox above hides its ink and Flutter throws in debug.
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            SwitchListTile(
              title: Text(l10n.available),
              subtitle: Text(l10n.productAvailableHint),
              value: _isAvailable,
              onChanged: (value) => setState(() => _isAvailable = value),
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openCategoryPicker() async {
    final repo = ref.read(merchantDashboardRepositoryProvider);
    final merchantId = await ref.read(_merchantIdProvider.future);
    if (!mounted) return;
    List<String> categories;
    try {
      final products = await repo.getMerchantProducts(merchantId);
      categories =
          products
              .map((p) => (p['category'] as String? ?? '').trim())
              .where((c) => c.isNotEmpty)
              .toSet()
              .toList()
            ..sort();
    } catch (_) {
      categories = const [];
    }
    if (!mounted || categories.isEmpty) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final c in categories)
              ListTile(
                title: Text(c),
                onTap: () => Navigator.of(sheetCtx).pop(c),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() => _categoryController.text = picked);
    }
  }

  Future<void> _save(AppLocalizations l10n) async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      final repo = ref.read(merchantDashboardRepositoryProvider);
      // Read through the future so a still-resolving id can never
      // silently become an empty string and write the product with a null
      // merchant.
      final merchantId = await ref.read(providerMerchantIdProvider.future);

      final productData = <String, Object?>{
        'name': _nameController.text.trim(),
        'description': _descriptionController.text.trim(),
        'price': double.parse(_priceController.text.trim()),
        'category': _categoryController.text.trim(),
        // V1-002: digitsOnly + required above, so this parse cannot fail.
        'stock_quantity': int.parse(_stockController.text.trim()),
        // "No image" is NULL everywhere (same as set_product_images).
        'image_url': _images.isEmpty ? null : _images.first,
        'is_available': _isAvailable,
      };

      // One barcode per store (migration 400 index enforces it server-side;
      // this check gives the merchant a clear Arabic error instead of a raw
      // constraint violation). Empty barcodes are stored as NULL so they
      // never collide.
      final barcode = normalizeBarcode(_barcodeController.text);
      if (barcode.isNotEmpty) {
        final existing = await repo.getMerchantProducts(merchantId);
        if (!mounted) return;
        if (barcodeTakenByOtherProduct(existing, barcode, widget.productId)) {
          context.showAppSnackBar(l10n.barcodeDuplicateError, isError: true);
          return;
        }
      }
      productData['barcode'] = barcode.isEmpty ? null : barcode;

      final wasEditing = _persistedId != null;
      final productId = _persistedId ?? (_draftId ??= newProductId());
      if (wasEditing) {
        await repo.updateProduct(productId, productData);
      } else {
        await repo.createProduct(merchantId, {...productData, 'id': productId});
        _persistedId = productId;
      }
      // Write the ordered gallery (also sets products.image_url to image #1).
      // Skipped when there is nothing to write, so products without photos
      // behave exactly as before.
      if (shouldWriteGallery(
        dirty: _galleryDirty,
        loaded: _galleryLoaded,
        images: _images,
      )) {
        await ref
            .read(supabaseProductImagesDataSourceProvider)
            .setImages(productId, _images);
        _galleryDirty = false;
        _galleryLoaded = true;
      }

      if (mounted) {
        ref.invalidate(merchantProductsProvider);
        context.pop();
        context.showAppSnackBar(
          _isEditing ? l10n.productUpdated : l10n.productCreated,
        );
      }
    } catch (e) {
      if (mounted) {
        final msg = e.toString();
        final duplicate =
            msg.contains('products_merchant_barcode_uq') ||
            msg.contains('duplicate key');
        context.showAppSnackBar(
          duplicate ? l10n.barcodeDuplicateError : l10n.somethingWentWrong,
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }
}
