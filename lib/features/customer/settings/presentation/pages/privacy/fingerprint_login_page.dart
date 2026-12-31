import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/data/datasources/local/biometric_auth_store.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_service.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/confirm_dialog.dart';

class FingerprintLoginPage extends ConsumerStatefulWidget {
  const FingerprintLoginPage({super.key});

  @override
  ConsumerState<FingerprintLoginPage> createState() =>
      _FingerprintLoginPageState();
}

class _FingerprintLoginPageState extends ConsumerState<FingerprintLoginPage> {
  final LocalAuthentication _localAuth = LocalAuthentication();
  bool _available = false;
  bool _enabled = false;
  bool _busy = false;
  String? _loginIdentifier;
  String? _userId;
  List<SavedLoginAccount> _accounts = [];

  /// Saved accounts other than the signed-in one (that one has the switch).
  List<SavedLoginAccount> get _others =>
      _accounts.where((a) => a.userId != _userId).toList();

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final user = ref
        .read(authStateProvider)
        .whenOrNull(authenticated: (u) => u);
    if (user != null && mounted) {
      setState(() {
        _userId = user.id;
        _loginIdentifier = biometricLoginIdentifier(
          phone: user.phone,
          username: user.username,
          email: user.email,
        );
      });
    }
    await _load();
  }

  /// The switch is on when this phone holds a fingerprint-locked saved
  /// session for the signed-in account. No password is ever stored.
  Future<void> _load() async {
    try {
      final store = ref.read(savedSessionStoreProvider);
      final available = await store.available();
      final accounts = await store.accounts();
      final id = _userId;
      final on = id != null && await store.isSaved(id);
      if (mounted) {
        setState(() {
          _available = available;
          _enabled = on;
          _accounts = accounts;
        });
      }
    } catch (_) {}
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showTrackedSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

  /// Phone fingerprint or screen lock: whatever the owner set up.
  Future<bool> _confirmOwner(String reason) async {
    try {
      return await _localAuth.authenticate(localizedReason: reason);
    } catch (_) {
      return false;
    }
  }

  Future<void> _toggle(bool value) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final userId = _userId;
    if (userId == null || userId.isEmpty) return;
    setState(() => _busy = true);
    try {
      final store = ref.read(savedSessionStoreProvider);
      final svc = ref.read(savedSessionServiceProvider);
      if (value) {
        if (!_available) {
          _toast(l10n.biometricNotAvailable);
          return;
        }
        final token = svc.currentRefreshToken;
        final label = _loginIdentifier;
        if (token == null || label == null || label.isEmpty) {
          _toast(l10n.somethingWentWrong);
          return;
        }
        final ok = await store.save(
          userId: userId,
          label: label,
          refreshToken: token,
          promptMessage: l10n.biometricReason,
          name: svc.currentName,
          google: svc.currentIsGoogle,
        );
        _toast(
          ok
              ? l10n.savedAccountStaysSignedIn
              : l10n.fingerprintSavedAccountsOff,
        );
      } else {
        if (!await _confirmOwner(l10n.deviceLockReason)) {
          _toast(l10n.deviceLockFailed);
          return;
        }
        await store.remove(userId);
        _toast(l10n.fingerprintDisabled);
      }
      await _load();
    } catch (_) {
      _toast(l10n.somethingWentWrong);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmRemove(SavedLoginAccount account) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await ConfirmDialog.show(
      context,
      title: l10n.delete,
      message: l10n.removeSavedAccountConfirm(account.label),
      confirmLabel: l10n.delete,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    await _removeAccount(account);
  }

  /// Same order as the sign-in screen: the saved token is revoked on the
  /// server first (queued when offline), then the phone copy is deleted.
  Future<void> _removeAccount(SavedLoginAccount account) async {
    final l10n = AppLocalizations.of(context);
    final store = ref.read(savedSessionStoreProvider);
    var pending = false;
    var notRevoked = account.needsSignIn;
    if (!account.needsSignIn) {
      final res = await store.unlock(
        account.userId,
        promptMessage: l10n.biometricReason,
      );
      if (!mounted) return;
      if (res.status == UnlockStatus.canceled) return;
      final token = res.refreshToken;
      if (res.status == UnlockStatus.ok && token != null) {
        final revoked = await ref
            .read(savedSessionServiceProvider)
            .revokeRemote(token);
        if (!revoked) {
          await store.addPendingRevoke(account.userId, token);
          pending = true;
        }
      } else {
        notRevoked = true;
      }
    }
    try {
      await store.remove(account.userId);
    } catch (_) {
      _toast(l10n.somethingWentWrong);
      return;
    }
    _toast(
      notRevoked
          ? l10n.accountRemovedNotRevoked
          : pending
          ? l10n.accountRemovedPendingRevoke
          : l10n.accountRemoved,
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = context.colorScheme;
    final titleScale = MediaQuery.textScalerOf(context)
        .scale(1)
        .clamp(1.0, 3.0)
        .toDouble();

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: MediaQuery.sizeOf(context).width < 360
            ? kToolbarHeight * titleScale + 36
            : null,
        title: Text(
          l10n.fingerprintLogin,
          maxLines: 3,
          softWrap: true,
          overflow: TextOverflow.visible,
          style: context.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        leading: IconButton(
          tooltip: l10n.back,
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  AppColors.brandPurpleDeep,
                  AppColors.brandPurple,
                  AppColors.brandViolet,
                ],
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.fingerprint_rounded,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.fingerprintLogin,
                        style: context.textTheme.titleMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (_loginIdentifier != null &&
                          _loginIdentifier!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          _loginIdentifier!,
                          style: context.textTheme.bodySmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _buildSection(context, l10n.security, [
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 6,
              ),
              // Large text: the icon gives its width to the title so words
              // never break mid-word.
              secondary: MediaQuery.textScalerOf(context).scale(1) > 1.3
                  ? null
                  : Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: cs.primary.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.fingerprint_rounded,
                        color: cs.primary,
                        size: 20,
                      ),
                    ),
              title: Text(
                l10n.fingerprintLogin,
                style: context.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                l10n.fingerprintLoginDescription,
                style: context.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              value: _enabled,
              onChanged: _busy ? null : _toggle,
            ),
          ]),
          if (_others.isNotEmpty) ...[
            const SizedBox(height: 20),
            _buildSection(context, l10n.savedAccounts, [
              for (var i = 0; i < _others.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 66,
                    endIndent: 16,
                    color: cs.outlineVariant.withValues(alpha: 0.35),
                  ),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  leading: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      _others[i].label.isNotEmpty
                          ? _others[i].label[0].toUpperCase()
                          : '?',
                      style: context.textTheme.titleSmall?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  title: Text(
                    _others[i].label,
                    style: context.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  trailing: IconButton(
                    tooltip: l10n.delete,
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: AppColors.errorLight,
                    ),
                    onPressed: () => _confirmRemove(_others[i]),
                  ),
                ),
              ],
            ]),
          ],
        ],
      ),
    );
  }

  Widget _buildSection(
    BuildContext context,
    String title,
    List<Widget> children,
  ) {
    final cs = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, bottom: 10),
          child: Row(
            children: [
              Container(
                width: 4,
                height: 16,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.brandPurple, AppColors.brandViolet],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                title,
                style: context.textTheme.titleSmall?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        Material(
          color: cs.surfaceContainerLowest,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
          ),
          child: Column(children: children),
        ),
      ],
    );
  }
}
