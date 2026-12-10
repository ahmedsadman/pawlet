import 'sms_text.dart';

/// Transaction kind. Values mirror the backend `TransactionType` enum.
enum TxType {
  income('income'),
  expense('expense'),
  transfer('transfer');

  const TxType(this.value);

  final String value;

  static TxType fromValue(String value) =>
      values.firstWhere((t) => t.value == value, orElse: () => TxType.expense);
}

/// A single transaction row.
class TransactionItem {
  const TransactionItem({
    required this.id,
    required this.messageId,
    this.bankId,
    this.bankName,
    this.bankAccountType,
    required this.sender,
    required this.normalizedAmount,
    required this.normalizedCurrency,
    this.originalAmount,
    this.originalCurrency,
    required this.type,
    required this.date,
    this.pairedWithId,
    this.pairedWithMessageId,
    this.billId,
    this.message,
    this.pairedMessage,
  });

  final int id;
  final int? messageId;
  final int? bankId;
  final String? bankName;

  /// `"deposit"` or `"credit"` for the linked bank, else null.
  final String? bankAccountType;
  final String sender;

  /// Decimal amount kept as a string for precision.
  final String normalizedAmount;
  final String normalizedCurrency;
  final String? originalAmount;
  final String? originalCurrency;
  final TxType type;
  final DateTime date;
  final int? pairedWithId;
  final int? pairedWithMessageId;
  final int? billId;

  /// This row's backing SMS; null for a manual row.
  final SmsText? message;

  /// The paired transaction's backing SMS, when there is one.
  final SmsText? pairedMessage;

  bool get isCreditCard => bankAccountType == 'credit';

  /// Whether there is any SMS text to reveal for this row (its own message or
  /// its paired counterpart's).
  bool get hasSmsText => message != null || pairedMessage != null;

  /// Numeric magnitude for display math (sign is applied per [type]).
  double get amountValue => double.tryParse(normalizedAmount) ?? 0;
}
