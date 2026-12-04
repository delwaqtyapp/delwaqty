import 'package:delwaqty/domain/entities/app_notification.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/notifications/notification_localizer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() async {
    await (FontLoader(
      'Cairo',
    )..addFont(rootBundle.load('assets/fonts/Cairo-400.ttf'))).load();
  });

  AppNotification notification(String title, String body) =>
      AppNotification(
        id: 'n-${title.hashCode}',
        title: title,
        body: body,
        type: NotificationType.order,
        createdAt: DateTime(2026),
      );

  testWidgets(
    'R4-02: stored English order-status notifications render in Arabic',
    (tester) async {
      // The exact stored wordings: migration 495 ("is confirmed") and the
      // live rows Round 4 read ("was confirmed").
      final notifications = [
        notification(
          'Your order was confirmed ✅',
          'The store confirmed your order and will start preparing it',
        ),
        notification(
          'Your order is being prepared 👨‍🍳',
          'The store is preparing your order now',
        ),
        notification(
          'Your order is ready 📦',
          'Your order is ready and waiting for delivery',
        ),
        notification(
          'Your order is on the way 🛵',
          'The courier is on the way to you with your order',
        ),
        notification(
          'Your order was delivered 🎉',
          'Your order has arrived. Enjoy!',
        ),
        notification(
          'Your order was cancelled ❌',
          'Sorry, the order was cancelled',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  for (final n in notifications) ...[
                    Text(NotificationLocalizer.title(context, n)),
                    Text(NotificationLocalizer.body(context, n)),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تم تأكيد الطلب'), findsOneWidget);
      expect(
        find.text('تم تأكيد طلبك وبدأ المطعم بتحضيره.'),
        findsOneWidget,
      );
      expect(find.text('جاري التحضير'), findsOneWidget);
      expect(
        find.text('المتجر يجهّز طلبك الآن'),
        findsOneWidget,
      );
      expect(find.text('جاهز'), findsOneWidget);
      expect(
        find.text('طلبك جاهز وبانتظار التوصيل'),
        findsOneWidget,
      );
      expect(find.text('في الطريق'), findsOneWidget);
      expect(
        find.text('الكابتن في الطريق إليك بطلبك'),
        findsOneWidget,
      );
      expect(find.text('تم التوصيل'), findsOneWidget);
      expect(
        find.text('طلبك وصل، بالهنا والشفا'),
        findsOneWidget,
      );
      expect(find.text('تم إلغاء الطلب'), findsOneWidget);
      expect(
        find.text('عذرًا، تم إلغاء الطلب'),
        findsOneWidget,
      );

      // Nothing English survives for these six statuses.
      expect(find.textContaining('Your order'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'R4-02: unknown notification text still passes through unchanged',
    (tester) async {
      final n = notification(
        'Something completely new',
        'An unmatched body stays as stored',
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  Text(NotificationLocalizer.title(context, n)),
                  Text(NotificationLocalizer.body(context, n)),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Something completely new'), findsOneWidget);
      expect(find.text('An unmatched body stays as stored'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
