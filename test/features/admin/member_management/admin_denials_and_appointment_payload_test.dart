import 'package:delwaqty/features/admin/member_management/domain/admin_write_payloads.dart';
import 'package:delwaqty/features/admin/member_management/presentation/widgets/permission_denials_section.dart'
    show AdminPermissionDenial;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('deny', () {
    test('sends exactly the three parameters 876 declares', () {
      final params = denyPermissionParams(
        adminId: 'admin-1',
        permission: 'ORDER_CANCEL',
        reason: '  cancels without telling the shop  ',
      );
      expect(params.keys.toSet(), {'p_admin_id', 'p_permission', 'p_reason'});
      expect(params['p_admin_id'], 'admin-1');
      expect(params['p_permission'], 'ORDER_CANCEL');
      expect(params['p_reason'], 'cancels without telling the shop');
    });

    test(
      'refuses a blank reason instead of sending a denial nobody can explain',
      () {
        for (final blank in ['', '   ', '\n\t ']) {
          expect(
            () => denyPermissionParams(
              adminId: 'admin-1',
              permission: 'ORDER_CANCEL',
              reason: blank,
            ),
            throwsArgumentError,
            reason: 'reason was "$blank"',
          );
        }
      },
    );
  });

  group('lift', () {
    test('carries denied_at back exactly as the server sent it, microseconds '
        'and offset included', () {
      // The case a round trip through DateTime breaks: Postgres keeps
      // microseconds, DateTime keeps milliseconds and re-encodes in UTC, so a
      // reformatted value no longer equals the row and the owner is told the
      // denial was replaced when it never moved.
      const fromServer = '2026-12-06 07:01:23.456789+02';
      final params = liftDenialParams(
        adminId: 'admin-1',
        permission: 'MEMBER_BAN',
        reason: 'the shop asked us to lift it',
        deniedAtIso: fromServer,
      );
      expect(params.keys.toSet(), {
        'p_admin_id',
        'p_permission',
        'p_reason',
        'p_denied_at',
      });
      expect(params['p_denied_at'], fromServer);
      expect(
        params['p_denied_at'],
        isNot(endsWith('Z')),
        reason: 'a UTC re-encoding is what loses the offset and microseconds',
      );
    });

    test('refuses a blank reason', () {
      expect(
        () => liftDenialParams(
          adminId: 'admin-1',
          permission: 'MEMBER_BAN',
          reason: ' ',
          deniedAtIso: '2026-12-06 07:01:23.456789+02',
        ),
        throwsArgumentError,
      );
    });

    test('refuses a denial with no server timestamp rather than reformatting '
        'one', () {
      expect(
        () => liftDenialParams(
          adminId: 'admin-1',
          permission: 'MEMBER_BAN',
          reason: 'lift it',
          deniedAtIso: '  ',
        ),
        throwsArgumentError,
      );
    });

    test('fromMap keeps the server string beside the parsed value', () {
      final denial = AdminPermissionDenial.fromMap(<String, dynamic>{
        'permission': 'MEMBER_BAN',
        'reason': 'x',
        'denied_at': '2026-12-06T07:01:23.456789+02:00',
      });
      expect(denial.deniedAtRaw, '2026-12-06T07:01:23.456789+02:00');
      expect(denial.deniedAt.millisecondsSinceEpoch, isNot(0));
    });
  });

  group('the revoke path probe', () {
    test(
      'a missing versioned revoke is a capability answer, not a failure',
      () {
        // What PostgREST answers on a build carrying 744 but not 917.
        expect(
          appointmentRevokePathMissing(
            'PostgrestException(message: Could not find the function '
            'public.revoke_appointment_right(p_admin_id, p_permission, '
            'p_region_id, p_expected_granted_at) in the schema cache, '
            'code: PGRST202)',
          ),
          isTrue,
        );
      },
    );

    test('a refusal from the revoke that does exist is not a missing path', () {
      // 917's own refusals: the grant moved, or there is no such right. Both
      // mean the function is there and answered.
      expect(
        appointmentRevokePathMissing(
          'PostgrestException(message: No such appointment right, '
          'code: P0001)',
        ),
        isFalse,
      );
      expect(
        appointmentRevokePathMissing(
          'PostgrestException(message: APPOINTMENT_GRANT_CHANGED, '
          'code: P0001)',
        ),
        isFalse,
      );
    });
  });

  group('appointment rights', () {
    test('grant sends an explicit null region for "every region"', () {
      final params = grantAppointmentRightParams(
        adminId: 'admin-1',
        permission: 'ADMIN_CREATE',
        regionId: null,
      );
      expect(params.keys.toSet(), {
        'p_admin_id',
        'p_permission',
        'p_region_id',
      });
      expect(params.containsKey('p_region_id'), isTrue);
      expect(params['p_region_id'], isNull);
    });

    test('grant sends the chosen region', () {
      final params = grantAppointmentRightParams(
        adminId: 'admin-1',
        permission: 'ADMIN_ROLE_ASSIGN',
        regionId: 'region-cairo',
      );
      expect(params['p_region_id'], 'region-cairo');
    });

    test('revoke names the region the row holds, not a screen selection', () {
      final scoped = revokeAppointmentRightParams(
        adminId: 'admin-1',
        right: AdminAppointmentRight(
          permission: 'ADMIN_CREATE',
          grantedAt: DateTime.utc(2026, 12, 1),
          grantedAtRaw: '2026-12-01 00:00:00+00',
          regionId: 'region-giza',
        ),
      );
      expect(scoped['p_region_id'], 'region-giza');
      // 917: the revoke names the version of the row the confirmation was for
      expect(scoped['p_expected_granted_at'], '2026-12-01 00:00:00+00');

      final unscoped = revokeAppointmentRightParams(
        adminId: 'admin-1',
        right: AdminAppointmentRight(
          permission: 'ADMIN_CREATE',
          grantedAt: DateTime.utc(2026, 12, 1),
          grantedAtRaw: '2026-12-01 00:00:00+00',
        ),
      );
      expect(unscoped.containsKey('p_region_id'), isTrue);
      expect(unscoped['p_region_id'], isNull);
    });

    test('the version goes back exactly as the server sent it, microseconds and '
        'offset included', () {
      // the case a round trip through DateTime breaks: Postgres keeps
      // microseconds, DateTime keeps milliseconds, and toIso8601String
      // re-encodes in UTC. Reformatted, this value would not equal the row and
      // the owner would be told the grant changed when it never did.
      const fromServer = '2026-12-06 07:01:23.456789+02';
      final params = revokeAppointmentRightParams(
        adminId: 'admin-1',
        right: AdminAppointmentRight(
          permission: 'ADMIN_CREATE',
          grantedAt: DateTime.parse(fromServer).toLocal(),
          grantedAtRaw: fromServer,
        ),
      );
      expect(params['p_expected_granted_at'], fromServer);
      expect(
        params['p_expected_granted_at'],
        isNot(endsWith('Z')),
        reason:
            'a UTC re-encoding is what loses the offset and the microseconds',
      );
    });

    test('fromMap keeps the server string beside the parsed value', () {
      final right = AdminAppointmentRight.fromMap(<String, dynamic>{
        'permission': 'ADMIN_CREATE',
        'region_id': 'region-giza',
        'granted_at': '2026-12-06T07:01:23.456789+02:00',
      });
      expect(right.grantedAtRaw, '2026-12-06T07:01:23.456789+02:00');
      expect(right.grantedAt.millisecondsSinceEpoch, isNot(0));
    });

    test(
      'a right with no server string is refused rather than reformatted',
      () {
        expect(
          () => revokeAppointmentRightParams(
            adminId: 'admin-1',
            right: AdminAppointmentRight(
              permission: 'ADMIN_CREATE',
              grantedAt: DateTime.utc(2026, 12, 1),
            ),
          ),
          throwsArgumentError,
        );
      },
    );

    test('a right with a region id but no region name is never shown as every '
        'region', () {
      const all = 'Every region';
      const unknown = 'Unknown region';

      final unscoped = AdminAppointmentRight(
        permission: 'ADMIN_CREATE',
        grantedAt: DateTime.utc(2026, 12, 1),
      );
      expect(
        unscoped.label('ar', allRegions: all, unknownRegion: unknown),
        all,
      );

      // the name follows the interface language, chosen at render time
      final scoped = AdminAppointmentRight(
        permission: 'ADMIN_CREATE',
        grantedAt: DateTime.utc(2026, 12, 1),
        regionId: 'region-cairo',
      ).withRegionNames(nameAr: 'القاهرة', nameEn: 'Cairo');
      expect(
        scoped.label('ar', allRegions: all, unknownRegion: unknown),
        'القاهرة',
      );
      expect(
        scoped.label('en', allRegions: all, unknownRegion: unknown),
        'Cairo',
      );

      // 744 keeps no foreign key on region_id: a deleted region leaves a
      // scoped right with nothing to name, and it is not an all-regions right
      final orphan = AdminAppointmentRight(
        permission: 'ADMIN_CREATE',
        grantedAt: DateTime.utc(2026, 12, 1),
        regionId: 'region-deleted',
      );
      expect(
        orphan.label('en', allRegions: all, unknownRegion: unknown),
        unknown,
      );
      expect(
        orphan.label('ar', allRegions: all, unknownRegion: unknown),
        unknown,
      );
    });
  });
}
