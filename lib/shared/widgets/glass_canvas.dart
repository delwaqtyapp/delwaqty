import 'package:flutter/material.dart';

import '../../core/theme/app_glass.dart';

/// Paints the tinted canvas that glass surfaces are designed against.
///
/// Put it behind a transparent [Scaffold] (`backgroundColor: Colors.transparent`)
/// and keep the app bar and nav bars transparent so the canvas shows through.
/// Glass over a flat white scaffold renders as a grey box with a hairline
/// border; that is the failure this widget exists to prevent.
class GlassCanvas extends StatelessWidget {
  const GlassCanvas({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: AppGlass.canvas(brightness),
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const AlignmentDirectional(-0.8, -0.9),
                radius: 1.2,
                colors: [
                  AppGlass.canvasGlow,
                  AppGlass.canvasGlow.withValues(alpha: 0),
                ],
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}
