import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';

/// Distance, in logical pixels, a hold must travel toward the recording bar
/// before releasing discards the recording.
const double kVoiceCancelDistance = 70;

/// True when a hold that moved [dx] from where it started is far enough
/// toward the recording bar to cancel. The bar sits on the start side of the
/// mic (to its left in LTR, to its right in RTL), so the cancel direction
/// follows the text direction instead of being a fixed "left".
bool voiceHoldCancels({
  required double dx,
  required bool rtl,
  double distance = kVoiceCancelDistance,
}) {
  final towardBar = rtl ? dx : -dx;
  return towardBar > distance;
}

/// Hands out a token when a hold starts and invalidates it when the hold
/// ends. Starting the recorder awaits permission and the temp directory, so
/// the hold can be over (or stolen by the permission dialog) before the
/// recorder is actually running; a start whose token is no longer current
/// must be discarded instead of left recording unattended.
class VoiceHoldToken {
  int _generation = 0;

  /// The hold started; the returned token identifies this hold.
  int begin() => ++_generation;

  /// The hold ended (released or cancelled); every older token is orphaned.
  void end() => _generation++;

  /// True while the hold that produced [token] is still the active one.
  bool isCurrent(int token) => token == _generation;
}

/// Stops [recorder], deletes the temp file it wrote (if any) and disposes
/// the recorder, in that order. Widget dispose() cannot await, so callers
/// run this unawaited; the ordering still holds inside the future.
Future<void> stopRecorderAndDelete(AudioRecorder recorder) async {
  String? path;
  try {
    path = await recorder.stop();
  } catch (_) {
    path = null;
  }
  if (path != null) {
    try {
      final file = File(path);
      if (file.existsSync()) await file.delete();
    } catch (_) {}
  }
  try {
    await recorder.dispose();
  } catch (_) {}
}

/// Press-and-hold mic. The caller must keep this widget (same [key], same
/// parent) in the tree while recording: replacing it disposes the gesture
/// mid-hold and the release is never delivered.
class VoiceHoldButton extends StatefulWidget {
  const VoiceHoldButton({
    super.key,
    required this.recording,
    required this.willCancel,
    required this.onStart,
    required this.onCancelChanged,
    required this.onEnd,
    required this.backgroundColor,
    required this.cancelColor,
    required this.onCancelColor,
    required this.idleColor,
  });

  final bool recording;
  final bool willCancel;
  final VoidCallback onStart;
  final ValueChanged<bool> onCancelChanged;

  /// Called on release or when the system cancels the gesture. `cancelled`
  /// is true when the hold ended past the cancel distance. The release case
  /// is computed from the drop point in the event itself, not from
  /// [willCancel]: a drag without an intervening frame would otherwise send
  /// a recording the user meant to discard.
  final void Function(bool cancelled) onEnd;
  final Color backgroundColor;
  final Color cancelColor;

  /// Icon color on [cancelColor]; `Colors.white` on the dark scheme's error
  /// color fails contrast, so the caller passes `colorScheme.onError`.
  final Color onCancelColor;
  final Color idleColor;

  @override
  State<VoiceHoldButton> createState() => _VoiceHoldButtonState();
}

class _VoiceHoldButtonState extends State<VoiceHoldButton> {
  /// Where the hold started; the release drag distance is computed from it
  /// because LongPressEndDetails has no localOffsetFromOrigin.
  Offset? _pressOrigin;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return GestureDetector(
      onLongPressStart: (details) {
        _pressOrigin = details.globalPosition;
        HapticFeedback.mediumImpact();
        widget.onStart();
      },
      onLongPressMoveUpdate: (details) {
        if (!widget.recording) return;
        final cancel = voiceHoldCancels(
          dx: details.localOffsetFromOrigin.dx,
          rtl: rtl,
        );
        if (cancel != widget.willCancel) {
          HapticFeedback.lightImpact();
          widget.onCancelChanged(cancel);
        }
      },
      onLongPressEnd: (details) {
        final origin = _pressOrigin;
        final dx = origin == null ? 0.0 : details.globalPosition.dx - origin.dx;
        widget.onEnd(voiceHoldCancels(dx: dx, rtl: rtl));
      },
      // End on EVERY system cancel, not only when the recording prop has
      // caught up: the prop is stale until the next frame, and the caller's
      // hold token must be invalidated so the late start is discarded.
      onLongPressCancel: () => widget.onEnd(true),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: widget.recording
              ? (widget.willCancel
                    ? widget.cancelColor
                    : widget.backgroundColor)
              : widget.idleColor,
        ),
        child: Icon(
          widget.recording
              ? (widget.willCancel
                    ? Icons.delete_outline_rounded
                    : Icons.mic_rounded)
              : Icons.mic_none_rounded,
          color: widget.recording
              ? (widget.willCancel ? widget.onCancelColor : Colors.white)
              : cs.onSurfaceVariant,
        ),
      ),
    );
  }
}
