import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:record/record.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/widgets/voice_hold_button.dart';

class _Harness extends StatefulWidget {
  const _Harness({required this.log, this.rtl = false});
  final List<String> log;
  final bool rtl;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  bool recording = false;
  bool willCancel = false;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Directionality(
        textDirection: widget.rtl ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            // Same shape as the chat input: the field area swaps for the bar,
            // the mic keeps its key and parent.
            child: Row(
              children: [
                if (!recording)
                  const SizedBox(width: 40, child: Text('attach')),
                Expanded(
                  child: recording ? const Text('bar') : const Text('field'),
                ),
                VoiceHoldButton(
                  key: const ValueKey('chatVoice'),
                  recording: recording,
                  willCancel: willCancel,
                  onStart: () => setState(() {
                    recording = true;
                    widget.log.add('start');
                  }),
                  onCancelChanged: (c) => setState(() => willCancel = c),
                  onEnd: (cancelled) => setState(() {
                    recording = false;
                    willCancel = false;
                    widget.log.add(cancelled ? 'cancel' : 'send');
                  }),
                  backgroundColor: Colors.purple,
                  cancelColor: Colors.red,
                  onCancelColor: Colors.white,
                  idleColor: Colors.grey,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _hold(WidgetTester tester, {Offset drag = Offset.zero}) async {
  final g = await tester.startGesture(
    tester.getCenter(find.byKey(const ValueKey('chatVoice'))),
  );
  await tester.pump(const Duration(milliseconds: 700));
  if (drag != Offset.zero) {
    await g.moveBy(drag);
    await tester.pump();
  }
  await g.up();
  await tester.pump();
}

void main() {
  test('cancel direction follows the text direction', () {
    expect(voiceHoldCancels(dx: -80, rtl: false), isTrue);
    expect(voiceHoldCancels(dx: 80, rtl: false), isFalse);
    expect(voiceHoldCancels(dx: 80, rtl: true), isTrue);
    expect(voiceHoldCancels(dx: -80, rtl: true), isFalse);
    expect(voiceHoldCancels(dx: -60, rtl: false), isFalse);
  });

  testWidgets('releasing a hold sends even though the bar replaced the field', (
    tester,
  ) async {
    final log = <String>[];
    await tester.pumpWidget(_Harness(log: log));
    await _hold(tester);
    expect(log, ['start', 'send']);
    expect(find.text('field'), findsOneWidget);
  });

  testWidgets('RTL: dragging toward the bar cancels', (tester) async {
    final log = <String>[];
    await tester.pumpWidget(_Harness(log: log, rtl: true));
    await _hold(tester, drag: const Offset(120, 0));
    expect(log, ['start', 'cancel']);
  });

  testWidgets('RTL: dragging away from the bar still sends', (tester) async {
    final log = <String>[];
    await tester.pumpWidget(_Harness(log: log, rtl: true));
    await _hold(tester, drag: const Offset(-120, 0));
    expect(log, ['start', 'send']);
  });

  testWidgets('LTR: dragging left cancels', (tester) async {
    final log = <String>[];
    await tester.pumpWidget(_Harness(log: log));
    await _hold(tester, drag: const Offset(-120, 0));
    expect(log, ['start', 'cancel']);
  });

  // Regression: the release must decide send-vs-cancel from the drop point
  // in the event itself. Moving and releasing without an intermediate pump
  // leaves the willCancel prop stale; deciding from it would SEND a
  // recording the user dragged out to cancel.
  testWidgets('release without an intermediate pump still cancels (LTR)', (
    tester,
  ) async {
    final log = <String>[];
    await tester.pumpWidget(_Harness(log: log));
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('chatVoice'))),
    );
    await tester.pump(const Duration(milliseconds: 700));
    await g.moveBy(const Offset(-120, 0));
    await g.up();
    await tester.pump();
    expect(log, ['start', 'cancel']);
  });

  testWidgets('release without an intermediate pump still cancels (RTL)', (
    tester,
  ) async {
    final log = <String>[];
    await tester.pumpWidget(_Harness(log: log, rtl: true));
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('chatVoice'))),
    );
    await tester.pump(const Duration(milliseconds: 700));
    await g.moveBy(const Offset(120, 0));
    await g.up();
    await tester.pump();
    expect(log, ['start', 'cancel']);
  });

  // Regression (#1562): a system cancel must end the hold even when the
  // recording prop has not caught up yet (stale false before the next
  // frame). Otherwise the caller's hold token is never invalidated and the
  // late recorder start is not discarded.
  testWidgets('system cancel before the recording flag flips ends the hold', (
    tester,
  ) async {
    final log = <String>[];
    await tester.pumpWidget(_Harness(log: log));
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('chatVoice'))),
    );
    await tester.pump(const Duration(milliseconds: 700));
    // The hold started (onStart ran) but no frame rebuilt the button yet,
    // so its recording prop is still false when the system cancels.
    await g.cancel();
    await tester.pump();
    expect(log, ['start', 'cancel']);
  });

  testWidgets('cancel state uses onCancelColor for dark-mode contrast', (
    tester,
  ) async {
    final scheme = ThemeData.dark().colorScheme;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: VoiceHoldButton(
            recording: true,
            willCancel: true,
            onStart: () {},
            onCancelChanged: (_) {},
            onEnd: (_) {},
            backgroundColor: Colors.purple,
            cancelColor: scheme.error,
            onCancelColor: scheme.onError,
            idleColor: Colors.grey,
          ),
        ),
      ),
    );
    final icon = tester.widget<Icon>(find.byIcon(Icons.delete_outline_rounded));
    expect(icon.color, scheme.onError);
  });

  group('VoiceHoldToken', () {
    test(
      'current after begin, orphaned after end, revalidated by new begin',
      () {
        final token = VoiceHoldToken();
        final a = token.begin();
        expect(token.isCurrent(a), isTrue);
        token.end();
        expect(token.isCurrent(a), isFalse);
        final b = token.begin();
        expect(token.isCurrent(b), isTrue);
        expect(token.isCurrent(a), isFalse);
        token.end();
        expect(token.isCurrent(b), isFalse);
      },
    );
  });

  group('stopRecorderAndDelete', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('voice_hold_test');
    });

    tearDown(() async {
      if (tmp.existsSync()) await tmp.delete(recursive: true);
    });

    test('stops, deletes the temp file, then disposes, in order', () async {
      final recorder = _MockRecorder();
      final file = File('${tmp.path}/voice_1.m4a');
      await file.writeAsBytes(const [1, 2, 3]);
      final calls = <String>[];
      when(() => recorder.stop()).thenAnswer((_) async {
        calls.add('stop');
        return file.path;
      });
      when(() => recorder.dispose()).thenAnswer((_) async {
        calls.add('dispose');
      });
      await stopRecorderAndDelete(recorder);
      expect(calls, ['stop', 'dispose']);
      expect(file.existsSync(), isFalse);
    });

    test('still disposes when stop throws', () async {
      final recorder = _MockRecorder();
      when(() => recorder.stop()).thenThrow(StateError('gone'));
      when(() => recorder.dispose()).thenAnswer((_) async {});
      await stopRecorderAndDelete(recorder);
      verify(() => recorder.dispose()).called(1);
    });
  });
}

class _MockRecorder extends Mock implements AudioRecorder {}
