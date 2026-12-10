import 'package:flutter/material.dart';

/// Fades the edge of a horizontal scroller while there is more content past
/// that edge.
///
/// A row that runs off the screen otherwise ends in a sliced half-word: at
/// 360dp with Arabic at device density the first chip in the home category row
/// is cut flush at the frame edge and reads "الم…", which looks like a broken
/// label rather than a row that continues. The fade is the row saying there is
/// more.
///
/// The fade is measured from the scroll metrics, not assumed. An edge with
/// nothing beyond it is drawn at full strength, so a row that fits its screen
/// is pixel-identical to the same row without this widget, and a row at rest
/// fades only on the side that continues.
class HorizontalEdgeFade extends StatefulWidget {
  const HorizontalEdgeFade({super.key, required this.child, this.width = 28});

  /// The horizontal scroller to fade the edges of.
  final Widget child;

  /// How far the fade reaches in from each edge, in logical pixels.
  final double width;

  @override
  State<HorizontalEdgeFade> createState() => _HorizontalEdgeFadeState();
}

class _HorizontalEdgeFadeState extends State<HorizontalEdgeFade> {
  bool _moreAtStart = false;
  bool _moreAtEnd = false;

  bool _update(ScrollMetrics metrics) {
    final start = metrics.extentBefore > 0.5;
    final end = metrics.extentAfter > 0.5;
    if (start == _moreAtStart && end == _moreAtEnd) return false;
    setState(() {
      _moreAtStart = start;
      _moreAtEnd = end;
    });
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final textDirection = Directionality.of(context);
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) => _update(notification.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) => _update(notification.metrics),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final extent = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 0.0;
            final stop = extent <= 0
                ? 0.0
                : (widget.width / extent).clamp(0.0, 0.5);
            return ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => LinearGradient(
                begin: AlignmentDirectional.centerStart,
                end: AlignmentDirectional.centerEnd,
                colors: [
                  Color(_moreAtStart ? 0x00FFFFFF : 0xFFFFFFFF),
                  const Color(0xFFFFFFFF),
                  const Color(0xFFFFFFFF),
                  Color(_moreAtEnd ? 0x00FFFFFF : 0xFFFFFFFF),
                ],
                stops: [0, stop, 1 - stop, 1],
              ).createShader(rect, textDirection: textDirection),
              child: widget.child,
            );
          },
        ),
      ),
    );
  }
}
