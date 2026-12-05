import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;

import 'package:delwaqty/shared/widgets/genie_art.dart';

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/data/repositories/category_repository_impl.dart';
import 'package:delwaqty/features/customer/home/domain/entities/platform_category.dart';
import 'package:delwaqty/features/customer/home/domain/repositories/platform_category_repository.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_glass_header.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/auth/platform_capabilities.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

/// Owner flag for the web admin. The web entrypoint never starts the auth
/// notifier, so this reads users.role for the current session, the same source
/// AdminWebGate uses. Override in tests.
final adminWebIsOwnerProvider = FutureProvider.autoDispose<bool>((ref) {
  final client = Supabase.instance.client;
  return resolveAdminWebOwner(
    client.auth.currentSession?.user.id,
    (uid) => isOwnerByRole(client, uid),
  );
});

@visibleForTesting
Future<bool> resolveAdminWebOwner(
  String? userId,
  Future<bool> Function(String userId) isOwner,
) async {
  if (userId == null) return false;
  return isOwner(userId);
}

final _allCategoriesProvider =
    FutureProvider.autoDispose<List<PlatformCategory>>((ref) async {
      final repo = ref.watch(platformCategoryRepositoryProvider);
      return repo.getAllCategories();
    });

class AdminCategoriesPage extends ConsumerStatefulWidget {
  const AdminCategoriesPage({super.key});

  @override
  ConsumerState<AdminCategoriesPage> createState() =>
      _AdminCategoriesPageState();
}

class _AdminCategoriesPageState extends ConsumerState<AdminCategoriesPage> {
  bool _saving = false;

  Future<void> _refresh() async {
    ref.invalidate(_allCategoriesProvider);
  }

  PlatformCategoryRepository get _repo =>
      ref.read(platformCategoryRepositoryProvider);

  Future<void> _toggleActive(PlatformCategory cat) async {
    setState(() => _saving = true);
    try {
      await _repo.updateCategory(id: cat.id, isActive: !cat.isActive);
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).operationFailed),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _updateSortOrder(PlatformCategory cat, int order) async {
    setState(() => _saving = true);
    try {
      await _repo.updateCategory(id: cat.id, sortOrder: order);
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).operationFailed),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _uploadImage(PlatformCategory cat) async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 85,
    );
    if (picked == null) return;

    setState(() => _saving = true);
    try {
      final bytes = await picked.readAsBytes();
      await _repo.uploadCategoryImage(
        categoryId: cat.id,
        imageBytes: bytes,
        fileName: picked.name,
      );
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).operationFailed),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteImage(PlatformCategory cat) async {
    if (cat.imageUrl == null) return;
    setState(() => _saving = true);
    try {
      await _repo.deleteCategoryImage(cat.imageUrl!);
      await _repo.updateCategory(id: cat.id);
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).operationFailed),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteCategory(PlatformCategory cat) async {
    final l10n = AppLocalizations.of(context);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: AppSpacing.borderRadiusDialog,
        ),
        title: Text(l10n.deleteCategory),
        content: Text(l10n.deleteCategoryConfirm(cat.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.errorLight),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true) return;

    setState(() => _saving = true);
    try {
      if (cat.imageUrl != null) {
        await _repo.deleteCategoryImage(cat.imageUrl!);
      }
      await _repo.deleteCategory(cat.id);
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).operationFailed),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editCategory(PlatformCategory cat) async {
    final result = await showDialog<_CategoryFormData>(
      context: context,
      builder: (_) => _CategoryDialog(category: cat),
    );
    if (result == null) return;

    setState(() => _saving = true);
    try {
      await _repo.updateCategory(
        id: cat.id,
        nameAr: result.nameAr,
        nameEn: result.nameEn,
        sortOrder: result.sortOrder,
      );

      final isOwner = await ref.read(adminWebIsOwnerProvider.future);
      if (isOwner && result.imageBytes != null) {
        await _repo.uploadCategoryImage(
          categoryId: cat.id,
          imageBytes: result.imageBytes!,
          fileName: result.fileName ?? 'category.png',
        );
      }

      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).operationFailed),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addCategory() async {
    final result = await showDialog<_CategoryFormData>(
      context: context,
      builder: (_) => const _CategoryDialog(),
    );
    if (result == null) return;

    setState(() => _saving = true);
    try {
      final created = await _repo.createCategory(
        nameAr: result.nameAr,
        nameEn: result.nameEn,
        name: result.nameEn ?? result.nameAr ?? 'Category',
        sortOrder: result.sortOrder,
      );

      if (result.imageBytes != null) {
        await _repo.uploadCategoryImage(
          categoryId: created.id,
          imageBytes: result.imageBytes!,
          fileName: result.fileName ?? 'category.png',
        );
      }

      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).operationFailed),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final categoriesAsync = ref.watch(_allCategoriesProvider);
    final isOwner = ref.watch(adminWebIsOwnerProvider).asData?.value ?? false;

    final padding = MediaQuery.sizeOf(context).width < 600 ? 16.0 : 32.0;
    return Padding(
      padding: EdgeInsets.all(padding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AdminGlassHeader(
            title: l10n.adminCategories,
            subtitle: l10n.adminCategoriesSubtitle,
            icon: Icons.category_rounded,
            actions: [
              if (_saving)
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Theme.of(context).colorScheme.onPrimary,
                  ),
                ),
              FilledButton.icon(
                onPressed: _saving ? null : _addCategory,
                icon: const Icon(Icons.add_rounded, size: 20),
                label: Text(l10n.addCategory),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.onPrimary
                      .withValues(alpha: 0.2),
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: AppSpacing.borderRadiusMd,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: categoriesAsync.when(
              loading: () => const AdminLoadingState(),
              error: (e, _) => AdminErrorState(
                message: appErrorText(context, e),
                onRetry: _refresh,
              ),
              data: (categories) {
                if (categories.isEmpty) {
                  return AdminEmptyState(
                    message:
                        '${l10n.adminCategoriesEmpty}\n${l10n.adminCategoriesEmptyHint}',
                    art: GenieKind.adminSettings,
                  );
                }

                final sorted = List<PlatformCategory>.from(categories)
                  ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

                return LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 700;
                    final tileWidth = wide
                        ? (constraints.maxWidth - 12) / 2
                        : constraints.maxWidth;
                    return SingleChildScrollView(
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final cat in sorted)
                            SizedBox(
                              width: tileWidth,
                              child: _CategoryTile(
                                cat: cat,
                                isOwner: isOwner,
                                saving: _saving,
                                onToggleActive: () => _toggleActive(cat),
                                onSortOrder: (v) => _updateSortOrder(cat, v),
                                onEdit: () => _editCategory(cat),
                                onUploadImage: () => _uploadImage(cat),
                                onDeleteImage: () => _deleteImage(cat),
                                onDelete: () => _deleteCategory(cat),
                                onRenameAr: (v) async {
                                  setState(() => _saving = true);
                                  try {
                                    await _repo.updateCategory(
                                      id: cat.id,
                                      nameAr: v,
                                    );
                                    await _refresh();
                                  } catch (_) {}
                                  if (mounted) {
                                    setState(() => _saving = false);
                                  }
                                },
                                onRenameEn: (v) async {
                                  setState(() => _saving = true);
                                  try {
                                    await _repo.updateCategory(
                                      id: cat.id,
                                      nameEn: v,
                                    );
                                    await _refresh();
                                  } catch (_) {}
                                  if (mounted) {
                                    setState(() => _saving = false);
                                  }
                                },
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.cat,
    required this.isOwner,
    required this.saving,
    required this.onToggleActive,
    required this.onSortOrder,
    required this.onEdit,
    required this.onUploadImage,
    required this.onDeleteImage,
    required this.onDelete,
    required this.onRenameAr,
    required this.onRenameEn,
  });

  final PlatformCategory cat;
  final bool isOwner;
  final bool saving;
  final VoidCallback onToggleActive;
  final ValueChanged<int> onSortOrder;
  final VoidCallback onEdit;
  final VoidCallback onUploadImage;
  final VoidCallback onDeleteImage;
  final VoidCallback onDelete;
  final ValueChanged<String> onRenameAr;
  final ValueChanged<String> onRenameEn;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return GlassCard(
      padding: const EdgeInsets.all(AppSpacing.d16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildThumbnail(cat),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _EditableTextField(
                      value: cat.nameAr ?? '',
                      onSubmitted: onRenameAr,
                    ),
                    const SizedBox(height: 2),
                    _EditableTextField(
                      value: cat.nameEn ?? '',
                      onSubmitted: onRenameEn,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        AdminStatusChip(
                          label: '${l10n.sequence}: ${cat.sortOrder}',
                          color: AppColors.brandPurple,
                        ),
                        const SizedBox(width: 8),
                        AdminStatusChip(
                          label: cat.isActive ? l10n.active : l10n.inactive,
                          color: cat.isActive
                              ? AppColors.successLight
                              : AppColors.textMuted,
                          icon: cat.isActive
                              ? Icons.check_circle_rounded
                              : Icons.pause_circle_rounded,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Switch(
                value: cat.isActive,
                onChanged: saving ? null : (_) => onToggleActive(),
                activeThumbColor: AppColors.brandPurple,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _SortOrderSpinner(value: cat.sortOrder, onChanged: onSortOrder),
              const Spacer(),
              _ActionIconButton(
                icon: Icons.edit_rounded,
                tooltip: l10n.editCategory,
                color: AppColors.brandViolet,
                onTap: onEdit,
              ),
              const SizedBox(width: 4),
              if (isOwner) ...[
                _ActionIconButton(
                  icon: Icons.cloud_upload_rounded,
                  tooltip: l10n.uploadImage,
                  color: AppColors.brandCyan,
                  onTap: onUploadImage,
                ),
                if (cat.imageUrl != null) ...[
                  const SizedBox(width: 4),
                  _ActionIconButton(
                    icon: Icons.image_not_supported_rounded,
                    tooltip: l10n.removeImage,
                    color: AppColors.warningLight,
                    onTap: onDeleteImage,
                  ),
                ],
              ],
              const SizedBox(width: 4),
              _ActionIconButton(
                icon: Icons.delete_rounded,
                tooltip: l10n.deleteCategory,
                color: AppColors.errorLight,
                onTap: onDelete,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildThumbnail(PlatformCategory cat) {
    if (cat.imageUrl != null && cat.imageUrl!.isNotEmpty) {
      return ClipRRect(
        borderRadius: AppSpacing.borderRadiusMd,
        child: Image.network(
          cat.imageUrl!,
          width: 56,
          height: 56,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _fallbackIcon(cat),
        ),
      );
    }
    return _fallbackIcon(cat);
  }

  Widget _fallbackIcon(PlatformCategory cat) {
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: AppColors.brandPurple.withValues(alpha: 0.1),
        borderRadius: AppSpacing.borderRadiusMd,
      ),
      child: const Icon(
        Icons.category_rounded,
        color: AppColors.brandPurple,
        size: 28,
      ),
    );
  }
}

class _ActionIconButton extends StatelessWidget {
  const _ActionIconButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppSpacing.borderRadiusMd,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: AppSpacing.borderRadiusMd,
          ),
          child: Icon(icon, size: 16, color: color),
        ),
      ),
    );
  }
}

class _EditableTextField extends StatefulWidget {
  const _EditableTextField({required this.value, required this.onSubmitted});

  final String value;
  final ValueChanged<String> onSubmitted;

  @override
  State<_EditableTextField> createState() => _EditableTextFieldState();
}

class _EditableTextFieldState extends State<_EditableTextField> {
  late final TextEditingController _controller;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(_EditableTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_editing && oldWidget.value != widget.value) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_editing) {
      return SizedBox(
        width: 180,
        child: TextField(
          controller: _controller,
          autofocus: true,
          // Theme-based: TextField.style replaces the ambient style, so
          // the bare token would drop Cairo (same trap as adminGlassAppBar).
          style: Theme.of(context).textTheme.bodySmall,
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 6,
            ),
            border: OutlineInputBorder(borderRadius: AppSpacing.borderRadiusMd),
          ),
          onSubmitted: (v) {
            setState(() => _editing = false);
            widget.onSubmitted(v);
          },
          onTapOutside: (_) {
            setState(() => _editing = false);
            widget.onSubmitted(_controller.text);
          },
        ),
      );
    }

    return GestureDetector(
      onTap: () => setState(() => _editing = true),
      child: Container(
        width: 180,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: AppSpacing.borderRadiusMd,
          border: Border.all(color: Colors.transparent),
        ),
        child: Text(
          widget.value.isEmpty ? '-' : widget.value,
          style: AppTextStyles.bodySmall.copyWith(
            color: widget.value.isEmpty ? AppColors.textMuted : null,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

class _SortOrderSpinner extends StatelessWidget {
  const _SortOrderSpinner({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 80,
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.borderSubtle),
        borderRadius: AppSpacing.borderRadiusMd,
      ),
      child: Row(
        children: [
          InkWell(
            onTap: value > 0 ? () => onChanged(value - 1) : null,
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(AppSpacing.radiusMd),
            ),
            child: Container(
              width: 28,
              height: 32,
              alignment: Alignment.center,
              child: Icon(
                Icons.remove_rounded,
                size: 16,
                color: value > 0
                    ? AppColors.textMuted
                    : AppColors.textMuted.withValues(alpha: 0.4),
              ),
            ),
          ),
          Expanded(
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodySmall.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          InkWell(
            onTap: () => onChanged(value + 1),
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(AppSpacing.radiusMd),
            ),
            child: Container(
              width: 28,
              height: 32,
              alignment: Alignment.center,
              child: const Icon(
                Icons.add_rounded,
                size: 16,
                color: AppColors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryFormData {
  const _CategoryFormData({
    this.nameAr,
    this.nameEn,
    this.sortOrder = 0,
    this.imageBytes,
    this.fileName,
  });

  final String? nameAr;
  final String? nameEn;
  final int sortOrder;
  final Uint8List? imageBytes;
  final String? fileName;
}

class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog({this.category});

  final PlatformCategory? category;

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  late final TextEditingController _nameArController;
  late final TextEditingController _nameEnController;
  late int _sortOrder;
  Uint8List? _imageBytes;
  String? _fileName;
  String? _imageUrl;

  bool get _isEditing => widget.category != null;

  @override
  void initState() {
    super.initState();
    _nameArController = TextEditingController(
      text: widget.category?.nameAr ?? '',
    );
    _nameEnController = TextEditingController(
      text: widget.category?.nameEn ?? '',
    );
    _sortOrder = widget.category?.sortOrder ?? 0;
    _imageUrl = widget.category?.imageUrl;
  }

  @override
  void dispose() {
    _nameArController.dispose();
    _nameEnController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 85,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    setState(() {
      _imageBytes = bytes;
      _fileName = picked.name;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: AppSpacing.borderRadiusDialog,
      ),
      title: Text(_isEditing ? l10n.editCategory : l10n.addCategory),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: GestureDetector(
                  onTap: _pickImage,
                  child: Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      color: AppColors.brandSoftGray,
                      borderRadius: AppSpacing.borderRadiusXl,
                      border: Border.all(color: AppColors.borderSubtle),
                      image: _imageBytes != null
                          ? DecorationImage(
                              image: MemoryImage(_imageBytes!),
                              fit: BoxFit.cover,
                            )
                          : _imageUrl != null
                          ? DecorationImage(
                              image: NetworkImage(_imageUrl!),
                              fit: BoxFit.cover,
                            )
                          : null,
                    ),
                    child: _imageBytes == null && _imageUrl == null
                        ? Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.cloud_upload_rounded,
                                color: AppColors.textMuted,
                                size: 32,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                l10n.upload,
                                style: AppTextStyles.labelMedium.copyWith(
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          )
                        : Align(
                            alignment: AlignmentDirectional.bottomEnd,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerLowest,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.camera_alt_rounded,
                                size: 16,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _nameArController,
                textDirection: TextDirection.rtl,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context).nameInArabic,
                  hintText: AppLocalizations.of(context).categoryName,
                  border: OutlineInputBorder(
                    borderRadius: AppSpacing.borderRadiusMd,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameEnController,
                decoration: InputDecoration(
                  labelText: 'Name (English)',
                  hintText: 'Category name',
                  border: OutlineInputBorder(
                    borderRadius: AppSpacing.borderRadiusMd,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text('${l10n.sortOrder}: '),
                  const SizedBox(width: 8),
                  _SortOrderSpinner(
                    value: _sortOrder,
                    onChanged: (v) => setState(() => _sortOrder = v),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop(
              _CategoryFormData(
                nameAr: _nameArController.text.isEmpty
                    ? null
                    : _nameArController.text,
                nameEn: _nameEnController.text.isEmpty
                    ? null
                    : _nameEnController.text,
                sortOrder: _sortOrder,
                imageBytes: _imageBytes,
                fileName: _fileName,
              ),
            );
          },
          style: FilledButton.styleFrom(backgroundColor: AppColors.brandPurple),
          child: Text(_isEditing ? l10n.save : l10n.create),
        ),
      ],
    );
  }
}
