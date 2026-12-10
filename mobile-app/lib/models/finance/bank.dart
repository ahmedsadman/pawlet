/// A bank account (deposit) or credit card.
class Bank {
  const Bank({
    required this.id,
    required this.name,
    required this.accountType,
    this.cardDigits,
    this.lastBalance,
    this.lastBalanceAt,
    required this.createdAt,
    this.matchers = const [],
  });

  final int id;
  final String name;

  /// `"deposit"` or `"credit"`.
  final String accountType;

  /// `"1234|5678"` (first4|last4) for credit cards, else null.
  final String? cardDigits;

  /// Lowercase matcher substrings from the bank catalog: an incoming SMS belongs
  /// to this bank when its sender contains any of them.
  final List<String> matchers;

  /// Decimal amount kept as a string for precision; null for credit cards.
  final String? lastBalance;
  final DateTime? lastBalanceAt;
  final DateTime createdAt;

  bool get isCredit => accountType == 'credit';
  bool get isDeposit => accountType == 'deposit';

  /// Last four card digits, or null when unavailable.
  String? get last4 {
    final digits = cardDigits;
    if (digits == null) return null;
    final parts = digits.split('|');
    return parts.length == 2 ? parts[1] : null;
  }
}
