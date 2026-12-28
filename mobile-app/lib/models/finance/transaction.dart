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

/// Longest note a transaction may carry.
const int kNoteMaxLength = 100;

/// Whether a row may carry a category. Income never does; expenses always can;
/// a transfer only when it is a bank-less manual entry (SMS and bank-attached
/// transfers are internal money movement).
bool isCategorizable({
  required TxType type,
  required int? messageId,
  required int? bankId,
}) => switch (type) {
  TxType.income => false,
  TxType.expense => true,
  TxType.transfer => messageId == null && bankId == null,
};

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
    this.categoryId,
    this.categoryName,
    this.categoryArgb,
    this.categoryIcon,
    this.note,
    this.categoryAuto = false,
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

  final int? categoryId;
  final String? categoryName;
  final int? categoryArgb;
  final String? categoryIcon;
  final String? note;

  /// Whether the category was set by a learned rule rather than the user.
  final bool categoryAuto;

  /// True for a user-entered row (no backing SMS).
  bool get isManual => messageId == null;

  /// True for a manual row with no bank attached (all new manual entries).
  bool get isBankless => messageId == null && bankId == null;

  /// Display title: the note when there is one, else the category for
  /// bank-less rows or the sender.
  String get title =>
      note ?? (isBankless ? (categoryName ?? 'Manual entry') : sender);

  /// An SMS/bank row whose title is its note (the sender moves to line two).
  bool get isTitledByNote => note != null && !isBankless;

  bool get isCreditCard => bankAccountType == 'credit';

  /// Whether the row has an expense category.
  bool get isCategorized => categoryName != null;

  /// Whether the category came from a learned rule and is still shown.
  bool get isAutoCategorized => categoryAuto && isCategorized;

  /// Whether there is any SMS text to reveal for this row (its own message or
  /// its paired counterpart's).
  bool get hasSmsText => message != null || pairedMessage != null;
}
