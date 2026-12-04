import 'dart:async';

/// Polls [fetch] every [interval] and emits the first result immediately,
/// then only results for which [changed] says the value differs from the last
/// emitted one. Fetches never overlap. A failed fetch is added as a stream
/// error and polling continues. The timer stops when the listener cancels.
Stream<T> pollingStream<T>({
  required Duration interval,
  required Future<T> Function() fetch,
  required bool Function(T previous, T next) changed,
}) {
  late final StreamController<T> controller;
  Timer? timer;
  var busy = false;
  var hasLast = false;
  late T last;

  Future<void> tick() async {
    if (busy || controller.isClosed) return;
    busy = true;
    try {
      final next = await fetch();
      if (controller.isClosed) return;
      if (!hasLast || changed(last, next)) {
        hasLast = true;
        last = next;
        controller.add(next);
      }
    } catch (e, st) {
      if (!controller.isClosed) controller.addError(e, st);
    } finally {
      busy = false;
    }
  }

  controller = StreamController<T>(
    onListen: () {
      unawaited(tick());
      timer = Timer.periodic(interval, (_) => unawaited(tick()));
    },
    onCancel: () {
      timer?.cancel();
      timer = null;
    },
  );
  return controller.stream;
}
