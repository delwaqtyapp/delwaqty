import 'package:flutter/material.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The input-row bar shown while a voice message is being recorded: a
/// slide-to-cancel hint, the red dot with the elapsed time, and a small
/// animated wave. The hint and the arrow follow the text direction (the mic
/// sits at the start edge, so in RTL the cancel drag goes right).
///
/// At large text scales (textScaler > 1.3, e.g. 320dp with scale 2) the
/// arrow, the wave and the red dot are dropped and the timer shrinks so the
/// hint keeps enough room to read in the real (narrower) input row.
class VoiceRecordingBar extends StatelessWidget {
  const VoiceRecordingBar({
    super.key,
    required this.elapsed,
    required this.willCancel,
  });

  final Duration elapsed;
  final bool willCancel;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final compact = MediaQuery.textScalerOf(context).scale(1.0) > 1.3;
    final secs = elapsed.inSeconds;
    final label = '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
    final tint = willCancel ? cs.error : cs.onSurfaceVariant;
    return Row(
      children: [
        if (!compact)
          Icon(
            rtl
                ? Icons.keyboard_arrow_right_rounded
                : Icons.keyboard_arrow_left_rounded,
            size: 18,
            color: tint,
          ),
        Expanded(
          child: Text(
            rtl ? l10n.chatSwipeToCancelRtl : l10n.chatSwipeToCancel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: tint),
          ),
        ),
        if (!compact) ...[
          Container(
            width: 9,
            height: 9,
            decoration: const BoxDecoration(
              color: Colors.red,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 4),
        ],
        Text(
          label,
          style: TextStyle(
            fontSize: compact ? 12 : 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (!compact) ...[const SizedBox(width: 8), const _RecordingWave()],
      ],
    );
  }
}

class _RecordingWave extends StatefulWidget {
  const _RecordingWave();

  @override
  State<_RecordingWave> createState() => _RecordingWaveState();
}

class _RecordingWaveState extends State<_RecordingWave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const base = [4.0, 8, 12, 7, 14, 9, 5, 11, 6, 13, 8, 4];
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < base.length; i++)
            Container(
              width: 2.5,
              height: base[i] * (0.7 + 0.5 * _c.value),
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.brandVioletForeground
                    : AppColors.chatBrandPurple,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
    );
  }
}
