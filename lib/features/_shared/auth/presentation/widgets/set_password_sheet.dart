import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import 'package:delwaqty/features/_shared/auth/data/saved_session_service.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Offers a Google/Facebook-created account to add a password. Needs the
/// phone's own lock right before it is set (fresh proof it is the owner),
/// then ends the account's OTHER sessions. Returns true when a password was
/// set. Skippable ("Later").
Future<bool> showSetPasswordSheet(BuildContext context, WidgetRef ref) async {
  final l10n = AppLocalizations.of(context);
  final password = TextEditingController();
  final confirm = TextEditingController();
  final key = GlobalKey<FormState>();
  var busy = false;
  String? error;
  final done = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          20 + MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: Form(
          key: key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.setPasswordPromptTitle,
                style: Theme.of(ctx).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(l10n.setPasswordPromptMessage),
              const SizedBox(height: 14),
              TextFormField(
                controller: password,
                obscureText: true,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: l10n.password),
                validator: (v) =>
                    (v == null || v.length < 8) ? l10n.passwordTooShort : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: confirm,
                obscureText: true,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: l10n.confirmPassword),
                validator: (v) {
                  if ((v ?? '').isEmpty) return l10n.fieldRequired;
                  return v != password.text ? l10n.passwordsDoNotMatch : null;
                },
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: busy ? null : () => Navigator.pop(ctx, false),
                      child: Text(l10n.setPasswordLater),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: busy
                          ? null
                          : () async {
                              if (!key.currentState!.validate()) return;
                              setState(() => busy = true);
                              try {
                                final ok = await LocalAuthentication()
                                    .authenticate(
                                      localizedReason: l10n.deviceLockReason,
                                    );
                                if (!ok) {
                                  setState(() {
                                    busy = false;
                                    error = l10n.deviceLockFailed;
                                  });
                                  return;
                                }
                                await ref
                                    .read(savedSessionServiceProvider)
                                    .setPassword(password.text);
                                if (ctx.mounted) Navigator.pop(ctx, true);
                              } catch (_) {
                                setState(() {
                                  busy = false;
                                  error = l10n.somethingWentWrong;
                                });
                              }
                            },
                      child: Text(l10n.setPasswordNow),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  password.dispose();
  confirm.dispose();
  return done ?? false;
}
