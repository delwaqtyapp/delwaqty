import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/utils/poll_stream.dart';

void main() {
  test('emits first at once, then only on change', () async {
    final values = [1, 1, 2, 2, 3];
    var i = 0;
    final out = <int>[];
    final sub = pollingStream<int>(
      interval: const Duration(milliseconds: 20),
      fetch: () async => values[i < values.length ? i++ : values.length - 1],
      changed: (a, b) => a != b,
    ).listen(out.add);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await sub.cancel();
    expect(out, [1, 2, 3]);
  });

  test('stops fetching after cancel', () async {
    var calls = 0;
    final sub = pollingStream<int>(
      interval: const Duration(milliseconds: 20),
      fetch: () async => ++calls,
      changed: (a, b) => a != b,
    ).listen((_) {});
    await Future<void>.delayed(const Duration(milliseconds: 90));
    await sub.cancel();
    final atCancel = calls;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(calls, atCancel);
  });

  test('errors reach the stream and polling continues', () async {
    var n = 0;
    final errors = <Object>[];
    final out = <int>[];
    final sub = pollingStream<int>(
      interval: const Duration(milliseconds: 20),
      fetch: () async {
        n++;
        if (n == 1) throw StateError('boom');
        return n;
      },
      changed: (a, b) => a != b,
    ).listen(out.add, onError: errors.add);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await sub.cancel();
    expect(errors, hasLength(1));
    expect(out, isNotEmpty);
  });
}
