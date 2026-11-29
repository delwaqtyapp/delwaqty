import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pushed page pops first', () {
    expect(
      adminBackAction(canPop: true, path: '/admin/orders'),
      AdminBackAction.pop,
    );
  });

  test('a section with no stack goes to the dashboard, not out of the app', () {
    expect(
      adminBackAction(canPop: false, path: '/admin/orders'),
      AdminBackAction.goDashboard,
    );
  });

  test('only the dashboard asks before exiting', () {
    expect(
      adminBackAction(canPop: false, path: '/admin'),
      AdminBackAction.confirmExit,
    );
  });
}
