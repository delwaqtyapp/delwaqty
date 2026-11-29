import 'dart:typed_data';

import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_balance.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_transaction.dart';
import 'package:delwaqty/features/customer/wallet/domain/repositories/wallet_repository.dart';
import 'package:delwaqty/features/customer/wallet/data/datasources/remote/supabase_wallet_data_source.dart';

class WalletRepositoryImpl implements WalletRepository {
  WalletRepositoryImpl(this._dataSource);

  final SupabaseWalletDataSource _dataSource;

  @override
  Future<WalletBalance> getBalance(String userId) =>
      _dataSource.getBalance(userId);

  @override
  Future<List<WalletTransaction>> getTransactions(
    String userId, {
    int limit = 20,
    int offset = 0,
  }) => _dataSource.getTransactions(userId, limit: limit, offset: offset);

  @override
  Future<WalletTransaction> topUp(
    String userId,
    double amount,
    String method, {
    String? idempotencyKey,
    String? transferReference,
    Uint8List? proofBytes,
    String? proofFileName,
  }) => _dataSource.topUp(
    userId,
    amount,
    method,
    idempotencyKey: idempotencyKey,
    transferReference: transferReference,
    proofBytes: proofBytes,
    proofFileName: proofFileName,
  );

  @override
  Future<WalletTransaction> pay(
    String userId,
    double amount,
    String description, {
    String? referenceId,
    String? referenceType,
  }) => _dataSource.pay(
    userId,
    amount,
    description,
    referenceId: referenceId,
    referenceType: referenceType,
  );

  @override
  Future<WalletTransaction?> getTransactionById(String transactionId) =>
      _dataSource.getTransactionById(transactionId);
}
