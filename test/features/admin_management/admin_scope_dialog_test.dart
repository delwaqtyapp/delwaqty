import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/admin_management/presentation/widgets/admin_scope_dialog.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// No caller reaches country level by saying nothing, and no human grants it
/// without seeing what they granted: the dialog has no default, and a root
/// region with 'descendants' says so in plain words before it can be confirmed.
Region _region({String? parent}) => Region(
  id: 'r1',
  code: 'R1',
  parentRegionId: parent,
  type: parent == null ? RegionType.country : RegionType.city,
  nameAr: 'مصر',
  nameEn: 'Egypt',
  createdAt: DateTime(2026),
);

Future<void> _open(
  WidgetTester tester,
  Region region,
  List<ConfirmedScope?> out,
) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async =>
              out.add(await askAdminScope(context, region: region)),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

FilledButton _confirm(WidgetTester tester) =>
    tester.widget<FilledButton>(find.byKey(const Key('adminScopeConfirm')));

void main() {
  testWidgets('nothing is selected and confirm is disabled until a choice', (
    tester,
  ) async {
    final out = <ConfirmedScope?>[];
    await _open(tester, _region(), out);
    expect(_confirm(tester).onPressed, isNull);
    expect(find.byKey(const Key('adminScopeRootWarning')), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(out, [null]);
  });

  testWidgets('root + descendants says every region and names the grant', (
    tester,
  ) async {
    final out = <ConfirmedScope?>[];
    await _open(tester, _region(), out);
    await tester.tap(find.text('This region and everything below it'));
    await tester.pumpAndSettle();
    expect(
      find.text('This admin will see every region, not just this one.'),
      findsOneWidget,
    );
    expect(find.text('Give access to every region'), findsOneWidget);
    await tester.tap(find.byKey(const Key('adminScopeConfirm')));
    await tester.pumpAndSettle();
    expect(out.single?.scope, 'descendants');
    expect(out.single?.regionId, 'r1');
  });

  testWidgets('root + self shows no every-region warning', (tester) async {
    final out = <ConfirmedScope?>[];
    await _open(tester, _region(), out);
    await tester.tap(find.text('This region only'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('adminScopeRootWarning')), findsNothing);
    expect(find.text('Give access to every region'), findsNothing);
    await tester.tap(find.byKey(const Key('adminScopeConfirm')));
    await tester.pumpAndSettle();
    expect(out.single?.scope, 'self');
    expect(out.single?.regionId, 'r1');
  });

  testWidgets('a non-root region with descendants shows no warning', (
    tester,
  ) async {
    final out = <ConfirmedScope?>[];
    await _open(tester, _region(parent: 'p'), out);
    await tester.tap(find.text('This region and everything below it'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('adminScopeRootWarning')), findsNothing);
    await tester.tap(find.byKey(const Key('adminScopeConfirm')));
    await tester.pumpAndSettle();
    expect(out.single?.scope, 'descendants');
    expect(out.single?.regionId, 'r1');
  });
}
