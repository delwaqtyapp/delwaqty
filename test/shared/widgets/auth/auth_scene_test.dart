import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

void main() {
  test('scene pick is stable per brightness and never mixed', () {
    final d1 = AuthKit.sceneFor(Brightness.dark);
    final l1 = AuthKit.sceneFor(Brightness.light);
    for (var i = 0; i < 20; i++) {
      expect(AuthKit.sceneFor(Brightness.dark), d1);
      expect(AuthKit.sceneFor(Brightness.light), l1);
    }
    expect(AuthKit.darkScenes, contains(d1));
    expect(AuthKit.lightScenes, contains(l1));
    expect(
      AuthKit.darkScenes.toSet().intersection(AuthKit.lightScenes.toSet()),
      isEmpty,
    );
  });
}
