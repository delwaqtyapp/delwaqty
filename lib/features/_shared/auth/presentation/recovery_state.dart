import 'package:flutter_riverpod/legacy.dart';

/// True from the moment a password-recovery link signs a temporary session in
/// until the member sets a new password (or cancels). While it is true the
/// router keeps the member on the set-new-password screen instead of letting
/// the recovery session open the app.
final passwordRecoveryPendingProvider = StateProvider<bool>((_) => false);

const String resetPasswordRoute = '/reset-password';

/// Router guard shared by every flavor. Returns the location to redirect to,
/// or null when the current location is already right.
String? recoveryRedirect({required bool pending, required String location}) {
  if (!pending) return null;
  return location == resetPasswordRoute ? null : resetPasswordRoute;
}
