import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/register_page.dart';
import 'package:delwaqty/features/_shared/auth/presentation/widgets/confirmation_address_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The address the customer has to check on the "check your email" dialog.
///
/// A long address does not fit the dialog at text scale 2 on a 320dp phone: at
/// 14sp the sentence gets 224dp and the local part of [longAddress] alone needs
/// 378dp. So the paragraph breaks inside the address, and these tests hold the
/// one thing a person can still read as their own address: that the break lands
/// between the address's parts, after a dot, an @ or a dash, wherever the
/// renderer has a choice. It has no choice inside a part wider than the line -
/// the local part alone is wider than the dialog - and nothing here claims
/// otherwise. The address is read off the line boxes of the paragraph that is
/// actually painted, not off a semantics label: a label once passed while the
/// address on screen read `@example.comsara.ali`.
const shortAddress = 'a@b.co';
const longAddress = 'elsayed.mohamed.abdulrahman@example-company.com';

/// Characters the fix may insert to steer line breaking and direction. They are
/// invisible, so they never change what the address says; they are dropped
/// before anything here is compared.
const invisibles = {'\u200B', '\u2066', '\u2067', '\u2068', '\u2069'};

String _clean(String text) {
  var out = text;
  for (final c in invisibles) {
    out = out.replaceAll(c, '');
  }
  return out;
}

Future<void> _openConfirmationDialog(WidgetTester tester, String email) async {
  tester.view.physicalSize = const Size(320, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authMethodsProvider.overrideWith(
          (ref) async => const AuthMethods(email: true),
        ),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ar'),
        theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2.0)),
          child: child!,
        ),
        home: const RegisterPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();

  ProviderScope.containerOf(tester.element(find.byType(RegisterPage)))
      .read(authStateProvider.notifier)
      .state = AuthState.emailConfirmationRequired(
    email: email,
  );
  await tester.pumpAndSettle();
}

RenderParagraph _dialogParagraph(WidgetTester tester) {
  final finder = find.byWidgetPredicate(
    (w) => w is RichText && _clean(w.text.toPlainText()).contains('@'),
  );
  expect(finder, findsOneWidget);
  return tester.renderObject<RenderParagraph>(finder);
}

/// The address as it is painted, one entry per rendered line, in reading order.
List<String> _addressLines(RenderParagraph paragraph, String email) {
  final plain = paragraph.text.toPlainText();

  // Plain index -> index in the text with the invisible characters removed.
  final cleanIndex = <int, int>{};
  final cleanBuffer = StringBuffer();
  for (var i = 0; i < plain.length; i++) {
    if (invisibles.contains(plain[i])) continue;
    cleanIndex[i] = cleanBuffer.length;
    cleanBuffer.write(plain[i]);
  }
  final clean = cleanBuffer.toString();
  final start = clean.indexOf(email);
  expect(
    start,
    isNonNegative,
    reason: 'the dialog must show the address as it was given: $email',
  );
  final end = start + email.length;

  // Which characters share a line, read off the caret geometry of the painted
  // paragraph. Grouping is by baseline, with half a line of tolerance so a
  // Latin word and an Arabic one on the same line stay together.
  final byLine = <double, List<int>>{};
  for (var i = 0; i < plain.length; i++) {
    final dy = paragraph
        .getOffsetForCaret(TextPosition(offset: i), Rect.zero)
        .dy;
    final line = byLine.keys.firstWhere(
      (k) => (k - dy).abs() < 20,
      orElse: () {
        byLine[dy] = <int>[];
        return dy;
      },
    );
    byLine[line]!.add(i);
  }
  final lines = byLine.keys.toList()..sort();

  final chunks = <String>[];
  for (final line in lines) {
    final buffer = StringBuffer();
    for (final i in byLine[line]!) {
      final c = cleanIndex[i];
      if (c == null || c < start || c >= end) continue;
      buffer.write(clean[c]);
    }
    if (buffer.isNotEmpty) chunks.add(buffer.toString());
  }
  return chunks;
}

const separators = {'@', '.', '-'};

/// A break between [at] - 1 and [at] is allowed when it lands on one of the
/// address's own separators, and only then. Breaking inside "elsayed" is what
/// made the address read as a wrong address.
bool _mayBreakAt(String email, int at) =>
    at <= 0 ||
    at >= email.length ||
    separators.contains(email[at - 1]) ||
    separators.contains(email[at]);

/// The faces the app ships. Loaded here rather than through the shared render
/// harness so this test stands on its own on master.
Future<void> _loadCairo() async {
  final loader = FontLoader('Cairo');
  for (final weight in const ['400', '500', '600', '700', '800', '900']) {
    loader.addFont(rootBundle.load('assets/fonts/Cairo-$weight.ttf'));
  }
  await loader.load();
}

/// A width taken in a family that was never loaded is a width taken in a
/// fallback face, and it looks like a real number. This fails when the theme's
/// Cairo is not the font these tests measured.
void _expectCairoLoaded() {
  double widthOf(String? family) => (TextPainter(
    text: TextSpan(
      text: longAddress,
      style: TextStyle(fontFamily: family, fontSize: 14),
    ),
    textDirection: TextDirection.ltr,
    textScaler: const TextScaler.linear(2.0),
  )..layout()).width;

  expect(
    widthOf('Cairo'),
    isNot(closeTo(widthOf(null), 0.5)),
    reason: 'Cairo is not loaded, so every width here belongs to a fallback',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadCairo();
    _expectCairoLoaded();
  });

  testWidgets('a long address breaks only between its parts', (tester) async {
    await _openConfirmationDialog(tester, longAddress);

    final chunks = _addressLines(_dialogParagraph(tester), longAddress);

    expect(
      chunks.join(),
      longAddress,
      reason: 'the address is shown whole and in order, split across lines',
    );
    expect(
      chunks.length,
      greaterThan(1),
      reason: 'this address does not fit one line at 320dp and scale 2',
    );

    var at = 0;
    for (var i = 0; i < chunks.length; i++) {
      final chunk = chunks[i];
      final startsAt = at;
      final endsAt = at + chunk.length - 1;
      if (i > 0) {
        expect(
          _mayBreakAt(longAddress, startsAt),
          isTrue,
          reason:
              'line $i starts with "$chunk", which cuts the word before it: '
              '"${longAddress.substring(startsAt - 1, endsAt + 1)}"',
        );
      }
      if (i < chunks.length - 1) {
        expect(
          _mayBreakAt(longAddress, endsAt + 1),
          isTrue,
          reason:
              'line $i ends with "$chunk", which cuts the word after it: '
              '"${longAddress.substring(startsAt, endsAt + 2)}"',
        );
      }
      at += chunk.length;
    }
  });

  // The address is isolated with isolateLtr(always: true). Without that flag the
  // first rune decides, and three of these five are not runes its default test
  // looks for - they are addresses the form accepts.
  for (final prefix in ['_', '+', '-', '0', 'a']) {
    testWidgets('an address beginning with "$prefix" is isolated and reads LTR', (
      tester,
    ) async {
      final address = '${prefix}elsayed@example.com';
      await _openConfirmationDialog(tester, address);
      final paragraph = _dialogParagraph(tester);
      final plain = paragraph.text.toPlainText();

      final lri = plain.indexOf('\u2066');
      expect(
        lri,
        isNonNegative,
        reason: '$address reached the renderer without an isolate',
      );
      expect(
        plain
            .substring(lri)
            .replaceAll(RegExp('[\u200B\u2066\u2069]'), '')
            .startsWith(address),
        isTrue,
        reason: 'the isolate must wrap the whole address',
      );

      // The local part sits to the left of the domain. Reading order and visual
      // order agree when the address is its own run, and they do not when it is
      // left as a bare Latin run inside an Arabic paragraph.
      final start = _clean(plain).indexOf(address);
      expect(start, isNonNegative);
      var visible = -1;
      final byLine = <double, List<double>>{};
      for (var i = 0; i < plain.length; i++) {
        if (invisibles.contains(plain[i])) continue;
        visible++;
        if (visible < start || visible >= start + address.length) continue;
        final caret = paragraph.getOffsetForCaret(
          TextPosition(offset: i),
          Rect.zero,
        );
        byLine
            .putIfAbsent(caret.dy.roundToDouble(), () => <double>[])
            .add(caret.dx);
      }
      expect(byLine, isNotEmpty);
      for (final line in byLine.values) {
        for (var i = 1; i < line.length; i++) {
          expect(
            line[i],
            greaterThanOrEqualTo(line[i - 1]),
            reason:
                'inside a line the address must read left to right: $address',
          );
        }
      }
    });
  }

  testWidgets('an address that is not in the sentence leaves it alone', (
    tester,
  ) async {
    const sentence = 'تم إرسال الرابط.';
    final span = confirmationAddressSpan(sentence: sentence, address: 'a@b.co');

    expect(span.toPlainText(), sentence);
    expect(span.children, isNull);
  });

  testWidgets('the address ends its own line, off the sentence full stop', (
    tester,
  ) async {
    await _openConfirmationDialog(tester, longAddress);
    final clean = _clean(_dialogParagraph(tester).text.toPlainText());
    final at = clean.indexOf(longAddress);

    expect(at, isNonNegative);
    expect(clean[at - 1], '\n', reason: 'the address starts a line of its own');
    // In a right-to-left paragraph the full stop that follows the address is
    // painted to its left, where it reads as a domain that starts with a dot.
    expect(
      clean[at + longAddress.length],
      '\n',
      reason: 'the full stop belongs to the sentence, not to the address',
    );
  });

  testWidgets('a screen reader hears the sentence, not the layout', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _openConfirmationDialog(tester, longAddress);

    final labelled = find.byWidgetPredicate(
      (w) => w is Text && w.semanticsLabel != null,
    );
    expect(labelled, findsOneWidget);
    final label = tester.getSemantics(labelled).label;

    expect(label, contains(longAddress));
    expect(
      label.contains('\u200B') || label.contains('\n'),
      isFalse,
      reason: 'the announced text carries no break hints and no line breaks',
    );
    handle.dispose();
  });

  testWidgets('a short address stays on one line', (tester) async {
    await _openConfirmationDialog(tester, shortAddress);

    final chunks = _addressLines(_dialogParagraph(tester), shortAddress);

    expect(chunks, [shortAddress]);
  });
}
