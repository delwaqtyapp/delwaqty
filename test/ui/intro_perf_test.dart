import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/shared/widgets/delwa_intro_cinematic.dart';

void main() {
  test('aura layer: 30 particles, painter cost stays small', () {
    const size = Size(228, 198);
    final paths = buildIntroSmokePaths(size);
    final particles = IntroParticle.generate(IntroTimeline.particleCount);
    expect(particles.length, 30);
    final sw = Stopwatch()..start();
    var frames = 0;
    for (var i = 0; i < 560; i++) {
      final rec = ui.PictureRecorder();
      IntroAuraPainter(
        s: i / 100,
        smokePaths: paths,
        particles: particles,
        reducedMotion: false,
      ).paint(Canvas(rec), size);
      rec.endRecording().dispose();
      frames++;
    }
    sw.stop();
    final avgMs = sw.elapsedMicroseconds / frames / 1000;
    // ignore: avoid_print
    print('intro aura paint avg ${avgMs.toStringAsFixed(3)} ms/frame');
    expect(avgMs, lessThan(4.0));
  });

  test('reduced motion paints the settled frame without exceptions', () {
    const size = Size(228, 198);
    final rec = ui.PictureRecorder();
    IntroAuraPainter(
      s: 4.6,
      smokePaths: buildIntroSmokePaths(size),
      particles: IntroParticle.generate(30),
      reducedMotion: true,
    ).paint(Canvas(rec), size);
    rec.endRecording().dispose();
  });
}
