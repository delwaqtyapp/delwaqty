import 'dart:typed_data';

import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_balance.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_transaction.dart';

abstract interface class WalletRepository {
  Future<WalletBalance> getBalance(String userId);
  Future<List<WalletTransaction>> getTransactions(
    String userId, {
    int limit,
    int offset,
  });
  Future<WalletTransaction> topUp(
    String userId,
    double amount,
    String method, {
    String? idempotencyKey,
    String? transferReference,
    Uint8List? proofBytes,
    String? proofFileName,
  });
  Future<WalletTransaction> pay(
    String userId,
    double amount,
    String description, {
    String? referenceId,
    String? referenceType,
  });
  Future<WalletTransaction?> getTransactionById(String transactionId);
}
