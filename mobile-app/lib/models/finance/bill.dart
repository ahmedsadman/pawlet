import 'sms_text.dart';

/// A credit-card bill.
class Bill {
  const Bill({
    required this.id,
    required this.messageId,
    required this.sender,
    required this.receivedAt,
    this.bankId,
    this.bankName,
    required this.normalizedTotalDue,
    required this.normalizedCurrency,
    this.originalAmount,
    this.originalCurrency,
    this.statementPeriod,
    this.paidAt,
    this.linkedTransactionIds = const [],
    required this.createdAt,
    this.message,
  });

  final int id;
  final int messageId;
  final String sender;
  final DateTime receivedAt;
  final int? bankId;
  final String? bankName;

  /// Decimal amount kept as a string for precision.
  final String normalizedTotalDue;
  final String normalizedCurrency;
  final String? originalAmount;
  final String? originalCurrency;
  final DateTime? statementPeriod;
  final DateTime? paidAt;
  final List<int> linkedTransactionIds;
  final DateTime createdAt;

  /// The bill's SMS.
  final SmsText? message;

  bool get isPaid => paidAt != null;
}
