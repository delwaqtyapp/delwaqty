import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/admin/member_management/data/member_config_save.dart';

/// A save is bound to the member it was started for. These tests render
/// member A, then try to write while the screen shows member B (or with a
/// scope confirmed for another region), and assert that nothing was written.
class _Recorder {
  final calls = <(String, Map<String, dynamic>)>[];
  Future<dynamic> call(String fn, Map<String, dynamic> params) async {
    calls.add((fn, params));
    return null;
  }
}

MemberConfigSnapshot _snapshotFor(
  String memberId, {
  String role = 'village_admin',
  String? regionId = 'r-a',
  Iterable<String> permissions = const ['ORDER_VIEW'],
}) => MemberConfigSnapshot(
  memberId: memberId,
  role: role,
  regionId: regionId,
  permissions: permissions,
);

void main() {
  test(
    'renders member A, screen now shows member B: nothing is written',
    () async {
      final rec = _Recorder();
      final outcome = await saveMemberConfiguration(
        rpc: rec.call,
        snapshot: _snapshotFor('member-A'),
        shownMemberId: 'member-B',
        confirmedRegionId: 'r-a',
        confirmedScope: 'self',
      );
      expect(outcome, MemberConfigSaveOutcome.refusedMemberChanged);
      expect(rec.calls, isEmpty);
    },
  );

  test('no member shown at all: nothing is written', () async {
    final rec = _Recorder();
    final outcome = await saveMemberConfiguration(
      rpc: rec.call,
      snapshot: _snapshotFor('member-A'),
      shownMemberId: null,
      confirmedRegionId: 'r-a',
      confirmedScope: 'self',
    );
    expect(outcome, MemberConfigSaveOutcome.refusedMemberChanged);
    expect(rec.calls, isEmpty);
  });

  test(
    'same member: exactly one call, carrying A\'s own configuration',
    () async {
      final rec = _Recorder();
      final outcome = await saveMemberConfiguration(
        rpc: rec.call,
        snapshot: _snapshotFor(
          'member-A',
          permissions: ['ORDER_VIEW', 'MEMBER_VIEW'],
        ),
        shownMemberId: 'member-A',
        confirmedRegionId: 'r-a',
        confirmedScope: 'descendants',
      );
      expect(outcome, MemberConfigSaveOutcome.saved);
      expect(rec.calls, hasLength(1));
      final (fn, params) = rec.calls.single;
      expect(fn, 'admin_promote_and_configure_member');
      expect(params['p_member_id'], 'member-A');
      expect(params['p_region_id'], 'r-a');
      expect(params['p_scope'], 'descendants');
      expect(params['p_permissions'], ['ORDER_VIEW', 'MEMBER_VIEW']);
    },
  );

  test('the snapshot does not follow the set it was copied from', () async {
    final live = <String>{'ORDER_VIEW'};
    final snap = _snapshotFor('member-A', permissions: live);
    // What _pickMember does to the shared set when another member is picked.
    live
      ..clear()
      ..add('FINANCIAL_VIEW');
    final rec = _Recorder();
    await saveMemberConfiguration(
      rpc: rec.call,
      snapshot: snap,
      shownMemberId: 'member-A',
      confirmedRegionId: 'r-a',
      confirmedScope: 'self',
    );
    expect(rec.calls.single.$2['p_permissions'], ['ORDER_VIEW']);
  });

  test('a scope confirmed for another region writes nothing', () async {
    final rec = _Recorder();
    final outcome = await saveMemberConfiguration(
      rpc: rec.call,
      snapshot: _snapshotFor('member-A', regionId: 'r-a'),
      shownMemberId: 'member-A',
      confirmedRegionId: 'r-b',
      confirmedScope: 'descendants',
    );
    expect(outcome, MemberConfigSaveOutcome.refusedScopeNotBound);
    expect(rec.calls, isEmpty);
  });

  test(
    'an admin role with a region and no confirmed scope writes nothing',
    () async {
      final rec = _Recorder();
      final outcome = await saveMemberConfiguration(
        rpc: rec.call,
        snapshot: _snapshotFor('member-A'),
        shownMemberId: 'member-A',
        confirmedRegionId: null,
        confirmedScope: null,
      );
      expect(outcome, MemberConfigSaveOutcome.refusedScopeNotBound);
      expect(rec.calls, isEmpty);
    },
  );

  test('demoting to customer needs no scope and sends none', () async {
    final rec = _Recorder();
    final outcome = await saveMemberConfiguration(
      rpc: rec.call,
      snapshot: _snapshotFor(
        'member-A',
        role: 'customer',
        permissions: const [],
      ),
      shownMemberId: 'member-A',
      confirmedRegionId: null,
      confirmedScope: null,
    );
    expect(outcome, MemberConfigSaveOutcome.saved);
    expect(rec.calls.single.$2.containsKey('p_scope'), isFalse);
  });
}
