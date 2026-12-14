import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/provider/financial/data/merchant_penalties_api.dart';
import 'package:delwaqty/features/provider/financial/domain/entities/merchant_penalty.dart';

final merchantPenaltiesProvider = FutureProvider<List<MerchantPenalty>>((
  ref,
) async {
  final api = ref.read(merchantPenaltiesApiProvider);
  return api.myPenalties();
});
