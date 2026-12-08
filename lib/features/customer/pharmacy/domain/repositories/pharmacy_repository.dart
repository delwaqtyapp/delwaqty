import 'package:delwaqty/features/customer/pharmacy/domain/entities/pharmacy.dart';

abstract class PharmacyRepository {
  Future<List<Pharmacy>> getPharmacies();

  Future<Pharmacy?> getPharmacyById(String id);
}
