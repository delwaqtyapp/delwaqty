import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/data/datasources/local/biometric_auth_store.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';

import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/domain/enums/verification_status.dart';
import 'package:delwaqty/features/customer/settings/presentation/pages/privacy/data_privacy_page.dart';
import 'package:delwaqty/features/customer/settings/presentation/pages/privacy_security_page.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/pages/client_support_page.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/chat_providers.dart';
import 'package:delwaqty/features/_shared/suggestions/presentation/pages/my_suggestions_page.dart';

final _u = User(id: 'u1', email: 'c@example.com', fullName: 'Test', username: 'test', phone: '01000000000', verificationStatus: VerificationStatus.approved, createdAt: DateTime(2024));
class _N extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(user: _u);
}


void main() {
  setUpAll(() async {
    final l = FontLoader('Cairo');
    for (final w in [300, 400, 500, 600, 700, 800, 900]) {
      l.addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/Cairo-$w.ttf').readAsBytesSync(),
          ),
        ),
      );
    }
    await l.load();
    final m = FontLoader('MaterialIcons')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File(
              '/tmp/w/fl/bin/cache/dart-sdk/bin/resources/devtools/assets/fonts/MaterialIcons-Regular.otf',
            ).readAsBytesSync(),
          ),
        ),
      );
    await m.load();
    for (final fam in [
      'Ahem',
      'Roboto',
      '.SF UI Display',
      '.AppleSystemUIFont',
    ]) {
      final r = FontLoader(fam)
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File('assets/fonts/Cairo-600.ttf').readAsBytesSync(),
            ),
          ),
        );
      await r.load();
    }
  });
  final pages = <String, Widget>{
    'data': const DataPrivacyPage(),
    'privsec': const PrivacySecurityPage(),
    'support': const ClientSupportPage(),
  };
  for (final lang in ['ar', 'en']) {
    for (final e in pages.entries) {
      testWidgets('${e.key} $lang', (t) async {
        t.view.physicalSize = const Size(720, 1400);
        t.view.devicePixelRatio = 2;
        final key = GlobalKey();
        await t.pumpWidget(RepaintBoundary(key: key, child: ProviderScope(
          overrides: [
            authStateProvider.overrideWith(_N.new),
            customerMyRoomsProvider.overrideWith((ref) async => []),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme(arabicFirstText: false),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale(lang),
            home: e.value,
          ),
        )));
        await t.runAsync(() async { await Future<void>.delayed(const Duration(milliseconds: 600)); });
        await t.pump(const Duration(milliseconds: 800));
        await t.runAsync(() async {
          final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 1);
          final d = await img.toByteData(format: ui.ImageByteFormat.png);
          File('/tmp/w/shots/vd_${e.key}_$lang.png').writeAsBytesSync(d!.buffer.asUint8List());
        });
      });
    }
  }
}
