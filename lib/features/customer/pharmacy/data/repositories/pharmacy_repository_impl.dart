import 'package:delwaqty/features/customer/pharmacy/data/datasources/remote/supabase_pharmacy_data_source.dart';
import 'package:delwaqty/features/customer/pharmacy/domain/entities/pharmacy.dart';
import 'package:delwaqty/features/customer/pharmacy/domain/repositories/pharmacy_repository.dart';

class PharmacyRepositoryImpl implements PharmacyRepository {
  PharmacyRepositoryImpl(this._dataSource);

  final SupabasePharmacyDataSource _dataSource;

  @override
  Future<List<Pharmacy>> getPharmacies() => _dataSource.getPharmacies();

  @override
  Future<Pharmacy?> getPharmacyById(String id) =>
      _dataSource.getPharmacyById(id);
}
