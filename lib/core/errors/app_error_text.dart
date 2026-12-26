import 'package:delwaqty/core/errors/error_handler.dart';
import 'package:delwaqty/core/errors/exceptions.dart';
import 'package:delwaqty/features/customer/wallet/wallet_flags.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The single place where an exception becomes text a person reads.
///
/// Data and domain layers are allowed to stringify the original failure -
/// `ServerException(message: e.toString())` keeps the Postgres text and the
/// PostgREST code, which is genuinely useful in a log. Nothing above the display
/// boundary may render it. `appErrorMessage` therefore never returns the raw
/// error: it classifies the failure and returns a localized sentence, so an
/// operator is told what went wrong for them ("no connection", "not allowed")
/// instead of being handed SQL.
///
/// The classifier is deliberately duck-typed rather than importing
/// `postgrest`/`dart:io`: it must compile for the Flutter-web admin target as
/// well as Android, so `dart:io` is out and the concrete transport types are
/// recognised by name.
enum AppErrorKind {
  network,
  timeout,
  unauthenticated,
  forbidden,
  notFound,
  conflict,
  server,
  location,
  unknown,
}

const Map<String, AppErrorKind> _transportNames = <String, AppErrorKind>{
  'SocketException': AppErrorKind.network,
  'HttpException': AppErrorKind.network,
  'ClientException': AppErrorKind.network,
  'HandshakeException': AppErrorKind.network,
  'TlsException': AppErrorKind.network,
  'TimeoutException': AppErrorKind.timeout,
};

AppErrorKind classifyAppError(Object? error) {
  if (error is NetworkException) return AppErrorKind.network;
  if (error is TimeoutException) return AppErrorKind.timeout;
  if (error is RateLimitException) return AppErrorKind.server;
  if (error is AuthException) {
    // Only a 401/400-style failure means "sign in again". 403 is forbidden,
    // 429 is a server-side throttle, 422 (weak password, duplicate) is not a
    // session problem.
    final status = error.statusCode;
    if (status == 403) return AppErrorKind.forbidden;
    if (status == 429) return AppErrorKind.server;
    if (status == 422) return AppErrorKind.unknown;
    return AppErrorKind.unauthenticated;
  }
  if (error is ServerException || error is CacheException) {
    return AppErrorKind.server;
  }
  if (error is UnexpectedException) return AppErrorKind.server;

  final typeName = error.runtimeType.toString();
  for (final entry in _transportNames.entries) {
    if (typeName == entry.key || typeName.endsWith('.${entry.key}')) {
      return entry.value;
    }
  }

  // PostgREST and raw Postgres both carry a machine code we can act on without
  // importing their packages.
  final code = _readStringField(error, 'code');
  if (code != null && code.isNotEmpty) {
    if (code == '42501') return AppErrorKind.forbidden;
    if (code == 'PGRST116') return AppErrorKind.notFound;
    if (code == 'PGRST301') return AppErrorKind.unauthenticated;
    // Only a unique violation is "something changed". Not-null (23502),
    // foreign-key (23503) and check (23514) failures are not a refresh problem.
    if (code == '23505') return AppErrorKind.conflict;
    if (code.startsWith('23')) return AppErrorKind.unknown;
    // PostgREST schema-cache errors (missing function / relationship / column)
    // mean the server and the app disagree: a server-side issue.
    if (code == 'PGRST202' || code == 'PGRST200' || code == 'PGRST204') {
      return AppErrorKind.server;
    }
    if (code == '57014' || code == '55P03' || code == '53300') {
      return AppErrorKind.timeout;
    }
    if (code.startsWith('PGRST') || code.startsWith('42')) {
      return AppErrorKind.server;
    }
  }

  final message = _readStringField(error, 'message') ?? error.toString();
  final lowered = message.toLowerCase();
  if (lowered.contains('failed host lookup') ||
      lowered.contains('clientexception') ||
      lowered.contains('failed to fetch') ||
      lowered.contains('network') ||
      lowered.contains('connection') ||
      lowered.contains('socket')) {
    return AppErrorKind.network;
  }
  if (lowered.contains('timeout') || lowered.contains('timed out')) {
    return AppErrorKind.timeout;
  }
  if (lowered.contains('jwt') || lowered.contains('not authenticated')) {
    return AppErrorKind.unauthenticated;
  }
  // Driver location States (DriverPositionSource) must be recognised before
  // the generic 'permission' substring below routes them to forbidden.
  if (lowered.contains('location_permission_required') ||
      lowered.contains('location_unavailable') ||
      lowered.contains('stale_location')) {
    return AppErrorKind.location;
  }
  // Storage API failures: a missing bucket or a refused mime type is a server
  // configuration problem, not a permission problem.
  if (lowered.contains('bucket not found') ||
      (lowered.contains('mime type') && lowered.contains('not supported'))) {
    return AppErrorKind.server;
  }
  if (lowered.contains('row-level security') ||
      lowered.contains('permission')) {
    return AppErrorKind.forbidden;
  }
  return AppErrorKind.unknown;
}

String? _readHintField(Object? error) {
  if (error == null) return null;
  try {
    final dynamic value = error as dynamic;
    final Object? hint = value.hint;
    return hint is String ? hint : null;
  } on NoSuchMethodError {
    return null;
  }
}

dynamic _readStringField(Object? error, String name) {
  if (error == null) return null;
  try {
    final dynamic value = error as dynamic;
    final Object? field = name == 'code' ? value.code : value.message;
    return field is String ? field : null;
  } on NoSuchMethodError {
    return null;
  }
}

/// True when [text] carries Arabic script. A database hint is written for the
/// Arabic reader only if it is actually in Arabic: a hint that arrives in
/// English (a Postgres-generated one, or a future trigger) must not be shown
/// verbatim to a person whose UI is Arabic.
bool _containsArabic(String text) => RegExp(r'[\u0600-\u06FF]').hasMatch(text);

/// Captain onboarding guards (migration 790). A duplicate phone or national ID
/// arrives as a unique violation whose HINT is the Arabic sentence the captain
/// should read, and the identity guard raises IDENTITY_DOCUMENT_REQUIRED with
/// the same shape when the offers switch is locked until the ID is approved.
/// The hint is the wording the database already ships, so for an
/// Arabic UI it wins over a generic line; any other UI language gets
/// the localized sentence instead of Arabic database text.
String? captainOnboardingErrorText(AppLocalizations l10n, Object? error) {
  final message = _readStringField(error, 'message') ?? error.toString();
  final hint = _readHintField(error)?.trim();
  final code = _readStringField(error, 'code');
  final duplicate =
      code == '23505' &&
      (message.contains('DUPLICATE_DRIVER_PHONE') ||
          message.contains('DUPLICATE_DRIVER_NATIONAL_ID'));
  final usableHint =
      (hint != null &&
          hint.isNotEmpty &&
          l10n.localeName == 'ar' &&
          _containsArabic(hint))
      ? hint
      : null;
  if (duplicate) {
    return usableHint ?? l10n.errorConflict;
  }
  if (message.contains('IDENTITY_DOCUMENT_REQUIRED')) {
    return usableHint ?? l10n.identityDocumentMissing;
  }
  if (message.contains('OFFERS_ON_HOLD')) {
    return usableHint ?? l10n.offersOnHold;
  }
  return null;
}

/// True when the offers switch was refused because the captain has to add a
/// phone number or renew a document first (791): the two things the captain can
/// act on, each with its own screen.
bool isOffersOnHoldError(Object? error) {
  final message = _readStringField(error, 'message') ?? error.toString();
  return message.contains('OFFERS_ON_HOLD');
}

/// Localized, user-safe text for [error]. Never contains the raw exception.
String appErrorMessage(AppLocalizations l10n, Object? error) {
  final delegation = _delegationErrorText(l10n, error);
  if (delegation != null) return delegation;
  final captainOnboarding = captainOnboardingErrorText(l10n, error);
  if (captainOnboarding != null) return captainOnboarding;
  final driverLifecycle = _driverLifecycleErrorText(l10n, error);
  if (driverLifecycle != null) return driverLifecycle;
  // Server machine codes that carry their own localized sentence, wherever
  // they surface (checkout, merchant completion, driver delivery, POS,
  // service bookings): COMMISSION_RATE_MISSING (595/596) and
  // IDEMPOTENCY_MISMATCH (617). Without this the merchant/driver flows,
  // which render through appErrorText, would show the generic sentence.
  final serverCode = _serverCodeErrorText(l10n, error);
  if (serverCode != null) return serverCode;
  switch (classifyAppError(error)) {
    case AppErrorKind.network:
      return l10n.noConnection;
    case AppErrorKind.timeout:
      return l10n.errorTimeout;
    case AppErrorKind.unauthenticated:
      return l10n.errorUnauthenticated;
    case AppErrorKind.forbidden:
      return l10n.errorForbidden;
    case AppErrorKind.notFound:
      return l10n.errorNotFound;
    case AppErrorKind.conflict:
      return l10n.errorConflict;
    case AppErrorKind.server:
      return l10n.errorServerIssue;
    case AppErrorKind.location:
      return l10n.locationPermissionRequired;
    case AppErrorKind.unknown:
      return l10n.somethingWentWrong;
  }
}

/// Checkout (create_order RPC) errors arrive as P0001 with a machine code and
/// an optional detail ("INSUFFICIENT_STOCK <product>", "BELOW_MIN_ORDER 100").
/// Map them to actionable localized sentences instead of the generic
/// "something went wrong" (UI review: the snackbar hid the real cause).
String checkoutErrorMessage(
  AppLocalizations l10n,
  Object? error, {
  bool walletTopUpEnabled = false,
}) {
  final raw = (_readStringField(error, 'message') ?? error.toString());
  final match = RegExp(
    r'(COMMISSION_RATE_MISSING|IDEMPOTENCY_MISMATCH|RECIPIENT_PHONE_REQUIRED|RECIPIENT_NAME_REQUIRED|INSUFFICIENT_STOCK|STOCK_RECORDS_INCOMPLETE|PRODUCT_UNAVAILABLE|PRODUCT_NOT_FOUND|MERCHANT_NOT_FOUND|EMPTY_CART|TOO_MANY_ITEMS|INVALID_QUANTITY|BELOW_MIN_ORDER|COUPON_[A-Z_]+|MISSING_DELIVERY_LOCATION|DELIVERY_OUT_OF_ZONE|MERCHANT_LOCATION_MISSING|ACCOUNT_SUSPENDED|INVALID_PAYMENT_METHOD|REQUIRED_MODIFIER_MISSING|MODIFIER_MAX_EXCEEDED|WALLET_PAYMENT_NOT_AVAILABLE|INSUFFICIENT_WALLET_BALANCE|CARD_PAYMENT_NOT_AVAILABLE)\b\s*([^\n]*)',
  ).firstMatch(raw);
  if (match == null) return appErrorMessage(l10n, error);
  final code = match.group(1)!;
  final detail = (match.group(2) ?? '').trim();
  switch (code) {
    case 'COMMISSION_RATE_MISSING':
      return l10n.checkoutCommissionRateMissing;
    case 'IDEMPOTENCY_MISMATCH':
      return l10n.checkoutIdempotencyMismatch;
    case 'INSUFFICIENT_STOCK':
      return detail.isNotEmpty
          ? l10n.checkoutOutOfStock(detail)
          : l10n.checkoutItemOutOfStock;
    case 'STOCK_RECORDS_INCOMPLETE':
      // A customer does not need to know about batch records, and should not be told about
      // them. From where he is standing the product is not available, and that is true.
      return l10n.checkoutItemOutOfStock;
    case 'PRODUCT_UNAVAILABLE':
    case 'PRODUCT_NOT_FOUND':
      return detail.isNotEmpty
          ? l10n.checkoutProductUnavailable(detail)
          : l10n.checkoutMerchantUnavailable;
    case 'MERCHANT_NOT_FOUND':
    case 'MERCHANT_LOCATION_MISSING':
      // The store has no verifiable location on the server, so it
      // cannot take delivery orders until its coordinates are set.
      return l10n.checkoutMerchantUnavailable;
    case 'EMPTY_CART':
      return l10n.checkoutEmptyCartError;
    case 'BELOW_MIN_ORDER':
      return l10n.checkoutBelowMinOrder(detail);
    case 'MISSING_DELIVERY_LOCATION':
      return l10n.checkoutMissingDeliveryLocation;
    case 'DELIVERY_OUT_OF_ZONE':
      return l10n.checkoutDeliveryOutOfZone;
    case 'ACCOUNT_SUSPENDED':
      return l10n.checkoutAccountSuspended;
    case 'RECIPIENT_PHONE_REQUIRED':
      return l10n.checkoutRecipientPhoneRequired;
    case 'RECIPIENT_NAME_REQUIRED':
      return l10n.checkoutRecipientNameRequired;
    case 'WALLET_PAYMENT_NOT_AVAILABLE':
      return l10n.checkoutWalletNotAvailable;
    case 'INSUFFICIENT_WALLET_BALANCE':
      // The server debits the wallet at create_order (migration 623), so
      // a balance that dropped after the pre-send check raises this code.
      // "Top up first" is only honest while the top-up door is open; with
      // it closed the neutral sentence names cash instead. The default
      // (false) keeps any caller without the flag on the honest sentence.
      // The checkout catch adds the Top Up action next to the top-up
      // sentence.
      return walletTopUpEnabled
          ? l10n.walletPaymentFailed
          : l10n.checkoutWalletNotAvailable;
    case 'CARD_PAYMENT_NOT_AVAILABLE':
      return l10n.checkoutCardNotAvailable;
    case 'REQUIRED_MODIFIER_MISSING':
      return l10n.checkoutRequiredModifier(detail);
    case 'MODIFIER_MAX_EXCEEDED':
      return l10n.checkoutModifierMaxExceeded(detail);
    default:
      if (code.startsWith('COUPON_')) return l10n.checkoutCouponInvalid;
      return appErrorMessage(l10n, error);
  }
}

/// Convenience wrapper for call sites that hold a [BuildContext].
String checkoutErrorText(BuildContext context, Object? error) =>
    checkoutErrorMessage(
      AppLocalizations.of(context),
      error,
      walletTopUpEnabled: ProviderScope.containerOf(
        context,
        listen: false,
      ).read(walletTopUpEnabledProvider),
    );

/// Convenience wrapper for call sites that hold a [BuildContext].
String appErrorText(BuildContext context, Object? error) =>
    appErrorMessage(AppLocalizations.of(context), error);

/// The technical text, for logs only. Never render this in the UI.
String appErrorDetail(Object? error) => error?.toString() ?? '';

/// True when the server refused a review INSERT because the reviewer is not
/// eligible (SQLSTATE 42501): a store review needs a delivered order at that
/// merchant and a service review needs a completed booking (migration 545
/// policies). Repositories wrap the PostgREST error as text, so the carried
/// code is matched as well as a raw exception.
bool isReviewNotEligibleError(Object? error) {
  if (_readStringField(error, 'code') == '42501') return true;
  final text = _readStringField(error, 'message') ?? error.toString();
  return text.contains('code: 42501');
}

/// True when the server refused an admin management call because only the owner may do it
/// (migration 534 wrappers raise 'forbidden: owner only', SQLSTATE 42501).
bool isAdminOwnerOnlyError(Object? error) {
  final message = _readStringField(error, 'message') ?? error.toString();
  return message.toLowerCase().contains('forbidden: owner only');
}

/// Text for a failed admin management action: a clear owner-only message, else the normal mapping.
String adminActionErrorMessage(AppLocalizations l10n, Object? error) {
  if (isAdminOwnerOnlyError(error)) return l10n.adminOwnerOnly;
  // 1414: a promotion with no region is refused by the create branch. The
  // person can act on that - choose a region - so it must not read as
  // "something went wrong" like an unclassified failure.
  final raw = _readStringField(error, 'message') ?? error.toString();
  if (raw.contains('REGION_REQUIRED')) return l10n.adminPromoteRegionRequired;
  return appErrorMessage(l10n, error);
}

/// Delivery-lifecycle RPCs (driver_arrive, start_trip, complete_delivery,
/// complete_delivery_no_code) reject a suspended or banned captain with the
/// machine reason driver_not_operational; give the captain a sentence instead
/// of the generic "something went wrong". start_trip also refuses the OTP
/// start at a shop whose cashier starts deliveries (1375,
/// USE_CASHIER_QR_SCAN): the captain is told to show the pickup QR.
String? _driverLifecycleErrorText(AppLocalizations l10n, Object? error) {
  final raw = (_readStringField(error, 'message') ?? error.toString())
      .toLowerCase();
  if (raw.contains('driver_not_operational')) {
    return l10n.driverNotOperational;
  }
  if (raw.contains('use_cashier_qr_scan')) {
    return l10n.pickupQrUseCashierScan;
  }
  return null;
}

/// True when start_trip refused the captain's OTP start because the shop has
/// an active cashier device (1375): the cashier scans the captain's pickup QR
/// there instead. Matched by text, like the other lifecycle reasons, so the
/// display layer needs no import of the delivery data source.
bool isUseCashierQrScanError(Object? error) {
  final message = _readStringField(error, 'message') ?? error.toString();
  return message.toUpperCase().contains('USE_CASHIER_QR_SCAN');
}

/// Server machine codes with their own localized sentence, matched by
/// message text before the generic classifier runs (see [appErrorMessage]).
String? _serverCodeErrorText(AppLocalizations l10n, Object? error) {
  final raw = (_readStringField(error, 'message') ?? error.toString());
  if (raw.contains('COMMISSION_RATE_MISSING')) {
    return l10n.checkoutCommissionRateMissing;
  }
  if (raw.contains('IDEMPOTENCY_MISMATCH')) {
    return l10n.checkoutIdempotencyMismatch;
  }
  return null;
}

/// Permission-delegation refusals (migration 554) arrive as 42501 or P0001, so
/// they are matched by their message text, before the generic mapping would
/// turn them into "not allowed" or "something went wrong".
String? _delegationErrorText(AppLocalizations l10n, Object? error) {
  final raw = (_readStringField(error, 'message') ?? error.toString())
      .toLowerCase();
  if (raw.contains('admin_create has not been granted')) {
    return l10n.permAdminCreateNotGranted;
  }
  if (raw.contains('different scope')) return l10n.permDifferentScope;
  if (raw.contains('a region is required')) return l10n.permNeedAreaFirst;
  if (raw.contains('nothing to revoke in your scope')) {
    return l10n.permNothingToRevoke;
  }
  if (raw.contains('you do not hold this permission')) return l10n.permNotHeld;
  if (raw.contains('region is outside scope')) return l10n.permAreaOutOfScope;
  if (raw.contains('not authorized for this admin')) {
    return l10n.permNotYourAdmin;
  }
  return null;
}

String adminActionErrorText(BuildContext context, Object? error) =>
    adminActionErrorMessage(AppLocalizations.of(context), error);

/// How a sign-in failure message should be shown, and whether a retry makes
/// sense for it.
enum AuthFailureKind {
  network,
  timeout,
  server,
  session,
  invalidCredentials,
  tooManyAttempts,
  forbidden,
  notFound,
  cancelled,
  other,
}

AuthFailureKind classifyAuthFailure(String? message) {
  final m = message ?? '';
  if (m == kNetworkFailureText || looksLikeRawTransportError(m)) {
    return AuthFailureKind.network;
  }
  if (m == kTimeoutFailureText ||
      m.toLowerCase().contains('timeoutexception') ||
      m.toLowerCase().contains('timed out')) {
    return AuthFailureKind.timeout;
  }
  if (m == kServerFailureText || m == kSignInUnavailableText) {
    return AuthFailureKind.server;
  }
  if (m == kSessionFailureText) return AuthFailureKind.session;
  if (m == kInvalidCredentialsText ||
      m.toLowerCase() == 'invalid login credentials') {
    return AuthFailureKind.invalidCredentials;
  }
  if (m == kTooManyAttemptsText ||
      m == kRateLimitFailureText ||
      m.startsWith(kRateLimitWaitPrefix)) {
    return AuthFailureKind.tooManyAttempts;
  }
  if (m == kForbiddenFailureText) return AuthFailureKind.forbidden;
  if (m == kNotFoundFailureText) return AuthFailureKind.notFound;
  if (m.toLowerCase().contains('sign in was cancelled')) {
    return AuthFailureKind.cancelled;
  }
  return AuthFailureKind.other;
}

/// Localized text for a message carried by `AuthState.error`. Every
/// failure becomes a short sentence in the app language; the raw
/// message is only ever matched, never shown, so a server or fallback
/// string in another language cannot reach the screen.
String authFailureText(AppLocalizations l10n, String? message) {
  switch (classifyAuthFailure(message)) {
    case AuthFailureKind.network:
      return l10n.noConnection;
    case AuthFailureKind.timeout:
      return l10n.errorTimeout;
    case AuthFailureKind.server:
      return l10n.errorServerIssue;
    case AuthFailureKind.session:
      return l10n.authSessionExpired;
    case AuthFailureKind.invalidCredentials:
      return l10n.authInvalidCredentials;
    case AuthFailureKind.tooManyAttempts:
      return l10n.authTooManyAttempts;
    case AuthFailureKind.forbidden:
      return l10n.errorForbidden;
    case AuthFailureKind.notFound:
      return l10n.errorNotFound;
    case AuthFailureKind.cancelled:
      return l10n.authSignInCancelled;
    case AuthFailureKind.other:
      return l10n.somethingWentWrong;
  }
}
