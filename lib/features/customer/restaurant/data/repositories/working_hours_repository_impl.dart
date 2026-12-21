import 'package:delwaqty/core/errors/exceptions.dart';
import 'package:delwaqty/core/net/read_timeout.dart';
import 'package:delwaqty/features/customer/restaurant/data/datasources/remote/supabase_working_hours_data_source.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/working_hours.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/working_hours_repository.dart';

class WorkingHoursRepositoryImpl implements WorkingHoursRepository {
  WorkingHoursRepositoryImpl(this._dataSource);
  final SupabaseWorkingHoursDataSource _dataSource;

  @override
  Future<List<WorkingHours>> getHours(
    String merchantId, {
    String? branchId,
  }) async {
    try {
      return await _dataSource
          .getHours(merchantId, branchId: branchId)
          .withCustomerReadTimeout();
    } on TimeoutException {
      rethrow;
    } catch (e) {
      throw ServerException(message: e.toString());
    }
  }
}
