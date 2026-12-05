import 'package:delwaqty/features/driver/domain/route/route_tile_config.dart';
import 'package:flutter_test/flutter_test.dart';

/// The map provider lives in one object so a switch is one line. These pin the
/// two things a switch gets wrong: the key never lands in the URL of a
/// provider that needs none, and it does land when one does.
void main() {
  test('the OpenStreetMap config needs no key and keeps its template', () {
    const config = RouteTileConfig.openStreetMap;
    expect(config.needsKey, isFalse);
    expect(config.resolvedUrlTemplate, config.urlTemplate);
    expect(config.attribution, contains('OpenStreetMap'));
    expect(config.userAgent, contains('DelwaqtyDriver'));
  });

  test('a keyed provider gets the key appended once', () {
    const config = RouteTileConfig(
      urlTemplate: 'https://tiles.example.com/{z}/{x}/{y}.png',
      attribution: '© Example',
      userAgent: 'DelwaqtyDriver/1.0 (com.delwaqty.driver)',
      packageName: 'com.delwaqty.driver',
      apiKey: 'abc123',
    );
    expect(config.resolvedUrlTemplate, endsWith('?key=abc123'));
  });

  test('a keyed provider with a query string gets an ampersand', () {
    const config = RouteTileConfig(
      urlTemplate: 'https://tiles.example.com/{z}/{x}/{y}.png?style=light',
      attribution: '© Example',
      userAgent: 'DelwaqtyDriver/1.0 (com.delwaqty.driver)',
      packageName: 'com.delwaqty.driver',
      apiKey: 'abc123',
    );
    expect(config.resolvedUrlTemplate, endsWith('&key=abc123'));
  });
}
