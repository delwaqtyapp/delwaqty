import 'package:delwaqty/core/extensions/context_extensions.dart'
    show ContextExtensions, TrackedSnackBar;
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/core/utils/avatar_initial.dart';
import 'package:delwaqty/core/utils/identity_document_url.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_page_header.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/shared/widgets/confirm_dialog.dart';

class AdminVerificationsWebPage extends StatefulWidget {
  const AdminVerificationsWebPage({super.key});

  @override
  State<AdminVerificationsWebPage> createState() =>
      _AdminVerificationsWebPageState();
}

class _AdminVerificationsWebPageState extends State<AdminVerificationsWebPage> {
  final _client = Supabase.instance.client;
  List<Map<String, dynamic>> _requests = [];
  bool _loading = true;
  String? _error;
  String? _processingId;

  @override
  void initState() {
    super.initState();
    _loadRequests();
  }

  Future<void> _loadRequests() async {
    try {
      final response = await _client
          .from('users')
          .select()
          .eq('verification_status', 'pending')
          .order('created_at', ascending: false);
      if (mounted) {
        setState(() {
          _requests = List<Map<String, dynamic>>.from(response);
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = appErrorText(context, e);
        });
      }
    }
  }

  // 611: the RPC rejects a second decision, so a row that was decided
  // elsewhere since the list loaded is dropped instead of erroring.
  bool _alreadyDecided(String userId) {
    for (final r in _requests) {
      if (r['id'] == userId) {
        final s = r['verification_status'];
        return s != 'pending' && s != 'rejected';
      }
    }
    return false;
  }

  Future<void> _approve(String userId) async {
    final l10n = AppLocalizations.of(context);
    if (_alreadyDecided(userId)) {
      setState(() => _requests.removeWhere((r) => r['id'] == userId));
      return;
    }
    final confirmed = await ConfirmDialog.show(
      context,
      title: l10n.adminVerifications,
      message: l10n.confirmApproveVerification,
      confirmLabel: l10n.approve,
    );
    if (!confirmed || !mounted) return;
    setState(() => _processingId = userId);
    try {
      await _client.rpc(
        'decide_user_verification',
        params: {'p_user_id': userId, 'p_decision': 'approve'},
      );
      if (!mounted) return;
      setState(() => _requests.removeWhere((r) => r['id'] == userId));
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(
          content: Text(l10n.userApproved),
          backgroundColor: AppColors.successLight,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(
              appErrorText(context, e),
              // The error fill is a pale tone in dark mode, so the label takes the ink the
              // scheme pairs with it rather than the default white. SnackBar has no
              // foregroundColor, so the colour goes on the content it colours.
              style: TextStyle(color: Theme.of(context).colorScheme.onError),
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _processingId = null);
    }
  }

  Future<String?> _promptRejectReason(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.adminVerifications),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: l10n.rejectionReason,
            hintText: l10n.rejectionReasonHint,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: Text(l10n.reject),
          ),
        ],
      ),
    );
    if (reason == null || reason.isEmpty) return null;
    return reason;
  }

  Future<void> _reject(String userId) async {
    final l10n = AppLocalizations.of(context);
    if (_alreadyDecided(userId)) {
      setState(() => _requests.removeWhere((r) => r['id'] == userId));
      return;
    }
    final reason = await _promptRejectReason(context);
    if (reason == null || !mounted) return;
    setState(() => _processingId = userId);
    try {
      await _client.rpc(
        'decide_user_verification',
        params: {
          'p_user_id': userId,
          'p_decision': 'reject',
          'p_reason': reason,
        },
      );
      if (!mounted) return;
      setState(() => _requests.removeWhere((r) => r['id'] == userId));
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(
          content: Text(l10n.userRejected),
          backgroundColor: AppColors.warningLight,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(
              appErrorText(context, e),
              // The error fill is a pale tone in dark mode, so the label takes the ink the
              // scheme pairs with it rather than the default white. SnackBar has no
              // foregroundColor, so the colour goes on the content it colours.
              style: TextStyle(color: Theme.of(context).colorScheme.onError),
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _processingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final padding = MediaQuery.sizeOf(context).width < 600 ? 16.0 : 32.0;
    return Padding(
      padding: EdgeInsets.all(padding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AdminPageHeader(
            title: l10n.adminVerifications,
            subtitle: l10n.adminVerificationsSubtitle,
            actions: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.warningLight.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _loading ? '' : l10n.adminPendingCount(_requests.length),
                  style: const TextStyle(
                    color: AppColors.warningLight,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Expanded(
            child: _loading
                ? const AdminLoadingState()
                : _error != null
                ? AdminErrorState(message: _error!, onRetry: _loadRequests)
                : _requests.isEmpty
                ? AdminEmptyState(
                    message: l10n.adminVerificationsEmpty,
                    art: GenieKind.verifyPending,
                  )
                : _buildList(l10n),
          ),
        ],
      ),
    );
  }

  Widget _buildList(AppLocalizations l10n) {
    return ListView.builder(
      itemCount: _requests.length,
      itemBuilder: (context, index) {
        final request = _requests[index];
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _VerificationCard(
            request: request,
            isProcessing: _processingId == request['id'],
            onApprove: () => _approve(request['id']),
            onReject: () => _reject(request['id']),
          ),
        );
      },
    );
  }
}

// One document dialog at a time across the page: a double tap must not stack
// two dialogs.
bool _webDocumentDialogOpen = false;

class _VerificationCard extends StatelessWidget {
  const _VerificationCard({
    required this.request,
    required this.isProcessing,
    required this.onApprove,
    required this.onReject,
  });

  final Map<String, dynamic> request;
  final bool isProcessing;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final name = request['full_name'] ?? 'Unknown';
    final email = request['email'] ?? '';
    final role = request['role'] ?? request['user_type'] ?? 'unknown';
    final idCardUrl = request['id_card_url'];
    final profilePhotoUrl = request['profile_photo_url'];

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
          ),
        ],
      ),
      // Stacked layout: the identity block keeps the full width and the
      // action buttons sit on their own line below, so the card never
      // overflows horizontally at narrow widths.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Provider profile photos are identity-documents paths now
              // (S8): resolve before showing, and fall back to the name
              // initial while loading or on any error (#1076).
              CircleAvatar(
                radius: 28,
                backgroundColor: AppColors.brandPurple.withValues(alpha: 0.1),
                child: _RequestAvatarImage(
                  storedValue: profilePhotoUrl as String?,
                  name: name as String,
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      email,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _roleColor(role).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _roleLabel(
                              AppLocalizations.of(context),
                              role.toString(),
                            ),
                            style: TextStyle(
                              color: _roleColor(role),
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (idCardUrl != null)
                          GestureDetector(
                            onTap: () => _showDocument(context, idCardUrl),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF007AFF)
                                    .withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'VIEW ID',
                                style: TextStyle(
                                  color: Color(0xFF007AFF),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: isProcessing
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OutlinedButton(
                        onPressed: onReject,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.errorLight,
                          side: const BorderSide(color: Color(0xFFC62828)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(l10n.reject),
                      ),
                      const SizedBox(width: 12),
                      FilledButton(
                        onPressed: onApprove,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.successLight,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(l10n.approve),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  // Localized role chip: never show raw backend codes in Arabic.
  String _roleLabel(AppLocalizations l10n, String role) => switch (role) {
    'customer' => l10n.customer,
    'merchant' => l10n.merchant,
    'driver' || 'delivery' => l10n.driver,
    'provider' => l10n.providerAdminLabel,
    _ => role,
  };

  Color _roleColor(String role) => switch (role) {
    'merchant' => const Color(0xFF8B5CF6),
    'driver' => const Color(0xFFFF9500),
    'provider' => const Color(0xFF34C759),
    'delivery' => const Color(0xFFFF9500),
    _ => const Color(0xFF4A90D9),
  };

  Future<void> _showDocument(BuildContext context, String url) async {
    if (_webDocumentDialogOpen) return;
    _webDocumentDialogOpen = true;
    try {
      // Legacy rows hold a public URL; new rows hold an identity-documents
      // storage path that must be signed on demand (S8).
      final resolved = await resolveIdentityDocumentUrl(
        Supabase.instance.client,
        url,
      );
      if (!context.mounted) return;
      await showDialog(
        context: context,
        builder: (context) => Dialog(
          child: InteractiveViewer(
            maxScale: 5,
            child: Image.network(
              resolved,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Padding(
                padding: EdgeInsets.all(24),
                child: Icon(Icons.broken_image_outlined, size: 48),
              ),
            ),
          ),
        ),
      );
    } catch (e) {
      if (context.mounted) {
        context.showAppSnackBar(appErrorText(context, e), isError: true);
      }
    } finally {
      _webDocumentDialogOpen = false;
    }
  }
}

/// The request card avatar: resolves the stored value (legacy public URL or
/// identity-documents path) through the cached resolver and shows the name
/// initial while loading or on error.
class _RequestAvatarImage extends StatelessWidget {
  const _RequestAvatarImage({required this.storedValue, required this.name});

  final String? storedValue;
  final String name;

  @override
  Widget build(BuildContext context) {
    const initialStyle = TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w700,
      color: AppColors.brandPurple,
    );
    final stored = storedValue;
    if (stored == null || stored.isEmpty) {
      return Text(safeInitial(name), style: initialStyle);
    }
    return ClipOval(
      child: FutureBuilder<String>(
        future: cachedIdentityDocumentUrl(Supabase.instance.client, stored),
        builder: (context, snapshot) {
          final resolved = snapshot.data;
          if (resolved == null) {
            return Center(child: Text(safeInitial(name), style: initialStyle));
          }
          return Image.network(
            resolved,
            width: 56,
            height: 56,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) =>
                Center(child: Text(safeInitial(name), style: initialStyle)),
          );
        },
      ),
    );
  }
}
