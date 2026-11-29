import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' show TestWidgetsFlutterBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  rotationTests();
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

void rotationTests() {
  test(
    'every launch picks a different scene than the last, per theme',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      AuthKit.init(prefs, random: Random(1));
      var lastD = AuthKit.sceneFor(Brightness.dark);
      var lastL = AuthKit.sceneFor(Brightness.light);
      final seenD = <String>{lastD};
      final seenL = <String>{lastL};
      final r = Random(42);
      for (var i = 0; i < 60; i++) {
        AuthKit.debugRotate(r);
        final d = AuthKit.sceneFor(Brightness.dark);
        final l = AuthKit.sceneFor(Brightness.light);
        expect(d, isNot(lastD));
        expect(l, isNot(lastL));
        lastD = d;
        lastL = l;
        seenD.add(d);
        seenL.add(l);
      }
      expect(seenD.length, AuthKit.darkScenes.length);
      expect(seenL.length, AuthKit.lightScenes.length);
      // the last pick is stored, so a new process also avoids it
      expect(
        prefs.getInt('auth_scene_last_dark'),
        AuthKit.darkScenes.indexOf(lastD),
      );
    },
  );
}
