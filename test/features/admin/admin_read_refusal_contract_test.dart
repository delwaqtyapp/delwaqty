import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_role_matrix_page.dart'
    show parsePermissionMatrixResponse, parseViewerEffectivePermissionsResponse;
import 'package:delwaqty/features/admin_management/data/datasources/remote/admin_management_data_source.dart'
    show parseAdminPermissionsResponse;
import 'package:delwaqty/features/admin/presentation/pages/admin_handoff_followups_page.dart'
    show HandoffFollowupsApi;
import 'package:delwaqty/features/admin/presentation/pages/admin_profile_page.dart'
    show parseAdminProfileResponse;
import 'package:delwaqty/features/admin/presentation/pages/admin_provider_pricing_page.dart'
    show parseProviderPricingPageResponse;
import 'package:delwaqty/features/admin/domain/admin_rpc_rows.dart';
import 'package:delwaqty/services/admin/admin_providers.dart'
    show parseCategoryPricingResponse;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('admin refusal-shaped read contracts', () {
    test('shared row parser keeps genuine empty data and rejects refusals', () {
      expect(parseAdminRpcRows([], operation: 'list_work_requests'), isEmpty);
      expect(
        () => parseAdminRpcRows({
          'code': '42501',
          'message': 'Not authorized',
        }, operation: 'list_work_requests'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => parseAdminRpcRows([42], operation: 'list_work_requests'),
        throwsA(isA<FormatException>()),
      );
    });

    test(
      'handoff list requires a successful envelope and a row list',
      () async {
        final emptyApi = HandoffFollowupsApi(
          call: (_, _) async => {'ok': true, 'items': <dynamic>[]},
        );
        expect(await emptyApi.list(), isEmpty);

        final refusedApi = HandoffFollowupsApi(
          call: (_, _) async => {'ok': false, 'code': 'FORBIDDEN'},
        );
        await expectLater(refusedApi.list(), throwsA(isA<FormatException>()));

        final malformedApi = HandoffFollowupsApi(
          call: (_, _) async => {'ok': true},
        );
        await expectLater(malformedApi.list(), throwsA(isA<FormatException>()));
      },
    );

    test(
      'provider pricing response keeps empty page distinct from refusal',
      () {
        expect(
          parseProviderPricingPageResponse({'items': <dynamic>[], 'total': 0}),
          containsPair('items', isEmpty),
        );
        expect(
          () => parseProviderPricingPageResponse({
            'code': '42501',
            'message': 'Not authorized',
          }),
          throwsA(isA<FormatException>()),
        );
        expect(
          () => parseProviderPricingPageResponse({'total': 0}),
          throwsA(isA<FormatException>()),
        );
      },
    );

    test('category pricing validates the required list envelope', () {
      expect(
        parseCategoryPricingResponse({
          'items': <dynamic>[],
          'can_edit': false,
          'platform_default_hourly_rate': 150,
        })['items'],
        isEmpty,
      );
      expect(
        () => parseCategoryPricingResponse({
          'code': '42501',
          'message': 'Not authorized',
        }),
        throwsA(isA<FormatException>()),
      );
    });

    test('role matrix requires its three real string lists', () {
      expect(
        parsePermissionMatrixResponse({
          'all': <String>[],
          'defaults': <String>[],
          'owner_only': <String>[],
        })['all'],
        isEmpty,
      );
      expect(
        () => parsePermissionMatrixResponse({'code': '42501'}),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => parsePermissionMatrixResponse({
          'all': <Object>['ORDER_VIEW', 1],
          'defaults': <String>[],
          'owner_only': <String>[],
        }),
        throwsA(isA<FormatException>()),
      );
    });

    test('viewer permission refusal is an error, not an empty grant set', () {
      expect(
        parseViewerEffectivePermissionsResponse({
          'authorized': true,
          'effective': <String>[],
          'grants': <String>[],
        }),
        isEmpty,
      );
      expect(
        () => parseViewerEffectivePermissionsResponse({
          'authorized': false,
          'effective': <String>[],
          'grants': <String>[],
        }),
        throwsA(isA<FormatException>()),
      );
    });

    test('capability editor preserves intentional authorized false', () {
      final denied = parseAdminPermissionsResponse({
        'authorized': false,
        'grants': <String>[],
        'effective': <String>[],
      });
      expect(denied['authorized'], isFalse);
      expect(denied['grants'], isEmpty);
      expect(denied['effective'], isEmpty);

      expect(
        parseAdminPermissionsResponse({
          'authorized': true,
          'grants': <String>[],
          'effective': <String>[],
        })['authorized'],
        isTrue,
      );
      expect(
        () => parseAdminPermissionsResponse({
          'code': '42501',
          'message': 'Not authorized',
        }),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => parseAdminPermissionsResponse({
          'authorized': false,
          'grants': <String>[],
        }),
        throwsA(isA<FormatException>()),
      );
    });

    test('profile refusal cannot populate an empty-looking profile', () {
      // The shape get_admin_profile returns, and nothing else: its one live
      // definition in 000_baseline.sql builds email, role, is_owner,
      // region_name and total_earnings. The fixture here used to carry id,
      // is_active, full_name and region_id, which no RPC in this repository
      // returns - a fixture written from the parser's expectation, so it
      // agreed with the parser and not with the server.
      final profile = parseAdminProfileResponse({
        'email': 'admin@example.test',
        'role': 'admin',
        'is_owner': false,
        'region_name': null,
        'total_earnings': 0,
      });
      expect(profile['total_earnings'], 0);

      expect(
        () => parseAdminProfileResponse({
          'code': '42501',
          'message': 'Not authorized',
        }),
        throwsA(isA<FormatException>()),
      );

      // A field the server does send, missing, is still a refusal: the point of
      // the parser is to refuse malformed answers, not to accept anything that
      // is not a refusal object.
      expect(
        () => parseAdminProfileResponse({
          'email': 'admin@example.test',
          'role': 'admin',
          'is_owner': false,
        }),
        throwsA(isA<FormatException>()),
        reason:
            'total_earnings is in the response; without it the read is wrong',
      );
    });
  });
}
