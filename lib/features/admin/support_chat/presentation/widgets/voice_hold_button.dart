import 'package:flutter/material.dart';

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

/// Press-and-hold mic. The caller must keep this widget (same [key], same
/// parent) in the tree while recording: replacing it disposes the gesture
/// mid-hold and the release is never delivered.
class VoiceHoldButton extends StatelessWidget {
  const VoiceHoldButton({
    super.key,
    required this.recording,
    required this.willCancel,
    required this.onStart,
    required this.onCancelChanged,
    required this.onEnd,
    required this.backgroundColor,
    required this.cancelColor,
    required this.idleColor,
  });

  final bool recording;
  final bool willCancel;
  final VoidCallback onStart;
  final ValueChanged<bool> onCancelChanged;

  /// Called on release or when the system cancels the gesture. `cancelled`
  /// is true when the hold ended past the cancel distance.
  final void Function(bool cancelled) onEnd;
  final Color backgroundColor;
  final Color cancelColor;
  final Color idleColor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return GestureDetector(
      onLongPressStart: (_) => onStart(),
      onLongPressMoveUpdate: (details) {
        if (!recording) return;
        final cancel = voiceHoldCancels(
          dx: details.localOffsetFromOrigin.dx,
          rtl: rtl,
        );
        if (cancel != willCancel) onCancelChanged(cancel);
      },
      onLongPressEnd: (_) => onEnd(willCancel),
      onLongPressCancel: () {
        if (recording) onEnd(true);
      },
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: recording
              ? (willCancel ? cancelColor : backgroundColor)
              : idleColor,
        ),
        child: Icon(
          recording
              ? (willCancel ? Icons.delete_outline_rounded : Icons.mic_rounded)
              : Icons.mic_none_rounded,
          color: recording ? Colors.white : cs.onSurfaceVariant,
        ),
      ),
    );
  }
}
