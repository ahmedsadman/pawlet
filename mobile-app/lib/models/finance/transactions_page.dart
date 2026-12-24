import 'transaction.dart';

/// Per-type sums for the current filter (transfers excluded).
class Totals {
  const Totals({required this.income, required this.expense});

  final String income;
  final String expense;
}

/// A page of transactions.
class TransactionsPage {
  const TransactionsPage({
    required this.transactions,
    required this.total,
    required this.page,
    required this.pageSize,
    required this.totals,
    this.dayNets = const {},
  });

  final List<TransactionItem> transactions;
  final int total;
  final int page;
  final int pageSize;
  final Totals totals;

  /// Income minus expense (Decimal string) per local day, keyed by local
  /// midnight. Only days present on this page with a non-zero net.
  final Map<DateTime, String> dayNets;

  int get totalPages =>
      pageSize <= 0 ? 1 : (total / pageSize).ceil().clamp(1, 1 << 30);
}
