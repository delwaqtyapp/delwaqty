import 'dart:convert';

import 'package:delwaqty/data/datasources/remote/postgrest_escape.dart';
import 'package:delwaqty/data/repositories/admin_repository.dart';
import 'package:delwaqty/data/datasources/remote/supabase_merchant_data_source.dart';
import 'package:delwaqty/data/datasources/remote/supabase_product_data_source.dart';
import 'package:delwaqty/features/_shared/regions/data/datasources/remote/supabase_region_data_source.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockHttpClient extends Mock implements http.Client {}

void main() {
  setUpAll(() {
    registerFallbackValue(http.Request('GET', Uri.parse('https://x')));
  });

  test('a comma becomes a space, so the or() list cannot split', () {
    expect(escapePostgrestLike('a,b'), 'a b');
  });

  test('parentheses and quotes become spaces, so the group cannot close', () {
    expect(escapePostgrestLike('a)b'), 'a b');
    expect(escapePostgrestLike('a(b'), 'a b');
    expect(escapePostgrestLike('a"b'), 'a b');
  });

  test('percent and underscore escape the LIKE wildcards', () {
    expect(escapePostgrestLike('50%'), r'50\%');
    expect(escapePostgrestLike('a_b'), r'a\_b');
  });

  test('the escape backslash itself is doubled first', () {
    expect(escapePostgrestLike(r'a\b'), r'a\\b');
    expect(escapePostgrestLike(r'\%'), r'\\\%');
  });

  group('captured PostgREST requests', () {
    late _MockHttpClient httpClient;
    late SupabaseClient supabase;
    late List<http.Request> captured;

    setUp(() {
      httpClient = _MockHttpClient();
      supabase = SupabaseClient(
        'https://example.supabase.co',
        'anon-key',
        httpClient: httpClient,
      );
      captured = [];
      when(() => httpClient.send(any())).thenAnswer((invocation) async {
        final request = invocation.positionalArguments[0] as http.Request;
        captured.add(request);
        return http.StreamedResponse(
          Stream.value(utf8.encode('[]')),
          200,
          request: request,
        );
      });
    });

    String orParam(http.Request request) {
      final or = request.url.queryParameters['or'];
      expect(or, isNotNull, reason: '${request.url} carries no or filter');
      return or!;
    }

    test('product search with "a,b" sends one or() condition', () async {
      await SupabaseProductDataSource(
        supabase,
        AppLogger(),
      ).searchProducts('a,b');
      expect(captured, hasLength(1));
      // PostgREST wraps the or value in its own parens; inside them the
      // whole filter is exactly three ilike conditions (name, Arabic name,
      // description) joined by structural commas, and the value carries no
      // structural characters.
      expect(
        orParam(captured.single),
        '(name.ilike.%a b%,name_ar.ilike.%a b%,description.ilike.%a b%)',
      );
    });

    test(
      'admin user search with "a,b" sends one condition per column',
      () async {
        await AdminRepository(client: supabase).getUsers(search: 'a,b');
        expect(
          orParam(captured.single),
          '(full_name.ilike.%a b%,email.ilike.%a b%)',
        );
      },
    );

    test('product search with "a)b" cannot close the or() group', () async {
      await SupabaseProductDataSource(
        supabase,
        AppLogger(),
      ).searchProducts('a)b');
      expect(
        orParam(captured.single),
        '(name.ilike.%a b%,name_ar.ilike.%a b%,description.ilike.%a b%)',
      );
    });

    test(
      'product search with "50%" escapes the wildcard on the wire',
      () async {
        await SupabaseProductDataSource(
          supabase,
          AppLogger(),
        ).searchProducts('50%');
        expect(
          orParam(captured.single),
          r'(name.ilike.%50\%%,name_ar.ilike.%50\%%,description.ilike.%50\%%)',
        );
      },
    );

    test('merchant search with "a,b" sends one or() condition', () async {
      await SupabaseMerchantDataSource(
        supabase,
        AppLogger(),
      ).searchMerchants('a,b');
      expect(captured, hasLength(1));
      // PostgREST wraps the or value in its own parens; inside them the
      // whole filter is exactly two ilike conditions joined by one
      // structural comma, and the value carries no structural characters.
      expect(
        orParam(captured.single),
        '(name.ilike.%a b%,description.ilike.%a b%)',
      );
    });

    test('merchant search with "a)b" cannot close the or() group', () async {
      await SupabaseMerchantDataSource(
        supabase,
        AppLogger(),
      ).searchMerchants('a)b');
      expect(
        orParam(captured.single),
        '(name.ilike.%a b%,description.ilike.%a b%)',
      );
    });

    test(
      'merchant search with "50%" escapes the wildcard on the wire',
      () async {
        await SupabaseMerchantDataSource(
          supabase,
          AppLogger(),
        ).searchMerchants('50%');
        expect(
          orParam(captured.single),
          r'(name.ilike.%50\%%,description.ilike.%50\%%)',
        );
      },
    );

    test('region search with "a,b" sends one or() condition', () async {
      await SupabaseRegionDataSource(supabase).searchRegions('a,b');
      expect(captured, hasLength(1));
      // PostgREST wraps the or value in its own parens; inside them the
      // whole filter is exactly two ilike conditions joined by one
      // structural comma, and the value carries no structural characters.
      expect(
        orParam(captured.single),
        '(name_ar.ilike.%a b%,name_en.ilike.%a b%)',
      );
    });

    test('region search with "a)b" cannot close the or() group', () async {
      await SupabaseRegionDataSource(supabase).searchRegions('a)b');
      expect(
        orParam(captured.single),
        '(name_ar.ilike.%a b%,name_en.ilike.%a b%)',
      );
    });

    test('region search with "50%" escapes the wildcard on the wire', () async {
      await SupabaseRegionDataSource(supabase).searchRegions('50%');
      expect(
        orParam(captured.single),
        r'(name_ar.ilike.%50\%%,name_en.ilike.%50\%%)',
      );
    });

    test('geo places search with "a,b" sends one or() condition', () async {
      await SupabaseRegionDataSource(supabase).getGeoPlaces(query: 'a,b');
      expect(captured, hasLength(1));
      expect(
        orParam(captured.single),
        '(name_ar.ilike.%a b%,name_en.ilike.%a b%)',
      );
    });

    test(
      'geo places search with "50%" escapes the wildcard on the wire',
      () async {
        await SupabaseRegionDataSource(supabase).getGeoPlaces(query: '50%');
        expect(
          orParam(captured.single),
          r'(name_ar.ilike.%50\%%,name_en.ilike.%50\%%)',
        );
      },
    );
  });
}
