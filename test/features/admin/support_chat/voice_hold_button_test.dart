import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
}
