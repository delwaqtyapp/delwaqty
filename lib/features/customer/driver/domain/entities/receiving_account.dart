/// A platform receiving account (InstaPay / Vodafone Cash / bank) that a
/// captain pays his open debt through. Read live from
/// get_active_receiving_accounts; never stored in the app.
class ReceivingAccount {
  const ReceivingAccount({
    required this.method,
    required this.name,
    required this.identifier,
    this.instructions,
  });

  factory ReceivingAccount.fromJson(Map<String, dynamic> row) =>
      ReceivingAccount(
        method: row['method'] as String? ?? '',
        name: (row['display_name'] as String? ?? '').trim(),
        identifier: (row['account_identifier'] as String? ?? '').trim(),
        instructions: (row['instructions'] as String?)?.trim(),
      );

  final String method;
  final String name;
  final String identifier;
  final String? instructions;

  /// The server returns an identifier only to captains with an open debt
  /// (migration 677); an empty identifier means there is no number to show
  /// for this method.
  bool get hasNumber => identifier.isNotEmpty;
}
