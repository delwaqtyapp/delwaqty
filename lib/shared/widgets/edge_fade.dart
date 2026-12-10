/// A horizontal row that runs off the edge, told the truth.
///
/// A row that continues past the edge with nothing at the edge reads as a row
/// that ended: the last item on screen looks like the last item, and the rest is
/// content the merchant never learns is there. [EdgeFade] fades whichever edge
/// still has content and changes nothing else.
///
/// It is inert when the row fits. With no overflow there is no shader and no
/// extra painting, so a row that already fits is what it was. That is what makes
/// it safe to put on every horizontal scroller rather than on a list of the ones
/// somebody remembered.
///
/// It changes no layout. The fade is a paint effect over the child's own box, so
/// padding, gaps, heights and hit areas are exactly what they were, and the fade
/// only ever reveals the surface already behind the row.
///
/// It wraps a scrollable it did not build: overflow is read from the scroll
/// metrics the scrollable reports, not from a controller, so an existing
/// [SingleChildScrollView] or [ListView] needs no other change.
library;

import 'package:flutter/material.dart';

class EdgeFade extends StatefulWidget {
  const EdgeFade({super.key, required this.child, this.extent = 24});

  /// The subtree holding one horizontal scrollable.
  final Widget child;

  /// How far the fade reaches in from an edge that still has content.
  final double extent;

  @override
  State<EdgeFade> createState() => _EdgeFadeState();
}

class _EdgeFadeState extends State<EdgeFade> {
  bool _hasStart = false;
  bool _hasEnd = false;
  bool _scheduled = false;

  /// Metrics arrive during layout, where a rebuild is not allowed, so the fade
  /// appears on the frame after the one that measured the row.
  void _read(ScrollMetrics metrics) {
    if (metrics.axis != Axis.horizontal) return;
    final bool hasStart = metrics.extentBefore > 0.5;
    final bool hasEnd = metrics.extentAfter > 0.5;
    if (hasStart == _hasStart && hasEnd == _hasEnd) return;
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      if (hasStart == _hasStart && hasEnd == _hasEnd) return;
      setState(() {
        _hasStart = hasStart;
        _hasEnd = hasEnd;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget listening = NotificationListener<ScrollMetricsNotification>(
      onNotification: (ScrollMetricsNotification n) {
        _read(n.metrics);
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (ScrollNotification n) {
          _read(n.metrics);
          return false;
        },
        child: widget.child,
      ),
    );
    if (!_hasStart && !_hasEnd) return listening;
    final bool rtl = Directionality.of(context) == TextDirection.rtl;
    final bool fadeLeft = rtl ? _hasEnd : _hasStart;
    final bool fadeRight = rtl ? _hasStart : _hasEnd;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (Rect rect) => _shader(rect, fadeLeft, fadeRight),
      child: listening,
    );
  }

  Shader _shader(Rect rect, bool fadeLeft, bool fadeRight) {
    const Color clear = Color(0x00000000);
    const Color solid = Color(0xFF000000);
    final double fade = rect.width <= 0
        ? 0
        : (widget.extent / rect.width).clamp(0.0, 0.49);
    return LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [
        fadeLeft ? clear : solid,
        solid,
        solid,
        fadeRight ? clear : solid,
      ],
      stops: [0, fade, 1 - fade, 1],
    ).createShader(rect);
  }
}
