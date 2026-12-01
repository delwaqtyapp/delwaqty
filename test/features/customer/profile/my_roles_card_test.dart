import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/roles/my_roles.dart';
import 'package:delwaqty/features/customer/profile/presentation/widgets/my_roles_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../helpers/golden_harness.dart';

Widget _app({
  required MyRolesFetcher fetch,
  Locale locale = const Locale('en'),
  bool dark = false,
  double scale = 1,
  String? account = 'sara@example.com',
}) {
  ThemeData cairo(ThemeData b) =>
      b.copyWith(textTheme: b.textTheme.apply(fontFamily: 'Cairo'));
  return ProviderScope(
    overrides: [myRolesFetcherProvider.overrideWithValue(fetch)],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: cairo(AppTheme.lightTheme(fontFamily: 'Cairo')),
      darkTheme: cairo(AppTheme.darkTheme(fontFamily: 'Cairo')),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: RepaintBoundary(
            key: const ValueKey('capture'),
            child: Material(
              child: SizedBox(
                width: 320,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: MyRolesCard(account: account),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700],
      materialIcons: true,
    );
  });

  group('MyRoles.fromJson fails closed', () {
    test('null, wrong types and missing primary give none', () {
      for (final j in [
        null,
        'x',
        1,
        <String, Object?>{},
        {'primary': 5},
        {'primary': ''},
      ]) {
        expect(MyRoles.fromJson(j).hasExtra, isFalse, reason: '$j');
        expect(MyRoles.fromJson(j).primary, isNull, reason: '$j');
      }
    });
    test('drops the primary, duplicates, empties and non-strings', () {
      final r = MyRoles.fromJson({
        'primary': 'customer',
        'extra': ['merchant', 'customer', 'merchant', '', 3, 'driver'],
        'active': 'merchant',
      });
      expect(r.primary, 'customer');
      expect(r.extra, ['merchant', 'driver']);
      expect(r.hasExtra, isTrue);
    });
    test('no extras means nothing to show', () {
      expect(
        MyRoles.fromJson({'primary': 'customer', 'extra': []}).hasExtra,
        isFalse,
      );
      expect(MyRoles.fromJson({'primary': 'customer'}).hasExtra, isFalse);
    });
  });

  group('MyRolesCard visibility', () {
    Future<void> hidden(WidgetTester t, MyRolesFetcher f) async {
      await t.pumpWidget(_app(fetch: f));
      await t.pump();
      await t.pump();
      expect(find.byType(ListTile), findsNothing);
      expect(find.text('Your accounts'), findsNothing);
    }

    testWidgets('hidden while loading', (t) async {
      await t.pumpWidget(
        _app(fetch: () => Future<Object?>.delayed(const Duration(seconds: 30))),
      );
      await t.pump();
      expect(find.text('Your accounts'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 31));
    });
    testWidgets('hidden on an RPC error', (t) async {
      await hidden(t, () async => throw Exception('boom'));
    });
    testWidgets('hidden for a guest (null answer)', (t) async {
      await hidden(t, () async => null);
    });
    testWidgets('hidden with no extra role (flag off, or no grant)', (t) async {
      await hidden(
        t,
        () async => {'primary': 'customer', 'extra': [], 'active': null},
      );
    });
    testWidgets('hidden on a malformed answer', (t) async {
      await hidden(t, () async => 'nonsense');
    });
  });

  testWidgets('shows roles, account and the plain instruction', (t) async {
    await t.pumpWidget(
      _app(
        fetch: () async => {
          'primary': 'customer',
          'extra': ['merchant', 'driver'],
          'active': null,
        },
      ),
    );
    await t.pump();
    await t.pump();
    expect(find.text('Your accounts'), findsOneWidget);
    expect(
      find.textContaining('sign in with the same account'),
      findsOneWidget,
    );
    expect(find.text('sara@example.com'), findsOneWidget);
    expect(find.text('Customer'), findsOneWidget);
    expect(find.text('Merchant'), findsOneWidget);
    expect(find.text('Driver'), findsOneWidget);
    expect(find.text('This is your main account'), findsOneWidget);
    expect(
      find.text(
        'Open the DelwaQty Providers app. Your store dashboard is there.',
      ),
      findsOneWidget,
    );
    expect(find.text('Open the DelwaQty Delivery app'), findsOneWidget);
    // No button that does nothing: the tiles are plain information.
    for (final tile in t.widgetList<ListTile>(find.byType(ListTile))) {
      expect(tile.onTap, isNull);
    }
    expect(find.byType(ElevatedButton), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    expect(t.takeException(), isNull);
  });

  for (final acct in <String?>[null, '', '   ']) {
    testWidgets('no account value hides the sign-in row ($acct)', (t) async {
      await t.pumpWidget(
        _app(
          account: acct,
          fetch: () async => {
            'primary': 'customer',
            'extra': ['driver'],
          },
        ),
      );
      await t.pump();
      await t.pump();
      expect(find.text('Your accounts'), findsOneWidget);
      expect(find.text('Sign in with:'), findsNothing);
      expect(find.text('Open the DelwaQty Delivery app'), findsOneWidget);
    });
  }

  testWidgets('a phone-only account shows the phone', (t) async {
    await t.pumpWidget(
      _app(
        account: '+201001234567',
        fetch: () async => {
          'primary': 'customer',
          'extra': ['driver'],
        },
      ),
    );
    await t.pump();
    await t.pump();
    expect(find.text('Sign in with:'), findsOneWidget);
    expect(find.text('+201001234567'), findsOneWidget);
  });

  group('accountLoginLabel (what the card shows)', () {
    User u({
      String email = 'x@y.com',
      String? phone,
      String? username,
      String? contactPhone,
    }) => User(
      id: 'u1',
      email: email,
      phone: phone,
      username: username,
      contactPhone: contactPhone,
      createdAt: DateTime(2026),
    );

    test('email + phone account shows the email', () {
      expect(
        accountLoginLabel(u(email: 'sara@example.com', phone: '+201001234567')),
        'sara@example.com',
      );
    });
    test('a username wins over email and phone', () {
      expect(
        accountLoginLabel(
          u(username: 'sara', email: 'sara@example.com', phone: '+2010'),
        ),
        'sara',
      );
    });
    test('phone-only account (technical email) shows the phone', () {
      expect(
        accountLoginLabel(
          u(email: 'phone_201001234567@delwaqty.app', phone: '+201001234567'),
        ),
        '+201001234567',
      );
    });
    test('technical email only: row hidden', () {
      expect(
        accountLoginLabel(u(email: 'phone_201001234567@DelwaQty.app')),
        isNull,
      );
    });
    test('contactPhone is never shown', () {
      expect(
        accountLoginLabel(
          u(
            email: 'phone_201001234567@delwaqty.app',
            contactPhone: '+201119998888',
          ),
        ),
        isNull,
      );
      expect(
        accountLoginLabel(
          u(email: 'sara@example.com', contactPhone: '+201119998888'),
        ),
        'sara@example.com',
      );
    });
  });

  final variants = <String, ({Locale locale, bool dark})>{
    'en_light': (locale: const Locale('en'), dark: false),
    'en_dark': (locale: const Locale('en'), dark: true),
    'ar_light': (locale: const Locale('ar'), dark: false),
    'ar_dark': (locale: const Locale('ar'), dark: true),
  };
  for (final scale in const [1.0, 2.0]) {
    for (final e in variants.entries) {
      testWidgets('render ${e.key} x$scale', (t) async {
        setGoldenViewport(t, size: const Size(640, 1800), devicePixelRatio: 2);
        await t.pumpWidget(
          _app(
            locale: e.value.locale,
            dark: e.value.dark,
            scale: scale,
            fetch: () async => {
              'primary': 'customer',
              'extra': ['merchant', 'driver'],
              'active': null,
            },
          ),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        expect(t.takeException(), isNull);
        // No overflow, no clipping: the card stays inside the 320dp column.
        final card = t.getRect(find.byType(MyRolesCard));
        expect(card.width, lessThanOrEqualTo(320));
        expect(card.left, greaterThanOrEqualTo(0));
        final boundary = t.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('capture')),
        );
        await t.runAsync(() async {
          final img = await boundary.toImage(pixelRatio: 2);
          final d = await img.toByteData(format: ui.ImageByteFormat.png);
          Directory('test/_shots').createSync(recursive: true);
          File('test/_shots/roles_${e.key}_x${scale.toInt()}.png')
              .writeAsBytesSync(d!.buffer.asUint8List());
        });
      });
    }
  }
}
