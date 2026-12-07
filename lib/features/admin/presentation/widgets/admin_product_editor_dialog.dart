import 'package:delwaqty/features/admin/domain/product_editor_payload.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

class AdminProductEditorDialog extends StatefulWidget {
  const AdminProductEditorDialog({
    super.key,
    required this.product,
    required this.merchantId,
    required this.l10n,
  });

  final Map<String, dynamic>? product;
  final String merchantId;
  final AppLocalizations l10n;

  @override
  State<AdminProductEditorDialog> createState() =>
      _AdminProductEditorDialogState();
}

class _AdminProductEditorDialogState extends State<AdminProductEditorDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _priceController;
  late final TextEditingController _compareController;
  late final TextEditingController _categoryController;
  late final TextEditingController _stockController;
  late final TextEditingController _imageController;
  late final TextEditingController _descriptionController;
  late bool _isAvailable;

  /// Set when the stock box holds something the column cannot take. It is the
  /// only message this dialog shows, and it clears as soon as the admin types.
  String? _stockError;

  bool get _isEditing => widget.product != null;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    _nameController = TextEditingController(text: p?['name'] as String? ?? '');
    final price = p?['price'];
    _priceController = TextEditingController(
      text: price == null ? '' : price.toString(),
    );
    final compare = p?['compare_at_price'];
    _compareController = TextEditingController(
      text: compare == null ? '' : compare.toString(),
    );
    _categoryController = TextEditingController(
      text: p?['category'] as String? ?? '',
    );
    // Empty, not 0, when the product's stock is NULL: NULL means the product
    // is not tracked, and showing 0 there invited a save that started tracking
    // it at zero (986 turns a 0 written over NULL into an opening batch).
    _stockController = TextEditingController(
      text: p?['stock_quantity']?.toString() ?? '',
    );
    _imageController = TextEditingController(
      text: p?['image_url'] as String? ?? '',
    );
    _descriptionController = TextEditingController(
      text: p?['description'] as String? ?? '',
    );
    _isAvailable = p?['is_available'] == true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    _compareController.dispose();
    _categoryController.dispose();
    _stockController.dispose();
    _imageController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _save() {
    final l10n = AppLocalizations.of(context);
    final name = _nameController.text.trim();
    if (name.isEmpty) return;

    // The column is numeric(12,3). `int.tryParse` used to turn 1.5 and any
    // unparseable text into 0 and send that, so a typo wiped the stock instead
    // of being refused. Refuse here, where the admin can see it, and say which
    // rule they broke.
    //
    // Skipped when the box still holds what it was loaded with: nothing about
    // stock is being sent, so a legacy value the current rule would refuse must
    // not block a rename. The admin never typed it and is not sending it.
    final stockProblem =
        adminProductStockUnchanged(
          stockText: _stockController.text,
          originalStock: widget.product?['stock_quantity'],
          isNew: !_isEditing,
        )
        ? null
        : adminProductStockError(_stockController.text);
    if (stockProblem != null) {
      setState(() {
        _stockError = stockProblem == 'too_large'
            ? l10n.stockQuantityTooLarge
            : l10n.invalidStockQuantity;
      });
      return;
    }
    if (_stockError != null) setState(() => _stockError = null);

    final price = double.tryParse(_priceController.text.trim()) ?? 0;
    final compare = double.tryParse(_compareController.text.trim());

    Navigator.of(context).pop(
      buildAdminProductPayload(
        id: widget.product?['id'] as String?,
        merchantId: widget.merchantId,
        name: name,
        description: _descriptionController.text.trim().isEmpty
            ? null
            : _descriptionController.text.trim(),
        price: price,
        compareAtPrice: compare,
        category: _categoryController.text.trim().isEmpty
            ? null
            : _categoryController.text.trim(),
        imageUrl: _imageController.text.trim().isEmpty
            ? null
            : _imageController.text.trim(),
        isAvailable: _isAvailable,
        stockText: _stockController.text,
        // The row's own value, so an untouched field can be told apart from a
        // deliberate zero. See lib/features/admin/domain/product_editor_payload.dart.
        originalStock: widget.product?['stock_quantity'],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    return AlertDialog(
      title: Text(_isEditing ? l10n.editProduct : l10n.addProduct),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameController,
              decoration: InputDecoration(
                labelText: l10n.productName,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _priceController,
              decoration: InputDecoration(
                labelText: l10n.productPrice,
                border: const OutlineInputBorder(),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _compareController,
              decoration: InputDecoration(
                labelText: l10n.comparePrice,
                border: const OutlineInputBorder(),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _categoryController,
              decoration: InputDecoration(
                labelText: l10n.productCategory,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _stockController,
              decoration: InputDecoration(
                labelText: l10n.productStock,
                helperText: l10n.stockQuantityHint,
                border: const OutlineInputBorder(),
                errorText: _stockError,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) {
                if (_stockError != null) setState(() => _stockError = null);
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _imageController,
              decoration: InputDecoration(
                labelText: l10n.productImageUrl,
                border: const OutlineInputBorder(),
              ),
              keyboardType: TextInputType.url,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descriptionController,
              decoration: InputDecoration(
                labelText: l10n.productDescription,
                border: const OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.productAvailable),
              secondary: Icon(
                _isAvailable
                    ? Icons.visibility_rounded
                    : Icons.visibility_off_rounded,
              ),
              value: _isAvailable,
              onChanged: (value) => setState(() => _isAvailable = value),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(onPressed: _save, child: Text(l10n.saveProduct)),
      ],
    );
  }
}
