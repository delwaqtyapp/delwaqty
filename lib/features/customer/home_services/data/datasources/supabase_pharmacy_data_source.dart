import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/errors/exceptions.dart';
import 'package:delwaqty/core/net/read_timeout.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/pharmacy.dart';

/// The customer's only pharmacy read path (1407).
///
/// It reads the narrow `pharmacies_public` view - active, licensed
/// pharmacies, seven columns, no products and no prices - and it is
/// deliberately not [SupabaseMerchantDataSource]: that one excludes
/// `type = 'pharmacy'` in six queries and must keep doing so (1355), because
/// the commerce surfaces must never list a pharmacy.
class SupabasePharmacyDataSource {
  SupabasePharmacyDataSource(this._client);

  final SupabaseClient _client;

  Future<List<Pharmacy>> getPharmacies() async {
    try {
      // Typed as Future so the customer read timeout applies to the builder
      // rather than to a response that already arrived (1996).
      final Future<List<Map<String, dynamic>>> query = _client
          .from('pharmacies_public')
          .select()
          .order('name');
      final data = await query.withCustomerReadTimeout();
      return data.map((row) => Pharmacy.fromJson(row)).toList();
    } on TimeoutException {
      rethrow;
    } catch (e) {
      throw ServerException(message: e.toString());
    }
  }
}

final supabasePharmacyDataSourceProvider = Provider<SupabasePharmacyDataSource>(
  (ref) => SupabasePharmacyDataSource(ref.watch(supabaseClientProvider)),
);
