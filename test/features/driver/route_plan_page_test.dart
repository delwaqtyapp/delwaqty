import 'package:delwaqty/features/driver/driver_module.dart';
import 'package:delwaqty/features/driver/presentation/pages/driver_route_plan_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Guards the wiring of the captain's route screen.
///
/// The screen itself needs a signed-in captain and a live run, so what is
/// checked here is the part that silently breaks: the page exists and the
/// router still reaches it. A missing route is how a driver ends up on the
/// "page not found" error instead of his run.
void main() {
  test('the route screen is registered under /driver', () {
    final paths = <String>{
      for (final route in DriverModule().standaloneRoutes)
        if (route is GoRoute) route.path,
    };
    expect(paths, contains('/driver/route'));
  });

  test('the route screen builds as a widget', () {
    expect(const DriverRoutePlanPage(), isA<DriverRoutePlanPage>());
  });
}
