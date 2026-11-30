import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/admin/support_chat/data/order_chat_api.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/widgets.dart';

/// Customer-facing copy for an order chat failure (migration 521 codes).
/// Unknown errors fall back to the app-wide mapping.
String orderChatErrorText(BuildContext context, Object e) {
  final l = AppLocalizations.of(context);
  switch (extractOrderChatCode(e)) {
    case 'ORDER_NOT_ACTIVE':
      return l.orderChatErrNotActive;
    case 'ORDER_CHAT_CLOSED':
      return l.orderChatErrClosed;
    case 'FORBIDDEN':
      return l.orderChatErrForbidden;
    case 'DELIVERY_NOT_ASSIGNED':
      return l.orderChatErrNoDriver;
    case 'ALREADY_CLOSED':
      return l.orderChatErrAlreadyClosed;
    case 'ALREADY_COMPLAINED':
      return l.orderChatErrAlreadyComplained;
    case 'INVALID_CATEGORY':
      return l.orderChatErrInvalidCategory;
    case 'INVALID_RATING':
      return l.orderChatErrInvalidRating;
    case 'NOT_RATEABLE_YET':
      return l.orderChatErrNotRateable;
    case 'NOT_FOUND':
      return l.errorNotFound;
  }
  return appErrorText(context, e);
}

/// Banner copy for a closed order chat, by server close reason.
String orderChatClosedText(AppLocalizations l, String? reason) =>
    switch (reason) {
      'merchant' => l.orderChatClosedMerchant,
      'driver' => l.orderChatClosedDriver,
      'admin' => l.orderChatClosedAdmin,
      'delivered_and_rated' => l.orderChatClosedRated,
      'auto_no_rating' => l.orderChatClosedAuto,
      'order_cancelled' => l.orderChatClosedCancelled,
      _ => l.orderChatErrClosed,
    };
