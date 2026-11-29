import 'package:flutter/material.dart';

/// The two delivery genies (transparent art, no background or box).
enum GenieKind { scooter, box }

/// Draws a delivery genie inside a fixed square slot, so swapping it in for
/// an icon of the same size never moves anything around it.
class GenieArt extends StatelessWidget {
  const GenieArt({super.key, required this.kind, required this.size});

  final GenieKind kind;
  final double size;

  static String pathOf(GenieKind kind) => switch (kind) {
    GenieKind.scooter => 'assets/egypt/delwaqty_genie_scooter.webp',
    GenieKind.box => 'assets/egypt/delwaqty_genie_box.webp',
  };

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: Image.asset(
          pathOf(kind),
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}
