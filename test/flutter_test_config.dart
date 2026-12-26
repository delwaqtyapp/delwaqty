// Runs for every test in this tree before the suite starts.
//
// The guard here is about one hole: a golden regenerated on a machine whose clock is not UTC.
// Committed goldens come from the UTC render - golden-regenerate.yml pins TZ=UTC on its
// `flutter test --update-goldens` line - and ci.yml runs the suite under TZ=UTC too. Anything
// regenerated locally in another zone writes the local-time variant straight into the tree, and it
// then fails in CI for ever, for a reason no change caused: a frame that fails for a timezone reason
// is indistinguishable from a frame that fails for a real one, and the hours go into looking for a
// change that is not there.
//
// Measured 2026-12-26 on af583d0d by running every golden test twice, TZ=UTC and TZ=Africa/Cairo:
// two committed frames depend on the wall clock, both in
// test/features/provider/merchant/remittance_extension_golden_test.dart ("extension section, captain
// page, driver actor" and "extension section, shop wallet, merchant actor"). They pass under UTC and
// fail under Cairo, which is exactly the shape this guard refuses to let anyone commit.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  if (autoUpdateGoldenFiles) {
    final tz = Platform.environment['TZ'];
    if (tz != 'UTC') {
      throw StateError(
        'Refusing to regenerate goldens with TZ=${tz ?? '<unset>'}: committed goldens come from the '
        'UTC render, and a golden regenerated in ${tz ?? 'the local zone'} writes a variant that '
        'fails in CI for ever for a reason no change caused. Re-run with TZ=UTC, e.g.\n'
        '  TZ=UTC flutter test --update-goldens <path>',
      );
    }
  }
  await testMain();
}
