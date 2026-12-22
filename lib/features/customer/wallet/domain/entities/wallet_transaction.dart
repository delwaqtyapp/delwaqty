import 'package:freezed_annotation/freezed_annotation.dart';

part 'wallet_transaction.freezed.dart';
part 'wallet_transaction.g.dart';

// No tip type: a tip is cash hand-to-hand outside the platform and is
// never recorded (Founder correction 2026-12-12), so the wallet has
// no tip line.
enum TransactionType { topup, payment, refund, withdrawal, transfer }

@freezed
abstract class WalletTransaction with _$WalletTransaction {
  const factory WalletTransaction({
    required String id,
    required String walletId,
    required TransactionType type,
    required double amount,
    required String description,
    String? referenceId,
    required DateTime createdAt,
  }) = _WalletTransaction;

  factory WalletTransaction.fromJson(Map<String, dynamic> json) =>
      _$WalletTransactionFromJson(json);
}
